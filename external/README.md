# Vendored sources

## WINS

`WINS/` is a squashed Git subtree of
[WINS](https://github.com/DannyBaanks/WINS) at revision
`eeb035fa3bbaae4d0f301478f097bb09a7640b99`. The Nix build applies
the Legend patches from `native/` to a build copy of the subtree.

To update the upstream source, pull the desired commit into the subtree.

```sh
git subtree pull --prefix=external/WINS --squash \
  https://github.com/DannyBaanks/WINS.git <revision>
```

Update the revision here and the version in `flake.nix`, then run
`nix build .#winrun32` to check the patch series.

## TRLAU menu hook

`TRLAU-menu-hook/` contains the upstream source and all five pinned
dependencies as ordinary files. The dependencies keep their upstream
paths so Premake can find them. The upstream `.gitmodules` file was
omitted. The local `--with-wins` build option adds a startup export. The hook's GPL-3.0 license and dependency notices are in the
imported source.

| Path relative to `TRLAU-menu-hook/` | Upstream | Revision |
| --- | --- | --- |
| `.` | [TRLAU-menu-hook](https://github.com/TheIndra55/TRLAU-menu-hook) | `3892806e434c3999d143e82ea729dde6ab49fcc5` |
| `vendor/catch2` | [Catch2](https://github.com/catchorg/Catch2) | `4e8d92bf02f7d1c8006a0e7a5ecabd8e62d98502` |
| `vendor/imgui` | [Dear ImGui](https://github.com/ocornut/imgui) | `f1cc2ae15e53a861a874c3034aae6798fde194ab` |
| `vendor/jitasm` | [jitasm](https://github.com/TombRaiderModding/jitasm) | `b3c8f9e2d947bc5eb7989f4a51921850ff23681c` |
| `vendor/minhook` | [MinHook](https://github.com/TsudaKageyu/minhook) | `f5485b8454544c2f034c78f8f127c1d03dea3636` |
| `vendor/patterns` | [Hooking.Patterns](https://github.com/ThirteenAG/Hooking.Patterns) | `460a47bc813085b66c79768531caab1ed5ea96fc` |

Catch2 is used by the optional upstream test target.

## Build with Nix

From the repository root, cross-compile the vendored TR7 sources with
the flake's pinned i686 MinGW toolchain.

```sh
nix build .#menu-hook
```

The module is written to `result/lib/TR7-Menu-Hook.asi`. The flake app
builds and passes the same module to WINS directly from the Nix store.

```sh
nix run .#with-menu-hook -- "/path/to/game"
```

Press F8 to toggle the overlay once Legend is running. The Nix build
uses Dear ImGui's in-process clipboard and draws its own cursor. WINS
forwards SDL3 pointer events while the overlay has focus. The build
omits Dear ImGui's optional DPI, DWM and Windows IME helpers.

## Building with MSVC

The upstream Windows build uses Premake and MSVC. To produce the i386 PE
module, run these commands from `TRLAU-menu-hook/` in a Visual Studio
developer shell.

```powershell
premake5 vs2022 --with-wins
msbuild TRAE-menu-hook.sln /p:Configuration=Release /p:Platform=TR7
```

The build writes `bin/TR7/Release/TR7-Menu-Hook.asi` inside the
vendored directory. Pass a custom module to the default app with
`nix run . -- --menu-hook PATH`.

The launcher accepts the older Legend 1.2 executable, in which the
upstream TR7 device-init and Present signatures each match once in
`.text`, at preferred virtual addresses `0x00413d90` and `0x00eca2d0`.
WINS maps the module at its preferred base and resolves its imports
before running the game. On the game's startup call to
`GetStartupInfoA`, WINS calls the module's process-attach entry point
and its `InitializeTr7MenuHook` export on the guest stack. This takes
the place of upstream's MinHook detour on the Windows startup API.

The menu draws through Dear ImGui's DX9 backend before the engine
presents and handles F8 through the Win32 window procedure. Loading
requires imports that WINS can resolve. If mapping fails, check the
loader diagnostic and inspect the artifact with
`objdump -p TR7-Menu-Hook.asi`. WINS allocates a separate TLS block for
the hook and runs its TLS callbacks before DLL attach.
