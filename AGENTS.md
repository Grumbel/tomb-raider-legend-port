# Agent notes

Runs the Windows build of *Tomb Raider: Legend* 1.2 natively on x86-64
Linux under the WINS PE loader, and *Tomb Raider: Anniversary*, which
shares the engine (`nix run .#anniversary`, `docs/anniversary.md`).
Per-game addresses live in the `tr7_games` table in `src/winrun32.zig`. See `README.md` for the layout and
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

## Loader source

`src/` holds `winrun32` and the parts of WINS it uses (MIT, see
`src/LICENSE.WINS`), copied from upstream and edited directly. There is
no patch series. `git add` new files before `nix build`: the flake sees
only tracked files.

The code is Zig 0.16, compiled for `x86-linux-gnu` (i386).
`winrun32` is a 32-bit process, so every library it loads must be
32-bit (`pkgsi686Linux`) and appear in its rpath in `flake.nix`.
On i386, Zig lays out `u64` and `f64` in extern structs with 4-byte
alignment, as C does.

## Build and run

```sh
nix build .#winrun32          # builds the loader
nix run                       # lists the launchers
nix run .#legend              # Legend, default game location
```

Main code: `src/wins_d3d9.zig` (D3D9 COM layer),
`src/wins_d3d9_gl.zig` (GL renderer on the render thread),
`src/wins_d3d9_shader.zig` (shader translation), `src/wins_gl.zig`
(SDL3 window, GL context, render-thread job hand-off),
`src/winrun32.zig` (loader entry and environment variables).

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
