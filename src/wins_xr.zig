// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>
//! WINS_XR: render the presented image on a virtual screen in the headset.
//! Everything here runs on the render thread with the window's GLX context
//! current. The loader (libopenxr_loader.so.1) is opened at run time, so
//! builds without VR need neither the loader nor a runtime. winrun32 is a
//! 32-bit process and needs a 32-bit runtime: SteamVR ships one as
//! steamxr_linux32.json.
//!
//! OpenXR handles are 64-bit integers on 32-bit platforms. Zig lays out u64
//! in extern structs with the i386 C ABI's 4-byte alignment, so the structs
//! below match openxr.h.

const std = @import("std");
const host = @import("wins_gl.zig");
const sdl = @import("wins_sdl3_bindings.zig");

extern fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern fn dlopen(file: [*:0]const u8, mode: c_int) ?*anyopaque;
extern fn dlsym(handle: ?*anyopaque, name: [*:0]const u8) ?*anyopaque;
extern fn dlerror() ?[*:0]const u8;
const Timespec = extern struct { sec: c_long, nsec: c_long };
extern fn clock_gettime(clock: c_int, ts: *Timespec) c_int;

fn nowNs() u64 {
    var ts: Timespec = undefined;
    _ = clock_gettime(1, &ts); // CLOCK_MONOTONIC
    return @as(u64, @intCast(ts.sec)) * 1_000_000_000 + @as(u64, @intCast(ts.nsec));
}

// ---- OpenXR declarations (openxr.h 1.1, subset) ------------------------------

const Result = i32;
const Handle = u64;
const Time = i64;

const TYPE_INSTANCE_CREATE_INFO: i32 = 3;
const TYPE_SYSTEM_GET_INFO: i32 = 4;
const TYPE_SESSION_CREATE_INFO: i32 = 8;
const TYPE_SWAPCHAIN_CREATE_INFO: i32 = 9;
const TYPE_SESSION_BEGIN_INFO: i32 = 10;
const TYPE_VIEW_LOCATE_INFO: i32 = 6;
const TYPE_VIEW: i32 = 7;
const TYPE_VIEW_STATE: i32 = 11;
const TYPE_FRAME_END_INFO: i32 = 12;
const TYPE_COMPOSITION_LAYER_PROJECTION: i32 = 35;
const TYPE_COMPOSITION_LAYER_PROJECTION_VIEW: i32 = 48;
const TIMEOUT_EXPIRED: Result = 1;
const SPACE_LOCATION_ORIENTATION_VALID_BIT: u64 = 0x1;
const SPACE_LOCATION_POSITION_VALID_BIT: u64 = 0x2;
const VIEW_STATE_POSE_VALID_BITS: u64 = 0x3; // orientation and position
const TYPE_EVENT_DATA_BUFFER: i32 = 16;
const TYPE_EVENT_DATA_INSTANCE_LOSS_PENDING: i32 = 17;
const TYPE_EVENT_DATA_SESSION_STATE_CHANGED: i32 = 18;
const TYPE_FRAME_WAIT_INFO: i32 = 33;
const TYPE_EVENT_DATA_REFERENCE_SPACE_CHANGE_PENDING: i32 = 40;
const TYPE_SPACE_LOCATION: i32 = 42;
const TYPE_REFERENCE_SPACE_CREATE_INFO: i32 = 37;
const TYPE_FRAME_STATE: i32 = 44;
const TYPE_FRAME_BEGIN_INFO: i32 = 46;
const TYPE_SWAPCHAIN_IMAGE_ACQUIRE_INFO: i32 = 55;
const TYPE_SWAPCHAIN_IMAGE_WAIT_INFO: i32 = 56;
const TYPE_SWAPCHAIN_IMAGE_RELEASE_INFO: i32 = 57;
const TYPE_GRAPHICS_BINDING_OPENGL_XLIB_KHR: i32 = 1000023001;
const TYPE_SWAPCHAIN_IMAGE_OPENGL_KHR: i32 = 1000023004;
const TYPE_GRAPHICS_REQUIREMENTS_OPENGL_KHR: i32 = 1000023005;
const TYPE_VIEW_CONFIGURATION_VIEWS_CHANGED_EXT: i32 = 1000839000;
const view_change_extension = "XR_EXT_view_configuration_views_change";

const SESSION_STATE_READY: i32 = 2;
const SESSION_STATE_STOPPING: i32 = 6;
const SESSION_STATE_LOSS_PENDING: i32 = 7;
const SESSION_STATE_EXITING: i32 = 8;

const FORM_FACTOR_HEAD_MOUNTED_DISPLAY: i32 = 1;
const VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO: i32 = 2;
const ENVIRONMENT_BLEND_MODE_OPAQUE: i32 = 1;
const REFERENCE_SPACE_TYPE_VIEW: i32 = 1;
const REFERENCE_SPACE_TYPE_LOCAL: i32 = 2;
const SWAPCHAIN_USAGE_COLOR_ATTACHMENT_BIT: u64 = 0x01;
const INFINITE_DURATION: i64 = 0x7fffffffffffffff;
const EVENT_UNAVAILABLE: Result = 4;

fn makeVersion(major: u64, minor: u64, patch: u64) u64 {
    return (major << 48) | (minor << 32) | patch;
}

const ApplicationInfo = extern struct {
    applicationName: [128]u8,
    applicationVersion: u32,
    engineName: [128]u8,
    engineVersion: u32,
    apiVersion: u64,
};
const InstanceCreateInfo = extern struct {
    type: i32 = TYPE_INSTANCE_CREATE_INFO,
    next: ?*const anyopaque = null,
    createFlags: u64 = 0,
    applicationInfo: ApplicationInfo,
    enabledApiLayerCount: u32 = 0,
    enabledApiLayerNames: ?[*]const [*:0]const u8 = null,
    enabledExtensionCount: u32 = 0,
    enabledExtensionNames: ?[*]const [*:0]const u8 = null,
};
const ExtensionProperties = extern struct {
    type: i32 = 2, // XR_TYPE_EXTENSION_PROPERTIES
    next: ?*anyopaque = null,
    name: [128]u8 = @splat(0),
    version: u32 = 0,
};
const SystemGetInfo = extern struct {
    type: i32 = TYPE_SYSTEM_GET_INFO,
    next: ?*const anyopaque = null,
    formFactor: i32,
};
const GraphicsRequirementsOpenGL = extern struct {
    type: i32 = TYPE_GRAPHICS_REQUIREMENTS_OPENGL_KHR,
    next: ?*anyopaque = null,
    minApiVersionSupported: u64 = 0,
    maxApiVersionSupported: u64 = 0,
};
const GraphicsBindingOpenGLXlib = extern struct {
    type: i32 = TYPE_GRAPHICS_BINDING_OPENGL_XLIB_KHR,
    next: ?*const anyopaque = null,
    xDisplay: ?*anyopaque,
    visualid: u32,
    glxFBConfig: ?*anyopaque,
    glxDrawable: c_ulong,
    glxContext: ?*anyopaque,
};
const SessionCreateInfo = extern struct {
    type: i32 = TYPE_SESSION_CREATE_INFO,
    next: ?*const anyopaque = null,
    createFlags: u64 = 0,
    systemId: u64,
};
const SessionBeginInfo = extern struct {
    type: i32 = TYPE_SESSION_BEGIN_INFO,
    next: ?*const anyopaque = null,
    primaryViewConfigurationType: i32,
};
pub const Quaternion = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    z: f32 = 0,
    w: f32 = 1,

    fn inverse(q: Quaternion) Quaternion {
        return .{ .x = -q.x, .y = -q.y, .z = -q.z, .w = q.w };
    }

    fn mul(a: Quaternion, b: Quaternion) Quaternion {
        return .{
            .x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            .y = a.w * b.y + a.y * b.w + a.z * b.x - a.x * b.z,
            .z = a.w * b.z + a.z * b.w + a.x * b.y - a.y * b.x,
            .w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
        };
    }

    pub fn rotate(q: Quaternion, v: Vector3) Vector3 {
        const a: @Vector(3, f32) = .{ q.x, q.y, q.z };
        const b: @Vector(3, f32) = .{ v.x, v.y, v.z };
        const t = @as(@Vector(3, f32), @splat(2)) * cross(a, b);
        const r = b + @as(@Vector(3, f32), @splat(q.w)) * t + cross(a, t);
        return .{ .x = r[0], .y = r[1], .z = r[2] };
    }

    fn cross(a: @Vector(3, f32), b: @Vector(3, f32)) @Vector(3, f32) {
        return .{
            a[1] * b[2] - a[2] * b[1],
            a[2] * b[0] - a[0] * b[2],
            a[0] * b[1] - a[1] * b[0],
        };
    }

    /// Heading about OpenXR +Y. Pitch and roll are removed. A gaze nearly
    /// straight up or down takes its heading from the right vector.
    fn yawOnly(q: Quaternion) Quaternion {
        const forward = q.rotate(.{ .x = 0, .y = 0, .z = -1 });
        const horizontal = @sqrt(forward.x * forward.x + forward.z * forward.z);
        const yaw = if (horizontal < 0.0001) blk: {
            const right = q.rotate(.{ .x = 1, .y = 0, .z = 0 });
            break :blk std.math.atan2(-right.z, right.x);
        } else std.math.atan2(-forward.x, -forward.z);
        return axisAngle(0, 1, 0, yaw);
    }
};

fn axisAngle(ax: f32, ay: f32, az: f32, radians: f32) Quaternion {
    const s = @sin(radians * 0.5);
    return .{ .x = ax * s, .y = ay * s, .z = az * s, .w = @cos(radians * 0.5) };
}

/// Orientation that `sampleCamera` treats as the neutral head pose.
/// Horizon lock keeps the captured pose and uses only its yaw, so a
/// capture taken while looking up or down does not tilt the level image.
fn trackingReference(orientation: Quaternion, lock_horizon: bool) Quaternion {
    return if (lock_horizon) orientation.yawOnly() else orientation;
}
pub const Vector3 = extern struct { x: f32 = 0, y: f32 = 0, z: f32 = 0 };
const Pose = extern struct { orientation: Quaternion = .{}, position: Vector3 = .{} };
const ReferenceSpaceCreateInfo = extern struct {
    type: i32 = TYPE_REFERENCE_SPACE_CREATE_INFO,
    next: ?*const anyopaque = null,
    referenceSpaceType: i32,
    poseInReferenceSpace: Pose = .{},
};
const SpaceLocation = extern struct {
    type: i32 = TYPE_SPACE_LOCATION,
    next: ?*anyopaque = null,
    flags: u64 = 0,
    pose: Pose = .{},
};
const EventDataReferenceSpaceChangePending = extern struct {
    type: i32,
    next: ?*const anyopaque,
    session: Handle,
    referenceSpaceType: i32,
    changeTime: Time,
    poseValid: u32,
    poseInPreviousSpace: Pose,
};
const EventDataViewConfigurationViewsChanged = extern struct {
    type: i32,
    next: ?*const anyopaque,
    systemId: u64,
    viewConfigurationType: i32,
};
const SwapchainCreateInfo = extern struct {
    type: i32 = TYPE_SWAPCHAIN_CREATE_INFO,
    next: ?*const anyopaque = null,
    createFlags: u64 = 0,
    usageFlags: u64,
    format: i64,
    sampleCount: u32 = 1,
    width: u32,
    height: u32,
    faceCount: u32 = 1,
    arraySize: u32 = 1,
    mipCount: u32 = 1,
};
const SwapchainImageOpenGL = extern struct {
    type: i32 = TYPE_SWAPCHAIN_IMAGE_OPENGL_KHR,
    next: ?*anyopaque = null,
    image: u32 = 0,
};
const InfoHeader = extern struct { type: i32, next: ?*const anyopaque = null };
const SwapchainImageWaitInfo = extern struct {
    type: i32 = TYPE_SWAPCHAIN_IMAGE_WAIT_INFO,
    next: ?*const anyopaque = null,
    timeout: i64,
};
const FrameState = extern struct {
    type: i32 = TYPE_FRAME_STATE,
    next: ?*anyopaque = null,
    predictedDisplayTime: Time = 0,
    predictedDisplayPeriod: i64 = 0,
    shouldRender: u32 = 0,
};
const Rect2Di = extern struct { x: i32, y: i32, width: i32, height: i32 };
const SwapchainSubImage = extern struct { swapchain: Handle, imageRect: Rect2Di, imageArrayIndex: u32 = 0 };
const ViewConfigurationView = extern struct {
    type: i32 = 41, // XR_TYPE_VIEW_CONFIGURATION_VIEW
    next: ?*anyopaque = null,
    recommendedImageRectWidth: u32 = 0,
    maxImageRectWidth: u32 = 0,
    recommendedImageRectHeight: u32 = 0,
    maxImageRectHeight: u32 = 0,
    recommendedSwapchainSampleCount: u32 = 0,
    maxSwapchainSampleCount: u32 = 0,
};
const Fov = extern struct { angleLeft: f32 = 0, angleRight: f32 = 0, angleUp: f32 = 0, angleDown: f32 = 0 };
const ViewLocateInfo = extern struct {
    type: i32 = TYPE_VIEW_LOCATE_INFO,
    next: ?*const anyopaque = null,
    viewConfigurationType: i32 = VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO,
    displayTime: Time,
    space: Handle,
};
const ViewState = extern struct { type: i32 = TYPE_VIEW_STATE, next: ?*anyopaque = null, viewStateFlags: u64 = 0 };
const View = extern struct { type: i32 = TYPE_VIEW, next: ?*anyopaque = null, pose: Pose = .{}, fov: Fov = .{} };
const CompositionLayerProjectionView = extern struct {
    type: i32 = TYPE_COMPOSITION_LAYER_PROJECTION_VIEW,
    next: ?*const anyopaque = null,
    pose: Pose,
    fov: Fov,
    subImage: SwapchainSubImage,
};
const CompositionLayerProjection = extern struct {
    type: i32 = TYPE_COMPOSITION_LAYER_PROJECTION,
    next: ?*const anyopaque = null,
    layerFlags: u64 = 0,
    space: Handle,
    viewCount: u32,
    views: [*]const CompositionLayerProjectionView,
};
const FrameEndInfo = extern struct {
    type: i32 = TYPE_FRAME_END_INFO,
    next: ?*const anyopaque = null,
    displayTime: Time,
    environmentBlendMode: i32 = ENVIRONMENT_BLEND_MODE_OPAQUE,
    layerCount: u32,
    layers: ?[*]const *const anyopaque,
};
const InstanceProperties = extern struct {
    type: i32 = 32, // XR_TYPE_INSTANCE_PROPERTIES
    next: ?*anyopaque = null,
    runtimeVersion: u64 = 0,
    runtimeName: [128]u8 = @splat(0),
};
const SystemProperties = extern struct {
    type: i32 = 5, // XR_TYPE_SYSTEM_PROPERTIES
    next: ?*anyopaque = null,
    systemId: u64 = 0,
    vendorId: u32 = 0,
    systemName: [256]u8 = @splat(0),
    maxSwapchainImageHeight: u32 = 0,
    maxSwapchainImageWidth: u32 = 0,
    maxLayerCount: u32 = 0,
    orientationTracking: u32 = 0,
    positionTracking: u32 = 0,
};
const EventDataBuffer = extern struct {
    type: i32 = TYPE_EVENT_DATA_BUFFER,
    next: ?*const anyopaque = null,
    varying: [4000]u8 = undefined,
};
const EventDataSessionStateChanged = extern struct {
    type: i32,
    next: ?*const anyopaque,
    session: Handle,
    state: i32,
    time: Time,
};

comptime {
    // Sizes from openxr.h compiled for i386.
    std.debug.assert(@sizeOf(ApplicationInfo) == 272);
    std.debug.assert(@offsetOf(InstanceCreateInfo, "applicationInfo") == 16);
    std.debug.assert(@offsetOf(SessionCreateInfo, "systemId") == 16);
    std.debug.assert(@offsetOf(SwapchainCreateInfo, "format") == 24);
    std.debug.assert(@offsetOf(EventDataSessionStateChanged, "state") == 16);
    std.debug.assert(@offsetOf(EventDataViewConfigurationViewsChanged, "systemId") == 8);
    std.debug.assert(@offsetOf(EventDataViewConfigurationViewsChanged, "viewConfigurationType") == 16);
    std.debug.assert(@offsetOf(InstanceProperties, "runtimeName") == 16);
    std.debug.assert(@sizeOf(SystemProperties) == 296);
    std.debug.assert(@sizeOf(ViewLocateInfo) == 28);
    std.debug.assert(@sizeOf(View) == 52);
    std.debug.assert(@offsetOf(CompositionLayerProjectionView, "subImage") == 52);
    std.debug.assert(@sizeOf(CompositionLayerProjectionView) == 80);
    std.debug.assert(@sizeOf(CompositionLayerProjection) == 32);
}

const Fns = struct {
    xrCreateInstance: *const fn (*const InstanceCreateInfo, *Handle) callconv(.c) Result,
    xrDestroyInstance: *const fn (Handle) callconv(.c) Result,
    xrResultToString: *const fn (Handle, Result, *[64]u8) callconv(.c) Result,
    xrGetInstanceProperties: *const fn (Handle, *InstanceProperties) callconv(.c) Result,
    xrGetSystemProperties: *const fn (Handle, u64, *SystemProperties) callconv(.c) Result,
    xrPollEvent: *const fn (Handle, *EventDataBuffer) callconv(.c) Result,
    xrGetSystem: *const fn (Handle, *const SystemGetInfo, *u64) callconv(.c) Result,
    xrGetOpenGLGraphicsRequirementsKHR: *const fn (Handle, u64, *GraphicsRequirementsOpenGL) callconv(.c) Result,
    xrCreateSession: *const fn (Handle, *const SessionCreateInfo, *Handle) callconv(.c) Result,
    xrDestroySession: *const fn (Handle) callconv(.c) Result,
    xrBeginSession: *const fn (Handle, *const SessionBeginInfo) callconv(.c) Result,
    xrEndSession: *const fn (Handle) callconv(.c) Result,
    xrRequestExitSession: *const fn (Handle) callconv(.c) Result,
    xrDestroySpace: *const fn (Handle) callconv(.c) Result,
    xrLocateSpace: *const fn (Handle, Handle, Time, *SpaceLocation) callconv(.c) Result,
    xrCreateReferenceSpace: *const fn (Handle, *const ReferenceSpaceCreateInfo, *Handle) callconv(.c) Result,
    xrEnumerateSwapchainFormats: *const fn (Handle, u32, *u32, ?[*]i64) callconv(.c) Result,
    xrCreateSwapchain: *const fn (Handle, *const SwapchainCreateInfo, *Handle) callconv(.c) Result,
    xrDestroySwapchain: *const fn (Handle) callconv(.c) Result,
    xrEnumerateSwapchainImages: *const fn (Handle, u32, *u32, ?[*]SwapchainImageOpenGL) callconv(.c) Result,
    xrAcquireSwapchainImage: *const fn (Handle, *const InfoHeader, *u32) callconv(.c) Result,
    xrWaitSwapchainImage: *const fn (Handle, *const SwapchainImageWaitInfo) callconv(.c) Result,
    xrReleaseSwapchainImage: *const fn (Handle, *const InfoHeader) callconv(.c) Result,
    xrWaitFrame: *const fn (Handle, *const InfoHeader, *FrameState) callconv(.c) Result,
    xrBeginFrame: *const fn (Handle, *const InfoHeader) callconv(.c) Result,
    xrEndFrame: *const fn (Handle, *const FrameEndInfo) callconv(.c) Result,
    xrEnumerateViewConfigurationViews: *const fn (Handle, u64, i32, u32, *u32, [*]ViewConfigurationView) callconv(.c) Result,
    xrLocateViews: *const fn (Handle, *const ViewLocateInfo, *ViewState, u32, *u32, [*]View) callconv(.c) Result,
};
const EnumerateInstanceExtensionProperties = *const fn (?[*:0]const u8, u32, *u32, ?[*]ExtensionProperties) callconv(.c) Result;
const GetInstanceProcAddr = *const fn (Handle, [*:0]const u8, *?*const anyopaque) callconv(.c) Result;

// ---- GLX (only what the graphics binding needs) -------------------------------

const GLX_SCREEN: c_int = 0x800C;
const GLX_FBCONFIG_ID: c_int = 0x8013;
const XVisualInfo = extern struct { visual: ?*anyopaque, visualid: c_ulong, screen: c_int, depth: c_int };
const Glx = struct {
    glXGetCurrentDisplay: *const fn () callconv(.c) ?*anyopaque,
    glXGetCurrentContext: *const fn () callconv(.c) ?*anyopaque,
    glXGetCurrentDrawable: *const fn () callconv(.c) c_ulong,
    glXQueryContext: *const fn (?*anyopaque, ?*anyopaque, c_int, *c_int) callconv(.c) c_int,
    glXChooseFBConfig: *const fn (?*anyopaque, c_int, [*]const c_int, *c_int) callconv(.c) ?[*]?*anyopaque,
    glXGetVisualFromFBConfig: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) ?*XVisualInfo,
};

// ---- state -------------------------------------------------------------------

const State = enum { unknown, off, idle, running };
var g_state: State = .unknown;
var x: Fns = undefined;
var g_instance: Handle = 0;
var g_session: Handle = 0;
var g_space: Handle = 0;
var g_head_space: Handle = 0;
var g_head_origin: ?Pose = null;
var g_origin_position_valid = false;
var g_source_head: ?Quaternion = null;
var g_game_projection: ?[2]f32 = null;
var g_headset_lens: ?HeadsetLens = null;
var g_log_lens = false;
var g_immersive = false;
var g_logged_immersive = false;
const comfort_horizon: u32 = 1;
const comfort_aa: u32 = 2;
var g_comfort = std.atomic.Value(u32).init(comfort_horizon | comfort_aa);

pub fn getComfortFlags() callconv(.winapi) u32 {
    return g_comfort.load(.monotonic);
}

pub fn setComfortFlags(flags: u32) callconv(.winapi) void {
    g_comfort.store(flags & (comfort_horizon | comfort_aa), .monotonic);
}

pub fn horizonLocked() bool {
    return g_comfort.load(.monotonic) & comfort_horizon != 0;
}

const default_units_per_meter: f32 = 512;
var g_world_scale = std.atomic.Value(u32).init(@bitCast(default_units_per_meter));
var g_units_per_meter: f32 = default_units_per_meter;
var g_menu_open = std.atomic.Value(bool).init(false);

/// Integer units make the bridge independent of guest floating-point ABI.
pub fn getWorldScale() callconv(.winapi) u32 {
    const scale: f32 = @bitCast(g_world_scale.load(.monotonic));
    return @intFromFloat(scale);
}

pub fn setWorldScale(scale: u32) callconv(.winapi) void {
    const bounded: f32 = @floatFromInt(std.math.clamp(scale, 64, 2048));
    g_world_scale.store(@bitCast(bounded), .monotonic);
}

pub fn setMenuOpen(open: u32) callconv(.winapi) void {
    g_menu_open.store(open != 0, .monotonic);
}
var g_view_configs: [2]ViewConfigurationView = @splat(.{});
var g_head_recenter: ?Time = null;
var g_camera_time: Time = 0;
const WaitedFrame = struct { state: FrameState, wait_ns: u64 };
var g_waited_frame: ?WaitedFrame = null;
var g_camera_sampled = false;
var g_camera: ?GameCamera = null;
var g_system: u64 = 0;
var g_format: i64 = 0;
/// Formats to try, sRGB first. SteamVR lists GL_RGBA8 and then
/// glGenTextures fails inside xrCreateSwapchain (GL_INVALID_ENUM).
var g_format_tries: [4]i64 = .{ 0, 0, 0, 0 };
var g_format_try_count: u32 = 0;
var g_view_resize_pending = false;
/// Presents since the session started. The slider can move every frame;
/// swapchain lifetime is counted in these ticks, not in rendered frames.
var g_present_tick: u64 = 0;
/// The view size last offered to the game. A drag reports a new size every
/// step; the game image changes only after the same size has held.
var g_resize_candidate: [2]u32 = .{ 0, 0 };
var g_resize_stable: u32 = 0;
/// Nonzero asks the D3D9 device to resize the presented image. The guest
/// reads this on its own thread after the OpenXR submit returns.
pub var game_resize_w: u32 = 0;
pub var game_resize_h: u32 = 0;
/// Recommended size at session start. SteamVR's views-changed event has
/// reported a square rect (height copied from width) after this point.
var g_startup_eye: [2][2]u32 = @splat(.{ 0, 0 });
/// Previous projection images. SteamVR's Vulkan renderer still samples the
/// last submission, and destroying that swapchain faults in libvulkan_radeon.
var g_retired: [2]Swapchain = @splat(.{});
var g_retired_until: u64 = 0;
var g_glx_ready = false;
var g_glx: Glx = undefined;
var g_glx_make_current: ?*const fn (?*anyopaque, c_ulong, ?*anyopaque) callconv(.c) c_int = null;
var g_glx_display: ?*anyopaque = null;
var g_glx_drawable: c_ulong = 0;
var g_glx_context: ?*anyopaque = null;
const Swapchain = struct {
    handle: Handle = 0,
    images: []SwapchainImageOpenGL = &.{},
    width: u32 = 0,
    height: u32 = 0,

    fn create(sc: *Swapchain, view: ViewConfigurationView) bool {
        sc.width = view.recommendedImageRectWidth;
        sc.height = view.recommendedImageRectHeight;
        if (sc.width == 0 or sc.height == 0 or
            sc.width > view.maxImageRectWidth or sc.height > view.maxImageRectHeight) {
            std.debug.print("[WINS:XR] invalid recommended swapchain size {d}x{d} (maximum {d}x{d})\n", .{
                sc.width, sc.height, view.maxImageRectWidth, view.maxImageRectHeight,
            });
            return false;
        }
        var info: SwapchainCreateInfo = .{
            .usageFlags = SWAPCHAIN_USAGE_COLOR_ATTACHMENT_BIT,
            .format = g_format,
            .width = sc.width,
            .height = sc.height,
        };
        defer restoreGlx();
        var result: Result = -2;
        var tried: u32 = 0;
        while (tried < g_format_try_count) : (tried += 1) {
            g_format = g_format_tries[tried];
            info.format = g_format;
            result = x.xrCreateSwapchain(g_session, &info, &sc.handle);
            if (result >= 0) break;
            std.debug.print("[WINS:XR] swapchain format 0x{x} was rejected ({d})\n", .{ g_format, result });
        }
        if (result >= 0) {
            g_format_tries[0] = g_format;
            g_format_try_count = 1;
        }
        if (!check(result, "xrCreateSwapchain")) return false;
        var count: u32 = 0;
        if (!check(x.xrEnumerateSwapchainImages(sc.handle, 0, &count, null), "xrEnumerateSwapchainImages") or count == 0) return false;
        sc.images = std.heap.page_allocator.alloc(SwapchainImageOpenGL, count) catch return false;
        @memset(sc.images, .{});
        return check(x.xrEnumerateSwapchainImages(sc.handle, count, &count, sc.images.ptr), "xrEnumerateSwapchainImages");
    }

    fn destroy(sc: *Swapchain) void {
        defer restoreGlx();
        if (sc.handle != 0) _ = x.xrDestroySwapchain(sc.handle);
        if (sc.images.len != 0) std.heap.page_allocator.free(sc.images);
        sc.* = .{};
    }
};
var g_swapchains: [2]Swapchain = @splat(.{});

const GL_DRAW_FRAMEBUFFER = 0x8CA9;
const GL_READ_FRAMEBUFFER = 0x8CA8;
const GL_COLOR_ATTACHMENT0 = 0x8CE0;
const GL_TEXTURE_2D = 0x0DE1;
var g_fbo: [2]host.GLuint = @splat(0);
var g_source_texture: host.GLuint = 0;
var g_source_size: [2]u32 = .{ 0, 0 };
var g_vao: host.GLuint = 0;
var g_program: host.GLuint = 0;
var g_view_uniform: host.GLint = -1;
/// Scanout lookup, or 0 while the ramp is Direct3D's identity. The window
/// presenter owns the texture and publishes the name before present().
var g_gamma_tex: host.GLuint = 0;
var g_gamma_on: host.GLint = -1;

pub fn setGammaTexture(tex: host.GLuint) void {
    g_gamma_tex = tex;
}

/// Time the window swap took, for the stats.
pub fn noteSwap(ns: u64) void {
    g_stats.swap += ns;
    g_stats.swap_max = @max(g_stats.swap_max, ns);
}
/// Size and distance of the virtual screen, in meters.
var g_screen_width: f32 = 3.0;
var g_screen_distance: f32 = 2.5;
var g_frames: u64 = 0;
var g_logged_stereo = false;
/// Timings of the last second, printed once a second (WINS_XR_STATS=0 hides
/// them): where present() spends its time, and the time between presents.
const Stats = struct {
    since: u64 = 0,
    last_present: u64 = 0,
    frames: u32 = 0,
    no_render: u32 = 0,
    no_proj: u32 = 0,
    between_max: u64 = 0,
    wait: u64 = 0,
    locate: u64 = 0,
    acquire: u64 = 0,
    end: u64 = 0,
    total: u64 = 0,
    total_max: u64 = 0,
    swap: u64 = 0,
    swap_max: u64 = 0,
    w: u32 = 0,
    h: u32 = 0,
};
var g_stats: Stats = .{};

fn printStats(now: u64) void {
    const s = &g_stats;
    if (s.since == 0) s.since = now;
    if (now - s.since < 1_000_000_000) return;
    const quiet = if (getenv("WINS_XR_STATS")) |v| std.mem.eql(u8, std.mem.span(v), "0") else false;
    if (s.frames != 0 and !quiet) {
        const n: u64 = s.frames;
        std.debug.print("[WINS:XR] {d} frames/s, {d}x{d}; ms per frame: wait {d:.1}, locate {d:.1}, copy {d:.1}, end {d:.1}, all {d:.1} (max {d:.1}); window swap {d:.1} (max {d:.1}); max gap between presents {d:.1}; not rendered {d}, no projection {d}\n", .{
            s.frames,       s.w,              s.h,
            ms(s.wait / n), ms(s.locate / n), ms(s.acquire / n),
            ms(s.end / n),  ms(s.total / n),  ms(s.total_max),
            ms(s.swap / n), ms(s.swap_max),   ms(s.between_max),
            s.no_render,    s.no_proj,
        });
    }
    const last = s.last_present;
    s.* = .{ .since = now, .last_present = last };
}

fn ms(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) / 1e6;
}

/// Whether WINS_XR asks for a headset. Read before the window opens, which
/// must then use X11 and GLX: the runtime takes a GLX context.
pub fn requested() bool {
    const v = getenv("WINS_XR") orelse return false;
    const s = std.mem.span(v);
    return s.len != 0 and !std.mem.eql(u8, s, "0");
}

pub fn immersiveRequested() bool {
    const value = getenv("WINS_XR_IMMERSIVE") orelse return false;
    return requested() and std.mem.eql(u8, std.mem.span(value), "1");
}

pub fn headTrackingRequested() bool {
    if (immersiveRequested()) return true;
    const value = getenv("WINS_XR_HEAD_TRACKING") orelse return false;
    return requested() and std.mem.eql(u8, std.mem.span(value), "1");
}

pub const GameResolution = struct { width: u32, height: u32 };

/// Runs before Windows creates the D3D9 device. View recommendations are
/// system properties and do not require a GL context or a session.
pub fn recommendedGameResolution() ?GameResolution {
    if (!immersiveRequested()) return null;
    var result: ?GameResolution = null;
    host.runHost(&probeResolution, &result);
    return result;
}

fn probeResolution(raw: ?*anyopaque) void {
    const result: *?GameResolution = @ptrCast(@alignCast(raw.?));
    if (!setupInstance()) {
        destroyInstance();
        return;
    }
    const a, const b = g_view_configs;
    result.* = .{
        .width = std.math.clamp(@max(a.recommendedImageRectWidth, b.recommendedImageRectWidth), 640, 4096),
        .height = std.math.clamp(@max(a.recommendedImageRectHeight, b.recommendedImageRectHeight), 480, 4096),
    };
}

pub const GameCamera = struct {
    rotation: Quaternion,
    /// Relative to the neutral head, GL axes, in game units.
    translation: Vector3 = .{},
    focal_distance: ?f32 = null,
};

const HeadsetLens = struct {
    tangent_extent: [2]f32,
    eye_x: [2]f32,
};

/// Use a symmetric game-camera frustum that covers both headset views.
fn locateHeadsetLens(time: Time) ?HeadsetLens {
    var views: [2]View = @splat(.{});
    var vs: ViewState = .{};
    var count: u32 = 0;
    if (!check(x.xrLocateViews(g_session, &.{ .displayTime = time, .space = g_head_space }, &vs, views.len, &count, &views), "xrLocateViews (head space)") or
        count != views.len or vs.viewStateFlags & VIEW_STATE_POSE_VALID_BITS != VIEW_STATE_POSE_VALID_BITS) return null;
    var extent_x: f32 = 0;
    var extent_y: f32 = 0;
    for (views) |view| {
        const fov = view.fov;
        for ([_]f32{ @tan(fov.angleLeft), @tan(fov.angleRight) }) |side| {
            for ([_]f32{ @tan(fov.angleDown), @tan(fov.angleUp) }) |vertical| {
                const ray = view.pose.orientation.rotate(.{ .x = side, .y = vertical, .z = -1 });
                if (ray.z >= -0.01) return null;
                extent_x = @max(extent_x, @abs(ray.x / ray.z));
                extent_y = @max(extent_y, @abs(ray.y / ray.z));
            }
        }
    }
    if (!std.math.isFinite(extent_x) or !std.math.isFinite(extent_y) or extent_x <= 0 or extent_y <= 0) return null;
    // Leave room for small tracking updates between game render and submit.
    return .{
        .tangent_extent = .{ extent_x * 1.12, extent_y * 1.12 },
        .eye_x = .{ views[0].pose.position.x, views[1].pose.position.x },
    };
}

pub const GameViewport = struct {
    /// Legend's native camera scales, in its 512x384 view coordinates.
    scale: [2]f32,
};

const CameraSample = struct { viewport: GameViewport, camera: ?GameCamera = null };

/// Sample and cache the pose for the OpenXR frame this game camera will
/// render. The render thread owns both the wait and its later submission.
pub fn gameCamera(viewport: GameViewport) ?GameCamera {
    var sample: CameraSample = .{ .viewport = viewport };
    host.run(&sampleCamera, &sample);
    return sample.camera;
}

fn waitFrame() ?WaitedFrame {
    const start = nowNs();
    var fs: FrameState = .{};
    if (!check(x.xrWaitFrame(g_session, &.{ .type = TYPE_FRAME_WAIT_INFO }, &fs), "xrWaitFrame")) return null;
    return .{ .state = fs, .wait_ns = nowNs() - start };
}

fn sampleCamera(raw: ?*anyopaque) void {
    const sample: *CameraSample = @ptrCast(@alignCast(raw.?));
    if (g_state != .running or g_head_space == 0) return;
    if (g_immersive and g_waited_frame == null) {
        pollEvents();
        if (g_state != .running or !frameDue(nowNs())) return;
        g_waited_frame = waitFrame() orelse return;
        g_camera_time = g_waited_frame.?.state.predictedDisplayTime;
    }
    if (g_camera_time == 0) return;
    if (!g_camera_sampled) {
        g_camera_sampled = true;
        g_units_per_meter = @bitCast(g_world_scale.load(.monotonic));
        if (g_head_recenter) |time| {
            if (g_camera_time >= time) {
                g_head_origin = null;
                g_origin_position_valid = false;
                g_camera = null;
                g_source_head = null;
                g_head_recenter = null;
            }
        }
        var location: SpaceLocation = .{};
        if (check(x.xrLocateSpace(g_head_space, g_space, g_camera_time, &location), "xrLocateSpace (head)") and location.flags & SPACE_LOCATION_ORIENTATION_VALID_BIT != 0) {
            const head = location.pose;
            const position_valid = location.flags & SPACE_LOCATION_POSITION_VALID_BIT != 0;
            if (g_head_origin == null) {
                g_head_origin = head;
                g_origin_position_valid = position_valid;
                std.debug.print("[WINS:XR] game camera head tracking centered\n", .{});
            }
            if (position_valid and !g_origin_position_valid) {
                g_head_origin.?.position = head.position;
                g_origin_position_valid = true;
            }
            const origin = g_head_origin.?;
            const origin_orientation = trackingReference(origin.orientation, horizonLocked());
            var camera: GameCamera = .{ .rotation = origin_orientation.inverse().mul(head.orientation) };
            if (g_immersive) {
                g_game_projection = null;
                if (g_headset_lens == null) g_headset_lens = locateHeadsetLens(g_camera_time);
                if (g_headset_lens) |lens| {
                    const scale = sample.viewport.scale;
                    if (scale[0] > 0 and scale[1] > 0) {
                        // CAMERA_BuildViewVolume uses (x-256)/scaleX and
                        // (y-192)/scaleY before dividing by focal distance.
                        const horizontal = scale[0] / 256;
                        const vertical = scale[1] / 192;
                        const focal = @min(1 / (horizontal * lens.tangent_extent[0]), 1 / (vertical * lens.tangent_extent[1]));
                        if (std.math.isFinite(focal) and focal > 0) {
                            camera.focal_distance = focal;
                            g_game_projection = .{ focal * horizontal, focal * vertical };
                        }
                    }
                }
                if (g_log_lens and g_headset_lens != null and g_game_projection != null) {
                    g_log_lens = false;
                    const lens = g_headset_lens.?;
                    const projection = g_game_projection.?;
                    std.debug.print("[WINS:XR] headset projection tangents {d:.3} x {d:.3}, scale {d:.3} x {d:.3}\n", .{
                        lens.tangent_extent[0], lens.tangent_extent[1], projection[0], projection[1],
                    });
                }
                if (g_camera) |last| camera.translation = last.translation;
                if (position_valid) {
                    const offset = origin_orientation.inverse().rotate(.{
                        .x = head.position.x - origin.position.x,
                        .y = head.position.y - origin.position.y,
                        .z = head.position.z - origin.position.z,
                    });
                    camera.translation = .{
                        .x = offset.x * g_units_per_meter,
                        .y = offset.y * g_units_per_meter,
                        .z = offset.z * g_units_per_meter,
                    };
                }
            }
            g_camera = camera;
            g_source_head = head.orientation;
        }
    }
    sample.camera = g_camera;
}

pub fn eyeProjectionShift(eye: u1) ?f32 {
    if (!g_immersive or g_source_head == null) return null;
    const lens = g_headset_lens orelse return null;
    const projection = g_game_projection orelse return null;
    return -lens.eye_x[eye] * g_units_per_meter * projection[0];
}

fn envFloat(name: [*:0]const u8, default: f32) f32 {
    const v = getenv(name) orelse return default;
    const f = std.fmt.parseFloat(f32, std.mem.span(v)) catch return default;
    return if (f > 0) f else default;
}

fn check(r: Result, what: []const u8) bool {
    if (r >= 0) return true;
    var buf: [64]u8 = @splat(0);
    if (g_instance != 0) _ = x.xrResultToString(g_instance, r, &buf);
    var name: []const u8 = std.mem.sliceTo(&buf, 0);
    // xrResultToString needs an instance; name the failures that come before one.
    if (name.len == 0) name = switch (r) {
        -51 => "XR_ERROR_RUNTIME_UNAVAILABLE (no 32-bit runtime, or it failed to start)",
        -9 => "XR_ERROR_EXTENSION_NOT_PRESENT (the runtime has no XR_KHR_opengl_enable)",
        else => "?",
    };
    std.debug.print("[WINS:XR] {s} failed: {s} ({d})\n", .{ what, name, r });
    return false;
}

fn loadFns(gipa: GetInstanceProcAddr, instance: Handle) bool {
    inline for (std.meta.fields(Fns)) |f| {
        var p: ?*const anyopaque = null;
        if (gipa(instance, f.name ++ "", &p) < 0 or p == null) {
            std.debug.print("[WINS:XR] the runtime has no " ++ f.name ++ "\n", .{});
            return false;
        }
        @field(x, f.name) = @ptrCast(p.?);
    }
    return true;
}

fn loadGlx(glx: *Glx) bool {
    inline for (std.meta.fields(Glx)) |f| {
        const p = sdl.SDL_GL_GetProcAddress(f.name ++ "") orelse {
            std.debug.print("[WINS:XR] no " ++ f.name ++ ": the window needs SDL's X11 driver with GLX\n", .{});
            return false;
        };
        @field(glx, f.name) = @ptrCast(@alignCast(p));
    }
    return true;
}

fn graphicsBinding() ?GraphicsBindingOpenGLXlib {
    var glx: Glx = undefined;
    if (!loadGlx(&glx)) return null;
    const dpy = glx.glXGetCurrentDisplay();
    const ctx = glx.glXGetCurrentContext();
    if (dpy == null or ctx == null) {
        std.debug.print("[WINS:XR] no current GLX context: the window needs SDL's X11 driver with GLX\n", .{});
        return null;
    }
    var id: c_int = 0;
    var screen: c_int = 0;
    _ = glx.glXQueryContext(dpy, ctx, GLX_FBCONFIG_ID, &id);
    _ = glx.glXQueryContext(dpy, ctx, GLX_SCREEN, &screen);
    const attribs = [_]c_int{ GLX_FBCONFIG_ID, id, 0 };
    var n: c_int = 0;
    var config: ?*anyopaque = null;
    var visual: u32 = 0;
    if (glx.glXChooseFBConfig(dpy, screen, &attribs, &n)) |configs| {
        if (n > 0) config = configs[0];
    }
    if (config != null) {
        if (glx.glXGetVisualFromFBConfig(dpy, config)) |vi| visual = @truncate(vi.visualid);
    }
    return .{
        .xDisplay = dpy,
        .visualid = visual,
        .glxFBConfig = config,
        .glxDrawable = glx.glXGetCurrentDrawable(),
        .glxContext = ctx,
    };
}

fn supportsViewResize(gipa: GetInstanceProcAddr) bool {
    var proc: ?*const anyopaque = null;
    if (gipa(0, "xrEnumerateInstanceExtensionProperties", &proc) < 0) return false;
    const enumerate: EnumerateInstanceExtensionProperties = @ptrCast(proc orelse return false);
    var count: u32 = 0;
    if (enumerate(null, 0, &count, null) < 0 or count == 0) return false;
    const properties = std.heap.page_allocator.alloc(ExtensionProperties, count) catch return false;
    defer std.heap.page_allocator.free(properties);
    @memset(properties, .{});
    if (enumerate(null, count, &count, properties.ptr) < 0 or count > properties.len) return false;
    for (properties[0..count]) |prop| {
        if (std.mem.eql(u8, std.mem.sliceTo(&prop.name, 0), view_change_extension)) return true;
    }
    return false;
}

fn readViewConfigs(configs: *[2]ViewConfigurationView) bool {
    var count: u32 = 0;
    return check(x.xrEnumerateViewConfigurationViews(g_instance, g_system, VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO, configs.len, &count, configs), "xrEnumerateViewConfigurationViews") and count == configs.len;
}

fn captureGlx() void {
    var glx: Glx = undefined;
    if (!loadGlx(&glx)) return;
    g_glx = glx;
    if (sdl.SDL_GL_GetProcAddress("glXMakeCurrent")) |make_current|
        g_glx_make_current = @ptrCast(@alignCast(make_current));
    g_glx_display = glx.glXGetCurrentDisplay();
    g_glx_drawable = glx.glXGetCurrentDrawable();
    g_glx_context = glx.glXGetCurrentContext();
    g_glx_ready = g_glx_context != null and g_glx_make_current != null;
}

/// SteamVR on Linux has switched away from the application's GLX context
/// inside swapchain calls. Put it back before the next GL command.
fn restoreGlx() void {
    if (!g_glx_ready or g_glx.glXGetCurrentContext() == g_glx_context) return;
    if (g_glx_make_current.?(g_glx_display, g_glx_drawable, g_glx_context) == 0)
        std.debug.print("[WINS:XR] could not restore the GLX context\n", .{});
}

fn retiredBusy() bool {
    return g_retired[0].handle != 0 or g_retired[1].handle != 0;
}

fn destroyRetiredSwapchains() void {
    if (!retiredBusy() or g_present_tick < g_retired_until) return;
    for (&g_retired) |*sc| sc.destroy();
    g_retired_until = 0;
}

/// SteamVR has copied width into height after the views-changed event, so a
/// non-square headset becomes square until restart. Rebuild the height from
/// the aspect the runtime reported at session start.
fn correctReportedViews(configs: *[2]ViewConfigurationView) void {
    for (configs, g_startup_eye) |*config, startup| {
        const startup_w = startup[0];
        const startup_h = startup[1];
        const width = config.recommendedImageRectWidth;
        const height = config.recommendedImageRectHeight;
        if (startup_w == 0 or startup_h == 0 or startup_w == startup_h) continue;
        if (width == 0 or width != height or config.maxImageRectHeight == 0) continue;
        const fitted: u32 = @intCast(@min(
            @as(u64, config.maxImageRectHeight),
            (@as(u64, width) * startup_h + startup_w / 2) / startup_w,
        ));
        if (fitted == 0 or fitted == height) continue;
        std.debug.print("[WINS:XR] reported {d}x{d}; using {d}x{d} to keep the startup aspect\n", .{
            width, height, width, fitted,
        });
        config.recommendedImageRectHeight = fitted;
    }
}

fn setupInstance() bool {
    if (g_instance != 0) return true;
    // dlopen from winrun32 itself, so that its RUNPATH finds the loader.
    const lib = dlopen("libopenxr_loader.so.1", 2) orelse { // RTLD_NOW
        std.debug.print("[WINS:XR] cannot load the OpenXR loader: {s}\n", .{dlerror() orelse "?"});
        return false;
    };
    const gipa: GetInstanceProcAddr = @ptrCast(dlsym(lib, "xrGetInstanceProcAddr") orelse {
        std.debug.print("[WINS:XR] the loader has no xrGetInstanceProcAddr\n", .{});
        return false;
    });
    // Only the global functions may be queried without an instance.
    var create_fn: ?*const anyopaque = null;
    if (gipa(0, "xrCreateInstance", &create_fn) < 0 or create_fn == null) {
        std.debug.print("[WINS:XR] the loader has no xrCreateInstance\n", .{});
        return false;
    }
    x.xrCreateInstance = @ptrCast(create_fn.?);
    // SteamVR's vrclient.so links libGL and libuuid and opens Vulkan by
    // name. Load them from winrun32's RUNPATH before loading the runtime.
    // The immersive resolution probe runs before SDL has loaded OpenGL.
    inline for (.{ "libGL.so.1", "libuuid.so.1", "libvulkan.so.1" }) |name| {
        if (dlopen(name, 0x102) == null) // RTLD_NOW | RTLD_GLOBAL
            std.debug.print("[WINS:XR] cannot preload " ++ name ++ ": {s}\n", .{dlerror() orelse "?"});
    }

    var app: ApplicationInfo = .{
        .applicationName = @splat(0),
        .applicationVersion = 1,
        .engineName = @splat(0),
        .engineVersion = 1,
        .apiVersion = makeVersion(1, 0, 0),
    };
    @memcpy(app.applicationName[0..18], "Tomb Raider Legend");
    @memcpy(app.engineName[0..4], "WINS");
    const resize_supported = supportsViewResize(gipa);
    const extensions = [_][*:0]const u8{ "XR_KHR_opengl_enable", view_change_extension };
    const create: InstanceCreateInfo = .{
        .applicationInfo = app,
        .enabledExtensionCount = if (resize_supported) 2 else 1,
        .enabledExtensionNames = &extensions,
    };
    // SteamVR starts here if it is not running yet, which can take a while.
    std.debug.print("[WINS:XR] creating the instance (XR_RUNTIME_JSON={s})\n", .{getenv("XR_RUNTIME_JSON") orelse "unset"});
    if (!check(x.xrCreateInstance(&create, &g_instance), "xrCreateInstance")) return false;
    if (!loadFns(gipa, g_instance)) return false;
    std.debug.print("[WINS:XR] live projection resolution {s}\n", .{if (resize_supported) "enabled" else "unavailable on this runtime"});
    var props: InstanceProperties = .{};
    if (x.xrGetInstanceProperties(g_instance, &props) >= 0)
        std.debug.print("[WINS:XR] runtime \"{s}\" {d}.{d}.{d}\n", .{
            std.mem.sliceTo(&props.runtimeName, 0), props.runtimeVersion >> 48,
            (props.runtimeVersion >> 32) & 0xffff,  props.runtimeVersion & 0xffffffff,
        });

    if (!check(x.xrGetSystem(g_instance, &.{ .formFactor = FORM_FACTOR_HEAD_MOUNTED_DISPLAY }, &g_system), "xrGetSystem (is the headset connected?)")) return false;
    var sys: SystemProperties = .{};
    if (x.xrGetSystemProperties(g_instance, g_system, &sys) >= 0)
        std.debug.print("[WINS:XR] system \"{s}\", max swapchain {d}x{d}\n", .{ std.mem.sliceTo(&sys.systemName, 0), sys.maxSwapchainImageWidth, sys.maxSwapchainImageHeight });
    return readViewConfigs(&g_view_configs);
}

fn destroyInstance() void {
    if (g_instance != 0) _ = x.xrDestroyInstance(g_instance);
    g_instance = 0;
}

fn setup() bool {
    if (!setupInstance()) return false;
    g_immersive = immersiveRequested();
    if (g_immersive) {
        var comfort: u32 = comfort_horizon | comfort_aa;
        if (getenv("WINS_XR_HORIZON_LOCK")) |v| {
            if (std.mem.eql(u8, std.mem.span(v), "0")) comfort &= ~comfort_horizon;
        }
        if (getenv("WINS_XR_ANTIALIAS")) |v| {
            if (std.mem.eql(u8, std.mem.span(v), "0")) comfort &= ~comfort_aa;
        }
        g_comfort.store(comfort, .monotonic);
    }
    g_units_per_meter = std.math.clamp(envFloat("WINS_XR_GAME_UNITS_PER_METER", default_units_per_meter), 64, 2048);
    g_world_scale.store(@bitCast(g_units_per_meter), .monotonic);
    var req: GraphicsRequirementsOpenGL = .{};
    if (!check(x.xrGetOpenGLGraphicsRequirementsKHR(g_instance, g_system, &req), "xrGetOpenGLGraphicsRequirementsKHR")) return false;

    const binding = graphicsBinding() orelse return false;
    std.debug.print("[WINS:XR] creating the session (display {*}, visual 0x{x}, drawable 0x{x})\n", .{ binding.xDisplay, binding.visualid, binding.glxDrawable });
    if (!check(x.xrCreateSession(g_instance, &.{ .next = &binding, .systemId = g_system }, &g_session), "xrCreateSession")) return false;
    if (!check(x.xrCreateReferenceSpace(g_session, &.{ .referenceSpaceType = REFERENCE_SPACE_TYPE_LOCAL }, &g_space), "xrCreateReferenceSpace")) return false;

    if (headTrackingRequested()) {
        if (!check(x.xrCreateReferenceSpace(g_session, &.{ .referenceSpaceType = REFERENCE_SPACE_TYPE_VIEW }, &g_head_space), "xrCreateReferenceSpace (head)")) {
            g_head_space = 0;
        }
    }

    var formats: [64]i64 = undefined;
    var count: u32 = 0;
    if (!check(x.xrEnumerateSwapchainFormats(g_session, formats.len, &count, &formats), "xrEnumerateSwapchainFormats")) return false;
    const listed = formats[0..@min(count, formats.len)];
    std.debug.print("[WINS:XR] swapchain formats:", .{});
    for (listed) |f| std.debug.print(" 0x{x}", .{f});
    std.debug.print("\n", .{});
    // SteamVR on Linux creates GL_SRGB8_ALPHA8 and GL_SRGB8. GL_RGBA8 is
    // listed and then rejected: glGenTextures inside the runtime raises
    // GL_INVALID_ENUM and xrCreateSwapchain returns XR_ERROR_RUNTIME_FAILURE.
    // The projection draw leaves GL_FRAMEBUFFER_SRGB off. The shader writes
    // display-referred bytes, and enabling the encode lifts them: Legend's
    // brightness 0, contrast 0 is already brighter on the panel than the
    // same bytes in the window, and the sliders cannot reach the window.
    const order = [_]i64{ 0x8C43, 0x8C41, 0x8058 }; // GL_SRGB8_ALPHA8, GL_SRGB8, GL_RGBA8
    for (order) |want| {
        for (listed) |f| {
            if (f == want and g_format_try_count < g_format_tries.len) {
                g_format_tries[g_format_try_count] = f;
                g_format_try_count += 1;
                break;
            }
        }
    }
    // The enumerator has omitted formats this runtime can create.
    for ([_]i64{ 0x8C43, 0x8C41 }) |extra| {
        var seen = false;
        for (g_format_tries[0..g_format_try_count]) |have| seen = seen or have == extra;
        if (!seen and g_format_try_count < g_format_tries.len) {
            g_format_tries[g_format_try_count] = extra;
            g_format_try_count += 1;
        }
    }
    if (g_format_try_count == 0) {
        std.debug.print("[WINS:XR] the runtime offers no usable color swapchain format\n", .{});
        return false;
    }
    g_format = g_format_tries[0];
    captureGlx();
    for (&g_swapchains, g_view_configs) |*sc, config| {
        if (!sc.create(config)) return false;
        std.debug.print("[WINS:XR] projection swapchain {d}x{d}, {d} images\n", .{ sc.width, sc.height, sc.images.len });
    }
    for (&g_startup_eye, g_view_configs) |*eye, config| {
        eye.* = .{ config.recommendedImageRectWidth, config.recommendedImageRectHeight };
    }
    if (!setupProjection()) return false;
    g_screen_width = envFloat("WINS_XR_SCREEN_WIDTH", g_screen_width);
    g_screen_distance = envFloat("WINS_XR_SCREEN_DISTANCE", g_screen_distance);
    std.debug.print("[WINS:XR] session created (OpenGL {d}.{d} to {d}.{d}, format 0x{x}); screen {d} m wide at {d} m\n", .{
        req.minApiVersionSupported >> 48, (req.minApiVersionSupported >> 32) & 0xffff,
        req.maxApiVersionSupported >> 48, (req.maxApiVersionSupported >> 32) & 0xffff,
        g_format,                         g_screen_width,
        g_screen_distance,
    });
    return true;
}

fn teardown() void {
    const gl = &host.gl;
    // Finish drawing to the runtime-owned images before destroying them.
    if (g_fbo[0] != 0) {
        gl.glFinish();
        gl.glDeleteFramebuffers(g_fbo.len, &g_fbo[0]);
    }
    if (g_vao != 0) gl.glDeleteVertexArrays(1, &g_vao);
    if (g_source_texture != 0) gl.glDeleteTextures(1, &g_source_texture);
    if (g_program != 0) gl.glDeleteProgram(g_program);
    g_fbo = @splat(0);
    g_vao = 0;
    g_source_texture = 0;
    g_source_size = .{ 0, 0 };
    g_program = 0;
    for (&g_swapchains) |*sc| sc.destroy();
    if (g_head_space != 0) _ = x.xrDestroySpace(g_head_space);
    if (g_space != 0) _ = x.xrDestroySpace(g_space);
    g_head_space = 0;
    g_space = 0;
    g_head_origin = null;
    g_head_recenter = null;
    g_camera = null;
    g_source_head = null;
    g_game_projection = null;
    g_headset_lens = null;
    g_camera_time = 0;
    g_waited_frame = null;
    g_view_resize_pending = false;
    g_present_tick = 0;
    g_resize_candidate = .{ 0, 0 };
    g_resize_stable = 0;
    game_resize_w = 0;
    game_resize_h = 0;
    g_log_lens = false;
    g_startup_eye = @splat(.{ 0, 0 });
    g_retired_until = 0;
    for (&g_retired) |*sc| sc.destroy();
    g_glx_ready = false;
    g_glx_make_current = null;
    if (g_session != 0) _ = x.xrDestroySession(g_session);
    g_session = 0;
    destroyInstance();
}

fn pollEvents() void {
    while (g_state == .idle or g_state == .running) {
        var ev: EventDataBuffer = .{};
        const r = x.xrPollEvent(g_instance, &ev);
        if (r == EVENT_UNAVAILABLE or !check(r, "xrPollEvent")) return;
        switch (ev.type) {
            TYPE_EVENT_DATA_SESSION_STATE_CHANGED => {
                const sc: *const EventDataSessionStateChanged = @ptrCast(@alignCast(&ev));
                const names = [_][]const u8{ "unknown", "idle", "ready", "synchronized", "visible", "focused", "stopping", "loss pending", "exiting" };
                std.debug.print("[WINS:XR] session state: {s}\n", .{if (sc.state >= 0 and sc.state < names.len) names[@intCast(sc.state)] else "?"});
                switch (sc.state) {
                    SESSION_STATE_READY => if (check(x.xrBeginSession(g_session, &.{ .primaryViewConfigurationType = VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO }), "xrBeginSession")) {
                        g_state = .running;
                        std.debug.print("[WINS:XR] session running\n", .{});
                    },
                    SESSION_STATE_STOPPING => {
                        _ = check(x.xrEndSession(g_session), "xrEndSession");
                        g_state = .idle;
                        g_camera_time = 0;
                        g_waited_frame = null;
                        g_head_origin = null;
                        g_origin_position_valid = false;
                        g_camera = null;
                        g_source_head = null;
                        std.debug.print("[WINS:XR] session stopped\n", .{});
                    },
                    SESSION_STATE_EXITING, SESSION_STATE_LOSS_PENDING => {
                        std.debug.print("[WINS:XR] session ended by the runtime; showing the window only\n", .{});
                        teardown();
                        g_state = .off;
                    },
                    else => {},
                }
            },
            TYPE_VIEW_CONFIGURATION_VIEWS_CHANGED_EXT => {
                const change: *const EventDataViewConfigurationViewsChanged = @ptrCast(@alignCast(&ev));
                if (change.systemId == g_system and change.viewConfigurationType == VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO) {
                    // One event per slider step. The game image follows the
                    // size only after it stops changing.
                    g_view_resize_pending = true;
                }
            },
            TYPE_EVENT_DATA_REFERENCE_SPACE_CHANGE_PENDING => {
                const change: *const EventDataReferenceSpaceChangePending = @ptrCast(@alignCast(&ev));
                if (change.session == g_session and change.referenceSpaceType == REFERENCE_SPACE_TYPE_LOCAL)
                    g_head_recenter = change.changeTime;
            },
            TYPE_EVENT_DATA_INSTANCE_LOSS_PENDING => {
                std.debug.print("[WINS:XR] the runtime is going away; showing the window only\n", .{});
                teardown();
                g_state = .off;
            },
            else => {},
        }
    }
}

const projection_vertex =
    \\#version 130
    \\out vec2 screen_uv;
    \\void main() {
    \\    screen_uv = vec2((gl_VertexID == 1) ? 2.0 : 0.0,
    \\                     (gl_VertexID == 2) ? 2.0 : 0.0);
    \\    gl_Position = vec4(screen_uv * 2.0 - 1.0, 0.0, 1.0);
    \\}
;

const projection_fragment =
    \\#version 130
    \\uniform sampler2D game_image;
    \\uniform sampler2D gamma_ramp;
    \\uniform int gamma_on;
    \\uniform vec4 view_params[4];
    \\in vec2 screen_uv;
    \\out vec4 color;
    \\float luma(vec3 rgb) {
    \\    return dot(rgb, vec3(0.299, 0.587, 0.114));
    \\}
    \\vec3 sample_game(vec2 uv) {
    \\    vec3 center = texture(game_image, uv).rgb;
    \\    if (view_params[2].w < 0.5)
    \\        return center;
    \\    // FXAA estimates the edge direction in source-image texels.
    \\    vec2 px = 1.0 / vec2(textureSize(game_image, 0));
    \\    float nw = luma(texture(game_image, uv + px * vec2(-1, -1)).rgb);
    \\    float ne = luma(texture(game_image, uv + px * vec2( 1, -1)).rgb);
    \\    float sw = luma(texture(game_image, uv + px * vec2(-1,  1)).rgb);
    \\    float se = luma(texture(game_image, uv + px * vec2( 1,  1)).rgb);
    \\    float lo = min(luma(center), min(min(nw, ne), min(sw, se)));
    \\    float hi = max(luma(center), max(max(nw, ne), max(sw, se)));
    \\    if (hi - lo < max(0.0312, hi * 0.125))
    \\        return center;
    \\    vec2 dir = vec2((sw + se) - (nw + ne), (nw + sw) - (ne + se));
    \\    float reduce = max((nw + ne + sw + se) * (1.0 / 32.0), 1.0 / 128.0);
    \\    dir = clamp(dir / (min(abs(dir.x), abs(dir.y)) + reduce), -8.0, 8.0) * px;
    \\    vec3 inner = 0.5 * (texture(game_image, uv - dir / 6.0).rgb + texture(game_image, uv + dir / 6.0).rgb);
    \\    vec3 outer = 0.5 * inner + 0.25 * (texture(game_image, uv - dir * 0.5).rgb + texture(game_image, uv + dir * 0.5).rgb);
    \\    return (luma(outer) < lo || luma(outer) > hi) ? inner : outer;
    \\}
    \\vec3 apply_gamma(vec3 c) {
    \\    if (gamma_on == 0)
    \\        return c;
    \\    // c is a display-referred 8-bit value in 0..1. The ramp is 256
    \\    // entries of red, green, blue as fractions of 65535.
    \\    ivec3 i = ivec3(clamp(floor(c * 255.0 + 0.5), 0.0, 255.0));
    \\    return vec3(texelFetch(gamma_ramp, ivec2(i.r, 0), 0).r,
    \\                texelFetch(gamma_ramp, ivec2(i.g, 0), 0).g,
    \\                texelFetch(gamma_ramp, ivec2(i.b, 0), 0).b);
    \\}
    \\void main() {
    \\    vec4 fov = view_params[0];
    \\    vec4 orientation = view_params[1];
    \\    vec3 origin = view_params[2].xyz;
    \\    vec3 screen = view_params[3].xyz;
    \\    // Rotate the ray through the eye's asymmetric frustum into LOCAL space.
    \\    vec3 ray = vec3(mix(fov.xz, fov.yw, screen_uv), -1.0);
    \\    vec3 turn = 2.0 * cross(orientation.xyz, ray);
    \\    ray += orientation.w * turn + cross(orientation.xyz, turn);
    \\    color = vec4(0.01, 0.01, 0.012, 1.0);
    \\    if (ray.z >= 0.0 || origin.z <= -screen.z)
    \\        return;
    \\    // Immersive rays are expressed in the rendered head pose's basis.
    \\    vec2 uv;
    \\    if (view_params[3].w > 0.5) {
    \\        uv = 0.5 + (ray.xy / -ray.z) * screen.xy * vec2(0.5, -0.5);
    \\    } else {
    \\        vec2 hit = origin.xy + ray.xy * ((-screen.z - origin.z) / ray.z);
    \\        uv = hit / vec2(screen.x, -screen.y) + 0.5;
    \\    }
    \\    if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0))))
    \\        color = vec4(apply_gamma(sample_game(uv)), 1.0);
    \\}
;

fn setupProjection() bool {
    const gl = &host.gl;
    const vertex = host.compileShader(0x8B31, projection_vertex, "OpenXR projection vertex");
    if (vertex == 0) return false;
    defer gl.glDeleteShader(vertex);
    const fragment = host.compileShader(0x8B30, projection_fragment, "OpenXR projection fragment");
    if (fragment == 0) return false;
    defer gl.glDeleteShader(fragment);
    g_program = gl.glCreateProgram();
    gl.glAttachShader(g_program, vertex);
    gl.glAttachShader(g_program, fragment);
    gl.glLinkProgram(g_program);
    var linked: host.GLint = 0;
    gl.glGetProgramiv(g_program, 0x8B82, &linked); // GL_LINK_STATUS
    if (linked == 0) {
        var log: [1024]u8 = undefined;
        var len: host.GLsizei = 0;
        gl.glGetProgramInfoLog(g_program, log.len, &len, &log);
        std.debug.print("[WINS:XR] projection program failed to link: {s}\n", .{log[0..@intCast(len)]});
        return false;
    }
    g_view_uniform = gl.glGetUniformLocation(g_program, "view_params[0]");
    gl.glUseProgram(g_program);
    gl.glUniform1i(gl.glGetUniformLocation(g_program, "game_image"), 0);
    gl.glUniform1i(gl.glGetUniformLocation(g_program, "gamma_ramp"), 1);
    g_gamma_on = gl.glGetUniformLocation(g_program, "gamma_on");
    gl.glUseProgram(0);
    gl.glGenFramebuffers(g_fbo.len, &g_fbo[0]);
    gl.glGenVertexArrays(1, &g_vao);
    gl.glGenTextures(1, &g_source_texture);
    return true;
}

fn beginProjection() void {
    const gl = &host.gl;
    const caps = [_]host.GLenum{
        0x0B44, // GL_CULL_FACE
        0x0B71, // GL_DEPTH_TEST
        0x0B90, // GL_STENCIL_TEST
        0x0BC0, // GL_ALPHA_TEST
        0x0BE2, // GL_BLEND
        0x0C11, // GL_SCISSOR_TEST
        0x8DB9, // GL_FRAMEBUFFER_SRGB
    };
    for (caps) |cap| gl.glDisable(cap);
    // Stay off. The swapchain format is sRGB because that is what this
    // runtime creates, but the shader output is already the display byte.
    // Encoding it again is a brighter image at every ramp setting.
    for (0..8) |i| gl.glDisable(0x3000 + @as(host.GLenum, @intCast(i))); // GL_CLIP_DISTANCE0
    gl.glPolygonMode(0x0408, 0x1B02); // GL_FRONT_AND_BACK, GL_FILL
    gl.glColorMask(1, 1, 1, 1);
    gl.glClipControl(0x8CA1, 0x935E); // GL_LOWER_LEFT, GL_NEGATIVE_ONE_TO_ONE
    gl.glUseProgram(g_program);
    gl.glBindVertexArray(g_vao);
    gl.glActiveTexture(0x84C0); // GL_TEXTURE0
    gl.glBindSampler(0, 0);
    gl.glBindTexture(GL_TEXTURE_2D, g_source_texture);
    gl.glUniform1i(g_gamma_on, @intFromBool(g_gamma_tex != 0));
    gl.glActiveTexture(0x84C1); // GL_TEXTURE1
    gl.glBindSampler(1, 0);
    gl.glBindTexture(GL_TEXTURE_2D, g_gamma_tex);
    gl.glActiveTexture(0x84C0);
}

fn endProjection() void {
    const gl = &host.gl;
    gl.glDisable(0x8DB9); // GL_FRAMEBUFFER_SRGB
    gl.glBindFramebuffer(GL_DRAW_FRAMEBUFFER, 0);
    gl.glActiveTexture(0x84C1);
    gl.glBindTexture(GL_TEXTURE_2D, 0);
    gl.glActiveTexture(0x84C0);
    gl.glBindTexture(GL_TEXTURE_2D, 0);
    gl.glUseProgram(0);
    gl.glBindVertexArray(0); // D3D9 uses the compatibility context's default VAO.
    gl.glClipControl(0x8CA2, 0x935F); // D3D9: GL_UPPER_LEFT, GL_ZERO_TO_ONE
}

fn copySource(eye: Eye) bool {
    const gl = &host.gl;
    const w: i32 = @intCast(eye.width);
    const h: i32 = @intCast(eye.height);
    if (g_source_size[0] != eye.width or g_source_size[1] != eye.height) {
        gl.glTexParameteri(GL_TEXTURE_2D, 0x2801, 0x2601); // GL_TEXTURE_MIN_FILTER, GL_LINEAR
        gl.glTexParameteri(GL_TEXTURE_2D, 0x2800, 0x2601); // GL_TEXTURE_MAG_FILTER, GL_LINEAR
        gl.glTexParameteri(GL_TEXTURE_2D, 0x2802, 0x812F); // GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE
        gl.glTexParameteri(GL_TEXTURE_2D, 0x2803, 0x812F); // GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE
        gl.glTexImage2D(GL_TEXTURE_2D, 0, 0x8058, w, h, 0, 0x1908, 0x1401, null); // RGBA8
        g_source_size = .{ eye.width, eye.height };
    }
    gl.glBindFramebuffer(GL_DRAW_FRAMEBUFFER, g_fbo[0]);
    gl.glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, g_source_texture, 0);
    if (gl.glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) != 0x8CD5) {
        std.debug.print("[WINS:XR] game image framebuffer is incomplete\n", .{});
        return false;
    }
    gl.glBindFramebuffer(GL_READ_FRAMEBUFFER, eye.fbo);
    gl.glBlitFramebuffer(0, 0, w, h, 0, 0, w, h, 0x4000, 0x2600); // COLOR, NEAREST
    return true;
}

const ImmersiveSource = struct { head: Quaternion, projection: [2]f32 };

fn viewRelativeToHead(view: View, head: Pose) View {
    const inverse = head.orientation.inverse();
    var relative = view;
    relative.pose.orientation = inverse.mul(view.pose.orientation);
    relative.pose.position = inverse.rotate(.{
        .x = view.pose.position.x - head.position.x,
        .y = view.pose.position.y - head.position.y,
        .z = view.pose.position.z - head.position.z,
    });
    return relative;
}

fn renderView(sc: *const Swapchain, view: View, eye: Eye, source: ?ImmersiveSource) bool {
    var index: u32 = 0;
    if (!check(x.xrAcquireSwapchainImage(sc.handle, &.{ .type = TYPE_SWAPCHAIN_IMAGE_ACQUIRE_INFO }, &index), "xrAcquireSwapchainImage")) return false;
    // A timeout does not make the image writable. Retry the same wait.
    while (true) {
        const result = x.xrWaitSwapchainImage(sc.handle, &.{ .timeout = INFINITE_DURATION });
        if (result == TIMEOUT_EXPIRED) continue;
        if (!check(result, "xrWaitSwapchainImage")) return false;
        break;
    }
    const gl = &host.gl;
    gl.glBindFramebuffer(GL_DRAW_FRAMEBUFFER, g_fbo[1]);
    gl.glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, sc.images[index].image, 0);
    const complete = gl.glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) == 0x8CD5;
    if (complete) {
        const fov = view.fov;
        const q = if (source) |game| game.head.inverse().mul(view.pose.orientation) else view.pose.orientation;
        const pos = if (source == null) view.pose.position else Vector3{};
        const height = g_screen_width * @as(f32, @floatFromInt(eye.height)) / @as(f32, @floatFromInt(eye.width));
        var params = [16]f32{
            @tan(fov.angleLeft), @tan(fov.angleRight), @tan(fov.angleDown), @tan(fov.angleUp),
            q.x,                 q.y,                  q.z,                 q.w,
            pos.x,               pos.y,                pos.z,               0,
            g_screen_width,      height,               g_screen_distance,   0,
        };
        if (source) |game| {
            params[12..16].* = .{ game.projection[0], game.projection[1], 1, 1 };
            params[11] = @floatFromInt(@intFromBool(g_comfort.load(.monotonic) & comfort_aa != 0));
        }
        gl.glViewport(0, 0, @intCast(sc.width), @intCast(sc.height));
        gl.glUniform4fv(g_view_uniform, 4, &params);
        gl.glDrawArrays(0x0004, 0, 3); // GL_TRIANGLES
    } else std.debug.print("[WINS:XR] projection framebuffer is incomplete\n", .{});
    gl.glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, 0, 0);
    return check(x.xrReleaseSwapchainImage(sc.handle, &.{ .type = TYPE_SWAPCHAIN_IMAGE_RELEASE_INFO }), "xrReleaseSwapchainImage") and complete;
}

/// One image to show: a framebuffer holding a `width` x `height` picture
/// whose row 0 is the top, as the D3D9 renderer keeps it.
pub const Eye = struct { fbo: host.GLuint, width: u32, height: u32 };

/// How many identical view recommendations must arrive before the game image
/// changes. The SteamVR slider reports every step, and each report used to
/// rebuild the projection swapchains.
const game_resize_settle: u32 = 12;

/// `stable` counts how many presents have reported this size, including the
/// present that first saw it. The game already showing that size does not
/// ask for another resize.
fn gameResizeReady(stable: u32, same_as_game: bool) bool {
    return !same_as_game and stable >= game_resize_settle;
}

fn clampGameView(width: u32, height: u32) [2]u32 {
    return .{
        std.math.clamp(width, 640, 4096),
        std.math.clamp(height, 480, 4096),
    };
}

/// Follow a SteamVR render-scale change with the game image. The projection
/// swapchains stay at the size created for the session: replacing them makes
/// SteamVR's OpenGL compositor drop the picture, stall, and end the session.
/// The projection pass samples whatever image the game just presented.
fn resizeProjection(game_w: u32, game_h: u32) void {
    g_present_tick += 1;
    destroyRetiredSwapchains();
    if (!g_view_resize_pending or g_session == 0) return;
    var configs: [2]ViewConfigurationView = @splat(.{});
    if (!readViewConfigs(&configs)) return;
    correctReportedViews(&configs);
    const fitted = clampGameView(
        @max(configs[0].recommendedImageRectWidth, configs[1].recommendedImageRectWidth),
        @max(configs[0].recommendedImageRectHeight, configs[1].recommendedImageRectHeight),
    );
    if (fitted[0] == 0 or fitted[1] == 0) return;
    g_view_configs = configs;
    const changed = fitted[0] != g_resize_candidate[0] or fitted[1] != g_resize_candidate[1];
    if (changed) {
        g_resize_candidate = fitted;
        g_resize_stable = 1;
        std.debug.print("[WINS:XR] headset view {d}x{d}; game image is {d}x{d}\n", .{ fitted[0], fitted[1], game_w, game_h });
    } else g_resize_stable += 1;
    const same = fitted[0] == game_w and fitted[1] == game_h;
    if (!gameResizeReady(g_resize_stable, same)) {
        if (same) {
            g_view_resize_pending = false;
            std.debug.print("[WINS:XR] headset view matches the game image; projection swapchains stay {d}x{d}\n", .{
                g_swapchains[0].width, g_swapchains[0].height,
            });
        }
        return;
    }
    g_view_resize_pending = false;
    g_resize_stable = 0;
    game_resize_w = fitted[0];
    game_resize_h = fitted[1];
    std.debug.print("[WINS:XR] game image {d}x{d} -> {d}x{d}; projection swapchains stay {d}x{d}\n", .{
        game_w, game_h, fitted[0], fitted[1], g_swapchains[0].width, g_swapchains[0].height,
    });
}

/// SteamVR's vrclient leaks GPU buffers while its compositor takes no
/// frames from the game: while the headset is in SteamVR standby (the game
/// started before ALVR's headset client connected), and for an XR session
/// created a second time in one process. Every frame then leaves about six
/// /dev/dri mappings behind, pairs of 80 KiB and 16 KiB that look like a
/// RADV command buffer, even with xrWaitFrame answering shouldRender = 0
/// and xrEndFrame given no layers. At 75 frames a second that is 450
/// mappings a second, until the 32-bit address space is full and RADV
/// crashes at address 0x4 (three crashes, 95 to 136 s after standby
/// began). Once the compositor takes frames again, the stuck work finishes
/// and the mappings are freed. Destroying the session meanwhile hangs in a
/// GPU wait until then, and a session created again never reaches the
/// headset, so the session is kept.
///
/// While the runtime says not to render, or while the guard below sees
/// the mappings climb, the frame loop runs once a second (`idle_frame_ns`),
/// and the window keeps its own pace. That cuts the leak from 450 to about
/// 6 mappings a second. Full rate returns with the first frame the runtime
/// wants rendered. The guard counts the mappings every two seconds, and if
/// they ever pass `leak_cap` it leaves OpenXR alone for the rest of the run
/// instead of crashing. WINS_XR_LEAK_GUARD=0 turns the guard off.
const idle_frame_ns: u64 = 1_000_000_000;
const leak_check_period_ns: u64 = 2_000_000_000;
const leak_margin: u32 = 1000;
const leak_cap: u32 = 30000;
var g_idle_until: u64 = 0;
var g_idle_logged = false;
var g_leak_next_check: u64 = 0;
var g_leak_baseline: ?u32 = null;
var g_leak_last: u32 = 0;
var g_leak_paused = false;
/// OpenXR was abandoned: its calls would hang, so shutdown skips them.
var g_leak_abandoned = false;
var g_leak_buf: [64 * 1024]u8 = undefined;

extern fn nanosleep(req: *const Timespec, rem: ?*Timespec) c_int;

/// Whether the frame loop may run now, or is held to one frame a second.
fn frameDue(now: u64) bool {
    return g_waited_frame != null or now >= g_idle_until;
}

/// Called after each xrWaitFrame: holds the loop back while the runtime
/// takes no frames.
fn noteFrameState(fs: *const FrameState, now: u64) void {
    const idle = fs.shouldRender == 0 or g_leak_paused;
    g_idle_until = if (idle) now + idle_frame_ns else 0;
    if (idle != g_idle_logged) {
        g_idle_logged = idle;
        std.debug.print("[WINS:XR] {s}\n", .{if (idle) "the runtime takes no frames; slowing the headset loop to one frame a second" else "the runtime takes frames again; headset loop at full rate"});
    }
}

/// Paces a present that skipped the headset loop to the display period, so
/// the game does not race.
fn idleSleep(t0: u64) void {
    const period: u64 = 13_333_333;
    const last = g_stats.last_present;
    if (last == 0 or t0 >= last + period) return;
    const ns = last + period - t0;
    _ = nanosleep(&.{ .sec = 0, .nsec = @intCast(ns) }, null);
}

/// Counts the lines of /proc/self/maps that map /dev/dri. The file can pass
/// 4 MB while the leak runs, so it is streamed through a fixed buffer.
fn driMappings() ?u32 {
    const linux = std.os.linux;
    const fd = linux.open("/proc/self/maps", .{ .ACCMODE = .RDONLY }, 0);
    if (linux.errno(fd) != .SUCCESS) return null;
    defer _ = linux.close(@intCast(fd));
    const needle = "/dev/dri/";
    var count: u32 = 0;
    var kept: usize = 0; // tail of the last read, for a needle cut in two
    while (true) {
        const n = linux.read(@intCast(fd), g_leak_buf[kept..].ptr, g_leak_buf.len - kept);
        switch (linux.errno(n)) {
            .SUCCESS => {},
            .INTR => continue,
            else => return null,
        }
        if (n == 0) return count;
        const data = g_leak_buf[0 .. kept + n];
        var pos: usize = 0;
        while (std.mem.indexOfPos(u8, data, pos, needle)) |at| {
            count += 1;
            pos = at + needle.len;
        }
        kept = @min(needle.len - 1, data.len - pos);
        std.mem.copyForwards(u8, g_leak_buf[0..kept], data[data.len - kept ..]);
    }
}

fn leakGuard(now: u64) void {
    if (now < g_leak_next_check) return;
    g_leak_next_check = now + leak_check_period_ns;
    if (getenv("WINS_XR_LEAK_GUARD")) |v| {
        if (std.mem.eql(u8, std.mem.span(v), "0")) return;
    }
    const count = driMappings() orelse return;
    defer g_leak_last = count;
    const baseline = g_leak_baseline orelse {
        g_leak_baseline = count;
        return;
    };
    if (count >= leak_cap) {
        std.debug.print("[WINS:XR] {d} /dev/dri mappings; leaving OpenXR alone before the address space runs out, showing the window only\n", .{count});
        g_leak_abandoned = true;
        g_state = .off;
        return;
    }
    if (!g_leak_paused) {
        if (count < baseline) g_leak_baseline = count;
        if (count < baseline + leak_margin or count <= g_leak_last) return;
        std.debug.print("[WINS:XR] /dev/dri mappings climbed from {d} to {d}: the compositor takes no frames\n", .{ baseline, count });
        g_leak_paused = true;
        g_idle_until = now + idle_frame_ns;
    } else if (count <= g_leak_last) {
        std.debug.print("[WINS:XR] /dev/dri mappings hold at {d}; resuming\n", .{count});
        g_leak_paused = false;
        g_leak_baseline = @min(baseline, count);
    }
}

/// Hand the finished frame to the headset: one image for both eyes, or one
/// per eye. Waits for the headset's next frame, which paces the game to the
/// display. Leaves GL_DRAW_FRAMEBUFFER bound to 0 after rendering.
pub fn present(left: Eye, right: Eye) void {
    defer g_source_head = null;
    // OpenXR PRIMARY_STEREO views are ordered left, then right.
    const eyes = [2]Eye{ left, right };
    const stereo = left.fbo != right.fbo;
    if (g_state == .unknown) {
        g_state = .off;
        if (!requested()) return;
        if (setup()) g_state = .idle else {
            teardown();
            std.debug.print("[WINS:XR] OpenXR is unavailable; showing the window only\n", .{});
        }
    }
    if (g_state == .off) return;
    if (g_immersive) {
        leakGuard(nowNs());
        if (g_state == .off) return;
    }
    pollEvents();
    if (g_state != .running) return;

    const t0 = nowNs();
    if (!frameDue(t0)) {
        idleSleep(t0);
        g_stats.last_present = nowNs();
        return;
    }
    if (g_stats.last_present != 0) g_stats.between_max = @max(g_stats.between_max, t0 - g_stats.last_present);
    resizeProjection(eyes[0].width, eyes[0].height);
    const waited = g_waited_frame orelse waitFrame() orelse return;
    g_waited_frame = null;
    const fs = waited.state;
    noteFrameState(&fs, nowNs());
    if (!g_immersive) g_camera_time = fs.predictedDisplayTime + fs.predictedDisplayPeriod;
    g_camera_sampled = false;
    const t1 = nowNs();
    g_stats.wait += waited.wait_ns;
    defer {
        const t = nowNs();
        g_stats.total += t - t0;
        g_stats.total_max = @max(g_stats.total_max, t - t0);
        g_stats.frames += 1;
        g_stats.last_present = t;
        printStats(t);
    }
    if (fs.shouldRender == 0) g_stats.no_render += 1;
    if (!check(x.xrBeginFrame(g_session, &.{ .type = TYPE_FRAME_BEGIN_INFO }), "xrBeginFrame")) return;

    var views: [2]View = @splat(.{});
    var vs: ViewState = .{};
    var count: u32 = 0;
    const valid_views = fs.shouldRender != 0 and
        check(x.xrLocateViews(g_session, &.{ .displayTime = fs.predictedDisplayTime, .space = g_space }, &vs, views.len, &count, &views), "xrLocateViews") and
        count == views.len and vs.viewStateFlags & VIEW_STATE_POSE_VALID_BITS == VIEW_STATE_POSE_VALID_BITS;
    const menu_open = g_immersive and g_menu_open.load(.monotonic);
    const menu_head: ?Pose = if (menu_open and valid_views and g_head_space != 0) blk: {
        var location: SpaceLocation = .{};
        if (!check(x.xrLocateSpace(g_head_space, g_space, fs.predictedDisplayTime, &location), "xrLocateSpace (menu)") or
            location.flags & VIEW_STATE_POSE_VALID_BITS != VIEW_STATE_POSE_VALID_BITS) break :blk null;
        break :blk location.pose;
    } else null;
    const source: ?ImmersiveSource = if (g_immersive and !menu_open) blk: {
        const head = g_source_head orelse break :blk null;
        const projection = g_game_projection orelse break :blk null;
        break :blk .{ .head = head, .projection = projection };
    } else null;
    const t2 = nowNs();
    g_stats.locate += t2 - t1;
    g_stats.w = eyes[0].width;
    g_stats.h = eyes[0].height;
    var proj_views: [2]CompositionLayerProjectionView = undefined;
    const proj: CompositionLayerProjection = .{ .space = g_space, .viewCount = proj_views.len, .views = &proj_views };
    const layers = [_]*const anyopaque{&proj};
    var rendered = false;
    const can_render = valid_views and eyes[0].width != 0 and eyes[0].height != 0;
    if (can_render) {
        beginProjection();
        defer endProjection();
        rendered = true;
        for (&g_swapchains, views, &proj_views, eyes, 0..) |*sc, view, *pv, eye, i| {
            const sample_view = if (menu_head) |head| viewRelativeToHead(view, head) else view;
            if (((i == 0 or stereo) and !copySource(eye)) or !renderView(sc, sample_view, eye, source)) {
                rendered = false;
                break;
            }
            pv.* = .{
                .pose = view.pose,
                .fov = view.fov,
                .subImage = .{ .swapchain = sc.handle, .imageRect = .{
                    .x = 0,
                    .y = 0,
                    .width = @intCast(sc.width),
                    .height = @intCast(sc.height),
                } },
            };
        }
    }
    if (!rendered) g_stats.no_proj += 1;
    const t3 = nowNs();
    g_stats.acquire += t3 - t2;
    const end: FrameEndInfo = .{ .displayTime = fs.predictedDisplayTime, .layerCount = @intFromBool(rendered), .layers = if (rendered) &layers else null };
    if (check(x.xrEndFrame(g_session, &end), "xrEndFrame") and rendered) {
        g_frames += 1;
        if (g_frames == 1) std.debug.print("[WINS:XR] first projection frame submitted\n", .{});
        if (source) |game| {
            if (!g_logged_immersive) {
                g_logged_immersive = true;
                std.debug.print("[WINS:XR] immersive projection {d}x{d}; game projection scale {d:.3}x{d:.3}\n", .{ eyes[0].width, eyes[0].height, game.projection[0], game.projection[1] });
            }
        }
        if (stereo and !g_logged_stereo) {
            g_logged_stereo = true;
            std.debug.print("[WINS:XR] first stereo projection frame submitted\n", .{});
        }
    }
    g_stats.end += nowNs() - t3;
    if (can_render and !rendered) {
        std.debug.print("[WINS:XR] projection rendering failed; showing the window only\n", .{});
        shutdown();
    }
}

/// Close the session before the GL context goes away.
pub fn shutdown() void {
    if (g_leak_abandoned) return;
    if (g_state == .idle or g_state == .running) {
        if (g_state == .running) _ = x.xrRequestExitSession(g_session);
        teardown();
    }
    destroyInstance();
    g_state = .off;
}

test "game image resize waits until the headset view holds still" {
    try std.testing.expect(!gameResizeReady(game_resize_settle - 1, false));
    try std.testing.expect(!gameResizeReady(game_resize_settle, true));
    try std.testing.expect(gameResizeReady(game_resize_settle, false));
}

test "horizon lock uses only the captured pose's yaw" {
    const deg: f32 = std.math.pi / 180.0;
    const pitch20 = axisAngle(1, 0, 0, 20 * deg);
    const yaw10 = axisAngle(0, 1, 0, 10 * deg);
    const yaw80 = axisAngle(0, 1, 0, 80 * deg);
    // Natural look: yaw after a local pitch.
    const origin = yaw10.mul(pitch20);
    const locked = trackingReference(origin, true);
    const unlocked = trackingReference(origin, false);

    const Measure = struct {
        const scale: f32 = std.math.pi / 180.0;
        fn pitch(q: Quaternion) f32 {
            const f = q.rotate(.{ .x = 0, .y = 0, .z = -1 });
            return std.math.atan2(f.y, @sqrt(f.x * f.x + f.z * f.z)) / scale;
        }
        fn yaw(q: Quaternion) f32 {
            const f = q.rotate(.{ .x = 0, .y = 0, .z = -1 });
            return std.math.atan2(-f.x, -f.z) / scale;
        }
        fn roll(q: Quaternion) f32 {
            const right = q.rotate(.{ .x = 1, .y = 0, .z = 0 });
            return std.math.asin(@min(@max(right.y, -1), 1)) / scale;
        }
    };

    try std.testing.expectApproxEqAbs(Measure.pitch(locked), 0, 0.05);
    try std.testing.expectApproxEqAbs(Measure.yaw(locked), 10, 0.05);
    try std.testing.expectApproxEqAbs(Measure.roll(locked), 0, 0.05);
    try std.testing.expectApproxEqAbs(unlocked.x, origin.x, 0.00001);
    try std.testing.expectApproxEqAbs(unlocked.w, origin.w, 0.00001);

    // Level head, 70° left of the captured heading. The pitched origin
    // used whole tips this to about -6.7° pitch and -18.7° roll.
    const level_left = yaw80;
    const tipped = origin.inverse().mul(level_left);
    const level = locked.inverse().mul(level_left);
    try std.testing.expectApproxEqAbs(Measure.pitch(tipped), -6.72, 0.05);
    try std.testing.expectApproxEqAbs(Measure.roll(tipped), -18.75, 0.05);
    try std.testing.expectApproxEqAbs(Measure.pitch(level), 0, 0.05);
    try std.testing.expectApproxEqAbs(Measure.roll(level), 0, 0.05);
    try std.testing.expectApproxEqAbs(Measure.yaw(level), 70, 0.05);

    // Still looking along the captured gaze: the image center keeps that pitch.
    const same = locked.inverse().mul(origin);
    try std.testing.expectApproxEqAbs(Measure.pitch(same), 20, 0.05);
    try std.testing.expectApproxEqAbs(Measure.yaw(same), 0, 0.05);

    const composed = locked.mul(level);
    const want = level_left.rotate(.{ .x = 0, .y = 0, .z = -1 });
    const got = composed.rotate(.{ .x = 0, .y = 0, .z = -1 });
    try std.testing.expectApproxEqAbs(got.x, want.x, 0.0001);
    try std.testing.expectApproxEqAbs(got.y, want.y, 0.0001);
    try std.testing.expectApproxEqAbs(got.z, want.z, 0.0001);

    // Near vertical: heading comes from the right vector.
    const up = yaw10.mul(axisAngle(1, 0, 0, 89 * deg));
    try std.testing.expectApproxEqAbs(Measure.yaw(up.yawOnly()), 10, 0.05);
    try std.testing.expectApproxEqAbs(Measure.pitch(up.yawOnly()), 0, 0.05);
}
