# Stereo 3D and VR

Started 2026-11-29. The target is a modified ALVR, which runs OpenXR
and SteamVR games. The first step renders the game in stereo on a flat
screen, so that depth can be checked from screenshots without a headset.

## Run in stereo

```sh
WINS_STEREO=cross nix run .#legend
```

The window becomes twice as wide and shows both eyes side by side.
`WINS_STEREO=parallel` (or `1`) puts the left eye on the left, for
parallel viewing and side-by-side displays. `cross` swaps the halves for
cross-eyed viewing. The pointer maps over the left half.

| Variable | Default | Meaning |
| --- | --- | --- |
| `WINS_STEREO` | off | `parallel`, `cross`, or `1` (parallel) |
| `WINS_STEREO_SEPARATION` | `0.03` | Half the disparity at infinite depth, in normalized device units (2 is the image width) |
| `WINS_STEREO_CONVERGENCE` | `1500` | View depth of the screen plane, in game units |

At 800×600 the defaults give 24 px of uncrossed disparity at infinity.
In the Bolivia opening, the ledge in front of Lara measured 2 px, Lara
4 px, nearby foliage 10 px and the far rock wall 16 px. Everything sat
behind the screen plane. With a convergence of 150, which is closer
than the third-person camera ever gets, everything measured 18–19 px
and looked flat. Look for `[WINS:D3D9] stereo` in the log.

`WINS_D3D9_CAPTURE=<frame>:<path>[:<period>]` writes the side-by-side
image as `<path>-<frame>.ppm`, for swap-chain presents too. The log
lists the frames as `capture:` lines.

## Run in a headset

```sh
nix run .#legend -- --vr                      # stereo virtual screen
WINS_STEREO=0 nix run .#legend -- --vr        # mono virtual screen
nix run .#legend -- --vr-head-tracking --fov 85
```

For immersive third-person play:

```sh
nix run .#legend -- --vr-immersive
```

Legend keeps its third-person camera and controls. The headset's
rotation and position are applied relative to that camera, and the eye
separation comes from OpenXR. During gameplay each eye fills its own
projection. The virtual screen handles videos and menus that do not
provide a tracked game camera.

The game back buffers use the headset's recommended per-eye dimensions
within the game's supported resolution range. Use `--resolution` to
choose a lower internal size if needed. The OpenXR swapchains still use
the runtime's recommendation. The desktop mirror starts at up to
960×540 and can be resized independently of the headset. The game renders a symmetric frustum wide
enough for both eyes, and the projection shader maps it into each eye's
asymmetric FOV using Legend's native viewport calibration. The game
camera samples the headset pose for the frame being submitted. Fast
head motion can expose the source image's edge.

The HUD gets a layer of its own (Legend only). The game lays out its 2D
interface for 4:3 and stretches it over the whole image, so in the
headset it would be too narrow and cut off at the lens edges. Immersive
mode shows the layer as a 4:3 panel that follows the head, 0.5 times
the height of the game image (`WINS_XR_HUD_SCALE`, or **HUD size** in
the debug menu). The cutscene
letterbox bars are not drawn. Screen fades and the markers drawn at
points in the world (lock-on, caution, ledge-grab hand) stay in the game
image. Menus and the pause menu are on the HUD panel too. The desktop
mirror shows the layer over the full image, as the game drew it.

Immersive mode reports the headset render size to Legend's graphics
adapter. Both windowed and fullscreen game settings use that size.
Immersive mode copies the desktop graphics preferences on first use
and saves its settings separately.

Immersive mode defaults to FXAA and a level game camera. FXAA runs in
the headset projection pass, independent of Legend's multisample
setting. Horizon lock removes authored pitch and roll at the input to
Legend's camera builder. It preserves yaw, position and the native
viewport scales. Headset pitch and roll still apply. The first valid
pose is stored as captured. While the lock is on, the reference
orientation is that pose's yaw about OpenXR's up axis, so a capture
taken while the headset was pitched stays level as you look around.
Set `WINS_XR_ANTIALIAS=0` or `WINS_XR_HORIZON_LOCK=0` to disable either.

To change those settings while playing, launch the debug menu build:

```sh
nix run .#legend-with-menu-hook -- --vr-immersive
```

Hold both bumpers and press View/Back to open the menu. While it is
open, the game and menu appear together on a virtual screen in front
of you. Its text scales with the render size. Use the D-pad to select
a control and A to activate it. Press
B or choose **Close menu** to return to immersion. F8 and the mouse
also work. The controls apply for the current run.

`WINS_XR_GAME_UNITS_PER_METER` sets the scale of positional movement
and stereo eye separation in game units. It defaults to 512 and can
also be adjusted with **World scale** in the menu.

VR overrides Legend's Widescreen option because its projection already
uses the headset's field of view. Desktop launches use the saved option.

Start SteamVR (with ALVR) first. In `--vr` the game appears on a flat virtual
screen 3 m wide, 2.5 m in front of where the headset was when the session
started. Each headset eye gets its own game image. The desktop mirror
shows the images side by side, and `WINS_STEREO=cross` swaps their order
in the mirror. Both images come from the same game frame.

Use `--vr-head-tracking` to steer the game camera with headset yaw,
pitch and roll. The first valid headset pose sets the neutral orientation.
The game still appears on a virtual screen, and movement inputs still
control its third-person camera. Leaning changes your view of the
virtual screen. Game-camera translation is a separate step.

`--fov` sets Legend's reference horizontal camera FOV in degrees
(35–120) and also works on the desktop. Without it, Legend uses its
authored camera settings. The headset's optical FOV comes from OpenXR.

| Variable | Default | Meaning |
| --- | --- | --- |
| `WINS_XR` | off | `1` shows the game in the headset |
| `WINS_XR_SCREEN_WIDTH` | `3.0` | Width of the virtual screen, in meters |
| `WINS_XR_SCREEN_DISTANCE` | `2.5` | Distance of the virtual screen, in meters |
| `WINS_XR_HUD_SCALE` | `0.5` | Height of the immersive HUD panel relative to the game image |
| `WINS_XR_STATS` | `1` | `0` hides the per-second frame timings |
| `XR_RUNTIME_JSON` | see below | OpenXR runtime manifest, which must be 32-bit |

`winrun32` is a 32-bit process, so it can only load a 32-bit OpenXR
runtime. SteamVR ships one: `bin/vrclient.so` is i386 and exports
`xrNegotiateLoaderRuntimeInterface`, and `steamxr_linux32.json` points
to it. The OpenXR loader looks for `active_runtime.i686.json` first.
`active_runtime.json` and an `XR_RUNTIME_JSON` that names it both
point at `bin/linux64/vrclient.so`, which this process cannot load.
When that manifest sits next to `steamxr_linux32.json`, the launcher
sets `XR_RUNTIME_JSON` to the 32-bit file itself. The library path in
that file is relative, so the symlink in the config directory is not
enough.

`vrclient.so` links `libuuid.so.1` and looks for `libvulkan.so.1` by
name. NixOS has no 32-bit copy of either on the default search path.
Without libuuid the loader skips the manifest (`-51`); without the
Vulkan loader `xrCreateInstance` fails with `-2`. winrun32 has both in
its RUNPATH and loads them before it creates the instance, since a
loaded library is found by its name (the FA-18 Interceptor port does
the same). SteamVR's own log for the session is the place to look when
the runtime refuses something.

The runtime takes the OpenGL context through GLX
(`XR_KHR_opengl_enable` on Xlib), so `WINS_XR` makes SDL use its X11
driver unless `SDL_VIDEO_DRIVER` says otherwise. On Wayland this runs
under XWayland. If OpenXR cannot start, the log says why
(`[WINS:XR] ...`) and the game runs in the window only.

vrclient runs its GL work in the game's context and checks
`glGetError` after its own calls. The game's renderer leaves errors
pending (a `GL_INVALID_ENUM` on most frames), and vrclient took them as
its own failures: `SXR_GL_CHECK: error:0x500 ... glGenTextures` in
`xrclient_winrun32.txt`, followed by a swapchain image that was never
created and a rejected sRGB format. The session then leaked about six
GPU buffer mappings (`/dev/dri`) per frame until the 32-bit address
space ran out and RADV crashed, and vrcompositor counted nearly every
present as "Timed out". `clearGlErrors` drains the pending errors
before each OpenXR call that can touch GL.

The OpenXR projection layer contains the game screen and its dark
surroundings. Each eye uses a swapchain at the runtime's recommended
resolution, with the eye pose and field of view sampled for that frame.
When the runtime supports `XR_EXT_view_configuration_views_change`
(SteamVR does), a render-scale change asks Legend to resize the image
it presents. The projection swapchains stay at the size created when
the session started, and the projection pass samples the new image
into them. Replacing those swapchains on SteamVR breaks the picture:
the frame rate collapses and the runtime can end the session.
The same resize is what `WINS_D3D9_RESIZE` drives on the desktop (see
`docs/native-startup.md`). The slider has to hold one size for 12
presents before the game image follows it, so a drag does not rebuild
every render target on each step.

The headset and the desktop mirror show the same 8-bit image. That
image is already display-referred. The session uses an sRGB swapchain
(`GL_SRGB8_ALPHA8`, else `GL_SRGB8`). The projection draw leaves `GL_FRAMEBUFFER_SRGB` off. The shader
writes the display byte, and encoding it again makes every ramp
setting brighter than the same bytes in the window. Legend's
brightness and contrast call `SetGammaRamp`. The ramp is a lookup on
both outputs and is not written back into the game image. The lookup
is skipped while the ramp is Direct3D's identity, `i * 257`.
Legend builds the table as
`(i * (brightness + 0.5) + contrast * 40) * 256`, with the sliders
divided by 100. The slope is 1 at brightness 50 and contrast 0.
Brightness 0 is half slope, and contrast lifts the black level by
`contrast * 40` codes.
SteamVR has reported a square size from that event when the size at
session start was not square; the height is rebuilt from that startup
aspect before the game image is asked to change.
The log says `live projection resolution enabled` when the extension
is available, and `game image WxH -> WxH` when a resize is requested.

Each present waits for the headset's next frame (`xrWaitFrame`), which
paces the game to the headset's refresh rate. While the game presents
nothing, for example on loading screens, the headset gets no frames and
the runtime may show its own loading view.

## How it works

The WINS D3D9 translator executes each draw for both eyes before
returning to the game. It uses separate back buffers, depth/stencil
buffers and GPU render targets, and shares the input meshes and ordinary
textures. A present submits both views from the same game frame.

Each vertex shader ends by moving the clip-space position, as NVIDIA
3D Vision did:

```glsl
gl_Position.x += eye * separation * w * (1 - convergence / depth)
```

For a perspective projection `w` is the view depth, which makes this
`eye * separation * (w - convergence)`. These draws stay on the screen
plane:

- draws without a depth test (HUD, menus, full-screen passes)
- vertices with `w == 1` (orthographic passes)
- pretransformed (`XYZRHW`) vertices
- draws into targets that are not the presented image or an
  integer 1/2, 1/4, 1/8 or 1/16 copy of it, such as the fixed
  256, 512 and 1024 shadow maps. Aspect ratio is not enough:
  those maps are square, and so is a headset eye
- vertices on the near plane

Legend transforms some geometry into view space on the CPU and draws it
with only the projection matrix in `c0`–`c3`. This includes characters,
the cutscene letterbox bars and some overlays. The bars and overlays
lie on the near plane, at a depth of 16, where any shift would be large.
The translator recognizes the bare projection, with
`c3 = (0, 0, 1, 0)` and no rotation. It takes the depth mapping
`z = A·depth − B` from it. The shader recovers the depth from `z / w`,
which also works for positions scaled by the CPU.

In immersive mode, hooks in Legend's `BasicDrawable::Draw` sort the 2D
drawables, using addresses and rules from Rototrobot's
[Tomb Raider Legend VR mod](https://github.com/RototRobot/Tomb-Raider-Legend-VR-Port)
(`src/wins_tr7_hud.zig`). Draws of a `HUDDrawable` go into the HUD
layer, an RGBA texture the size of the presented image, drawn once for
both eyes. Blending into it keeps the colour premultiplied by coverage,
so the projection shader composites it with `hud + scene * (1 - alpha)`.
These stay in the game image: `SimpleDrawable`s, world markers (their
texture pages, and the pages in the world-sprite table at `0x011186AC`),
and the fades from `GAMELOOP_HandleScreenWipes`. Those fades go into
whatever 2D batch is open, so each of their `DrawQuads2D` calls gets a
batch of its own, which is remembered for that frame.

Legend draws part of the scene into a 400×300 target and composites it,
so scaled copies of the scene get the same clip-space shift. Glow and
other effects that read back a previous frame use each eye's own
render targets. That previous frame was drawn for the previous head
pose. Scenes that blend it over the current image, such as parts of
Bolivia, show a faint copy lagging the head by a frame or two. The
copy is already in the game image that the desktop mirror shows.

## Plan

1. **OpenXR session.** The game submits a virtual screen in the
   headset's projection layer.
2. **Stereo from one game frame.** Both eyes render from the same
   guest state. The virtual screen uses the fixed stereo settings
   above. Immersive mode uses the headset's eye separation.
3. **Head tracking.** The opt-in game camera uses headset rotation
   before Legend builds its culling frustum. Immersive mode also
   applies positional head motion and fills the headset projection.
4. **Controllers.** Map OpenXR controller input to the XInput device
   that WINS already emulates.

Gameplay in the headset first ran below 1 FPS while the menu ran at
75 FPS. The same save ran at 6–10 FPS on the desktop: draws re-uploaded
108 MiB of vertex data per frame (see
[performance.md](performance.md)). With that fixed it runs at ~475 FPS
headless; the headset still needs a new test.

Frame rate is the main risk. Busy menu scenes with about 2,400 draws per
frame ran at 6 FPS (see [native-startup.md](native-startup.md)). VR needs
a steady 72–90 FPS for two eyes, so draw submission must get much
faster first.
