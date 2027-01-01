# Atari Lynx for TRX64U MultiCore

The Atari Lynx (1989) for TRX64U MultiCore on the C64 Ultimate and the Ultimate 64 Elite II (XC7A50T or XC7A100T).
The machine is the VHDL of [MiSTer's Atari Lynx core](https://github.com/MiSTer-devel/AtariLynx_MiSTer) by Robert Peip and contributors, GNU GPL version 2; `PROVENANCE.md` names every file and every change.

**A test version.** The registry lists it as experimental and as a test version. What is known to work and what is not is under [State](#state).

## New in 0.4.0

- **Apps on F6**: the core's menu has the page `Apps` as soon as an application with a page of its own is installed, for example the terminal (`terminal.u2a`). You add one in the File Browser of the host with **A** (MultiCore 0.4.1).
- **A USB stick comes back** after a failed transfer. Before, one failed read or write gave the stick up until a restart ([#575](https://github.com/Jondalar/TRX64U-MultiCore/issues/575)).
- **`SD` is on the screen only while an SD card is in.**
- **Sharper smoothing**: with `Smoothing: On` the edges of the picture are a short blend of 1 to 3 screen pixels (5 for a turned picture stretched with Fill) instead of a ramp over a whole Lynx pixel. `Smoothing: Off` is as before.
- Built with SDK 0.13.0. New bitstreams.

## New in 0.3.0

- **A game that waits for ComLynx can start**: the machine hears its own ComLynx bytes, as a real Lynx with nothing plugged in does.
- **Short `.lnx` files**: a file shorter than its bank keeps the page size of its header.
- **Optical sound**: the 3.5 mm audio jack is also an optical S/PDIF output (a mini-TOSLINK cable). It carries the sound of the core.
- **A steadier picture for capture devices**: the HDMI vertical sync now starts together with a horizontal one.
- **Picture changes**: the pause and the time of the question `Keep this picture?` follow the host's `Sync pause` and `Confirm time` (MultiCore 0.4.1).
- **Boot ROM**: the host's ROM import (F8 System > `Cores and ROMs`, key **I**) finds your boot ROM under any file name.
- **For scripts on the network**: the core describes status panels (the cartridge, the machine) and its operations `Play a cartridge` and `Save the picture` to clients of its web interface.
- **A folder up** in the Library puts the cursor on the folder you came from.
- Built with SDK 0.11.0. New bitstreams.

## What you need

- MultiCore host 0.3.8 or later; `Restart Core` needs host 0.4.0.
- Your own copy of the Lynx's boot ROM in the folder `cores/lynx/roms/` on the card or stick:

  | File name | Size | SHA-1 |
  |---|---|---|
  | `lynxboot.img` (also taken: `lynxboot.bin`, `lynx.bin`) | 512 bytes | `e4ed47fae31693e016b081c6bda48da5b70d7ccb` |

  The core does not start without it. The menu names the file when it is missing, and refuses a wrong one with the SHA-1 it expects.
- Your own cartridges, in any folder; choose one in the Library (F3).

No boot ROM, cartridge or game is in this repository or in a release. Problems and wishes: https://github.com/Jondalar/TRX64U-MultiCore/issues

## Install

The host's F5 Download shows the core when test versions are switched on. Or by hand from the [releases](https://github.com/trx64-mc/lynx/releases): `lynx.cor` for a board with the XC7A50T, `lynx_100T.cor` for one
with the XC7A100T (F8 System of host 0.4.0 names the board's FPGA). On the card the file is `lynx.cor` in both cases.

## Cartridges

| File | What it is |
|---|---|
| `.lnx` | a cartridge with the 64 byte header: bank size, rotation, EEPROM |
| `.lyx` | a cartridge without a header, 64 to 512 KB |
| `.o` | a program with the `BS93` header; it runs without a cartridge |

- One bank of at most 512 KB. A header that names two banks, or a larger file, is refused with the reason: the machine core reads one bank only.
- Turned games: `Rotation` = Auto takes the header; the directions turn with the picture.
- EEPROM saves: type and width come from the header (byte 60); the settings `EEPROM` and `EEPROM width` name one by hand. The save is `cores/lynx/saves/<cartridge>.eep`, written by itself
  (setting `Save Changed Cartridge`).
- Free programs to try: `bash tools/homebrew.sh` builds the Lynx samples of cc65 (zlib licence) from source.

## Controls

| Lynx | USB pad | C64 or USB keyboard | Joystick, either port |
|---|---|---|---|
| Directions | d-pad | | directions |
| A | the right face button | | fire |
| B | the lower face button | SPACE | |
| Option 1 | Select | F1 | |
| Option 2 | Start | F3 | |
| Pause | R | P | |

`Map buttons, pad 1` in the menu changes the pad. `C64 key table` in the menu shows this list. The first two rows of F1 are `Reset` (the machine starts again from its boot ROM, the cartridge stays in) and
`Restart Core` (the core starts completely new).

## State

On a board (0.1.0, XC7A50T, 2026-12-25): Roadblasters and a diagnostic cartridge start, with sound; the inputs work.
0.2.0 and 0.2.1 have the same machine on a newer SDK and are not tried on a board yet. The XC7A100T was never tried on a board.

Known faults and limits:

- **The files "Tetris (1996)" `[b1]`, `[b2]` and `[b3]` do not start**: they are damaged copies (the two halves of every page are stored apart), and Handy does not start them either. A sound copy of the game
  (T-Tris, 1993) starts in simulation; not tried on a board.
- No cartridge with two banks or more than 512 KB, no ComLynx, no savestates, no rewind.
- EEPROM saves and turned games are checked in simulation and in the app's test only, not on a board.

## What is checked

| What | Where | Run |
|---|---|---|
| The app: boot ROM check, the three cartridge formats, refusals, rotation, EEPROM saves (with a negative control) | `cores/lynx/app/tests/` | `bash ci/lint.sh core:lynx` |
| Origin and licence of every imported file, no ROM in the repository | `tests/` | `python3 -m unittest discover -s tests -p 'test_*.py'` |
| The machine alone with a boot program and a cartridge written here | `cores/lynx/sim/machine/` | `bash cores/lynx/sim/machine/run.sh` (GHDL) |
| The picture path in three orientations | `cores/lynx/sim/frame/` | `bash cores/lynx/sim/frame/run.sh` (Icarus Verilog) |
| The sound path with two clocks that drift | `cores/lynx/sim/audio/` | `bash cores/lynx/sim/audio/run.sh` (Verilator) |
| The whole `layer2_lynx.v` with the real machine: picture, EEPROM, four voices, buttons, a second cartridge, eight controls that must fail | `cores/lynx/sim/l2/` | `bash cores/lynx/sim/l2/l2.sh` (Verilator, yosys with GHDL, 64tass; about 40 minutes) |

The results of the benches of 2026-12-25 are in `docs/evidence/`; the pipeline does not run the four simulations. `docs/plan.md` describes the design.

## Changelog

- **0.4.0**: see [New in 0.4.0](#new-in-040).
- **0.3.0**: see [New in 0.3.0](#new-in-030).
- **0.2.2**: the ComLynx echo and the page size of short `.lnx` files; not released on its own, part of 0.3.0.
- **0.2.1**: SDK 0.10.0: the web page of the running core with the PIN of the host's page (host 0.4.0), one access key for the host and all cores, the MultiCore folder of host 0.4.0. The machine is unchanged.
- **0.2.0**: for both FPGAs; SDK 0.9.0: `Reset` and `Restart Core` are the first two rows of F1, a new browser asks at the board. The first public version.
- **0.1.0**: first test version, not published.

## Build

`bash tools/build_local.sh lynx` builds the bitstream in your own Vivado image, `bash tools/pack_core.sh lynx` the `.cor`; [docs/upstream/](docs/upstream/) describes both, the pipeline and the two FPGA parts.
The scripts and the gateware blocks come from `trx64mc-cli` (`trx64.sources.toml`), `trx64mc-cli update` renews them. The build stages the files `cores/lynx/stage.toml` lists.

## Licence

GPL-3.0-or-later for the files written here ([LICENSE](LICENSE)). The machine's VHDL is under the GNU GPL as its authors published it (`cores/lynx/rtl/mister/COPYING`, [docs/licence-facts.md](docs/licence-facts.md)); other files
keep the licence their folder names. [NOTICE](NOTICE) and [PROVENANCE.md](PROVENANCE.md) have the details.
