# Performance

Status on 2026-11-29. Legend is a 2006 game running its own x86 code at
native speed, so it should easily reach the display rate. Any slowdown
comes from the WINS layer, mostly the Direct3D 9 to OpenGL translator.
Sound stutters in busy scenes, which points to long frames.

## Measuring

`WINS_D3D9_PROF=1` prints `[WINS:D3D9:prof]` lines every 120 frames
(see [native-startup.md](native-startup.md)). They split render-thread
time into state, uniforms, attributes, textures, draw calls, clears,
presentation, copies and queries, and report the guest's draw handoff.

`SDL_VIDEO_DRIVER=offscreen` renders on the real GPU through EGL
without opening a window:

```sh
SDL_VIDEO_DRIVER=offscreen WINS_AUDIO=0 WINS_D3D9_PROF=1 \
  WINS_D3D9_CAPTURE=500:/tmp/f:500 nix run 2>prof.log
```

The log names the renderer, for example `AMD Radeon RX 6700 (radeonsi…)`.
The offscreen driver has no input, so this run stays in the intro
(12 draws per frame, about 5,000 FPS). The menu and gameplay need key
presses. Under Xvfb, `xdotool key Return` reaches them, but Xvfb only
offers llvmpipe, which hides the GPU cost. An automatic input script
for the offscreen driver, such as `WINS_AUTOKEYS=90:Return:12:8`,
would allow repeatable GPU benchmarks of gameplay.

## What is known

| Scene | Renderer | Draws/frame | FPS | Notes |
| --- | --- | --- | --- | --- |
| Intro | RX 6700, offscreen | 12 | ~5,000 | 0.06 ms per draw job |
| Menu, before the affinity fix | RX 6700 | 2,457 | 2.8 | 0.26 ms presenting; most time unattributed |
| Menu, after the affinity fix | llvmpipe | ~2,460 | 6 | 8 ms handoff, 99 ms copies |

The affinity fix stopped the render thread from sharing CPU 0 with
the guest. Before it, both threads spun on one core for each of the
~2,500 synchronous draws. Gameplay on the GPU has not been measured
since.

## Likely costs, in order

1. **One synchronous round trip per draw.** `wins_gl.run` hands each
   job to the render thread and waits for it. At 2,500 draws a frame,
   even 5 µs per round trip costs 12 ms. Replace this with a command
   queue that the guest fills and the render thread drains. Only calls
   that return data (`Lock` of render targets, `GetRenderTargetData`,
   queries, `Present`) need to wait. Draw parameters, constants and
   user-pointer vertex data (`DrawPrimitiveUP`) have to be copied into
   the queue. This is also the basis for rendering both VR eyes from one
   recorded frame (see [vr.md](vr.md)).
2. **Redundant GL state.** Each draw job sets state, uniforms and
   vertex attributes. Caching the last values on the render thread
   avoids most GL calls. Each draw uploads every constant its shaders
   use (`glUniform4fv` in `wins_d3d9_gl.zig`), even when unchanged.
   Track a per-program generation and upload only on change.
3. **Copies.** `StretchRect` reads pixels back to the CPU only when
   the destination is neither a render target nor the back buffer.
   Check with a trace which surfaces take that path in the menu, since
   llvmpipe reported 99 ms of copies there.
4. **Dynamic buffers.** `Lock` with `D3DLOCK_DISCARD` and
   `NOOVERWRITE` should map orphaned or persistent buffers instead of
   re-uploading whole buffers.
5. **Audio.** Check the DirectSound buffer size and whether the mixer
   runs on the guest thread. If it does, long frames starve it.

## Keep WINS or extract

The port uses a small part of WINS: the i386 PE loader, the Win32 calls
Legend imports, D3D9 on OpenGL, DirectInput, XInput and DirectSound.
About 34 patches keep that part working for Legend. Extracting only
those parts into a self-contained project would end the patch series
and allow the D3D9 layer to be restructured freely, for example around
a command queue. The cost is losing upstream WINS fixes. Rewriting in
C would gain little: the Zig code already works, and the hard work is
in the Win32 and D3D9 behaviour, not the language. A reasonable time to
extract is when the command-queue rewrite starts, because that touches
most of the D3D9 code anyway.
