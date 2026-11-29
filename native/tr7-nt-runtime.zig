// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>

const std = @import("std");
const linux = std.os.linux;
const c = std.c;
const threads = @import("winrun_threads.zig");
const W: std.builtin.CallingConvention = .winapi;

const success: u32 = 0;
const timeout_status: u32 = 0x102;
const invalid_handle: u32 = 0xc0000008;
const invalid_parameter: u32 = 0xc000000d;
const no_memory: u32 = 0xc0000017;
const name_collision: u32 = 0xc0000035;
const not_supported: u32 = 0xc00000bb;
const current_process = std.math.maxInt(usize);
const named_directory: usize = 0x36a00000;
const section_base = named_directory + 1;
const windows_epoch: i128 = 11644473600;

const UnicodeString = extern struct {
    len: u16,
    capacity: u16,
    text: ?[*]const u16,
};

const ObjectAttributes = extern struct {
    size: u32,
    root: usize,
    name: ?*const UnicodeString,
    flags: u32,
    security: ?*const anyopaque,
    qos: ?*const anyopaque,
};

const Section = struct {
    fd: i32 = -1,
    size: usize = 0,
    handles: usize = 0,
    views: usize = 0,
    name_len: usize = 0,
    name: [260]u16 = undefined,
};

const View = struct {
    address: usize = 0,
    length: usize = 0,
    section: usize = 0,
};

var lock: c.pthread_mutex_t = .{};
var sections: [32]Section = @splat(.{});
var views: [64]View = @splat(.{});

fn sectionIndex(handle: usize) ?usize {
    if (handle < section_base or handle - section_base >= sections.len) return null;
    return handle - section_base;
}

pub fn ownsSection(handle: usize) bool {
    return sectionIndex(handle) != null;
}

fn releaseSection(section: *Section) void {
    if (section.handles != 0 or section.views != 0) return;
    _ = linux.close(section.fd);
    section.* = .{};
}

fn baseGetNamedObjectDirectory(result: ?*usize) callconv(W) u32 {
    const out = result orelse return invalid_parameter;
    out.* = named_directory;
    return success;
}

fn ntCreateSection(
    result: ?*usize,
    access: u32,
    attributes: ?*const ObjectAttributes,
    maximum_size: ?*align(4) const i64,
    protection: u32,
    allocation: u32,
    file: usize,
) callconv(W) u32 {
    _ = access;
    const out = result orelse return invalid_parameter;
    out.* = 0;
    if (file != 0 or protection != 4 or allocation != 0x08000000) return not_supported;
    const size = std.math.cast(usize, (maximum_size orelse return invalid_parameter).*) orelse return invalid_parameter;
    if (size == 0) return invalid_parameter;

    var name: []const u16 = &.{};
    var open_if = false;
    if (attributes) |attr| {
        if (attr.size != @sizeOf(ObjectAttributes)) return invalid_parameter;
        if (attr.root != 0 and attr.root != named_directory) return invalid_handle;
        open_if = attr.flags & 0x80 != 0;
        if (attr.name) |entry| {
            if (entry.len % 2 != 0 or entry.len > entry.capacity) return invalid_parameter;
            name = (entry.text orelse return invalid_parameter)[0 .. entry.len / 2];
            if (name.len > sections[0].name.len) return invalid_parameter;
        }
    }

    _ = c.pthread_mutex_lock(&lock);
    defer _ = c.pthread_mutex_unlock(&lock);
    var free_index: ?usize = null;
    for (&sections, 0..) |*section, index| {
        if (section.fd < 0) {
            if (free_index == null) free_index = index;
            continue;
        }
        if (name.len != 0 and std.mem.eql(u16, name, section.name[0..section.name_len])) {
            if (!open_if) return name_collision;
            section.handles += 1;
            out.* = section_base + index;
            return 0x40000000; // STATUS_OBJECT_NAME_EXISTS
        }
    }
    const index = free_index orelse return no_memory;
    const fd_result = linux.memfd_create("wins-nt-section", 1); // MFD_CLOEXEC
    if (linux.errno(fd_result) != .SUCCESS) return no_memory;
    const fd: i32 = @intCast(fd_result);
    if (linux.errno(linux.ftruncate(fd, size)) != .SUCCESS) {
        _ = linux.close(fd);
        return no_memory;
    }
    sections[index] = .{ .fd = fd, .size = size, .handles = 1, .name_len = name.len };
    @memcpy(sections[index].name[0..name.len], name);
    out.* = section_base + index;
    return success;
}

pub fn mapView(
    handle: usize,
    process: usize,
    base: ?*?*anyopaque,
    zero_bits: usize,
    commit: usize,
    offset: ?*align(4) const u64,
    view_size: ?*usize,
    inherit: u32,
    allocation: u32,
    protection: u32,
) u32 {
    if (process != current_process or zero_bits != 0 or commit != 0 or allocation != 0)
        return not_supported;
    if ((inherit != 1 and inherit != 2) or (protection != 2 and protection != 4))
        return not_supported;
    const out = base orelse return invalid_parameter;
    const length = view_size orelse return invalid_parameter;
    const start = std.math.cast(usize, if (offset) |o| o.* else 0) orelse return invalid_parameter;
    if (start % 4096 != 0) return invalid_parameter;
    const index = sectionIndex(handle) orelse return invalid_handle;

    _ = c.pthread_mutex_lock(&lock);
    defer _ = c.pthread_mutex_unlock(&lock);
    const section = &sections[index];
    if (section.handles == 0) return invalid_handle;
    if (start >= section.size or length.* > section.size - start) return invalid_parameter;
    const size = if (length.* == 0) section.size - start else length.*;
    const slot = for (&views) |*view| {
        if (view.address == 0) break view;
    } else return no_memory;
    const address = linux.mmap(if (out.*) |p| @ptrCast(p) else null, size, .{ .READ = true, .WRITE = protection == 4 }, .{ .TYPE = .SHARED, .FIXED_NOREPLACE = out.* != null }, section.fd, start);
    if (linux.errno(address) != .SUCCESS) return no_memory;
    if (inherit == 2) _ = linux.madvise(@ptrFromInt(address), size, linux.MADV.DONTFORK);
    slot.* = .{ .address = address, .length = size, .section = index };
    section.views += 1;
    out.* = @ptrFromInt(address);
    length.* = size;
    return success;
}

fn ntUnmapViewOfSection(process: usize, base: ?*const anyopaque) callconv(W) u32 {
    if (process != current_process) return not_supported;
    const address = @intFromPtr(base orelse return invalid_parameter);
    _ = c.pthread_mutex_lock(&lock);
    defer _ = c.pthread_mutex_unlock(&lock);
    for (&views) |*view| {
        if (view.address != address) continue;
        if (linux.errno(linux.munmap(@ptrFromInt(address), view.length)) != .SUCCESS)
            return invalid_parameter;
        const section = &sections[view.section];
        section.views -= 1;
        releaseSection(section);
        view.* = .{};
        return success;
    }
    return invalid_parameter;
}

pub fn closeSection(handle: usize) bool {
    const index = sectionIndex(handle) orelse return false;
    _ = c.pthread_mutex_lock(&lock);
    defer _ = c.pthread_mutex_unlock(&lock);
    const section = &sections[index];
    if (section.handles == 0) return false;
    section.handles -= 1;
    releaseSection(section);
    return true;
}

fn duplicateSection(handle: usize) usize {
    const index = sectionIndex(handle) orelse return 0;
    _ = c.pthread_mutex_lock(&lock);
    defer _ = c.pthread_mutex_unlock(&lock);
    if (sections[index].handles == 0) return 0;
    sections[index].handles += 1;
    return handle;
}

fn ntDuplicateObject(source: usize, handle: usize, target: usize, result: ?*usize, access: u32, attributes: u32, options: u32) callconv(W) u32 {
    _ = access;
    _ = attributes;
    if (source != current_process or target != current_process or options != 2)
        return not_supported;
    const out = result orelse return invalid_parameter;
    out.* = if (handle == current_process - 1) threads.dupCurrentThread() else if (ownsSection(handle)) duplicateSection(handle) else threads.dupHandle(handle);
    return if (out.* != 0) success else invalid_handle;
}

fn remaining100ns(interval: i64) u64 {
    if (interval <= 0) return @intCast(-@as(i128, interval));
    var now: linux.timespec = undefined;
    if (linux.errno(linux.clock_gettime(.REALTIME, &now)) != .SUCCESS) return 0;
    const current = (@as(i128, now.sec) + windows_epoch) * 10_000_000 + @divTrunc(now.nsec, 100);
    return @intCast(@max(0, @as(i128, interval) - current));
}

fn ntWaitForSingleObject(handle: usize, alertable: u8, interval: ?*align(4) const i64) callconv(W) u32 {
    if (alertable != 0) return not_supported;
    const ms: u32 = if (interval) |t| @intCast(@min(0xfffffffe, (remaining100ns(t.*) + 9999) / 10000)) else 0xffffffff;
    return threads.waitOne(handle, ms) orelse invalid_handle;
}

fn ntDelayExecution(alertable: u8, interval: ?*align(4) const i64) callconv(W) u32 {
    if (alertable != 0) return not_supported;
    const remaining = remaining100ns((interval orelse return invalid_parameter).*);
    if (remaining == 0) {
        _ = linux.sched_yield();
        return success;
    }
    var request: linux.timespec = .{ .sec = @intCast(remaining / 10_000_000), .nsec = @intCast((remaining % 10_000_000) * 100) };
    while (true) {
        var rest: linux.timespec = undefined;
        switch (linux.errno(linux.nanosleep(&request, &rest))) {
            .SUCCESS => return success,
            .INTR => request = rest,
            else => return invalid_parameter,
        }
    }
}

const KeyWaiter = struct {
    key: usize,
    release: bool,
    paired: bool = false,
    next: ?*KeyWaiter = null,
};

var key_lock: c.pthread_mutex_t = .{};
var key_wake: c.pthread_cond_t = .{};
var key_waiters: ?*KeyWaiter = null;

fn keyedEvent(handle: usize, key: usize, alertable: u8, interval: ?*align(4) const i64, release: bool) u32 {
    if (handle != 0 or alertable != 0) return not_supported;
    if (key & 1 != 0) return invalid_parameter;
    var deadline: c.timespec = undefined;
    const remaining = if (interval) |t| remaining100ns(t.*) else null;
    if (remaining) |ticks| {
        _ = c.clock_gettime(.REALTIME, &deadline);
        const nanos = @as(u64, @intCast(deadline.nsec)) + (ticks % 10_000_000) * 100;
        deadline.sec += @intCast(ticks / 10_000_000 + nanos / 1_000_000_000);
        deadline.nsec = @intCast(nanos % 1_000_000_000);
    }
    _ = c.pthread_mutex_lock(&key_lock);
    defer _ = c.pthread_mutex_unlock(&key_lock);
    var next = key_waiters;
    while (next) |waiter| : (next = waiter.next) {
        if (waiter.key == key and waiter.release != release and !waiter.paired) {
            waiter.paired = true;
            _ = c.pthread_cond_broadcast(&key_wake);
            return success;
        }
    }
    if (remaining == 0) return timeout_status;

    var waiter = KeyWaiter{ .key = key, .release = release, .next = key_waiters };
    key_waiters = &waiter;
    while (!waiter.paired) {
        const rc = if (remaining != null)
            c.pthread_cond_timedwait(&key_wake, &key_lock, &deadline)
        else
            c.pthread_cond_wait(&key_wake, &key_lock);
        if (rc != .SUCCESS) break;
    }
    var link = &key_waiters;
    while (link.* != &waiter) link = &link.*.?.next;
    link.* = waiter.next;
    return if (waiter.paired) success else timeout_status;
}

fn ntWaitForKeyedEvent(handle: usize, key: usize, alertable: u8, time: ?*align(4) const i64) callconv(W) u32 {
    return keyedEvent(handle, key, alertable, time, false);
}

fn ntReleaseKeyedEvent(handle: usize, key: usize, alertable: u8, time: ?*align(4) const i64) callconv(W) u32 {
    return keyedEvent(handle, key, alertable, time, true);
}

fn ntRaiseHardError(status: u32, count: u32, string_mask: u32, params: ?*const anyopaque, options: u32, response: ?*u32) callconv(W) u32 {
    _ = count;
    _ = string_mask;
    _ = params;
    _ = options;
    if (response) |out| out.* = 0;
    std.debug.print("[WINS:NT] Hard error 0x{x}\n", .{status});
    return not_supported;
}

fn rtlDllShutdownInProgress() callconv(W) u8 {
    // WINS does not run a guest DLL shutdown phase.
    return 0;
}

fn rtlNtStatusToDosError(status: u32) callconv(W) u32 {
    return switch (status) {
        success => 0,
        timeout_status => 1460, // ERROR_TIMEOUT
        name_collision => 183, // ERROR_ALREADY_EXISTS
        invalid_handle => 6,
        invalid_parameter => 87,
        no_memory => 8,
        not_supported => 50,
        else => 317, // ERROR_MR_MID_NOT_FOUND
    };
}

fn queryUnbiasedInterruptTime(result: ?*align(4) u64) callconv(W) i32 {
    const out = result orelse return 0;
    var time: linux.timespec = undefined;
    if (linux.errno(linux.clock_gettime(.MONOTONIC, &time)) != .SUCCESS) return 0;
    out.* = @as(u64, @intCast(time.sec)) * 10_000_000 + @as(u64, @intCast(time.nsec)) / 100;
    return 1;
}

fn raiseFailFastException(record: ?*const u32, context: ?*const anyopaque, flags: u32) callconv(W) noreturn {
    _ = context;
    _ = flags;
    std.debug.print("[WINS:NT] Fail-fast exception 0x{x}\n", .{if (record) |r| r.* else 0xc0000602});
    linux.exit_group(1);
}

pub fn lookupKernel32(name: []const u8) ?*const anyopaque {
    return lookup(name, .{
        .{ "BaseGetNamedObjectDirectory", &baseGetNamedObjectDirectory },
        .{ "QueryUnbiasedInterruptTime", &queryUnbiasedInterruptTime },
        .{ "RaiseFailFastException", &raiseFailFastException },
    });
}

pub fn lookupNtdll(name: []const u8) ?*const anyopaque {
    return lookup(name, .{
        .{ "NtCreateSection", &ntCreateSection },
        .{ "NtDelayExecution", &ntDelayExecution },
        .{ "NtDuplicateObject", &ntDuplicateObject },
        .{ "NtRaiseHardError", &ntRaiseHardError },
        .{ "NtReleaseKeyedEvent", &ntReleaseKeyedEvent },
        .{ "NtUnmapViewOfSection", &ntUnmapViewOfSection },
        .{ "NtWaitForKeyedEvent", &ntWaitForKeyedEvent },
        .{ "NtWaitForSingleObject", &ntWaitForSingleObject },
        .{ "RtlDllShutdownInProgress", &rtlDllShutdownInProgress },
        .{ "RtlNtStatusToDosError", &rtlNtStatusToDosError },
    });
}

fn lookup(name: []const u8, comptime functions: anytype) ?*const anyopaque {
    inline for (functions) |entry| {
        if (std.mem.eql(u8, name, entry[0])) return @ptrCast(entry[1]);
    }
    return null;
}
