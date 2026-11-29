# TRLAU menu hook

`TRLAU-menu-hook/` contains the upstream source and all five pinned
dependencies as ordinary files. The dependencies keep their upstream
paths so Premake can find them. The upstream `.gitmodules` file was
omitted. The hook's GPL-3.0 license and dependency notices are in the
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

## Loading it under WINS

The upstream Windows build uses Premake and MSVC. To produce the i386 PE
module, run these commands from `TRLAU-menu-hook/` in a Visual Studio
developer shell.

```powershell
premake5 vs2022
msbuild TRAE-menu-hook.sln /p:Configuration=Release /p:Platform=TR7
```

The resulting module is `bin/TR7/Release/TR7-Menu-Hook.asi`. The upstream
`DllMain` installs a MinHook detour on `GetStartupInfoA`, which defers
initialization for packed executables. Initialization registers the
modules and hooks engine device creation. The menu then draws through
Dear ImGui's DX9 backend before the engine presents and handles F8
through the Win32 window procedure.

In the older Legend 1.2 executable accepted by `flake.nix`, the
`GetStartupInfoA` import is present. The upstream TR7 device-init and
Present signatures each match once in `.text`, at preferred virtual
addresses `0x00413d90` and `0x00eca2d0`, respectively.

For a first WINS prototype, build the TR7 artifact and inspect its PE
imports with `objdump -p TR7-Menu-Hook.asi`. Use
[`native/pe32-dll.zig`](../native/pe32-dll.zig) as the starting point for
an opt-in module load. The Steam DLL patch already demonstrates mapping
an i386 module, resolving imports, and calling its process-attach
entry point. For the menu hook, schedule this after WINS maps and binds
the guest executable and before it runs the guest entry point. Resolve
the module's imports strictly and check its CRT requirements against the
loader.

WINS currently returns the game image base from `GetModuleHandleW` even
for a named module, while MinHook asks for `kernel32` and resolves
`GetStartupInfoA` through that handle. A WINS-specific guest entry point
could initialize the hook explicitly once the verified executable is
ready, bypassing that startup detour. The remaining MinHook detours
still need working executable memory and guest-thread handling. Check
window subclassing and the ImGui DX9 calls against WINS, then smoke-test
F8 focus, game input restoration, and device recreation before exposing
the module through the launcher.

This import leaves the launcher unchanged. The Windows build and
in-game overlay have yet to be tested.
