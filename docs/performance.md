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
  WINS_AUTOKEYS=20:Return:8:6 \
  WINS_D3D9_CAPTURE=1000:/tmp/f:1000 nix run 2>prof.log
```

The log names the renderer, for example `AMD Radeon RX 6700 (radeonsi…)`.
`WINS_AUTOKEYS` (`native/wins-autokeys.patch`) presses keys on a
schedule, since the offscreen driver has no keyboard. Items are
separated by commas. `TIME:KEY` presses KEY TIME seconds after the
window opened, and `TIME:KEY:COUNT:INTERVAL` repeats it. KEY is an SDL
scancode name such as `Return`, `Escape`, `Space` or `Up`. The log shows
each press as `autokey`. With a save in the Bolivia opening, eight
presses of Return from 20 s reach Lara standing by the waterfall after
about a minute. Without that save, the presses may land elsewhere in the
menus. Check the captures.

## What is known

| Scene | Renderer | Draws/frame | FPS | Notes |
| --- | --- | --- | --- | --- |
| Intro | RX 6700, offscreen | 12 | ~5,000 | 0.06 ms per draw job |
| Bolivia, by the waterfall | RX 6700, offscreen | ~1,595 | 26 | 38 ms frame: 17 ms draw jobs (12 ms in GL draw calls), 14 ms draw handoff |
| Bolivia, buffer objects | RX 6700, offscreen | ~1,600 | 69 | Quiet machine. 14 ms frame: 8 ms draw jobs (1.5 ms in GL draw calls, 2.3 ms attributes and uploads), 1.9 ms draw handoff |
| Menu, before the affinity fix | RX 6700 | 2,457 | 2.8 | 0.26 ms presenting; most time unattributed |
| Menu, after the affinity fix | llvmpipe | ~2,460 | 6 | 8 ms handoff, 99 ms copies |

The affinity fix stopped the render thread from sharing CPU 0 with
the guest. Before it, both threads spun on one core for each of the
~2,500 synchronous draws.

In the first Bolivia sample the GL draw calls alone took 7.5 µs each.
Every draw passed its vertices and indices as client-side arrays, so
the driver copied them on every call. `native/wins-d3d9-buffer-objects.patch`
mirrors each vertex and index buffer in a GL buffer object. `Lock`
records the written byte range, and a draw uploads only the dirty
bytes it reads. Many locks cover the whole buffer while the game writes
a few vertices, so uploading the whole range made the intro 20 times
slower. A `D3DLOCK_DISCARD` lock orphans the GL buffer.
`Draw*PrimitiveUP` still draws from client memory.

The draw handoff varies with machine load. On a busy desktop (load
average 9) the same scene ran at 25 FPS with buffer objects, with 20 ms
of handoff, and at 13 FPS with client arrays (`WINS_D3D9_CLIENT_ARRAYS=1`).
Compare variants back to back in the same conditions.

## Likely costs, in order

1. **Client-side vertex arrays.** Done, see above.
2. **One synchronous round trip per draw.** `wins_gl.run` hands each
   job to the render thread and waits for it. At 2,500 draws a frame,
   even 5 µs per round trip costs 12 ms. Replace this with a command
   queue that the guest fills and the render thread drains. Only calls
   that return data (`Lock` of render targets, `GetRenderTargetData`,
   queries, `Present`) need to wait. Draw parameters, constants and
   user-pointer vertex data (`DrawPrimitiveUP`) have to be copied into
   the queue. This is also the basis for rendering both VR eyes from one
   recorded frame (see [vr.md](vr.md)).
3. **Redundant GL state.** Each draw job sets state, uniforms and
   vertex attributes. Caching the last values on the render thread
   avoids most GL calls. Each draw uploads every constant its shaders
   use (`glUniform4fv` in `wins_d3d9_gl.zig`), even when unchanged.
   Track a per-program generation and upload only on change.
4. **Copies.** `StretchRect` reads pixels back to the CPU only when
   the destination is neither a render target nor the back buffer.
   Check with a trace which surfaces take that path in the menu, since
   llvmpipe reported 99 ms of copies there.
5. **Dynamic buffers.** Uploads now add about 1.4 ms a frame to the
   attribute step. Persistent mapped buffers for `D3DUSAGE_DYNAMIC`
   would let `Lock` hand out GPU-visible memory and skip the copy.
6. **Audio.** Check the DirectSound buffer size and whether the mixer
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

## OpenGL or Vulkan

OpenGL 4.6 is enough for a 2006 Direct3D 9 game. 1,600 draws a frame is
light work for radeonsi. The 7.5 µs per draw comes from how the
translator feeds the driver, not from OpenGL itself. Persistent mapped
buffers, cached state and a command queue fix that in OpenGL as well.
A Vulkan backend would be a new translator the size of DXVK's D3D9 part.
That is far more work than the fixes above. OpenGL also works for VR:
other OpenGL applications already run fine on the target ALVR setup.
