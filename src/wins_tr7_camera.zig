// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>
// SPDX-License-Identifier: MIT

//! Camera hooks for the digest-verified Legend 1.2 and Anniversary images.
//! Both games share the camera code and the layout of the camera struct;
//! only the addresses differ.
const std = @import("std");
const xr = @import("wins_xr.zig");

const image_base = 0x00400000;

/// Where one game keeps its camera code.
pub const Addresses = struct {
    main_camera: usize,
    /// Rebuilds the camera's view matrices from its position and angles.
    build_transform: usize,
    /// Builds the view volume and projection distance from those matrices.
    build_frustum: usize,
    /// Stores the projection distance for the draw code.
    set_draw_projection: usize,
    /// The `mov al,[esp+4]` that reads CAMERA_SetWideScreen's argument, as
    /// an image offset.
    widescreen_argument: usize,
    /// The main camera's transform calls, each paired with the frustum call
    /// that follows it.
    transform_calls: [5]usize,
    frustum_calls: [5]usize,
    /// The one frustum call that is a tail jump.
    frustum_jump: usize,
};

pub const legend: Addresses = .{
    .main_camera = 0x010fc660,
    .build_transform = 0x0048e100,
    .build_frustum = 0x0048e430,
    .set_draw_projection = 0x00402b00,
    .widescreen_argument = 0xca36,
    .transform_calls = .{ 0x44fe79, 0x452452, 0x47e709, 0x48065f, 0x5a4280 },
    .frustum_calls = .{ 0x44fe92, 0x45246b, 0x47e722, 0x480681, 0x5a4299 },
    .frustum_jump = 0x480681,
};

pub const anniversary: Addresses = .{
    .main_camera = 0x00850670,
    .build_transform = 0x00491b70,
    .build_frustum = 0x00491ea0,
    .set_draw_projection = 0x00402b30,
    .widescreen_argument = 0xd796,
    .transform_calls = .{ 0x452489, 0x454dd3, 0x481899, 0x483909, 0x5a3b90 },
    .frustum_calls = .{ 0x4524a2, 0x454dec, 0x4818b2, 0x48392b, 0x5a3ba9 },
    .frustum_jump = 0x48392b,
};

var main_camera: usize = 0;
var build_transform: usize = 0;
var build_frustum: usize = 0;
var set_draw_projection: usize = 0;
const projection_distance = 0x2b4;
const view_matrices = [_]usize{ 0x120, 0x160, 0x1a0 };

const Transform = [4][4]f32;
const Tr7Camera = *align(16) anyopaque;
const GuestC: std.builtin.CallingConvention = .{ .x86_sysv = .{ .incoming_stack_alignment = 4 } };
const CameraFn = *const fn (Tr7Camera) callconv(GuestC) void;
const SetProjectionFn = *const fn (f32) callconv(GuestC) void;

extern fn getenv([*:0]const u8) ?[*:0]const u8;

var head_tracking = false;
var focal_distance: ?f32 = null;
var headset_focal_distance: ?f32 = null;
var head_world_offset: [3]f32 = @splat(0);

const Hook = struct {
    site: usize,
    opcode: u8 = 0xe8,
    target: usize,
    replacement: CameraFn,

    fn displacement(site: usize, target: usize) u32 {
        return @intCast(target -% (site + 5));
    }

    fn matches(hook: Hook, image: []const u8) bool {
        const offset = hook.site - image_base;
        return offset + 5 <= image.len and image[offset] == hook.opcode and
            std.mem.readInt(u32, image[offset + 1 ..][0..4], .little) == displacement(hook.site, hook.target);
    }

    fn install(hook: Hook, image: []u8) void {
        const offset = hook.site - image_base;
        std.mem.writeInt(u32, image[offset + 1 ..][0..4], displacement(hook.site, @intFromPtr(hook.replacement)), .little);
    }
};

pub fn install(image: []u8, game: *const Addresses) void {
    main_camera = game.main_camera;
    build_transform = game.build_transform;
    build_frustum = game.build_frustum;
    set_draw_projection = game.set_draw_projection;
    if (xr.requested()) {
        // CAMERA_SetWideScreen is also used when the options menu changes
        // the setting. Force its argument to false for the VR camera.
        const input = image[game.widescreen_argument..][0..4];
        if (std.mem.eql(u8, input, &.{ 0x8a, 0x44, 0x24, 0x04 }))
            input.* = .{ 0x30, 0xc0, 0x90, 0x90 };
    }
    head_tracking = xr.headTrackingRequested();
    if (getenv("WINS_TR7_FOV")) |raw| {
        const degrees = std.fmt.parseFloat(f32, std.mem.span(raw)) catch 0;
        if (degrees >= 35 and degrees <= 120) {
            // The classic 4:3 camera uses a 512-unit horizontal viewport.
            focal_distance = 256 / @tan(degrees * (std.math.pi / 360.0));
            std.debug.print("[WINS:TR7 camera] reference horizontal FOV {d} degrees\n", .{degrees});
        } else std.debug.print("[WINS:TR7 camera] FOV must be between 35 and 120 degrees\n", .{});
    }
    var transform_hooks: [5]Hook = undefined;
    var fov_hooks: [5]Hook = undefined;
    for (game.transform_calls, game.frustum_calls, &transform_hooks, &fov_hooks) |t, f, *th, *fh| {
        th.* = .{ .site = t, .target = build_transform, .replacement = trackedTransform };
        fh.* = .{ .site = f, .opcode = if (f == game.frustum_jump) 0xe9 else 0xe8, .target = build_frustum, .replacement = adjustedFrustum };
    }
    if (head_tracking) installHooks(&transform_hooks, image, "head tracking");
    if (focal_distance != null or xr.immersiveRequested()) installHooks(&fov_hooks, image, "field of view");
}

fn installHooks(hooks: []const Hook, image: []u8, name: []const u8) void {
    for (hooks) |hook| {
        if (!hook.matches(image)) {
            std.debug.print("[WINS:TR7 camera] {s} hook site mismatch at 0x{x}\n", .{ name, hook.site });
            return;
        }
    }
    for (hooks) |hook| hook.install(image);
}

const camera_rotation_offsets = [_]usize{ 0x270, 0x2e0 };

fn buildCameraTransform(camera: Tr7Camera, level: bool) void {
    const original: CameraFn = @ptrFromInt(build_transform);
    if (!level) return original(camera);

    // Let Legend rebuild its matrices, including its nonuniform legacy
    // projection scales. Change the input angles only, then give the
    // gameplay camera its authored angles back for the next update.
    var saved: [camera_rotation_offsets.len][2]f32 = undefined;
    for (camera_rotation_offsets, &saved) |offset, *angles| {
        const rotation: *[3]f32 = @ptrFromInt(@intFromPtr(camera) + offset);
        angles.* = .{ rotation[0], rotation[1] };
        rotation[0] = 0;
        rotation[1] = 0;
    }
    original(camera);
    for (camera_rotation_offsets, saved) |offset, angles| {
        const rotation: *[3]f32 = @ptrFromInt(@intFromPtr(camera) + offset);
        rotation[0] = angles[0];
        rotation[1] = angles[1];
    }
}

fn viewScale(matrix: *const Transform, row: usize) f32 {
    return @sqrt(matrix[0][row] * matrix[0][row] +
        matrix[1][row] * matrix[1][row] + matrix[2][row] * matrix[2][row]);
}

fn trackedTransform(camera: Tr7Camera) callconv(GuestC) void {
    if (@intFromPtr(camera) != main_camera) return buildCameraTransform(camera, false);
    headset_focal_distance = null;
    head_world_offset = @splat(0);
    // Read the scales used by Legend's own view-volume builder.
    const viewport_scale: *const [2]f32 = @ptrFromInt(@intFromPtr(camera) + 0x2c0);
    const pose = xr.gameCamera(.{ .scale = viewport_scale.* }) orelse return buildCameraTransform(camera, false);
    headset_focal_distance = pose.focal_distance;
    buildCameraTransform(camera, pose.focal_distance != null and xr.horizonLocked());
    const head = pose.rotation;
    // Legend's camera basis is right, down, forward. OpenXR's is right,
    // up, back. Invert the head rotation and flip Y and Z, then apply it
    // to each column of the world-to-view transform, including the translation.
    const into_view = xr.Quaternion{ .x = -head.x, .y = head.y, .z = head.z, .w = head.w };
    for (view_matrices) |offset| {
        const matrix: *align(16) Transform = @ptrFromInt(@intFromPtr(camera) + offset);
        // The legacy world-to-camera matrix has viewport scale baked into
        // its rows. Rotate and translate in unscaled camera coordinates.
        const sx = viewScale(matrix, 0);
        const sy = viewScale(matrix, 1);
        const sz = viewScale(matrix, 2);
        if (sx <= 0.00001 or sy <= 0.00001 or sz <= 0.00001) continue;
        if (offset == 0x1a0) {
            for (0..3) |axis| {
                head_world_offset[axis] = matrix[axis][0] / sx * pose.translation.x -
                    matrix[axis][1] / sy * pose.translation.y -
                    matrix[axis][2] / sz * pose.translation.z;
            }
        }
        for (matrix, 0..) |*column, i| {
            var point: xr.Vector3 = .{ .x = column[0] / sx, .y = column[1] / sy, .z = column[2] / sz };
            if (i == 3) {
                point.x -= pose.translation.x;
                point.y += pose.translation.y;
                point.z += pose.translation.z;
            }
            const v = into_view.rotate(point);
            column[0] = v.x * sx;
            column[1] = v.y * sy;
            column[2] = v.z * sz;
        }
    }
}

fn adjustedFrustum(camera: Tr7Camera) callconv(GuestC) void {
    const original: CameraFn = @ptrFromInt(build_frustum);
    if (@intFromPtr(camera) != main_camera) return original(camera);
    const focal = headset_focal_distance orelse focal_distance orelse return original(camera);
    const distance: *f32 = @ptrFromInt(@intFromPtr(camera) + projection_distance);
    // Geometry and effects also read this field directly later in the frame.
    distance.* = focal;
    // The culling builder uses both the inverse view and the world-space
    // camera position. Supply the same head offset to both for this call.
    const position: *[3]f32 = @ptrCast(camera);
    const authored_position = position.*;
    for (position, head_world_offset) |*axis, offset| axis.* += offset;
    original(camera);
    position.* = authored_position;
    const set: SetProjectionFn = @ptrFromInt(set_draw_projection);
    set(focal);
}
