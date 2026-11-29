# Stereo 3D and VR

Started 2026-11-29. The target is a modified ALVR, which runs OpenXR
and SteamVR games. The first step renders the game in stereo on a flat
screen, so that depth can be checked from screenshots without a headset.

## Run in stereo

```sh
WINS_STEREO=cross nix run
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

## How it works

`native/wins-stereo.patch` implements alternate-frame stereo in the WINS
D3D9 translator. It renders two frames for the left eye, then two for
the right, and keeps the latest image of each eye for presentation.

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
- draws into targets whose aspect ratio differs from the presented
  image, such as shadow maps and reflections
- vertices on the near plane

Legend transforms some geometry into view space on the CPU and draws it
with only the projection matrix in `c0`–`c3`. This includes characters,
the cutscene letterbox bars and some overlays. The bars and overlays
lie on the near plane, at a depth of 16, where any shift would be large.
The translator recognizes the bare projection, with
`c3 = (0, 0, 1, 0)` and no rotation. It takes the depth mapping
`z = A·depth − B` from it. The shader recovers the depth from `z / w`,
which also works for positions scaled by the CPU.

Legend draws part of the scene into a 400×300 target and composites it,
so scaled copies of the scene get the same clip-space shift. Its glow
blends each frame with the previous frame's glow through two 400×300
targets that it swaps every frame. With one copy per target and one
frame per eye, each eye fed on the other eye's glow. That showed a
translucent second Lara at the other eye's position. Each eye therefore
renders into its own copy of every screen-shaped render target. Each
eye also gets two frames in a row, so the swap completes a cycle within
one eye. A copy an eye never rendered into reads the other eye's copy.

The two eyes are two frames apart, so moving objects show a small
vertical or depth error. Real VR needs both eyes rendered from the same
frame, as described in stage 2 below.

## Plan

1. **OpenXR session.** Create an OpenXR instance on the WINS render
   thread with `XR_KHR_opengl_enable`, using the existing GLX context.
   ALVR runs through SteamVR's OpenXR runtime. Submit the presented
   image to a quad layer first, as a large virtual screen. This tests
   the session, swapchains and frame timing without touching the game.
2. **Stereo from one game frame.** Record the draw stream of a frame
   and replay it once per eye, instead of alternating frames. The
   replay reuses the per-eye render targets above. Each eye's offset
   comes from the OpenXR view poses instead of the fixed separation.
3. **Head tracking.** Apply the head pose to the game camera. The menu
   hook already locates the camera (`CAMERA_GetCamera`, `wcTransform`,
   `projDistance`). Rotating the view in the translator only would
   leave the game culling geometry for the old view direction.
4. **Controllers.** Map OpenXR controller input to the XInput device
   that WINS already emulates.

Frame rate is the main risk. Busy menu scenes with about 2,400 draws per
frame ran at 6 FPS (see [native-startup.md](native-startup.md)). VR needs
a steady 72–90 FPS for two eyes, so draw submission must get much
faster first.
