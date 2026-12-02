# Tomb Raider: Anniversary

*Anniversary* (2007) is built on the same Crystal Dynamics engine as
Legend. `winrun32` recognizes the executable by file size and SHA-256.
Every game-specific address lives in `tr7_games` in `src/winrun32.zig`.

| | Legend 1.2 | Anniversary |
| --- | --- | --- |
| `tra.exe` / `trl.exe` size | 13668352 | 4646416 |
| SHA-256 | `561622f4…393e` | `2d06721d…f06c` |
| Archives | `bigfile.000`–`050` | `bigfile.000`–`026` |
| MakePeHandle | 0x4642f0 | 0x467e60 |
| Default mode immediates (RVA) | 0x469c, 0x46a6 | 0x492c, 0x4936 |
| Save folder | `My Documents\Tomb Raider - Legend` | `My Documents\Eidos\Tomb Raider - Anniversary` |

The MakePeHandle addresses match the `GET_ADDRESS(tr7, trae, tr8)`
table of the TRLAU menu hook.

## Imports

Legend calls the ANSI Win32 functions. Anniversary registers its window
class and creates its window through the wide ones (`RegisterClassW`,
`CreateWindowExW`, `DefWindowProcW`, `GetMessageW`, `PeekMessageW`,
`DispatchMessageW`, `Get/SetWindowLongW`, `LoadIconW`, `LoadCursorW`)
and also imports `ClipCursor`, `MessageBoxW` and
`CoInitializeSecurity`. An unresolved import falls back to a stub
without arguments. Called in place of a stdcall function, that stub
leaves the arguments on the stack, so the game crashed at EIP 0 soon
after start. `src/wins_user32.zig` now converts the W class names and
titles to UTF-8 and records per class whether it is Unicode, so
`IsWindowUnicode` and `WM_GETTEXT` answer in the right width.

## Key names

Anniversary's tutorial hints name the bound keys. It takes the names
from the keyboard objects of `IDirectInputDevice8W::EnumObjects`. The
port named them "Key <DIK code>", so the hints read "Press Key 57 to
JUMP". The keyboard objects now carry the US English names that Windows
reports ("Space", "Alt", "W"), and `GetObjectInfo` answers for keyboard
keys with the same names.

## Setup dialog and fullscreen

Before every start, Anniversary sets its rendering settings to
fullscreen and shows the setup dialog (template 102). Fullscreen needs a
display mode ID, which only the dialog's own procedure fills in. The
mode ID packs the width, height and refresh rate (for example
0x3c2d0500 for 1280x720 at 60 Hz). The launcher skips the dialog
(`WINS_TR7_USE_DEFAULTS`), so the ID stays 0 and matches no enumerated
mode. Legend then falls back to another mode. Anniversary instead
reports "Failed to initialize Direct3D with current settings", shows the
dialog again, and loops forever.

The dialog wrapper at 0x616ac0 copies the settings to 0x67ba10, runs
`DialogBoxParamW` and copies them back when it returns OK. The skipped
dialog therefore clears the fullscreen byte of that copy (0x67ba18).
Anniversary then creates a windowed device. Fullscreen is still
available through the host window (`--fullscreen`).

## Status

Measured with the offscreen driver on the RX 6700 at 1280x720:

- The menus run at about 145 FPS.
- The Croft Manor intro cutscene runs at 170–185 FPS.
- The pause menu works. Its default entry skips the cinematic.
- New Game reaches the first Peru level, where Lara can be controlled.
- The Bink intro movies are skipped when the i386 FFmpeg libraries are
  missing, as with Legend.

Not done yet:

- Camera, FOV and immersive VR hooks. `wins_tr7_camera.zig` only has
  Legend addresses.
- A WINS build of the menu hook's TRAE target.
