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
They also count state-cache resets and render-state misses per frame.
The timers read the TSC. They used `clock_gettime` before, which is a
real system call in winrun32 because it does not use the vDSO. With ten
reads per draw that added about 7 ms to each Bolivia frame, so numbers
taken before the state cache are pessimistic.

`SDL_VIDEO_DRIVER=offscreen` renders on the real GPU through EGL
without opening a window:

```sh
SDL_VIDEO_DRIVER=offscreen WINS_AUDIO=0 WINS_D3D9_PROF=1 \
  WINS_AUTOKEYS=20:Return:8:6 SDL_NO_SIGNAL_HANDLERS=1 \
  WINS_D3D9_CAPTURE=1000:/tmp/f:1000 timeout -k 5 90 nix run 2>prof.log
```

Without `SDL_NO_SIGNAL_HANDLERS=1`, SDL turns SIGTERM into a quit event
that the game ignores. `timeout` then ends only the launcher script and
leaves winrun32 running.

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
| Bolivia, buffer objects | RX 6700, offscreen | ~1,600 | 69 | Quiet machine, old profiler. 14 ms frame: 8 ms draw jobs (1.5 ms in GL draw calls, 2.3 ms attributes and uploads), 1.9 ms draw handoff |
| Bolivia, cache forced off | RX 6700, offscreen | ~1,590 | ~130 | TSC profiler. 7.4 ms frame: 3.9 ms draw jobs, 1.4 ms draw handoff |
| Bolivia, state cache | RX 6700, offscreen | ~1,590 | ~134 | TSC profiler, run right after the previous row. 7.4 ms frame: 3.4 ms draw jobs (1.5 ms attributes and uploads, 0.7 ms GL draw calls), 1.7 ms draw handoff |
| Plane flashback, one dirty interval | RX 6700, offscreen | ~500 | 6–10 | 100–150 ms attributes and uploads: 108 MiB uploaded per frame in ~1,500 calls |
| Plane flashback, dirty chunks | RX 6700, offscreen | ~340 | ~475 | 2.1 ms frame, 0.12 ms attributes and uploads: 266 KiB uploaded per frame in 42 calls |
| Menu, before the affinity fix | RX 6700 | 2,457 | 2.8 | 0.26 ms presenting; most time unattributed |
| Menu, after the affinity fix | llvmpipe | ~2,460 | 6 | 8 ms handoff, 99 ms copies |

The affinity fix stopped the render thread from sharing CPU 0 with
the guest. Before it, both threads spun on one core for each of the
~2,500 synchronous draws.

In the first Bolivia sample the GL draw calls alone took 7.5 µs each.
Every draw passed its vertices and indices as client-side arrays, so
the driver copied them on every call. `native/wins-d3d9-buffer-objects.patch`
mirrors each vertex and index buffer in a GL buffer object. `Lock`
marks the written bytes dirty, and a draw uploads only the dirty
bytes it reads. Many locks cover the whole buffer while the game writes
a few vertices, so uploading the whole range made the intro 20 times
slower. A `D3DLOCK_DISCARD` lock orphans the GL buffer.

At first the dirty bytes were one interval. A draw could shrink it
only from either end, so a draw that read a slice from its middle
uploaded that slice again on every draw until the next `Lock`. In the
plane flashback (the autosave after the opening) that came to 108 MiB a
frame, and the game ran at 6–10 FPS on the desktop as well as in the
headset. `native/wins-d3d9-dirty-chunks.patch` tracks dirty bytes in
1 KiB chunks with one bit each, so every written chunk is uploaded once.
The profiler's `cache:` line reports the upload volume per frame; if it
is far above what the game can plausibly write, suspect this again.
`Draw*PrimitiveUP` still draws from client memory.

The draw handoff varies with machine load. On a busy desktop (load
average 9) the same scene ran at 25 FPS with buffer objects, with 20 ms
of handoff, and at 13 FPS with client arrays (`WINS_D3D9_CLIENT_ARRAYS=1`).
Compare variants back to back in the same conditions.

`native/wins-d3d9-state-cache.patch` keeps the GL state the render
thread last set: bound framebuffer, viewport, render states, program,
textures, sampler objects (which replace per-draw `glTexParameteri`),
buffer bindings and attribute pointers. Each program keeps a copy of the
uniforms it was given and uploads only the range of constants that
changed. Program lookup uses hash maps instead of a linear search. Any
other render job (clear, copy, upload, present) may change GL state, so
the cache resets when one ran since the last draw. That happens about 7
times a frame. Of ~1,600 draws, ~135 change render states. The cache
cuts draw-job time from 3.9 to 3.4 ms per frame, but the frame rate
barely moves. The render thread is no longer the limit: of the 7.4 ms
frame, about 2.5 ms is the game's own work and 1.5 ms the handoff.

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
3. **Redundant GL state.** Done, see above.
4. **Copies.** `StretchRect` reads pixels back to the CPU only when
   the destination is neither a render target nor the back buffer.
   Check with a trace which surfaces take that path in the menu, since
   llvmpipe reported 99 ms of copies there.
5. **Dynamic buffers.** Uploads are now the largest render-thread
   cost: the attribute step takes 1.5 ms of the 3.4 ms of draw jobs. Persistent mapped buffers for `D3DUSAGE_DYNAMIC`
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
