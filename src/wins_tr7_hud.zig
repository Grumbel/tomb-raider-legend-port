// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>
// SPDX-License-Identifier: MIT

//! Sorts Legend's 2D drawables for immersive VR. The head-up display goes
//! to a layer of its own, which the headset shows as a smaller 4:3 panel
//! instead of stretching it over the wide game image. Screen fades and the
//! markers drawn at points in the world stay in the game image, and the
//! cutscene letterbox bars are not drawn.
//!
//! The addresses and the drawable classification come from the Tomb Raider
//! Legend VR mod by Rototrobot (Apache-2.0,
//! https://github.com/RototRobot/Tomb-Raider-Legend-VR-Port,
//! src/vr/ui_space.cpp). They were checked against the digest-verified
//! Legend 1.2 executable.
const std = @import("std");
const hostgl = @import("wins_d3d9_gl.zig");

const image_base = 0x00400000;

pub const Addresses = struct {
    /// BasicDrawable::Draw, `__thiscall(this, pass, previous)`, `ret 8`.
    basic_draw: usize,
    /// Slot 1 of these vtables is Draw.
    simple_vtable: usize,
    hud_vtable: usize,
    /// GAMELOOP_HandleScreenWipes and the calls to it.
    screen_wipes: usize,
    screen_wipes_calls: [2]usize,
    /// DrawQuads2D, cdecl with four arguments, and its calls in the wipe code.
    draw_quads: usize,
    draw_quads_calls: [3]usize,
    /// The drawable that DrawQuads2D adds quads to.
    batch_drawable: usize,
    /// playerDrawSpriteScreen's texture for each world sprite type.
    world_sprite_textures: usize,
};

pub const legend: Addresses = .{
    .basic_draw = 0x00415ab0,
    .simple_vtable = 0x00efe3e0,
    .hud_vtable = 0x00efe3f4,
    .screen_wipes = 0x00450430,
    .screen_wipes_calls = .{ 0x00450b1f, 0x004e7895 },
    .draw_quads = 0x00406f20,
    .draw_quads_calls = .{ 0x00450830, 0x00450913, 0x00450a1b },
    .batch_drawable = 0x01002520,
    .world_sprite_textures = 0x011186ac,
};

const GuestC: std.builtin.CallingConvention = .{ .x86_sysv = .{ .incoming_stack_alignment = 4 } };
const GuestThis: std.builtin.CallingConvention = .{ .x86_thiscall = .{ .incoming_stack_alignment = 4 } };
const DrawFn = *const fn (*anyopaque, u32, ?*anyopaque) callconv(GuestThis) void;
const WipesFn = *const fn () callconv(GuestC) void;
const QuadsFn = *const fn (u32, u32, u32, u32) callconv(GuestC) void;

var addr: *const Addresses = &legend;

/// Texture pages of the markers the game draws at points in the world:
/// caution triangle, lock-on ring and arrows, ledge-grab hand.
const marker_pages = [_]u32{ 0x202f, 0x204e, 0x205a, 0x2096 };
/// The page and index count of the cinematic letterbox bars.
const bars_page = 0x2000;
const bars_indices = 12;

/// Drawables that hold this frame's screen-fade quads. They come from a
/// per-frame pool, so the list holds only for the present it was made in
/// and the next one.
var wipe_drawables: [8]usize = @splat(0);
var wipe_count: usize = 0;
var wipe_present: u32 = 0;
var in_wipes = false;

fn call(site: usize, target: usize, image: []const u8) bool {
    const offset = site - image_base;
    return image[offset] == 0xe8 and
        std.mem.readInt(u32, image[offset + 1 ..][0..4], .little) == @as(u32, @truncate(target -% (site + 5)));
}

fn redirect(site: usize, replacement: usize, image: []u8) void {
    const offset = site - image_base;
    std.mem.writeInt(u32, image[offset + 1 ..][0..4], @truncate(replacement -% (site + 5)), .little);
}

pub fn install(image: []u8, game: *const Addresses) void {
    addr = game;
    const slots = [_]usize{ game.simple_vtable + 4, game.hud_vtable + 4 };
    for (slots) |slot| {
        if (std.mem.readInt(u32, image[slot - image_base ..][0..4], .little) != game.basic_draw) {
            std.debug.print("[WINS:TR7 HUD] Draw slot mismatch at 0x{x}; HUD layer off\n", .{slot});
            return;
        }
    }
    for (game.screen_wipes_calls) |site| if (!call(site, game.screen_wipes, image)) {
        std.debug.print("[WINS:TR7 HUD] wipe call mismatch at 0x{x}; HUD layer off\n", .{site});
        return;
    };
    for (game.draw_quads_calls) |site| if (!call(site, game.draw_quads, image)) {
        std.debug.print("[WINS:TR7 HUD] quad call mismatch at 0x{x}; HUD layer off\n", .{site});
        return;
    };
    for (slots) |slot| std.mem.writeInt(u32, image[slot - image_base ..][0..4], @intFromPtr(&draw), .little);
    for (game.screen_wipes_calls) |site| redirect(site, @intFromPtr(&screenWipes), image);
    for (game.draw_quads_calls) |site| redirect(site, @intFromPtr(&wipeQuads), image);
    hostgl.hud_layer_enabled = true;
    std.debug.print("[WINS:TR7 HUD] HUD layer on\n", .{});
}

fn screenWipes() callconv(GuestC) void {
    const original: WipesFn = @ptrFromInt(addr.screen_wipes);
    wipe_count = 0;
    in_wipes = true;
    defer in_wipes = false;
    original();
}

/// Each fade quad call gets a drawable of its own. The batch is closed
/// before, so the quads are not added to a menu batch, and after, so later
/// menu quads are not added to the fade's.
fn wipeQuads(a: u32, b: u32, c: u32, d: u32) callconv(GuestC) void {
    const original: QuadsFn = @ptrFromInt(addr.draw_quads);
    const batch: *volatile usize = @ptrFromInt(addr.batch_drawable);
    batch.* = 0;
    original(a, b, c, d);
    const made = batch.*;
    batch.* = 0;
    if (made == 0 or isWipe(made) or wipe_count == wipe_drawables.len) return;
    wipe_drawables[wipe_count] = made;
    wipe_count += 1;
    wipe_present = hostgl.presents;
}

fn isWipe(drawable: usize) bool {
    if (hostgl.presents -% wipe_present > 1) return false;
    return std.mem.indexOfScalar(usize, wipe_drawables[0..wipe_count], drawable) != null;
}

/// The world sprite type whose texture is this page, if any. The plain
/// white and font pages are never in the table.
fn worldSprite(page: u32) bool {
    if (page == 0 or page == 0x2000 or page == 0x2001 or page == 0x2002) return false;
    const table: *const [0x20]u32 = @ptrFromInt(addr.world_sprite_textures);
    for (table) |entry| {
        if (entry != 0 and (entry == page or 0x2000 + entry == page)) return true;
    }
    return false;
}

fn draw(self: *anyopaque, pass: u32, previous: ?*anyopaque) callconv(GuestThis) void {
    const original: DrawFn = @ptrFromInt(addr.basic_draw);
    const fields: *const [8]u32 = @ptrCast(@alignCast(self));
    const vtable = fields[0];
    const page = fields[3];
    const indices = fields[7];
    const hud = vtable == addr.hud_vtable;
    if (hud and page == bars_page and indices == bars_indices) return;
    const layer = hud and !isWipe(@intFromPtr(self)) and
        std.mem.indexOfScalar(u32, &marker_pages, page) == null and !worldSprite(page);
    const outer = hostgl.hud_drawing;
    hostgl.hud_drawing = layer;
    defer hostgl.hud_drawing = outer;
    original(self, pass, previous);
}
