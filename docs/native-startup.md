# Wine-free startup

The first runtime target is the older Legend 1.2 installation running
unchanged under a Linux i386 PE host. Steam remains a follow-up target.
Both executables share the same engine code at the same addresses.
Keep the older executable with its own Bigfile set.

## Build and run with Nix

On x86-64 Linux with flakes enabled and a Wayland or X11 session:

```sh
nix build
nix run
nix run . -- --help
nix run . -- --resolution 1920x1080
nix run . -- --fullscreen --resolution 1920x1080
nix run . -- "/path/to/Tomb Raider - Legend"
```

With no argument, the launcher uses the older installation in
`~/games/TombRaiderLegend/drive_c/Program Files/Tomb Raider - Legend`.
It checks the executable fingerprint and stages the game temporarily.
Game files are supplied at runtime. The Nix store contains the launcher
and native loader. Use `nix build .#winrun32` for the loader alone.

SDL3 manages the game window and input. To choose a specific video
driver, launch with `SDL_VIDEO_DRIVER=wayland` or `SDL_VIDEO_DRIVER=x11`.

The game defaults to 800×600. Use `--resolution WIDTHxHEIGHT` to set
its rendering resolution. The loader accepts widths from
640 to 4096 and heights from 480 to 4096.

`WINS_D3D9_RESIZE=<frame>:<WIDTHxHEIGHT>` is a desktop prototype of
changing that resolution after startup. After that many presents it
resizes the image that was just presented (the additional swap chain,
once that image is at least 64×64 on both axes) and the default-pool
color and depth surfaces that are that size or an exact 1/2, 1/4, 1/8
or 1/16 copy. Legend's implicit device buffer stays 2×2 and is left
alone. The viewport and scissor follow only when they still cover the
whole old image. When the verified Legend image still has its startup
render-target descriptor at the old size, that descriptor is updated
too, including the viewport rectangle SetViewport reads from it. The
device is not reset. The same resize runs when a SteamVR
render-scale change has held one size for 12 presents. A later
`SetViewport` back to the old size is logged as
`viewport WxH while the presented image is WxH`.

`--fullscreen` asks SDL3 to cover a monitor at its
current display mode. The game scales to fit and keeps its aspect ratio.
Use `--resolution` with `--fullscreen` to change the internal render size.

Savegames (`autosave.dat` and `Saved Games`) are stored in
`${XDG_STATE_HOME:-$HOME/.local/state}/tomb-raider-legend`.
Options (`wins_reg.bin`) use
`${XDG_CONFIG_HOME:-$HOME/.config}/tomb-raider-legend`.
The launcher copies legacy options and saves from the previous
`XDG_DATA_HOME` location without overwriting files in the new locations.

Run `nix run .#with-menu-hook` to launch Legend with the flake-built
TR7 menu hook. Press F8 to open or close the overlay. The default app
also accepts `--menu-hook PATH` for a custom module. See the
[menu hook build and launch instructions](../external/README.md).

The flake includes 32-bit SDL3, which WINS uses to expose SDL-compatible
gamepads to Legend as Xbox 360 controllers through XInput. Legend lists
controllers only once at startup. The launcher therefore keeps XInput
controller 1 available even without a gamepad. A gamepad connected
later takes over that slot. Select "Xbox 360 Controller - 1" in the
controls options to use it. Set `WINS_XINPUT_KEEP_SLOT0=0` to report
only attached gamepads. Look for `[WINS:XInput] controller 0 connected`
in the log.

DirectSound audio uses the default PulseAudio output or PipeWire's
PulseAudio-compatible output. The flake supplies the 32-bit client
library. Set `WINS_AUDIO=0` to disable audio on a headless run.

To measure frame timing, run `WINS_D3D9_PROF=1 nix run 2>legend-profile.log`.
Look for `[WINS:GL]` to identify the active 32-bit OpenGL renderer and
`[WINS:D3D9:prof]` for FPS and render-thread timings. The profiler
reports after each 120-frame window following a 120-frame warm-up.
Leave the game in each scene long enough to collect a full window.
The entire draw-job time includes the draw stages listed separately.
Draw handoff is the time the caller spent in the synchronous draw
submission outside that job. Copies and queries have separate counters.

Vertex and index buffers are drawn from OpenGL buffer objects. Each
draw uploads only the bytes the game locked since the last upload that
the draw reads. Set `WINS_D3D9_CLIENT_ARRAYS=1` to draw from guest
memory instead, to compare performance or rule the buffers out.

Set `WINS_STEREO=cross` or `WINS_STEREO=parallel` for side-by-side
stereo 3D. See [vr.md](vr.md).

Under Xvfb with llvmpipe, the startup sequence reported 114–133 FPS
at 12 draws per frame. A menu sample reported 3.4 FPS at 1,398 draws
per frame. The measured render stages accounted for about 34 ms of
the 291 ms frame, including 8 ms in presentation. These counters
leave time in uninstrumented render jobs, render-thread handoff, and
game code unattributed.

On the Radeon RX 6700, a 2.8 FPS sample had 2,457 draws per frame and
spent only 0.26 ms of its 360 ms frame presenting. Faster samples at
51–58 FPS had 32–49 draws per frame. Presentation alone therefore cannot
account for the slowdown.

Legend pins its guest thread to CPU 0 before it creates the D3D9 device.
The WINS render thread inherited that mask and shared the core with
the guest for every synchronous draw. The loader now saves the Linux CPU
mask at startup and restores it on the host render thread before it
initializes OpenGL. This preserves any affinity restrictions applied
when starting the launcher.
In the headless test, the guest stayed on CPU 0 and the renderer regained
CPUs 0–11. At roughly 2,460 draws per frame the menu reached 6 FPS,
with about 8 ms in draw handoff and 99 ms in surface copies.

## Reproduce the main-menu run

The older 1.2 build reached its original main menu under native WINS
and OpenGL on an Xvfb display. The rendered menu included the title,
Lara, the animated background, and the original menu entries. The
intro movies were skipped because the i386 FFmpeg decoder libraries
were unavailable. The game still logs unsupported pixel shader 1.1
draws. Gameplay, sound output, and the Steam edition are outside
this verification.

Run `nix build .#winrun32` from the repository root to build the
patched loader from `external/WINS`. To build manually, replay the
patch series in a temporary copy of `external/WINS`, with `legend_repo`
set to the absolute path of this repository:

```sh
cp "$legend_repo/native/pe32-dll.zig" native/tr7_pe32_dll.zig
cp "$legend_repo/native/tr7-nt-runtime.zig" native/tr7_nt_runtime.zig
for patch in reg-open-key-w overlapped-read legend-default-setup directinput-com \
  reg-enum-value module-filename legacy-steam-dll paint-callback \
  additional-swapchain monitor-startup pointer-startup tr7-resource-code \
  mixed-vertex-texturing swapchain-profile render-profile render-affinity \
  legend-resolution thread-start-abi fullscreen legend-persistence \
  registry-fast-write tr7-menu-hook tr7-menu-imports tr7-menu-crt \
  tr7-nt-runtime tr7-menu-pointer virtual-query d3d9-lock-rect \
  tr7-pointer-geometry sdl3 guest-mouse
do
  git apply "$legend_repo/native/wins-$patch.patch"
done
```

Build `winrun32` as described below and make 32-bit SDL3 and OpenGL
available on its host library path. For an isolated test, copy
`trl.exe` and `binkw32.dll` into a temporary directory and link the
older installation's Bigfile segments and Bink movies into that
directory. Pass the full path to the staged executable:

```sh
SDL_VIDEO_DRIVER=x11 WINS_TR7_USE_DEFAULTS=1 xvfb-run -a /path/to/winrun32 \
  --run --ignore-missing-imports "$staging_directory/trl.exe"
```

The diagnostic flag is required because the loader still has
unresolved imports. This command is a reproduction of the menu
smoke test.

## Evaluate the native loader

WINS provides an i386 PE host with Win32 and D3D9 shims. The initial
evaluation uses upstream commit
`eeb035fa3bbaae4d0f301478f097bb09a7640b99` and Zig 0.16.0.
[WINS source](https://github.com/DannyBaanks/WINS/tree/eeb035fa3bbaae4d0f301478f097bb09a7640b99)

For a manual build, set `sdl3_include` to the SDL3 headers' include
directory and `sdl3_lib` to the 32-bit SDL3 library directory. Generate
the Zig bindings and compile `winrun32` from the patched copy:

```sh
printf '#include <SDL3/SDL.h>\n' > sdl3.h
zig translate-c -target x86-linux-gnu.2.39 -lc -I "$sdl3_include" \
  sdl3.h > native/wins_sdl3_bindings.zig
zig build-exe native/winrun32.zig -target x86-linux-gnu.2.39 -mcpu=i386 \
  -O ReleaseFast -lc -dynamic --image-base 0x2000000 -L "$sdl3_lib" -lSDL3
```

The host ELF image base keeps it clear of the guest at `0x00400000`.
If the system has no `/lib/ld-linux.so.2`, use `patchelf
--set-interpreter` to point the loader at the host's i386 glibc
interpreter and set its runtime search path to the corresponding libraries.

Run the import inventory before attempting execution:

```sh
steam_game="$HOME/games/SteamLibrary/steamapps/common/Tomb Raider Legend"
./winrun32 --imports "$steam_game/trl.exe"
```

This maps the executable and reports the loader's resolution result for
each import. WINS uses a separate `--run` mode to invoke the guest entry
point. A resolved import establishes that a shim is present. Its runtime
behavior still needs validation against the Proton baseline.

## Initial findings

The upstream loader mapped both local executables at `0x00400000`.
Their import reports matched slot for slot. WINS resolved 145 of 178
imports and refused normal startup with 33 unresolved slots.

| DLL | Unresolved upstream |
| --- | ---: |
| USER32 | 18 |
| WINMM | 9 |
| ADVAPI32 | 2 |
| BINKW32 | 2 |
| KERNEL32 | 1 |
| OLE32 | 1 |

For diagnosis, the older control can be run from a temporary
installation with `--run --ignore-missing-imports`. This is useful for
locating the first missing call. The generic unresolved handler has
zero arguments and cannot unwind arbitrary stdcall argument lists,
so the process may fail after the actual unresolved call.

The older control reached its PE entry at `0x00ee7488` and requested
game settings from the loader's Win32 registry. Disassembly of the
failing stack frame showed a call to the `RegOpenKeyW` import at
`0x00efd008`, followed by an invalid return. Apply the local WINS patch
to route this import through its existing wide-character registry
backend with the correct i386 calling convention:

```sh
git apply /path/to/tombraider-legend/native/wins-reg-open-key-w.patch
```

Apply the patch from the pinned WINS checkout before building.

The patched census resolved 146 of 178 Steam imports. The older control
passed the registry lookup, opened `BIGFILE.000`, and then spent the rest
of the bounded run issuing reads at EOF. Disassembly shows the archive
reader passing a real `OVERLAPPED` structure to `ReadFile`. The loader
ignores that argument and never records a byte count for
`GetOverlappedResult`, which is the next native I/O boundary to test.

## Archive startup

Apply `native/wins-overlapped-read.patch` to the same WINS checkout.
The i386 `ReadFile` shim now completes overlapped file reads inline
using the requested byte offset and records the status and byte count
for `GetOverlappedResult`. Its non-overlapped path still uses the file
cursor. [ReadFile API](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-readfile)

The freestanding PE regression probe failed on the registry-only
loader (exit 2) and passed with the read patch (exit 0). It checks
the bytes, completed count, unchanged file cursor, and EOF. Build
and run it from this project with the rebuilt WINS loader:

```sh
probe_dir=$(mktemp -d)
i686-w64-mingw32-gcc -nostdlib -fno-stack-protector -Wl,--entry,_probe@0 \
  native/overlapped-probe.c -lkernel32 -o "$probe_dir/overlapped-probe.exe"
printf ABCDEF > "$probe_dir/overlapped-fixture.bin"
/path/to/winrun32 --run "$probe_dir/overlapped-probe.exe"
```

The older control then opened all 51 Bigfile segments and called
`Direct3DCreate9`, enumerated an adapter and display mode, and reached
the rendering setup path. WINS reported a null adapter monitor and
the process faulted. The setup code calls the unresolved
`DialogBoxParamW` import at `0x00efd208`. Monitor and dialog behavior
remain to be implemented or traced. A window or menu has yet to be
verified with the Wine-free loader.

## Graphics setup and Steam startup

The unmodified Steam executable reached its own entry point at
`0x01575000` in a bounded diagnostic launch with WINS. It displayed
**Failed to find Steam** and exited with code 2 before entering the
shared engine. The test ran outside Steam's compatibility-tool launch
path. A real Steam launch through the native loader remains unverified.

The separate `native/wins-legend-default-setup.patch` enables an
opt-in diagnostic for the older control. Set `WINS_TR7_USE_DEFAULTS=1`
to accept the rendering settings the engine already supplied for
setup dialog resources 101 and 102. This is a startup probe and does
not display the setup dialog. With template 102 accepted, the older
control requested its game window, created a D3D9 device, and began
DirectSound and input initialization. The input path requested
`CLSID_DirectInput8` via `CoCreateInstance`, which WINS reported as
unregistered.

Apply `native/wins-directinput-com.patch` after the setup patch. It routes
in-process `CLSID_DirectInput8` requests for the ANSI and Unicode
interfaces through WINS's existing DirectInput 8 implementation. The
older executable then created and configured a mouse and keyboard.
With 32-bit X11, GLVND and Mesa on the host library path, WINS also
created a 2×2 OpenGL window using llvmpipe under Xvfb. The window is an
initialization milestone. The game faulted later while enumerating
input settings through the unresolved `RegEnumValueA` import
at `0x00efd000`.

Apply `native/wins-reg-enum-value.patch` after the wide registry patch.
It exposes ANSI enumeration through the shared registry backend.
A freestanding PE probe verified enumeration of a stored DWORD, the
buffer-too-small result, and the end-of-enumeration result. The older
engine passed registry enumeration and faulted later in startup.

Apply `native/wins-module-filename.patch` after the DirectInput patch.
It replaces the hard-coded executable filename with the actual path
of the loaded image in Win32 form. A PE probe checked a relative launch
and the small-buffer result. The Steam image then advanced from
**Failed to find Steam** (exit 2) to **Failed to load Steam** (exit 3).
It called `LoadLibraryExA` for `Steam.dll`, then requested
`SteamStartup`, `SteamIsAppSubscribed`, and `SteamCleanup`. The current
WINS bridge exposes newer Steam client interfaces. It does not yet
provide the legacy exports requested by this executable. The local
Steam client ships a PE32 `legacycompat/Steam.dll` containing all three.

## Loading Valve's legacy Steam DLL

Copy `native/pe32-dll.zig` from this repository into the WINS checkout
as `native/tr7_pe32_dll.zig`, then apply
`native/wins-legacy-steam-dll.patch` after the module-filename patch.
Set `WINS_LEGACY_STEAM_DLL` to the installed client's
`legacycompat/Steam.dll` when running a staged game. For an existing
request on disk, WINS can also use the requested path directly.

The loader reserves the DLL's preferred base without replacing existing
mappings. It copies the image, binds imports using the i386 Win32
resolver, runs process attach, and exposes named exports. The current
implementation is scoped to one process-lifetime Steam DLL with no TLS,
preferred-base mapping, and no forwarded exports. It refuses to run
DLL code while any imports are unresolved.

An i386 PE fixture verified process attach, an imported kernel call,
a named export returning the expected value, and a missing-export
lookup. The unmodified Steam game reached the DLL loader when pointed at
Valve's installed file. That file has 166 imports. WINS resolved 150
after adding the ANSI registry-key shim, leaving 16 across KERNEL32,
USER32, and PSAPI. The native loader rejected the incomplete binding
before invoking Valve's code. Steam-backed game startup remains open.

## Older build paint and presentation

Apply `native/wins-paint-callback.patch` after the legacy DLL patch.
It gives the i386 paint callback a correctly shaped `FillRect` entry
point. The i386 USER32 backend supplies a placeholder paint DC, so
this path reports that filling the rectangle is unsupported.

With the patch, the older control kept a 2×2 native X11 window open
through a bounded run. The main thread was sampled in the original
engine's startup message loop, sleeping for 100 ms between iterations.
The D3D9 trace showed an unsupported `CreateAdditionalSwapChain`
call. Disassembly confirms that the engine checks the error and
requires a back buffer from the additional chain on success. A
rendered game frame or main menu has yet to be verified.

## Additional swap chain

Apply `native/wins-additional-swapchain.patch` and rebuild WINS. It
implements the single-buffer, windowed, non-multisampled swap chain
needed by Legend on the existing OpenGL host. Its presentation path
blits the chain's own back buffer to X11.

An i386 PE regression probe created an additional 480×320 swap chain,
verified its back buffer, cleared it, and presented successfully under
Xvfb without Wine. Build the probe with:

```sh
probe_dir=$(mktemp -d)
i686-w64-mingw32-gcc -O2 -nostdlib -fno-stack-protector -Wl,--entry,_probe@0 \
  native/swapchain-probe.c -lkernel32 -ld3d9 -o "$probe_dir/probe.exe"
xvfb-run -a /path/to/winrun32 --run "$probe_dir/probe.exe"
```

The older game build then created an 800×600 chain, passed back-buffer
initialization, and left the previous startup wait. It faulted before
presenting. The last guest stack trace contains the startup frame
timing call at `0x0061b3d6`. The fault address was `0x42055556`.
The main menu still needs visual verification.

## Implicit swap chain

With the in-game fullscreen option (`GraphicsFullscreen` in the saved
options), Legend creates the device with `Windowed = FALSE` and renders
through `GetSwapChain(0)` instead of an additional swap chain. WINS
returned `E_NOTIMPL` there, so the display stayed in an error state and
the main loop slept in `Sleep(100)` waiting for it to recover, with no
frame ever presented. `native/wins-implicit-swapchain.patch` returns a
swap chain whose back buffer and `Present` are the device's own.

## Monitor and accessibility calls

Apply `native/wins-monitor-startup.patch` after the swap-chain patch.
It gives D3D9 and USER32 a consistent single-monitor identity and
models the StickyKeys settings in the guest process. It also prints
the caller address when an unresolved import is invoked in diagnostic
mode.

The caller trace documented two StickyKeys calls before device
creation and a monitor lookup after creating the 800×600 chain. An
i386 PE probe verified the guest settings round trip and that USER32
and D3D9 report the same primary monitor. On the older game build,
the patches moved startup past the previous fault and through input
initialization to the first cursor-position calls in the message loop.
[SystemParametersInfoA](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-systemparametersinfoa)
[MonitorFromWindow](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-monitorfromwindow)

## Pointer input and embedded resource code

Apply `native/wins-pointer-startup.patch` after the monitor patch.
It connects `GetCursorPos` and `SetCursorPos` to the X11 root pointer
through the render thread and passes relative synthetic motion to
the existing input backend. An i386 PE probe moved and read the pointer,
restored its position, and presented a frame under Xvfb.

The game progressed through input polling to the introductory Bink
calls and save-file lookup. The WINS decoder skipped the movies
because its i386 FFmpeg libraries were unavailable. The subsequent
fault was an instruction fetch from a non-executable mapping. The
call at `0x004646d2` invokes an export from a PE resource loaded by
the engine. TRLAU-menu-hook has a DEP fix for the same loader routine
at `0x004642f0`, which identifies the next compatibility change.
No main menu was captured.

Apply `native/wins-tr7-resource-code.patch` after the pointer patch.
For the exact older executable fingerprint, it redirects two calls
through the original embedded PE parser, then enables execution for
the pages covering sections marked as code. These pages stay writable
because the guest relocator still updates them in place. The executable
on disk is unchanged.

The older game survived the former instruction-fetch fault and issued
additional D3D9 draws after loading the embedded resources. In the
captured run, the native window resized to 640×480 and presented black
frames. The GL trace reported an unsupported pixel shader 1.1 and a
fixed-function vertex path paired with a pixel shader.


## Mixed vertex and texture-stage rendering

`native/wins-mixed-vertex-texturing.patch` links the existing translated
D3D9 vertex shader to the fixed-function texture-stage fragment shader.
It shares the color and texture-coordinate semantics between both
stages and uses the translated attribute bindings and vertex constants.
The shader cache distinguishes each vertex program paired with a
fixed-function texture-stage state. The earlier loader presented
uniformly black frames. This patch produced the original frontend menu.

## Menu cursor

Legend draws its own menu cursor. Its window procedure sets the cursor
from `WM_MOUSEMOVE` client coordinates divided by the monitor size,
because it creates its window at the monitor size. The back buffer can
be smaller, and D3D9 stretches it over the client area. Every frame, the
message loop also passes the `GetCursorPos` result to `SetCursorPos` and
calls `mouse_event` to request a fresh `WM_MOUSEMOVE`.

Apply `native/wins-guest-mouse.patch` after the SDL3 patch. It posts
SDL pointer motion, buttons and wheel input to the guest window. It
maps coordinates through the presented frame onto the guest client
area. `GetCursorPos` returns the last mapped position. `SetCursorPos`
skips the host warp when the position is unchanged, so the per-frame
call does not pull the pointer back. While the menu hook overlay is
open, its messages keep back-buffer coordinates. Under Xvfb, the
cursor followed the pointer in the 800×600 window. Hovering
highlighted the item under the pointer.
