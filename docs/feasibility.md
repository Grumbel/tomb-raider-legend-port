# Tomb Raider Legend on Linux

Initial investigation, 2026-11-28.

Running the shipped x86 gameplay code directly on an x86-64 Linux CPU is
practical. A standalone release would need a game-specific Windows
compatibility runtime or replacements at several engine boundaries. The
lowest-cost prototype uses Wine as a reference and tests one Linux-backed
engine service before committing to a standalone loader.

## Steam reference build

Use the Steam installation at
`~/games/SteamLibrary/steamapps/common/Tomb Raider Legend/` for development.
The installed manifest identifies App ID 7000, build 251820, with depots
7001 through 7005 and English selected. Steam's install script sets version
258 (`0x102`) and the full-install flag. The older Wine prefix also records
`0x102`, identifies the installation as Legend 1.2, and selects English.
The older directory has multilingual manuals and a retail-style uninstaller.
Those files and registry values do not establish the original media or its
region. [Steam store listing](https://store.steampowered.com/app/7000/Tomb_Raider_Legend/)

| Executable | SHA-256 | Entry RVA |
| --- | --- | --- |
| Steam | `a1ed2cd21b03764935f3a12f9be89b6ff3d0d5d2849caefe2e15282ca0b2731e` | `0x01175000` |
| Older Wine installation | `561622f44955e63f721ae07d9caff1fa6a79fe645e785cbf4bea0b96e2fa393e` | `0x00ae7488` |

Both executables are fixed-base i386 PE files at `0x00400000` with the same
PE timestamp and static imports. The Steam file differs in 27 header bytes
within the original file length and appends a 4 KiB executable `.bind`
section containing its entry point. The five original sections, including
`.text` and `.rsrc`, are byte-identical and have the same virtual addresses.
Treat the Steam launch path separately from the shared engine code. A direct
Wine launch of the staged Steam executable produced **Failed to find Steam**.
Launching App ID 7000 through the Steam client with Proton Experimental
(prefix version 11.0-100) reached the rendering setup dialog, the legal
screen, and the main menu with the default settings and Next Generation
Content disabled. The menu displayed `1.2 May 18 2006`. The game also
rendered the display options screen and then the window closed before a
level could be verified on the first run. On a second launch,
`/proc` showed the executable mapped at `0x00400000`, the shipped
Bink DLL, Proton's XInput and DirectSound DLLs, and the prefix's
DXVK D3D9 DLL. The process had five of Steam's Bigfile segments
open for reading. Audio output and the live ModLoader hook remain
unverified.

Steam ships a `tr7.pdb` with useful names such as
`cdc::PCDeviceManager::AddDeviceResource`. Its GUID and age
(`671933ED-A016-447B-99A3-9AF6EB2A3002`, 6) differ from the executable's
CodeView record (`F51BCF45-7BB2-43BF-ACD1-564A03C6255E`, 1).
Use its names for research and verify locations independently.

The copies share identical `binkw32.dll`, `title.bik` and `death.bik`.
All 51 numbered Bigfile segments differ. Segments 000–049 have the same
lengths and different SHA-256 hashes. The Steam segment 050 is 2,048 bytes
shorter. Keep each installation's archive set together. Steam adds
`nvidia.bik`, `testapp.exe`, the PDB, and the install script. The older
directory has loose asset files and debug listings absent from Steam.

The TR7 ModLoader archive initializer at `0x0045c670` reads the disk
filesystem pointer at `0x010e58c0`, stores the active filesystem pointer
at `0x010e58bc`, and tries to open `BIGFILE.DAT`. I verified the relevant
instructions in the Steam executable with `objdump`. Both rendering
signatures from the older copy also match at the same addresses.
The build check for instrumenting the archive initializer is:

```sh
steam_game="$HOME/games/SteamLibrary/steamapps/common/Tomb Raider Legend"
python3 tools/check-steam-build.py "$steam_game/trl.exe"
```

The first replacement should intercept one loose-file lookup through this
filesystem interface, serve it from a Linux backend, and use the existing
archive filesystem for misses. Keep the callback and request behavior until
the live Proton trace establishes what the caller expects.

## Older executable

I inspected `~/games/TombRaiderLegend/drive_c/Program Files/Tomb Raider - Legend/`
with `file`, `sha256sum`, `objdump -p`, `objdump -h` and `strings -a`.
The executable fingerprint is:

```text
trl.exe SHA-256  561622f44955e63f721ae07d9caff1fa6a79fe645e785cbf4bea0b96e2fa393e
Format          PE32 GUI, i386
Image base      0x00400000
Entry RVA       0x00ae7488
Image size      0x01175000
PE timestamp    2006-05-18 17:13:26 UTC
```

The executable has stripped relocations, so a standalone prototype should
reserve the preferred base and fail clearly if it is unavailable. It has
no PE TLS directory, but imports the Win32 TLS APIs and `RtlUnwind`.
A loader needs to map sections by virtual extent, zero-fill their tails,
resolve imports including ordinals, and honor page protections. Guest
threads need Win32 thread state, including the x86 FS-based TEB where
accessed. Any bridge must preserve calling conventions and data layouts
across Win32, MSVC C++ and Linux boundaries, including callbacks and
vtable calls.

The executable has 178 static imports across nine DLLs.

| DLL | Imports |
| --- | ---: |
| KERNEL32 | 94 |
| USER32 | 48 |
| WINMM | 10 |
| BINKW32 | 10 |
| ADVAPI32 | 8 |
| OLE32 | 4 |
| OLEAUT32 | 2 |
| COMCTL32 | 1 |
| GDI32 | 1 |

This is a lower bound on API coverage. The executable imports
`LoadLibraryA` and `GetProcAddress`, and its strings include
`d3d9.dll`, `dsound.dll` and `xinput9_1_0.dll`. Strings establish
candidates for tracing. The mod independently confirms the D3D9
interface. The shipped Bink DLL itself imports KERNEL32, USER32, GDI32
and WINMM. Other significant static dependencies include overlapped
file I/O, threads and synchronization, registry, COM, window messages,
and resource-backed dialogs.

## Local Wine smoke test

Wine 11.0 launched the staged executable in a fresh temporary prefix
under Xvfb. Wine mapped the executable at `0x00400000`, loaded the
shipped `binkw32.dll` and its own `d3d9.dll` and `wined3d.dll`, and
created the **Tomb Raider: Legend - Setup** dialog. This confirms that
D3D9 is loaded before gameplay. The smoke test ended at the setup
dialog. Gameplay, media playback and the mod remain unverified.

## What the neighboring mod gives us

The local TRLAU-menu-hook checkout at `3892806` builds a separate
32-bit TR7 Windows DLL. It attaches through MinHook, starts its
instrumentation at `GetStartupInfoA`, and finds engine code using a
mix of signatures and build-specific addresses. Its wrapper code
includes MSVC `__thiscall` calls. Its initial hook accommodates packed
builds, so compatibility evidence should be tied to the executable
fingerprint.

- `src/Hook.cpp` hooks D3D initialization and reads the
  `cdc::PCDeviceManager` singleton. The TR7/Anniversary signature has
  one match in this executable's on-disk `.text`, at `0x00413d90`.
- `src/cdc/render/PCDeviceManager.cpp` exposes the window and
  `IDirect3DDevice9`. Its TR7/Anniversary `AddDeviceResource` signature
  also has one on-disk match, at `0x00ec5660`.
- `src/game/GameLoop.cpp` and `src/input/MessageHook.cpp` provide
  frame and input observation points. The filesystem wrappers and
  ModLoader show how to plug another filesystem into the engine.

The signature matches make this build a good candidate for the
mod's rendering probes. The signatures and inferred layouts still
need runtime validation. The mod relies on Windows types and services,
so its main value is the map it provides of where to intercept them.
[TRLAU-menu-hook](https://github.com/TheIndra55/TRLAU-menu-hook)

## Existing work

- **cdcEngine** is TheIndra55's public GPL-3.0 decompilation of Legend.
  It contains TR7 runtime and game code and a 32-bit C++ windowed-app
  build definition. The published material establishes a partial
  reconstruction to consult for class layouts and platform boundaries.
  I found no demonstrated playable Linux build there.
  [Source tree and build file](https://github.com/TheIndra55/cdcEngine)
- **cdcResearch**, **ModLoader**, **TR7AE-level-viewer**, and **Yura**
  cover engine research, filesystem interception, level data and Bigfile
  inspection respectively. ModLoader is a standalone extraction of the
  menu hook's file override code and a useful starting point for an
  isolated filesystem experiment.
  [cdcResearch](https://github.com/TheIndra55/cdcResearch)
  [ModLoader](https://github.com/TombRaiderModding/ModLoader)
  [Level viewer](https://github.com/TheIndra55/TR7AE-level-viewer)
  [Yura](https://github.com/TheIndra55/Yura)
- **Proton and DXVK** provide the compatibility baseline. DXVK's
  configuration names Legend alongside Anniversary and Underworld.
  DXVK can also build native Linux libraries, but calling those from
  TR7's original code would require validating the 32-bit COM ABI,
  object lifetime, and window-system integration.
  [Proton](https://github.com/ValveSoftware/Proton)
  [DXVK](https://github.com/doitsujin/dxvk)
  [DXVK game configuration](https://github.com/doitsujin/dxvk/blob/master/src/util/config/config.cpp)
- **WINS** is the closest architectural precedent I found. Its
  maintainers report running the original 32-bit Fallout: New Vegas
  executable with their Linux PE loader and game-specific shims. That
  makes its loader worth evaluating for this experiment. I found no
  reported Legend support.
  [WINS upstream](https://github.com/DannyBaanks/WINS)

I found no public, playable Wine-free port or active project explicitly
targeting this same Legend binary-on-Linux approach. The relevant search
hits were the decompilation, mods, compatibility tooling, and unrelated
classic Tomb Raider engines.

## Prototype decision

1. Extend the Steam/Proton baseline on build 251820 into Bolivia. Capture
   DLL and symbol resolution and the order of platform initialization
   during startup and level streaming, starting with Next Generation
   Content disabled. Record whether rendering, input, audio, movies and
   save/load work, then repeat with Next Generation Content enabled.
2. Use the mod's filesystem seam for a small substitution. Keep the
   original archive loader and demonstrate one loose-file read served by
   a Linux backend during ordinary play, preserving filename and callback
   behavior. This tests the original-code-to-Linux boundary without
   coupling the experiment to the renderer or replacing archive logic.
3. If Wine-free operation is the goal, use the trace to test an existing
   32-bit PE loader or a small ELF host against this exact build. The
   first milestone is reaching engine startup and creating a window.
   The next is one interactive level, including streaming and save/reload.
   Retain the D3D9 API boundary initially and leave a renderer rewrite
   until there is evidence it buys something the adapter cannot provide.

The project is practical as an incremental binary port. Replacing the
whole compatibility runtime is the costliest path. The main uncertainty
is how much Win32 behavior startup and level streaming depend on, followed
by the graphics and audio integration needed for a playable release.
