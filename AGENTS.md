# Agent notes

Runs the Windows build of *Tomb Raider: Legend* 1.2 natively on x86-64
Linux under the WINS PE loader. See `README.md` for the layout and
`docs/` for findings. Keep this file short and true; fix it when it drifts.

## Rules

- Author: Ingo Ruhnke <grumbel@gmail.com>, in SPDX headers and commits.
  Credit the agent only with a `Co-Authored-By:` trailer in the last
  paragraph of the commit message.
- Commit finished work. Message style: an imperative subject line, then
  prose explaining why, with measured numbers where there are any.
- Never add game files, saves or captures of copyrighted game output to
  git. The game lives outside the repository.
- Never send synthetic input (xdotool and similar) to the user's desktop
  display.
- Stay on OpenGL for rendering. Vulkan was considered and rejected
  (`docs/performance.md`).
- Moving the WINS code the port uses into this repository is allowed
  when it helps, for example when a change would touch most of the D3D9
  translator. Until then, change WINS through patches.

## WINS patch workflow

`external/WINS/` is an unmodified upstream subtree. All changes are
`native/wins-*.patch` files that `flake.nix` applies in order in
`patchPhase`. To change WINS:

1. Copy `external/WINS` into the scratchpad, `git init` it, commit, and
   apply the patches in flake order (copy `native/pe32-dll.zig` to
   `native/tr7_pe32_dll.zig` and `native/tr7-nt-runtime.zig` to
   `native/tr7_nt_runtime.zig` first). Commit again as the base.
2. Edit there. For a new patch, `git diff` the result into
   `native/wins-<topic>.patch` and add it to the end of the list in
   `flake.nix`. When you change an existing patch, regenerate the
   patches that come after it if they no longer apply.
3. `git add` new patches before `nix build`: the flake sees only
   tracked files.

The WINS code is Zig 0.16, compiled for `x86-linux-gnu` (i386).
`winrun32` is a 32-bit process, so every library it loads must be
32-bit (`pkgsi686Linux`) and appear in its rpath in `flake.nix`.
On i386, Zig lays out `u64` and `f64` in extern structs with 4-byte
alignment, as C does.

## Build and run

```sh
nix build .#winrun32          # checks that the patch series applies and builds
nix run                       # launcher, default game location
```

Main code (after patching): `native/wins_d3d9.zig` (D3D9 COM layer),
`native/wins_d3d9_gl.zig` (GL renderer on the render thread),
`native/wins_d3d9_shader.zig` (shader translation), `native/wins_gl.zig`
(SDL3 window, GL context, render-thread job hand-off),
`native/winrun32.zig` (loader entry and environment variables).

All GL calls run on the process main thread. Guest threads hand work
over with `host.run(job, ctx)`.

## Testing headless

- Run with `SDL_NO_SIGNAL_HANDLERS=1 timeout -k 5 <secs>`. Otherwise SDL
  turns SIGTERM into a quit event that the game ignores, and winrun32
  keeps running. Afterwards check `ps -eo pid,args | grep winrun32`.
- `SDL_VIDEO_DRIVER=offscreen` renders on the real GPU without a window.
  `WINS_AUTOKEYS` presses keys on a schedule to get past the menus.
- `WINS_D3D9_CAPTURE=<frame>:<path>[:<period>]` writes PPM screenshots.
  `WINS_D3D9_PROF=1` prints per-frame timings. `WINS_AUDIO=0` mutes audio.
- Use separate `XDG_STATE_HOME` and `XDG_CONFIG_HOME` directories in the
  scratchpad, so test runs leave the user's saves and options alone.
- Keep runs short and compare variants back to back, because desktop
  load shifts the timings.
