# Tomb Raider Legend for Linux

Runs the unmodified Windows build of *Tomb Raider: Legend* (2006) on
x86-64 Linux without Wine. The game's i386 code runs natively under the
[WINS](https://github.com/DannyBaanks/WINS) PE loader. Small Windows
replacements provide the parts of the OS and DirectX the game uses:
Direct3D 9 is translated to OpenGL, and windowing, input and audio go
through SDL3 and PulseAudio. You need your own copy of the game.

## Quick start

On x86-64 Linux with Nix flakes:

```sh
nix run                                   # default install location
nix run . -- "/path/to/Tomb Raider - Legend"
nix run . -- --fullscreen --resolution 1920x1080
nix run .#with-menu-hook                  # with the TRLAU menu hook (F8)
WINS_STEREO=cross nix run                 # side-by-side stereo 3D
nix run . -- --vr                         # virtual screen in an OpenXR headset
nix run . -- --vr-immersive               # headset projection and tracking
```

Saves go to `~/.local/state/tomb-raider-legend` and options to
`~/.config/tomb-raider-legend`.

*Tomb Raider: Anniversary* (2007) uses the same engine and runs too:

```sh
nix run .#anniversary                     # default install location
nix run .#anniversary -- --fullscreen --resolution 1920x1080
nix run .#anniversary -- --fov 90 --vr    # same camera and VR options as Legend
```

It keeps saves and options in `tomb-raider-anniversary` directories.
The virtual screen (`--vr`), the FOV override and the menu hook
(`nix run .#anniversary-with-menu-hook`) work. Head tracking and
immersive VR share Legend's hooks but are untested with a headset. See
[Anniversary](docs/anniversary.md).

## Layout

| Path | Contents |
| --- | --- |
| `flake.nix` | Builds `winrun32` and the launcher |
| `src/` | The `winrun32` loader: the part of WINS the port uses, with Legend's changes |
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
  of Legend.
- [Vendored sources](external/README.md): WINS and the menu hook,
  their revisions and how to build them.

## Links

- [github:RototRobot/Tomb-Raider-Legend-VR-Port](https://github.com/RototRobot/Tomb-Raider-Legend-VR-Port) — another VR version with some more camera options

## License

The vendored projects keep their own licenses: see `external/`.
