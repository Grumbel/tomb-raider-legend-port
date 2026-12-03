# Tomb Raider: Legend and Anniversary for Linux

Runs the unmodified Windows builds of *Tomb Raider: Legend* (2006) and
*Tomb Raider: Anniversary* (2007) on x86-64 Linux without Wine. Both
games use the same Crystal Dynamics engine, and one loader runs both.
The games' i386 code runs natively under the
[WINS](https://github.com/DannyBaanks/WINS) PE loader. Small Windows
replacements provide the parts of the OS and DirectX the games use:
Direct3D 9 is translated to OpenGL, and windowing, input and audio go
through SDL3 and PulseAudio. You need your own copy of each game.

## Supported games

| | Legend | Anniversary |
| --- | --- | --- |
| Executable | `trl.exe`, version 1.2 (the older release) | `tra.exe` |
| Launcher | `nix run .#legend` | `nix run .#anniversary` |
| Menu hook (F8) | `nix run .#legend-with-menu-hook` | `nix run .#anniversary-with-menu-hook` |
| Default location | `~/games/TombRaiderLegend/drive_c/Program Files/Tomb Raider - Legend` | `~/games/TombRaiderAnniversary/drive_c/Program Files/Tomb Raider - Anniversary` |
| Options | `~/.config/tomb-raider-legend` | `~/.config/tomb-raider-anniversary` |
| Saves | `~/.local/state/tomb-raider-legend` | `~/.local/state/tomb-raider-anniversary` |
| Stereo 3D, virtual VR screen, FOV override | yes | yes |
| Head tracking, immersive VR | tested with a headset | hooks installed, untested with a headset |

The launchers check the executable's SHA-256 and refuse other
versions. Anniversary skips its setup dialog and always creates a
windowed device; use `--fullscreen` to cover the monitor. See
[Anniversary](docs/anniversary.md) for what it needs on top of Legend.

## Quick start

On x86-64 Linux with Nix flakes, `nix run` without a target lists the
launchers. Pick a game explicitly:

```sh
nix run                                   # list the games and options
nix run .#legend                          # Legend, default install location
nix run .#anniversary                     # Anniversary, default install location
nix run .#legend -- "/path/to/Tomb Raider - Legend"
nix run .#anniversary -- --fullscreen --resolution 1920x1080
nix run .#legend -- --help                # all launcher options
```

Both launchers take the same options:

```sh
nix run .#legend -- --fullscreen --resolution 1920x1080
nix run .#legend -- --fov 90              # wider camera (35-120 degrees)
WINS_STEREO=cross nix run .#legend        # side-by-side stereo 3D
nix run .#legend -- --vr                  # virtual screen in an OpenXR headset
nix run .#legend -- --vr-immersive        # headset projection and tracking
```

Replace `.#legend` with `.#anniversary` for the other game.

## Layout

| Path | Contents |
| --- | --- |
| `flake.nix` | Builds `winrun32`, the menu hooks and a launcher per game |
| `src/` | The `winrun32` loader: the part of WINS the port uses, with the changes for both games |
| `native/` | PE regression probes and the menu hook's build files |
| `external/TRLAU-menu-hook/` | Vendored [TRLAU menu hook](https://github.com/TheIndra55/TRLAU-menu-hook), built for WINS |
| `docs/` | Findings and usage notes |
| `prototype/`, `tools/` | Early Wine-based probes and helper scripts |

## Documentation

- [Feasibility study](docs/feasibility.md): the first investigation
  and the reasons for a native loader.
- [Native startup](docs/native-startup.md): build options, settings,
  environment variables and the fixes needed to reach gameplay.
- [Performance](docs/performance.md): measurements and the plan to
  speed up the Direct3D translation.
- [Stereo 3D and VR](docs/vr.md): side-by-side stereo, a virtual
  screen in an OpenXR headset, and immersive third-person play
  through ALVR or SteamVR.
- [Anniversary](docs/anniversary.md): what Anniversary needs on top
  of Legend, and its status.
- [Vendored sources](external/README.md): WINS and the menu hook,
  their revisions and how to build them.

## Links

- [github:RototRobot/Tomb-Raider-Legend-VR-Port](https://github.com/RototRobot/Tomb-Raider-Legend-VR-Port) — another VR version with some more camera options

## License

The vendored projects keep their own licenses: see `external/`.
