// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>

const std = @import("std");
const linux = std.os.linux;

pub const Resolve = *const fn ([]const u8, []const u8, ?u16) ?*const anyopaque;

fn span(bytes: []const u8, offset: usize, length: usize) ![]const u8 {
    if (offset > bytes.len or length > bytes.len - offset) return error.InvalidRange;
    return bytes[offset..][0..length];
}

fn read(comptime T: type, bytes: []const u8, offset: usize) !T {
    const value = try span(bytes, offset, @sizeOf(T));
    return std.mem.readInt(T, value[0..@sizeOf(T)], .little);
}

fn string(bytes: []const u8, offset: usize) ![]const u8 {
    const tail = try span(bytes, offset, bytes.len -| offset);
    const bounded = tail[0..@min(tail.len, 4096)];
    const end = std.mem.indexOfScalar(u8, bounded, 0) orelse return error.InvalidString;
    return bounded[0..end];
}

pub const Tls = struct {
    template: []const u8,
    zero_fill: usize,
    alignment: std.mem.Alignment,
    index: []u8,
    callbacks: []const u8,

    pub fn setIndex(self: Tls, value: u32) void {
        std.mem.writeInt(u32, self.index[0..4], value, .little);
    }

    pub fn allocate(self: Tls, allocator: std.mem.Allocator) ![]u8 {
        const len = @max(1, self.template.len + self.zero_fill);
        const ptr = allocator.rawAlloc(len, self.alignment, @returnAddress()) orelse return error.OutOfMemory;
        @memcpy(ptr[0..self.template.len], self.template);
        @memset(ptr[self.template.len..len], 0);
        return ptr[0..len];
    }

    pub fn notify(self: Tls, base: usize, reason: u32) void {
        var offset: usize = 0;
        while (offset < self.callbacks.len) : (offset += 4) {
            const address = std.mem.readInt(u32, self.callbacks[offset..][0..4], .little);
            const callback: *const fn (usize, u32, ?*anyopaque) callconv(.{ .x86_stdcall = .{} }) void = @ptrFromInt(address);
            callback(base, reason, null);
        }
    }
};

pub const Image = struct {
    bytes: []u8,
    entry: u32,
    exports: u32,
    export_size: u32,
    tls: ?Tls = null,

    pub fn deinit(self: Image) void {
        _ = linux.munmap(self.bytes.ptr, self.bytes.len);
    }

    pub fn find(self: Image, name: []const u8) !?*const anyopaque {
        if (self.exports == 0 or self.export_size < 40) return null;
        const table = try span(self.bytes, self.exports, self.export_size);
        const function_count = try read(u32, table, 20);
        const count = try read(u32, table, 24);
        const functions = try read(u32, table, 28);
        const names = try read(u32, table, 32);
        const ordinals = try read(u32, table, 36);
        if (count > self.bytes.len / 4 or names >= self.bytes.len or
            ordinals >= self.bytes.len or functions >= self.bytes.len) return error.InvalidExports;
        for (0..count) |i| {
            const name_rva = try read(u32, self.bytes, names + i * 4);
            if (!std.mem.eql(u8, name, try string(self.bytes, name_rva))) continue;
            const index = try read(u16, self.bytes, ordinals + i * 2);
            if (index >= function_count) return error.InvalidExports;
            const rva = try read(u32, self.bytes, functions + @as(usize, index) * 4);
            if (rva >= self.exports and rva - self.exports < self.export_size)
                return error.ForwardedExport;
            if (rva == 0 or rva >= self.bytes.len) return error.InvalidExports;
            return @ptrCast(self.bytes.ptr + rva);
        }
        return null;
    }
};

/// Map at the preferred base and resolve direct imports. The caller owns
/// initialization and must release the image if its DLL entry point fails.
pub fn map(file: []const u8, resolve: Resolve) !Image {
    return mapImage(file, resolve, false);
}

/// The caller installs static TLS and runs its callbacks before DLL attach.
pub fn mapWithTls(file: []const u8, resolve: Resolve) !Image {
    return mapImage(file, resolve, true);
}

fn mapImage(file: []const u8, resolve: Resolve, supports_tls: bool) !Image {
    if (!std.mem.eql(u8, try span(file, 0, 2), "MZ")) return error.InvalidPe;
    const pe = try read(u32, file, 0x3c);
    const coff = try span(file, pe, 24);
    if (!std.mem.eql(u8, coff[0..4], "PE\x00\x00") or
        try read(u16, coff, 4) != 0x14c or
        try read(u16, coff, 22) & 0x2000 == 0) return error.InvalidDll;
    const sections = try read(u16, coff, 6);
    const opt_len = try read(u16, coff, 20);
    const opt = try span(file, @as(usize, pe) + 24, opt_len);
    if (try read(u16, opt, 0) != 0x10b or try read(u32, opt, 92) < 2)
        return error.InvalidDll;
    const base = try read(u32, opt, 28);
    const size = try read(u32, opt, 56);
    const headers = try read(u32, opt, 60);
    const entry = try read(u32, opt, 16);
    if (base == 0 or size == 0 or size > 64 * 1024 * 1024 or headers > size or entry >= size)
        return error.InvalidImage;
    const header_data = try span(file, 0, headers);
    const section_table = try span(file, @as(usize, pe) + 24 + opt_len, @as(usize, sections) * 40);

    const exports = try read(u32, opt, 96);
    const export_size = try read(u32, opt, 100);
    const imports = try read(u32, opt, 104);
    const import_size = try read(u32, opt, 108);
    const tls_rva = if (try read(u32, opt, 92) > 9) try read(u32, opt, 168) else 0;
    if (tls_rva != 0 and !supports_tls) return error.UnsupportedTls;

    const flags = linux.MAP{ .TYPE = .PRIVATE, .ANONYMOUS = true, .FIXED_NOREPLACE = true };
    const address = linux.mmap(@ptrFromInt(base), size, .{ .READ = true, .WRITE = true }, flags, -1, 0);
    if (linux.errno(address) != .SUCCESS) return error.PreferredBaseUnavailable;
    const destination: [*]u8 = @ptrFromInt(address);
    var image = Image{ .bytes = destination[0..size], .entry = entry, .exports = exports, .export_size = export_size };
    errdefer image.deinit();

    @memcpy(image.bytes[0..headers], header_data);
    for (0..sections) |i| {
        const section = section_table[i * 40 ..][0..40];
        const rva = try read(u32, section, 12);
        const raw_size = try read(u32, section, 16);
        const raw_offset = try read(u32, section, 20);
        _ = try span(image.bytes, rva, @max(raw_size, try read(u32, section, 8)));
        if (raw_size != 0) @memcpy(image.bytes[rva..][0..raw_size], try span(file, raw_offset, raw_size));
    }
    if (tls_rva != 0) image.tls = try parseTls(image.bytes, base, tls_rva, try read(u32, opt, 172));
    if (imports != 0) try bind(image.bytes, imports, import_size, resolve);
    if (linux.errno(linux.mprotect(destination, size, .{ .READ = true, .WRITE = true, .EXEC = true })) != .SUCCESS)
        return error.ProtectionFailed;
    return image;
}

fn vaOffset(base: u32, address: u32) !usize {
    if (address < base) return error.InvalidTls;
    return address - base;
}

fn parseTls(bytes: []u8, base: u32, rva: u32, size: u32) !Tls {
    if (size < 24) return error.InvalidTls;
    const directory = try span(bytes, rva, size);
    const start = try read(u32, directory, 0);
    const end = try read(u32, directory, 4);
    const index = try read(u32, directory, 8);
    const callbacks = try read(u32, directory, 12);
    const zero_fill = try read(u32, directory, 16);
    const flags = try read(u32, directory, 20);
    if (end < start) return error.InvalidTls;
    const template = if (start == 0 and end == 0) &.{} else try span(bytes, try vaOffset(base, start), end - start);
    if (zero_fill > bytes.len - template.len) return error.InvalidTls;
    const encoded_alignment = (flags >> 20) & 0xf;
    if (encoded_alignment == 15) return error.InvalidTls;

    var callback_table: []const u8 = &.{};
    if (callbacks != 0) {
        const offset = try vaOffset(base, callbacks);
        var cursor = offset;
        while (true) : (cursor += 4) {
            const address = try read(u32, bytes, cursor);
            if (address == 0) break;
            if (try vaOffset(base, address) >= bytes.len) return error.InvalidTls;
        }
        callback_table = bytes[offset..cursor];
    }

    return .{
        .template = template,
        .zero_fill = zero_fill,
        .alignment = if (encoded_alignment == 0) .@"4" else @enumFromInt(encoded_alignment - 1),
        .index = @constCast(try span(bytes, try vaOffset(base, index), 4)),
        .callbacks = callback_table,
    };
}

fn bind(bytes: []u8, rva: u32, size: u32, resolve: Resolve) !void {
    const directory = try span(bytes, rva, size);
    var offset: usize = 0;
    var missing: usize = 0;
    while (offset + 20 <= directory.len) : (offset += 20) {
        const source = try read(u32, directory, offset);
        const name = try read(u32, directory, offset + 12);
        const target = try read(u32, directory, offset + 16);
        if (source == 0 and name == 0 and target == 0) {
            if (missing != 0) return error.UnresolvedImports;
            return;
        }
        if (name == 0 or target == 0) return error.InvalidImports;
        const dll = try string(bytes, name);
        var lookup: usize = if (source == 0) target else source;
        var slot: usize = target;
        while (true) : ({
            lookup += 4;
            slot += 4;
        }) {
            const item = try read(u32, bytes, lookup);
            _ = try span(bytes, slot, 4);
            if (item == 0) break;
            const ordinal: ?u16 = if (item & 0x80000000 != 0) @truncate(item) else null;
            const symbol = if (ordinal == null) try string(bytes, @as(usize, item) + 2) else "";
            if (resolve(dll, symbol, ordinal)) |address| {
                std.mem.writeInt(u32, bytes[slot..][0..4], @intCast(@intFromPtr(address)), .little);
            } else {
                if (ordinal) |number| {
                    std.debug.print("[WINS:PE DLL] unresolved {s}!#{d}\n", .{ dll, number });
                } else {
                    std.debug.print("[WINS:PE DLL] unresolved {s}!{s}\n", .{ dll, symbol });
                }
                missing += 1;
            }
        }
    }
    return error.UnterminatedImports;
}
