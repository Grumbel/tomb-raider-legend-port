//! SDL3 presentation and input for the 32-bit loader. The process main
//! thread owns SDL and OpenGL. Guest threads submit synchronous host jobs
//! so platform libraries always run on a native, properly aligned stack.

const std = @import("std");
const linux = std.os.linux;
const input = @import("wins_dinput.zig");
const user32 = @import("wins_user32.zig");
const xr = @import("wins_xr.zig");

const sdl = @import("wins_sdl3_bindings.zig");

pub const GLenum = c_uint;
pub const GLuint = c_uint;
pub const GLint = c_int;
pub const GLsizei = c_int;

fn vkFromKeycode(ks: sdl.SDL_Keycode) u8 {
    if (ks >= 'a' and ks <= 'z') return @intCast(ks - 'a' + 'A');
    if (ks >= '0' and ks <= '9') return @intCast(ks);
    if (ks >= sdl.SDLK_F1 and ks <= sdl.SDLK_F12) return @intCast(0x70 + (ks - sdl.SDLK_F1)); // F1..F12
    if (ks >= sdl.SDLK_KP_1 and ks <= sdl.SDLK_KP_9) return @intCast(0x61 + (ks - sdl.SDLK_KP_1));
    return switch (ks) {
        sdl.SDLK_KP_0 => 0x60,
        0x20 => 0x20,
        sdl.SDLK_BACKSPACE => 0x08, // BackSpace
        sdl.SDLK_TAB => 0x09, // Tab
        sdl.SDLK_RETURN, sdl.SDLK_KP_ENTER => 0x0D, // Return, KP_Enter
        sdl.SDLK_ESCAPE => 0x1B, // Escape
        sdl.SDLK_PAUSE => 0x13, // Pause
        sdl.SDLK_HOME => 0x24, // Home
        sdl.SDLK_LEFT => 0x25, // Left
        sdl.SDLK_UP => 0x26, // Up
        sdl.SDLK_RIGHT => 0x27, // Right
        sdl.SDLK_DOWN => 0x28, // Down
        sdl.SDLK_PAGEUP => 0x21, // Prior
        sdl.SDLK_PAGEDOWN => 0x22, // Next
        sdl.SDLK_END => 0x23, // End
        sdl.SDLK_INSERT => 0x2D, // Insert
        sdl.SDLK_DELETE => 0x2E, // Delete
        sdl.SDLK_LSHIFT => 0xA0, // Shift_L
        sdl.SDLK_RSHIFT => 0xA1, // Shift_R
        sdl.SDLK_LCTRL => 0xA2, // Control_L
        sdl.SDLK_RCTRL => 0xA3, // Control_R
        sdl.SDLK_LALT, sdl.SDLK_MODE => 0xA4, // Alt_L
        sdl.SDLK_RALT => 0xA5, // Alt_R / ISO_Level3_Shift (AltGr)
        sdl.SDLK_CAPSLOCK => 0x14, // Caps_Lock
        sdl.SDLK_LGUI => 0x5B, // Super_L
        sdl.SDLK_RGUI => 0x5C, // Super_R
        sdl.SDLK_APPLICATION => 0x5D, // Menu
        sdl.SDLK_KP_MULTIPLY => 0x6A, // KP_Multiply
        sdl.SDLK_KP_PLUS => 0x6B, // KP_Add
        sdl.SDLK_KP_MINUS => 0x6D, // KP_Subtract
        sdl.SDLK_KP_PERIOD => 0x6E, // KP_Decimal
        sdl.SDLK_KP_DIVIDE => 0x6F, // KP_Divide
        ';' => 0xBA,
        '=' => 0xBB,
        ',' => 0xBC,
        '-' => 0xBD,
        '.' => 0xBE,
        '/' => 0xBF,
        '`' => 0xC0,
        '[' => 0xDB,
        '\\' => 0xDC,
        ']' => 0xDD,
        '\'' => 0xDE,
        0xf1, 0xd1 => 0xC0, // ntilde on Spanish layouts sits on the OEM_3 key
        else => 0,
    };
}

pub const Gl = struct {
    glGetString: *const fn (GLenum) callconv(.c) ?[*:0]const u8,
    glGetError: *const fn () callconv(.c) GLenum,
    glViewport: *const fn (GLint, GLint, GLsizei, GLsizei) callconv(.c) void,
    glScissor: *const fn (GLint, GLint, GLsizei, GLsizei) callconv(.c) void,
    glDepthRange: *const fn (f64, f64) callconv(.c) void,
    glEnable: *const fn (GLenum) callconv(.c) void,
    glDisable: *const fn (GLenum) callconv(.c) void,
    glClearColor: *const fn (f32, f32, f32, f32) callconv(.c) void,
    glClearDepth: *const fn (f64) callconv(.c) void,
    glClearStencil: *const fn (GLint) callconv(.c) void,
    glClear: *const fn (c_uint) callconv(.c) void,
    glColorMask: *const fn (u8, u8, u8, u8) callconv(.c) void,
    glDepthMask: *const fn (u8) callconv(.c) void,
    glDepthFunc: *const fn (GLenum) callconv(.c) void,
    glStencilMask: *const fn (GLuint) callconv(.c) void,
    glStencilFunc: *const fn (GLenum, GLint, GLuint) callconv(.c) void,
    glStencilOp: *const fn (GLenum, GLenum, GLenum) callconv(.c) void,
    glAlphaFunc: *const fn (GLenum, f32) callconv(.c) void,
    glBlendFuncSeparate: *const fn (GLenum, GLenum, GLenum, GLenum) callconv(.c) void,
    glBlendEquationSeparate: *const fn (GLenum, GLenum) callconv(.c) void,
    glCullFace: *const fn (GLenum) callconv(.c) void,
    glFrontFace: *const fn (GLenum) callconv(.c) void,
    glPolygonMode: *const fn (GLenum, GLenum) callconv(.c) void,
    glPixelStorei: *const fn (GLenum, GLint) callconv(.c) void,
    glReadPixels: *const fn (GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, ?*anyopaque) callconv(.c) void,
    glFinish: *const fn () callconv(.c) void,
    glClipControl: *const fn (GLenum, GLenum) callconv(.c) void,

    glGenTextures: *const fn (GLsizei, *GLuint) callconv(.c) void,
    glDeleteTextures: *const fn (GLsizei, *const GLuint) callconv(.c) void,
    glBindTexture: *const fn (GLenum, GLuint) callconv(.c) void,
    glActiveTexture: *const fn (GLenum) callconv(.c) void,
    glTexParameteri: *const fn (GLenum, GLenum, GLint) callconv(.c) void,
    glTexImage2D: *const fn (GLenum, GLint, GLint, GLsizei, GLsizei, GLint, GLenum, GLenum, ?*const anyopaque) callconv(.c) void,
    glCompressedTexImage2D: *const fn (GLenum, GLint, GLenum, GLsizei, GLsizei, GLint, GLsizei, ?*const anyopaque) callconv(.c) void,
    glTexImage3D: *const fn (GLenum, GLint, GLint, GLsizei, GLsizei, GLsizei, GLint, GLenum, GLenum, ?*const anyopaque) callconv(.c) void,
    glCompressedTexImage3D: *const fn (GLenum, GLint, GLenum, GLsizei, GLsizei, GLsizei, GLint, GLsizei, ?*const anyopaque) callconv(.c) void,

    glCreateShader: *const fn (GLenum) callconv(.c) GLuint,
    glShaderSource: *const fn (GLuint, GLsizei, *const [*:0]const u8, ?*const GLint) callconv(.c) void,
    glCompileShader: *const fn (GLuint) callconv(.c) void,
    glGetShaderiv: *const fn (GLuint, GLenum, *GLint) callconv(.c) void,
    glGetShaderInfoLog: *const fn (GLuint, GLsizei, ?*GLsizei, [*]u8) callconv(.c) void,
    glDeleteShader: *const fn (GLuint) callconv(.c) void,
    glDeleteProgram: *const fn (GLuint) callconv(.c) void,
    glCreateProgram: *const fn () callconv(.c) GLuint,
    glAttachShader: *const fn (GLuint, GLuint) callconv(.c) void,
    glBindAttribLocation: *const fn (GLuint, GLuint, [*:0]const u8) callconv(.c) void,
    glLinkProgram: *const fn (GLuint) callconv(.c) void,
    glGetProgramiv: *const fn (GLuint, GLenum, *GLint) callconv(.c) void,
    glGetProgramInfoLog: *const fn (GLuint, GLsizei, ?*GLsizei, [*]u8) callconv(.c) void,
    glUseProgram: *const fn (GLuint) callconv(.c) void,
    glGetUniformLocation: *const fn (GLuint, [*:0]const u8) callconv(.c) GLint,
    glUniform4fv: *const fn (GLint, GLsizei, [*]const f32) callconv(.c) void,
    glUniform4iv: *const fn (GLint, GLsizei, [*]const i32) callconv(.c) void,
    glUniform1i: *const fn (GLint, GLint) callconv(.c) void,
    glUniform2f: *const fn (GLint, f32, f32) callconv(.c) void,
    glUniformMatrix4fv: *const fn (GLint, GLsizei, u8, *const [16]f32) callconv(.c) void,

    glBindBuffer: *const fn (GLenum, GLuint) callconv(.c) void,
    glGenSamplers: *const fn (GLsizei, *GLuint) callconv(.c) void,
    glBindSampler: *const fn (GLuint, GLuint) callconv(.c) void,
    glSamplerParameteri: *const fn (GLuint, GLenum, GLint) callconv(.c) void,
    glGenBuffers: *const fn (GLsizei, *GLuint) callconv(.c) void,
    glDeleteBuffers: *const fn (GLsizei, *const GLuint) callconv(.c) void,
    glBufferData: *const fn (GLenum, isize, ?*const anyopaque, GLenum) callconv(.c) void,
    glBufferSubData: *const fn (GLenum, isize, isize, ?*const anyopaque) callconv(.c) void,
    glEnableVertexAttribArray: *const fn (GLuint) callconv(.c) void,
    glDisableVertexAttribArray: *const fn (GLuint) callconv(.c) void,
    glVertexAttribPointer: *const fn (GLuint, GLint, GLenum, u8, GLsizei, ?*const anyopaque) callconv(.c) void,
    glVertexAttrib4f: *const fn (GLuint, f32, f32, f32, f32) callconv(.c) void,
    glGenVertexArrays: *const fn (GLsizei, *GLuint) callconv(.c) void,
    glDeleteVertexArrays: *const fn (GLsizei, *const GLuint) callconv(.c) void,
    glBindVertexArray: *const fn (GLuint) callconv(.c) void,
    glDrawArrays: *const fn (GLenum, GLint, GLsizei) callconv(.c) void,
    glDrawElements: *const fn (GLenum, GLsizei, GLenum, ?*const anyopaque) callconv(.c) void,
    glDrawRangeElements: *const fn (GLenum, GLuint, GLuint, GLsizei, GLenum, ?*const anyopaque) callconv(.c) void,

    glDeleteFramebuffers: *const fn (GLsizei, *const GLuint) callconv(.c) void,
    glGenFramebuffers: *const fn (GLsizei, *GLuint) callconv(.c) void,
    glBindFramebuffer: *const fn (GLenum, GLuint) callconv(.c) void,
    glFramebufferTexture2D: *const fn (GLenum, GLenum, GLenum, GLuint, GLint) callconv(.c) void,
    glDeleteRenderbuffers: *const fn (GLsizei, *const GLuint) callconv(.c) void,
    glGenRenderbuffers: *const fn (GLsizei, *GLuint) callconv(.c) void,
    glBindRenderbuffer: *const fn (GLenum, GLuint) callconv(.c) void,
    glRenderbufferStorage: *const fn (GLenum, GLenum, GLsizei, GLsizei) callconv(.c) void,
    glFramebufferRenderbuffer: *const fn (GLenum, GLenum, GLenum, GLuint) callconv(.c) void,
    glCheckFramebufferStatus: *const fn (GLenum) callconv(.c) GLenum,
    glGetFramebufferAttachmentParameteriv: *const fn (GLenum, GLenum, GLenum, *GLint) callconv(.c) void,
    glDrawBuffers: *const fn (GLsizei, [*]const GLenum) callconv(.c) void,
    glBlitFramebuffer: *const fn (GLint, GLint, GLint, GLint, GLint, GLint, GLint, GLint, c_uint, GLenum) callconv(.c) void,

    glGenQueries: *const fn (GLsizei, *GLuint) callconv(.c) void,
    glDeleteQueries: *const fn (GLsizei, *const GLuint) callconv(.c) void,
    glBeginQuery: *const fn (GLenum, GLuint) callconv(.c) void,
    glEndQuery: *const fn (GLenum) callconv(.c) void,
    glGetQueryObjectuiv: *const fn (GLuint, GLenum, *GLuint) callconv(.c) void,
};

/// Valid on the render thread once `start` returned true.
pub var gl: Gl = undefined;
var g_window: ?*sdl.SDL_Window = null;
var g_context: sdl.SDL_GLContext = null;
var g_guest_finished = std.atomic.Value(bool).init(false);
var g_serving = false;
pub var width: u32 = 0;
pub var height: u32 = 0;
pub var fullscreen = false;
var requested_size: [2]u32 = .{ 0, 0 };
var immersive_mirror = false;

fn loadGl() bool {
    inline for (std.meta.fields(Gl)) |f| {
        const sym = sdl.SDL_GL_GetProcAddress(f.name ++ "") orelse {
            std.debug.print("[WINS:GL] this OpenGL implementation has no " ++ f.name ++ "\n", .{});
            return false;
        };
        @field(gl, f.name) = @ptrCast(@alignCast(sym));
    }
    return true;
}

pub fn compileShader(kind: GLenum, source: [:0]const u8, what: []const u8) GLuint {
    const sh = gl.glCreateShader(kind);
    const ptr: [*:0]const u8 = source.ptr;
    gl.glShaderSource(sh, 1, &ptr, null);
    gl.glCompileShader(sh);
    var ok: GLint = 0;
    gl.glGetShaderiv(sh, 0x8B81, &ok); // COMPILE_STATUS
    if (ok == 0) {
        var log: [1024]u8 = undefined;
        var n: GLsizei = 0;
        gl.glGetShaderInfoLog(sh, log.len, &n, &log);
        std.debug.print("[WINS:GL] {s} shader does not compile:\n{s}\n--- source ---\n{s}\n", .{ what, log[0..@intCast(@max(0, n))], source });
        gl.glDeleteShader(sh);
        return 0;
    }
    return sh;
}

// ---- job hand-off -----------------------------------------------------------

pub const JobFn = *const fn (ctx: ?*anyopaque) void;

var g_job_fn: ?JobFn = null;
var g_job_ctx: ?*anyopaque = null;
/// Counts jobs run on the render thread, so a renderer can tell whether
/// another job ran (and may have changed GL state) since its last one.
pub var job_serial: u32 = 0;
/// Jobs posted / jobs finished; a waiter sleeps on the word it is waiting for.
var g_posted = std.atomic.Value(u32).init(0);
var g_done = std.atomic.Value(u32).init(0);
/// 0 free, 1 held: one guest thread hands over a job at a time.
var g_submit = std.atomic.Value(u32).init(0);
/// 0 starting, 1 ready, 2 failed.
var g_state = std.atomic.Value(u32).init(0);
fn futexWait(word: *std.atomic.Value(u32), expect: u32) void {
    _ = linux.syscall4(.futex, @intFromPtr(word), 0, expect, 0); // FUTEX_WAIT, no timeout
}
fn futexWake(word: *std.atomic.Value(u32)) void {
    _ = linux.syscall3(.futex, @intFromPtr(word), 1, std.math.maxInt(i32)); // FUTEX_WAKE
}

/// Run `func(ctx)` on the render thread and wait until it returned. No-op when
/// there is no surface.
pub fn run(func: JobFn, ctx: ?*anyopaque) void {
    if (!ready()) return;
    runHost(func, ctx);
}

/// Submit work that can run before a window exists, such as gamepad polling.
pub fn runHost(func: JobFn, ctx: ?*anyopaque) void {
    if (!g_serving) return;
    while (g_submit.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) futexWait(&g_submit, 1);
    g_job_fn = func;
    g_job_ctx = ctx;
    const ticket = g_posted.fetchAdd(1, .release) +% 1;
    futexWake(&g_posted);
    // Most jobs are a single draw that takes microseconds: look for the answer
    // a little before sleeping, since a sleep and a wake cost more than the job.
    var spins: u32 = 0;
    while (true) {
        const done = g_done.load(.acquire);
        if (done == ticket) break;
        if (spins < SPIN_SUBMIT) {
            spins += 1;
            std.atomic.spinLoopHint();
            continue;
        }
        futexWait(&g_done, done);
    }
    g_submit.store(0, .release);
    futexWake(&g_submit);
}

pub fn ready() bool {
    return g_state.load(.acquire) == 1;
}

const StartArgs = struct { w: u32, h: u32, title: [128:0]u8 };

extern fn getenv(name: [*:0]const u8) ?[*:0]const u8;
extern fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;
extern fn access(path: [*:0]const u8, mode: c_int) c_int;

/// On a laptop with an integrated GPU driving the screen and an NVIDIA one
/// beside it, GLX renders on the integrated one unless asked otherwise (a
/// Radeon 760M ran FalloutNV's Mojave at 10-15 fps next to an idle RTX 4050).
/// Ask for the NVIDIA GPU when its device node and its GLX library for this
/// architecture are both there. WINS_GPU=integrated keeps the default, and a
/// choice already made in the environment is left alone.
fn preferDiscreteGpu() void {
    if (getenv("WINS_GPU")) |v| {
        if (std.mem.eql(u8, std.mem.sliceTo(v, 0), "integrated")) return;
    }
    if (getenv("__NV_PRIME_RENDER_OFFLOAD") != null or getenv("__GLX_VENDOR_LIBRARY_NAME") != null or getenv("DRI_PRIME") != null) return;
    if (access("/dev/nvidiactl", 6) != 0) { // R_OK | W_OK
        if (access("/sys/module/nvidia", 0) == 0) std.debug.print("[WINS:GL] an NVIDIA GPU is present but /dev/nvidiactl is not reachable here; rendering on the default GPU\n", .{});
        return;
    }
    const vendor = sdl.SDL_LoadObject("libGLX_nvidia.so.0") orelse {
        std.debug.print("[WINS:GL] an NVIDIA GPU is present but libGLX_nvidia.so.0 is not installed for this architecture; rendering on the default GPU\n", .{});
        return;
    };
    sdl.SDL_UnloadObject(vendor);
    _ = setenv("__NV_PRIME_RENDER_OFFLOAD", "1", 1);
    _ = setenv("__GLX_VENDOR_LIBRARY_NAME", "nvidia", 1);
    std.debug.print("[WINS:GL] NVIDIA GPU found: asking GLX to render on it (WINS_GPU=integrated to keep the default)\n", .{});
}

fn refreshDrawableSize() void {
    var w: c_int = 0;
    var h: c_int = 0;
    if (sdl.SDL_GetWindowSizeInPixels(g_window, &w, &h) and w > 0 and h > 0) {
        width = @intCast(w);
        height = @intCast(h);
    }
}

fn surfaceError(operation: []const u8) bool {
    std.debug.print("[WINS:GL] {s}: {s}\n", .{ operation, sdl.SDL_GetError() });
    return false;
}

fn initialWindowSize(args: *const StartArgs) [2]u32 {
    if (!immersive_mirror or fullscreen) return .{ args.w, args.h };

    const default_size = [2]u32{ 960, 540 };
    var usable: sdl.SDL_Rect = undefined;
    if (!sdl.SDL_GetDisplayUsableBounds(sdl.SDL_GetPrimaryDisplay(), &usable) or
        usable.w <= 0 or usable.h <= 0) return default_size;
    // Leave room for window decorations and for the surrounding desktop.
    return .{
        @min(default_size[0], @as(u32, @intCast(usable.w)) * 3 / 4),
        @min(default_size[1], @as(u32, @intCast(usable.h)) * 3 / 4),
    };
}

fn openSurface(args: *const StartArgs) bool {
    preferDiscreteGpu();
    _ = sdl.SDL_SetHint(sdl.SDL_HINT_MOUSE_EMULATE_WARP_WITH_RELATIVE, "0");
    // OpenXR runtimes take an OpenGL context through GLX (XR_KHR_opengl_enable
    // on Xlib), so a headset needs SDL's X11 driver, under XWayland if need be.
    if (xr.requested() and getenv("SDL_VIDEO_DRIVER") == null) _ = sdl.SDL_SetHint(sdl.SDL_HINT_VIDEO_DRIVER, "x11");
    if (!sdl.SDL_InitSubSystem(sdl.SDL_INIT_VIDEO)) return surfaceError("SDL video initialization failed");
    // Depth and stencil live in the renderer's framebuffer object.
    for ([_]sdl.SDL_GLAttr{ sdl.SDL_GL_RED_SIZE, sdl.SDL_GL_GREEN_SIZE, sdl.SDL_GL_BLUE_SIZE }) |attr|
        _ = sdl.SDL_GL_SetAttribute(attr, 8);
    _ = sdl.SDL_GL_SetAttribute(sdl.SDL_GL_DOUBLEBUFFER, 1);
    // The D3D9 renderer uses compatibility-profile OpenGL entry points.
    _ = sdl.SDL_GL_SetAttribute(sdl.SDL_GL_CONTEXT_PROFILE_MASK, sdl.SDL_GL_CONTEXT_PROFILE_COMPATIBILITY);
    fullscreen = if (getenv("WINS_FULLSCREEN")) |value| std.mem.eql(u8, std.mem.span(value), "1") else false;
    immersive_mirror = xr.immersiveRequested();
    const size = initialWindowSize(args);
    const flags = sdl.SDL_WINDOW_OPENGL | sdl.SDL_WINDOW_HIGH_PIXEL_DENSITY |
        (if (fullscreen) sdl.SDL_WINDOW_FULLSCREEN else sdl.SDL_WINDOW_RESIZABLE);
    const window = sdl.SDL_CreateWindow(&args.title, @intCast(@max(size[0], 1)), @intCast(@max(size[1], 1)), flags) orelse
        return surfaceError("SDL window creation failed");
    const context = sdl.SDL_GL_CreateContext(window) orelse {
        sdl.SDL_DestroyWindow(window);
        return surfaceError("SDL OpenGL context creation failed");
    };
    if (!loadGl()) {
        _ = sdl.SDL_GL_DestroyContext(context);
        sdl.SDL_DestroyWindow(window);
        return false;
    }
    g_window = window;
    g_context = context;
    _ = sdl.SDL_GL_SetSwapInterval(0);
    _ = sdl.SDL_HideCursor(); // Legend draws the cursor itself.
    requested_size = size;
    refreshDrawableSize();
    std.debug.print("[WINS:GL] SDL3 ({s}) window {d}x{d}; renderer \"{s}\", OpenGL {s}\n", .{
        sdl.SDL_GetCurrentVideoDriver(),   width,                             height,
        gl.glGetString(0x1F01) orelse "?", gl.glGetString(0x1F02) orelse "?",
    });
    return true;
}

const SPIN_RENDER: u32 = 8000;
const SPIN_SUBMIT: u32 = 4000;

/// Launch the PE loader on a native worker. SDL window calls and event
/// pumping must stay on the process's main thread.
pub fn serveGuest(comptime guest: fn (std.process.Init) anyerror!void, init: std.process.Init) !void {
    const Worker = struct {
        fn execute(args: std.process.Init, result: *anyerror!void) void {
            result.* = guest(args);
            g_guest_finished.store(true, .release);
            futexWake(&g_posted);
        }
    };
    var result: anyerror!void = {};
    g_serving = true;
    defer g_serving = false;
    const worker = try std.Thread.spawn(.{}, Worker.execute, .{ init, &result });
    serve();
    worker.join();
    xr.shutdown();
    if (g_context != null) _ = sdl.SDL_GL_DestroyContext(g_context);
    if (g_window != null) sdl.SDL_DestroyWindow(g_window);
    sdl.SDL_Quit();
    return result;
}

fn serve() void {
    var served: u32 = 0;
    var idle_spins: u32 = 0;
    while (!g_guest_finished.load(.acquire)) {
        const posted = g_posted.load(.acquire);
        if (posted == served and idle_spins < SPIN_RENDER) {
            // Inside a frame the next draw arrives within microseconds; a
            // thousand draws each paying a sleep and a wake was most of the
            // frame (FalloutNV's Mojave: 20 ms of rendering in an 80 ms frame).
            idle_spins += 1;
            std.atomic.spinLoopHint();
            continue;
        }
        idle_spins = 0;
        if (posted == served) {
            // Wake at least every 10 ms to serve the window's input even while
            // the game presents nothing (loading screens, long waits).
            var ts: linux.timespec = .{ .sec = 0, .nsec = 10_000_000 };
            _ = linux.syscall4(.futex, @intFromPtr(&g_posted), 0, posted, @intFromPtr(&ts));
            if (g_posted.load(.acquire) == served) pumpInput();
            continue;
        }
        job_serial +%= 1;
        if (g_job_fn) |f| f(g_job_ctx);
        served +%= 1;
        g_done.store(served, .release);
        futexWake(&g_done);
    }
}

fn openSurfaceJob(raw: ?*anyopaque) void {
    const args: *const StartArgs = @ptrCast(@alignCast(raw.?));
    if (g_state.load(.monotonic) == 0)
        g_state.store(if (openSurface(args)) 1 else 2, .release);
}

/// Create the window and context once, when the guest makes its D3D device.
pub fn start(w: u32, h: u32, title: []const u8) bool {
    var args: StartArgs = .{ .w = w, .h = h, .title = @splat(0) };
    const n = @min(title.len, args.title.len - 1);
    @memcpy(args.title[0..n], title[0..n]);
    runHost(&openSurfaceJob, &args);
    return ready();
}

pub fn swap() void {
    var a: linux.timespec = undefined;
    var b: linux.timespec = undefined;
    _ = linux.clock_gettime(.MONOTONIC, &a);
    _ = sdl.SDL_GL_SwapWindow(g_window);
    _ = linux.clock_gettime(.MONOTONIC, &b);
    const ns = (b.sec - a.sec) * 1_000_000_000 + (b.nsec - a.nsec);
    xr.noteSwap(@intCast(@max(ns, 0)));
    pumpInput();
}

/// Window managers place a new window by its first size and keep its
/// top-left corner on resize; keep the center instead, inside the monitor.
fn centeredPosition(new_w: c_int, new_h: c_int) ?[2]c_int {
    _ = sdl.SDL_SyncWindow(g_window);
    var x: c_int = 0;
    var y: c_int = 0;
    var old_w: c_int = 0;
    var old_h: c_int = 0;
    if (!sdl.SDL_GetWindowPosition(g_window, &x, &y) or !sdl.SDL_GetWindowSize(g_window, &old_w, &old_h)) return null;
    var pos: [2]c_int = .{ x + @divTrunc(old_w - new_w, 2), y + @divTrunc(old_h - new_h, 2) };
    var area: sdl.SDL_Rect = undefined;
    if (!sdl.SDL_GetDisplayUsableBounds(sdl.SDL_GetDisplayForWindow(g_window), &area)) return pos;
    var top: c_int = 0;
    var left: c_int = 0;
    var bottom: c_int = 0;
    var right: c_int = 0;
    _ = sdl.SDL_GetWindowBordersSize(g_window, &top, &left, &bottom, &right);
    const lo = [2]c_int{ area.x + left, area.y + top };
    const hi = [2]c_int{ area.x + area.w - right - new_w, area.y + area.h - bottom - new_h };
    for (&pos, lo, hi) |*p, l, u| p.* = @max(l, @min(p.*, u));
    return pos;
}

pub fn resize(w: u32, h: u32) void {
    // The immersive mirror size belongs to the desktop user. The game
    // can resize its per-eye buffers independently.
    if (fullscreen or immersive_mirror or (requested_size[0] == w and requested_size[1] == h)) return;
    const new_w: c_int = @intCast(@max(w, 1));
    const new_h: c_int = @intCast(@max(h, 1));
    const pos = centeredPosition(new_w, new_h);
    if (sdl.SDL_SetWindowSize(g_window, new_w, new_h)) {
        if (pos) |p| _ = sdl.SDL_SetWindowPosition(g_window, p[0], p[1]);
        requested_size = .{ w, h };
        refreshDrawableSize();
    }
}

pub const Presentation = struct {
    left: i32,
    top: i32,
    width: u32,
    height: u32,
    source_width: u32,
    source_height: u32,

    fn project(self: Presentation, x: i32, y: i32) [2]i32 {
        return .{
            @intCast(@divFloor((@as(i64, x) - self.left) * self.source_width, self.width)),
            @intCast(@divFloor((@as(i64, y) - self.top) * self.source_height, self.height)),
        };
    }
};

// Render-thread state. Use the very same rectangle for blitting and input.
var presentation: ?Presentation = null;

fn presentationRect(src_w: u32, src_h: u32, dst_w: u32, dst_h: u32, fit: bool) Presentation {
    var w = dst_w;
    var h = dst_h;
    if (fit) {
        w = @intCast(@min(w, @max(1, @as(u64, h) * src_w / src_h)));
        h = @intCast(@min(h, @max(1, @as(u64, w) * src_h / src_w)));
    }
    return .{
        .left = @intCast((dst_w - w) / 2),
        .top = @intCast((dst_h - h + 1) / 2),
        .width = w,
        .height = h,
        .source_width = src_w,
        .source_height = src_h,
    };
}

pub fn setPresentation(src_w: u32, src_h: u32, dst_w: u32, dst_h: u32) Presentation {
    const rect = presentationRect(src_w, src_h, dst_w, dst_h, fullscreen);
    presentation = rect;
    return rect;
}

/// Map window pointer input through `rect` instead of the last blit.
pub fn setPresentationRect(rect: Presentation) void {
    presentation = rect;
}

fn menuPointerJob(raw: ?*anyopaque) void {
    const output: *?[2]i32 = @ptrCast(@alignCast(raw.?));
    if (sdl.SDL_GetMouseFocus() != g_window) return;
    if (presentation) |rect| {
        var x: f32 = 0;
        var y: f32 = 0;
        _ = sdl.SDL_GetMouseState(&x, &y);
        output.* = projectPointer(rect, x, y);
    }
}

pub fn getMenuPointer() ?[2]i32 {
    if (g_state.load(.acquire) != 1) return null;
    var point: ?[2]i32 = null;
    run(&menuPointerJob, &point);
    return point;
}

test "project window pointer coordinates into the presented back buffer" {
    const five_four = presentationRect(800, 600, 1280, 1024, true);
    try std.testing.expectEqual([2]i32{ 0, 0 }, five_four.project(0, 32));
    try std.testing.expectEqual([2]i32{ 400, 300 }, five_four.project(640, 512));
    try std.testing.expectEqual([2]i32{ 0, -1 }, five_four.project(0, 31));

    const odd_pillar = presentationRect(800, 600, 1201, 600, true);
    try std.testing.expectEqual([2]i32{ 0, 0 }, odd_pillar.project(200, 0));
    try std.testing.expectEqual([2]i32{ 800, 600 }, odd_pillar.project(1000, 600));

    const stretched = presentationRect(800, 600, 1280, 720, false);
    try std.testing.expectEqual([2]i32{ 400, 300 }, stretched.project(640, 360));
}

/// Last Win32 screen position of the guest pointer, packed as two i16
/// (i386 has no 64-bit atomics). Updated from host motion and SetCursorPos;
/// GetCursorPos keeps returning it while the host pointer is elsewhere.
var guest_cursor = std.atomic.Value(u32).init(0);

fn packPoint(point: [2]i32) u32 {
    const x: i16 = @intCast(std.math.clamp(point[0], std.math.minInt(i16), std.math.maxInt(i16)));
    const y: i16 = @intCast(std.math.clamp(point[1], std.math.minInt(i16), std.math.maxInt(i16)));
    return @as(u32, @as(u16, @bitCast(x))) | @as(u32, @as(u16, @bitCast(y))) << 16;
}

fn unpackPoint(value: u32) [2]i32 {
    return .{ @as(i16, @bitCast(@as(u16, @truncate(value)))), @as(i16, @bitCast(@as(u16, @truncate(value >> 16)))) };
}

/// Scales `value` from a span of `from` units to a span of `to` units.
fn rescale(value: i32, to: i32, from: u32) i32 {
    return @intCast(@divFloor(@as(i64, value) * to, @max(from, 1)));
}

/// Host window coordinates as a point in the guest window's client area.
/// D3D9 stretches the back buffer over the whole client area, which Legend
/// creates at the monitor size rather than the render resolution.
fn guestClientPoint(rect: Presentation, target: user32.MouseTarget, x: f32, y: f32) [2]i32 {
    const point = projectPointer(rect, x, y);
    return .{
        rescale(point[0], target.width, rect.source_width),
        rescale(point[1], target.height, rect.source_height),
    };
}

/// Host window coordinates for a guest client point; inverse of guestClientPoint.
fn hostWindowPoint(rect: Presentation, target: user32.MouseTarget, client: [2]i32) [2]f32 {
    var logical_w: c_int = 0;
    var logical_h: c_int = 0;
    _ = sdl.SDL_GetWindowSize(g_window, &logical_w, &logical_h);
    const fx = (@as(f64, @floatFromInt(client[0])) + 0.5) / @as(f64, @floatFromInt(@max(target.width, 1)));
    const fy = (@as(f64, @floatFromInt(client[1])) + 0.5) / @as(f64, @floatFromInt(@max(target.height, 1)));
    const px = @as(f64, @floatFromInt(rect.left)) + fx * @as(f64, @floatFromInt(rect.width));
    const py = @as(f64, @floatFromInt(rect.top)) + fy * @as(f64, @floatFromInt(rect.height));
    return .{
        @floatCast(px * @as(f64, @floatFromInt(logical_w)) / @as(f64, @floatFromInt(@max(width, 1)))),
        @floatCast(py * @as(f64, @floatFromInt(logical_h)) / @as(f64, @floatFromInt(@max(height, 1)))),
    };
}

fn warpJob(raw: ?*anyopaque) void {
    const client: *const [2]i32 = @ptrCast(@alignCast(raw.?));
    // Win32's screen pointer is scoped to the game window on the host.
    if (sdl.SDL_GetMouseFocus() != g_window) return;
    const rect = presentation orelse return;
    const target = user32.hostMouseTarget() orelse return;
    const point = hostWindowPoint(rect, target, client.*);
    sdl.SDL_WarpMouseInWindow(g_window, point[0], point[1]);
}

pub fn getPointer() ?[2]i32 {
    if (g_state.load(.acquire) != 1) return null;
    return unpackPoint(guest_cursor.load(.acquire));
}

pub fn setPointer(x: i32, y: i32) bool {
    if (g_state.load(.acquire) != 1) return false;
    // Legend re-sets the position it just read every frame to provoke a
    // WM_MOUSEMOVE; warping the host pointer there would undo user motion.
    if (guest_cursor.swap(packPoint(.{ x, y }), .acq_rel) == packPoint(.{ x, y })) return true;
    const target = user32.hostMouseTarget() orelse return true;
    var client: [2]i32 = .{ x - target.origin.x, y - target.origin.y };
    run(&warpJob, &client);
    return true;
}

var menu_pointer = std.atomic.Value(bool).init(false);

pub fn setMenuPointerMode(enabled: bool) void {
    menu_pointer.store(enabled, .release);
}

pub fn menuPointerMode() bool {
    return menu_pointer.load(.acquire);
}

fn dikFromScancode(scan: sdl.SDL_Scancode) u8 {
    const letters = [_]u8{
        0x1e, 0x30, 0x2e, 0x20, 0x12, 0x21, 0x22, 0x23, 0x17, 0x24, 0x25, 0x26, 0x32,
        0x31, 0x18, 0x19, 0x10, 0x13, 0x1f, 0x14, 0x16, 0x2f, 0x11, 0x2d, 0x15, 0x2c,
    };
    if (scan >= sdl.SDL_SCANCODE_A and scan <= sdl.SDL_SCANCODE_Z) return letters[scan - sdl.SDL_SCANCODE_A];
    if (scan >= sdl.SDL_SCANCODE_1 and scan <= sdl.SDL_SCANCODE_0) return @intCast(2 + scan - sdl.SDL_SCANCODE_1);
    if (scan >= sdl.SDL_SCANCODE_F1 and scan <= sdl.SDL_SCANCODE_F10) return @intCast(0x3b + scan - sdl.SDL_SCANCODE_F1);
    return switch (scan) {
        sdl.SDL_SCANCODE_ESCAPE => 0x01,
        sdl.SDL_SCANCODE_MINUS => 0x0c,
        sdl.SDL_SCANCODE_EQUALS => 0x0d,
        sdl.SDL_SCANCODE_BACKSPACE => 0x0e,
        sdl.SDL_SCANCODE_TAB => 0x0f,
        sdl.SDL_SCANCODE_LEFTBRACKET => 0x1a,
        sdl.SDL_SCANCODE_RIGHTBRACKET => 0x1b,
        sdl.SDL_SCANCODE_RETURN => 0x1c,
        sdl.SDL_SCANCODE_LCTRL => 0x1d,
        sdl.SDL_SCANCODE_SEMICOLON => 0x27,
        sdl.SDL_SCANCODE_APOSTROPHE => 0x28,
        sdl.SDL_SCANCODE_GRAVE => 0x29,
        sdl.SDL_SCANCODE_LSHIFT => 0x2a,
        sdl.SDL_SCANCODE_BACKSLASH, sdl.SDL_SCANCODE_NONUSHASH => 0x2b,
        sdl.SDL_SCANCODE_COMMA => 0x33,
        sdl.SDL_SCANCODE_PERIOD => 0x34,
        sdl.SDL_SCANCODE_SLASH => 0x35,
        sdl.SDL_SCANCODE_RSHIFT => 0x36,
        sdl.SDL_SCANCODE_KP_MULTIPLY => 0x37,
        sdl.SDL_SCANCODE_LALT => 0x38,
        sdl.SDL_SCANCODE_SPACE => 0x39,
        sdl.SDL_SCANCODE_CAPSLOCK => 0x3a,
        sdl.SDL_SCANCODE_NUMLOCKCLEAR => 0x45,
        sdl.SDL_SCANCODE_SCROLLLOCK => 0x46,
        sdl.SDL_SCANCODE_KP_7 => 0x47,
        sdl.SDL_SCANCODE_KP_8 => 0x48,
        sdl.SDL_SCANCODE_KP_9 => 0x49,
        sdl.SDL_SCANCODE_KP_MINUS => 0x4a,
        sdl.SDL_SCANCODE_KP_4 => 0x4b,
        sdl.SDL_SCANCODE_KP_5 => 0x4c,
        sdl.SDL_SCANCODE_KP_6 => 0x4d,
        sdl.SDL_SCANCODE_KP_PLUS => 0x4e,
        sdl.SDL_SCANCODE_KP_1 => 0x4f,
        sdl.SDL_SCANCODE_KP_2 => 0x50,
        sdl.SDL_SCANCODE_KP_3 => 0x51,
        sdl.SDL_SCANCODE_KP_0 => 0x52,
        sdl.SDL_SCANCODE_KP_PERIOD => 0x53,
        sdl.SDL_SCANCODE_NONUSBACKSLASH => 0x56,
        sdl.SDL_SCANCODE_F11 => 0x57,
        sdl.SDL_SCANCODE_F12 => 0x58,
        sdl.SDL_SCANCODE_KP_ENTER => 0x9c,
        sdl.SDL_SCANCODE_RCTRL => 0x9d,
        sdl.SDL_SCANCODE_KP_DIVIDE => 0xb5,
        sdl.SDL_SCANCODE_PRINTSCREEN => 0xb7,
        sdl.SDL_SCANCODE_RALT => 0xb8,
        sdl.SDL_SCANCODE_PAUSE => 0xc5,
        sdl.SDL_SCANCODE_HOME => 0xc7,
        sdl.SDL_SCANCODE_UP => 0xc8,
        sdl.SDL_SCANCODE_PAGEUP => 0xc9,
        sdl.SDL_SCANCODE_LEFT => 0xcb,
        sdl.SDL_SCANCODE_RIGHT => 0xcd,
        sdl.SDL_SCANCODE_END => 0xcf,
        sdl.SDL_SCANCODE_DOWN => 0xd0,
        sdl.SDL_SCANCODE_PAGEDOWN => 0xd1,
        sdl.SDL_SCANCODE_INSERT => 0xd2,
        sdl.SDL_SCANCODE_DELETE => 0xd3,
        sdl.SDL_SCANCODE_LGUI => 0xdb,
        sdl.SDL_SCANCODE_RGUI => 0xdc,
        sdl.SDL_SCANCODE_APPLICATION => 0xdd,
        else => 0,
    };
}

fn projectPointer(rect: Presentation, x: f32, y: f32) [2]i32 {
    var logical_w: c_int = 0;
    var logical_h: c_int = 0;
    _ = sdl.SDL_GetWindowSize(g_window, &logical_w, &logical_h);
    const scale_x = @as(f64, @floatFromInt(width)) / @as(f64, @floatFromInt(@max(logical_w, 1)));
    const scale_y = @as(f64, @floatFromInt(height)) / @as(f64, @floatFromInt(@max(logical_h, 1)));
    return rect.project(@intFromFloat(@floor(x * scale_x)), @intFromFloat(@floor(y * scale_y)));
}

var mouse_buttons: sdl.SDL_MouseButtonFlags = 0;
var relative_remainder: [2]f32 = .{ 0, 0 };
var wheel_remainder: [2]f32 = .{ 0, 0 };
var held_vk: [sdl.SDL_SCANCODE_COUNT]u8 = @splat(0);

fn pointerKeyFlags() usize {
    const mod = sdl.SDL_GetModState();
    const masks = [_]sdl.SDL_MouseButtonFlags{
        sdl.SDL_BUTTON_LMASK,  sdl.SDL_BUTTON_RMASK,  0, 0, sdl.SDL_BUTTON_MMASK,
        sdl.SDL_BUTTON_X1MASK, sdl.SDL_BUTTON_X2MASK,
    };
    var flags: usize = 0;
    for (masks, 0..) |mask, index| {
        if (mouse_buttons & mask != 0) flags |= @as(usize, 1) << @intCast(index);
    }
    if (mod & sdl.SDL_KMOD_SHIFT != 0) flags |= 0x04;
    if (mod & sdl.SDL_KMOD_CTRL != 0) flags |= 0x08;
    return flags;
}

/// Win32 mouse message in guest client coordinates; Legend's window
/// procedure drives its menu cursor from these. The menu hook overlay
/// draws in back-buffer pixels and gets those coordinates instead.
fn guestMouse(message: u32, detail: u16, x: f32, y: f32) void {
    const rect = presentation orelse return;
    const target = user32.hostMouseTarget() orelse return;
    const point = guestClientPoint(rect, target, x, y);
    if (message == 0x0200)
        guest_cursor.store(packPoint(.{ point[0] + target.origin.x, point[1] + target.origin.y }), .release);
    const posted = if (menuPointerMode()) projectPointer(rect, x, y) else point;
    user32.hostMouse(message, pointerKeyFlags(), detail, posted[0], posted[1]);
}

fn keyboard(ev: sdl.SDL_KeyboardEvent) void {
    if (ev.scancode >= held_vk.len) return;
    const dik = dikFromScancode(ev.scancode);
    if (!ev.repeat) input.keyEvent(dik, ev.down);
    const previous_vk = held_vk[ev.scancode];
    const vk = if (ev.down and previous_vk == 0)
        vkFromKeycode(sdl.SDL_GetKeyFromScancode(ev.scancode, sdl.SDL_KMOD_NONE, false))
    else
        previous_vk;
    held_vk[ev.scancode] = if (ev.down) vk else 0;
    const typed = sdl.SDL_GetKeyFromScancode(ev.scancode, ev.mod, false);
    const ch: u8 = if (ev.down and typed <= 0xff) @intCast(typed) else 0;
    user32.hostKey(vk, dik & 0x7f, dik >= 0x80, ev.down, ch);
}

fn lostFocus() void {
    input.focus(false);
    for (&held_vk, 0..) |*vk, scan| {
        if (vk.* == 0) continue;
        const dik = dikFromScancode(@intCast(scan));
        user32.hostKey(vk.*, dik & 0x7f, dik >= 0x80, false, 0);
        vk.* = 0;
    }
    mouse_buttons = 0;
    relative_remainder = .{ 0, 0 };
    wheel_remainder = .{ 0, 0 };
}

fn mouseButton(ev: sdl.SDL_MouseButtonEvent) void {
    const button: u3, const message: u32, const extra: u16 = switch (ev.button) {
        sdl.SDL_BUTTON_LEFT => .{ 0, 0x0201, 0 },
        sdl.SDL_BUTTON_RIGHT => .{ 1, 0x0204, 0 },
        sdl.SDL_BUTTON_MIDDLE => .{ 2, 0x0207, 0 },
        sdl.SDL_BUTTON_X1 => .{ 3, 0x020b, 1 },
        sdl.SDL_BUTTON_X2 => .{ 4, 0x020b, 2 },
        else => return,
    };
    const mask = @as(sdl.SDL_MouseButtonFlags, 1) << @intCast(ev.button - 1);
    if (ev.down) mouse_buttons |= mask else mouse_buttons &= ~mask;
    input.mouseButton(button, ev.down);
    guestMouse(message + @intFromBool(!ev.down), extra, ev.x, ev.y);
}

fn accumulate(delta: f32, remainder: *f32) i32 {
    const total = remainder.* + delta;
    const whole = @trunc(total);
    remainder.* = total - whole;
    return @intFromFloat(whole);
}

fn wheelDetail(delta: i32) u16 {
    const value: i16 = @intCast(std.math.clamp(delta, std.math.minInt(i16), std.math.maxInt(i16)));
    return @bitCast(value);
}

fn mouseWheel(ev: sdl.SDL_MouseWheelEvent) void {
    const sign: f32 = if (ev.direction == sdl.SDL_MOUSEWHEEL_FLIPPED) -1 else 1;
    const vertical = accumulate(ev.y * sign * 120, &wheel_remainder[1]);
    const horizontal = accumulate(ev.x * sign * 120, &wheel_remainder[0]);
    if (vertical != 0) {
        input.mouseWheel(vertical);
        guestMouse(0x020a, wheelDetail(vertical), ev.mouse_x, ev.mouse_y);
    }
    if (horizontal != 0)
        guestMouse(0x020e, wheelDetail(horizontal), ev.mouse_x, ev.mouse_y);
}

fn pumpInput() void {
    if (g_window == null) return;
    var event: sdl.SDL_Event = undefined;
    while (sdl.SDL_PollEvent(&event)) {
        switch (event.type) {
            sdl.SDL_EVENT_KEY_DOWN, sdl.SDL_EVENT_KEY_UP => keyboard(event.key),
            sdl.SDL_EVENT_MOUSE_BUTTON_DOWN, sdl.SDL_EVENT_MOUSE_BUTTON_UP => mouseButton(event.button),
            sdl.SDL_EVENT_MOUSE_WHEEL => mouseWheel(event.wheel),
            sdl.SDL_EVENT_MOUSE_MOTION => {
                const ev = event.motion;
                guestMouse(0x0200, 0, ev.x, ev.y);
                const dx = accumulate(ev.xrel, &relative_remainder[0]);
                const dy = accumulate(ev.yrel, &relative_remainder[1]);
                input.mouseMove(dx, dy);
            },
            sdl.SDL_EVENT_WINDOW_MOUSE_LEAVE => user32.hostMouseLeave(),
            sdl.SDL_EVENT_WINDOW_FOCUS_GAINED => input.focus(true),
            sdl.SDL_EVENT_WINDOW_FOCUS_LOST => lostFocus(),
            sdl.SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED => refreshDrawableSize(),
            sdl.SDL_EVENT_WINDOW_CLOSE_REQUESTED => user32.hostClose(),
            else => {},
        }
    }
    autoKeys();
}

// ---- scripted key presses ---------------------------------------------------

/// One `TIME:KEY[:COUNT:INTERVAL]` item of WINS_AUTOKEYS.
const AutoKey = struct {
    scancode: sdl.SDL_Scancode,
    next_ns: u64,
    interval_ns: u64,
    remaining: u32,
    release_ns: u64 = 0,
};
var auto_keys: [32]AutoKey = undefined;
var auto_key_count: usize = 0;
/// 0 unparsed, 1 active, 2 nothing to do.
var auto_state: u8 = 0;
var auto_start_ns: u64 = 0;
const auto_hold_ns: u64 = 100 * std.time.ns_per_ms;

fn monotonicNs() u64 {
    var ts: linux.timespec = undefined;
    _ = linux.clock_gettime(.MONOTONIC, &ts);
    return @as(u64, @intCast(ts.sec)) * std.time.ns_per_s + @as(u64, @intCast(ts.nsec));
}

fn secondsNs(text: []const u8) ?u64 {
    const v = std.fmt.parseFloat(f64, text) catch return null;
    if (!(v >= 0) or v > 1e6) return null;
    return @intFromFloat(v * std.time.ns_per_s);
}

/// WINS_AUTOKEYS presses keys on a schedule, for benchmarks and captures
/// without a keyboard (the offscreen video driver, Xvfb). Items are separated
/// by commas: `TIME:KEY` presses KEY TIME seconds after the window opened,
/// `TIME:KEY:COUNT:INTERVAL` repeats it COUNT times INTERVAL seconds apart.
/// KEY is an SDL scancode name such as Return, Escape, Space or Up. Each
/// press lasts 100 ms. Example: `90:Return:8:12`.
fn parseAutoKeys(spec: []const u8) void {
    var items = std.mem.tokenizeAny(u8, spec, ", ");
    while (items.next()) |item| {
        var fields = std.mem.splitScalar(u8, item, ':');
        const time = fields.next() orelse continue;
        const key = fields.next() orelse "";
        const count_text = fields.next();
        const interval_text = fields.next();
        var name: [64:0]u8 = @splat(0);
        if (key.len == 0 or key.len >= name.len) {
            std.debug.print("[WINS:GL] WINS_AUTOKEYS: ignoring \"{s}\": expected TIME:KEY[:COUNT:INTERVAL]\n", .{item});
            continue;
        }
        @memcpy(name[0..key.len], key);
        const scancode = sdl.SDL_GetScancodeFromName(&name);
        const at = secondsNs(time);
        const count = if (count_text) |c| std.fmt.parseInt(u32, c, 10) catch 0 else 1;
        const interval = if (interval_text) |t| secondsNs(t) else @as(?u64, 0);
        if (scancode == sdl.SDL_SCANCODE_UNKNOWN or at == null or count == 0 or interval == null or (count > 1 and interval.? < 2 * auto_hold_ns)) {
            std.debug.print("[WINS:GL] WINS_AUTOKEYS: ignoring \"{s}\": expected TIME:KEY[:COUNT:INTERVAL] with an SDL key name and an interval of at least 0.2 s\n", .{item});
            continue;
        }
        if (auto_key_count == auto_keys.len) {
            std.debug.print("[WINS:GL] WINS_AUTOKEYS: only the first {d} items are used\n", .{auto_keys.len});
            break;
        }
        auto_keys[auto_key_count] = .{ .scancode = scancode, .next_ns = at.?, .interval_ns = interval.?, .remaining = count };
        auto_key_count += 1;
    }
}

fn autoKeyEvent(scancode: sdl.SDL_Scancode, down: bool) void {
    var ev: sdl.SDL_KeyboardEvent = std.mem.zeroes(sdl.SDL_KeyboardEvent);
    ev.scancode = scancode;
    ev.key = sdl.SDL_GetKeyFromScancode(scancode, sdl.SDL_KMOD_NONE, false);
    ev.down = down;
    keyboard(ev);
}

fn autoKeys() void {
    if (auto_state == 2) return;
    const now = monotonicNs();
    if (auto_state == 0) {
        auto_state = 2;
        const spec = getenv("WINS_AUTOKEYS") orelse return;
        parseAutoKeys(std.mem.span(spec));
        if (auto_key_count == 0) return;
        auto_state = 1;
        auto_start_ns = now;
        std.debug.print("[WINS:GL] WINS_AUTOKEYS: {d} scheduled key item(s)\n", .{auto_key_count});
    }
    const t = now - auto_start_ns;
    var active = false;
    for (auto_keys[0..auto_key_count]) |*k| {
        if (k.release_ns != 0 and t >= k.release_ns) {
            autoKeyEvent(k.scancode, false);
            k.release_ns = 0;
        }
        if (k.remaining != 0 and k.release_ns == 0 and t >= k.next_ns) {
            std.debug.print("[WINS:GL] autokey {s} at {d:.1} s\n", .{ sdl.SDL_GetScancodeName(k.scancode), @as(f64, @floatFromInt(t)) / std.time.ns_per_s });
            autoKeyEvent(k.scancode, true);
            k.release_ns = t + auto_hold_ns;
            k.remaining -= 1;
            k.next_ns += k.interval_ns;
        }
        if (k.remaining != 0 or k.release_ns != 0) active = true;
    }
    if (!active) auto_state = 2;
}
