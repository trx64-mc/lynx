# Provenance

Every third-party file of this repository, where it came from, and what was changed. A file listed as "unchanged" is a byte-exact copy
(sha256 in the table).

## MiSTer-devel/AtariLynx_MiSTer (the Atari Lynx machine)

- Source: https://github.com/MiSTer-devel/AtariLynx_MiSTer, commit `fa30cfcf67c2464f2ef83a88561a8b42f13f02d2` (2026-12-06, "Merge pull
  request #30 from slaapliedje/comlynx-uart"), read 2026-12-25 (T361 D1).
- Authors: Robert Peip (Copyright (c) 2021, per `AtariLynx.sv`) and the contributors named in `NOTICE`. Licence: GNU GPL version 2 (the
  repository's `LICENSE`, copied here as `cores/lynx/rtl/mister/COPYING`). The VHDL files have no header; see `docs/licence-facts.md`.
  Decision of Alex, 2026-12-25: an open source licence is enough to release; the core goes offline when the author asks.
- Taken: the VHDL files of `rtl/`. Not taken: `AtariLynx.sv`, `sdram.sv`, `ddram.sv`, `savestate_ui.sv`, `pll*` (the MiSTer frame, the memory
  controllers, the Intel PLL), `sys/`, `sim/`, `releases/` (upstream bitstreams), the Quartus files. The files for savestates, rewind,
  cheats and the frame-rate overlay stay in the list because `lynxTop.vhd` instantiates them; their inputs are tied off (no savestate, no
  rewind, no cheat, no overlay; spec D1).
- Replaced: `dpram.vhd` (Intel altsyncram wrapper, library altera_mf) is not copied; `cores/lynx/rtl/dpram.vhd` is written here with the same
  entity and ports (GPL-3.0-or-later).
- No boot ROM, cartridge or game is taken. `lynxboot.vhd` is an empty 512-byte RAM that the app fills (`bios_wr`).

| File here (`cores/lynx/rtl/mister/`) | Source file | sha256 of the copy as taken | State |
|---|---|---|---|
| `SyncFifoFallThrough.vhd` | `rtl/SyncFifoFallThrough.vhd` | `57a9f3f3694293ad348549b8f0e6ec2416d8a2660064147223904b388ae87ee1` | unchanged |
| `SyncRamDual.vhd` | `rtl/SyncRamDual.vhd` | `02d582aa2f202e66d9a43c2feee2fcad34eadaaa24563b552d64a75c2c8d2690` | unchanged |
| `bus_savestates.vhd` | `rtl/bus_savestates.vhd` | `d89dea1c89d6dc5fc53cc478cec154bee6563a0de8313babce958316c64db96e` | unchanged |
| `cart.vhd` | `rtl/cart.vhd` | `0c7d8f02f5b043a4a8892cae71de69488b455db6cb3089271603e302949eb68a` | changed: C1 |
| `cpu.vhd` | `rtl/cpu.vhd` | `94e0f130abadb542a989503d0f11041527c5c77b9f4e6f7d322dfd78c47448aa` | unchanged |
| `display_dma.vhd` | `rtl/display_dma.vhd` | `cbf8615ad1b6860d3ea960e404778b4b2de778702d2182281c1cd607aa692959` | unchanged |
| `dummyregs.vhd` | `rtl/dummyregs.vhd` | `be1b478716ad21ae81ea509a0cc9cd585e77b2c241bccc3a04fece30910e7bdc` | unchanged |
| `export.vhd` | `rtl/export.vhd` | `9f2e836cb18e353b2577a0d3a0bbab2ebfe916ace5f41f698d3853e2e208a0bf` | unchanged |
| `fpsoverlay.vhd` | `rtl/fpsoverlay.vhd` | `ed1532f1b399760a370408a80e9313bf25e3f6912935a3edd37007ec6d41425c` | changed: C2 |
| `gpu.vhd` | `rtl/gpu.vhd` | `9146f4f702b9824d671275973bc574b057ea08b128706a3e2c0f9822da3717be` | unchanged |
| `header.vhd` | `rtl/header.vhd` | `09b9ced80a7b628967dea55a6f473850169c5d228ce473ee735b6ff749d267df` | unchanged |
| `joypad.vhd` | `rtl/joypad.vhd` | `4fc6577f8f76b3bc5fe8e3a29501a5efadc92b191a44d72ee3097bd438033877` | unchanged |
| `lynxTop.vhd` | `rtl/lynxTop.vhd` | `299c66274003b7ef261a9741c3b1735c2844eef73fa3ae52e7afb2d6719f5f66` | changed: C1, C2 |
| `lynx_cheats.vhd` | `rtl/lynx_cheats.vhd` | `4f0b340acca0333d23cc1bc74e2db7a19db33f514ef63a9219939cec6cd9ee20` | unchanged |
| `lynxboot.vhd` | `rtl/lynxboot.vhd` | `e9a25b439af536ac0811ebf9cab9097d3ac289a3ed46ab02cdceda3371519226` | unchanged |
| `math.vhd` | `rtl/math.vhd` | `9c7ac68ca1c1b5e3385043416220ad7610385c09167deefe6d7e870b365bddb1` | unchanged |
| `memorymux.vhd` | `rtl/memorymux.vhd` | `551e22794bfa59b94ea4146f686ff7abb801bfbe01f524c55d298bca42043688` | changed: C2 |
| `overlay.vhd` | `rtl/overlay.vhd` | `d2d677749bd99b5fdcbf7419eb02d1397057fe4adbc49905b85f7b0f9d2b1bdf` | changed: C2 |
| `reg_mikey.vhd` | `rtl/reg_mikey.vhd` | `edb7b9e7aaebd546c7e42703c5eafc3c007ee6df800defa89e5b61d34ba29e3a` | unchanged |
| `reg_savestates.vhd` | `rtl/reg_savestates.vhd` | `cb75c8c073a93db35501765538783d778f6a82238f08f7bedac381945d5549fd` | unchanged |
| `reg_suzy.vhd` | `rtl/reg_suzy.vhd` | `72d35565341cc64baab1ab883d590dfb09f03c26d0ef010ee1f8864ed05fe27f` | unchanged |
| `registerpackage.vhd` | `rtl/registerpackage.vhd` | `eacb257ae7c7b3e181d43c45ecdc594eb4e5b4c05c027f49ca8626b74a4d22a7` | unchanged |
| `savestates.vhd` | `rtl/savestates.vhd` | `3179141e6100d885af0f3ce9c54be2b6f0ae6d118420df91964d0cc06f9e37af` | unchanged |
| `serial.vhd` | `rtl/serial.vhd` | `d5b71c5c0931dae89c74e60d376e0108c2909df95e82e1bb5793772e1ce4c603` | unchanged |
| `sound.vhd` | `rtl/sound.vhd` | `288009370fb1bd5871b6ba3f2ad13d930cff121e73c59af9070cbab77dc70fc9` | unchanged |
| `sound_module.vhd` | `rtl/sound_module.vhd` | `bf03caf1bada4771330d6aaf6f9c4378c78fab59e9dee7ae1d06bc743357123f` | unchanged |
| `statemanager.vhd` | `rtl/statemanager.vhd` | `e375d1f1586b95bd0fbe5cb63a991028b4864a7a34d2f4011dc2e800d5f5496b` | unchanged |
| `timer.vhd` | `rtl/timer.vhd` | `f87d2660980ead49a04530aad93709aaeebf870315b6f9bf4996c3e806c3ff3c` | changed: C2 |
| `timer_module.vhd` | `rtl/timer_module.vhd` | `74b698f829e227f2dd77164ec154ec7b9dce365980d66a1ef57d3c0dc939b33f` | unchanged |
| `COPYING` | `LICENSE` | `8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643` | unchanged (the upstream licence text) |

## Changes to copied files

- **C1 (T361 decision 5, 2026-12-25): the EEPROM pins of the cartridge.** The source core has no EEPROM. `cart.vhd` gets five ports: `cnt_out` (the
  11 bit cartridge address counter `cartCnt`), `iodir_out` and `iodat_out` (the registers IODIR and IODAT), `eep_en` and `eep_do` (input, default `0`
  and `1`); the line `IODAT_readback(4)` reads `eep_do` when IODIR bit 4 is an input and `eep_en` is high (before: always 1). `lynxTop.vhd` gets the
  same five ports as `cart_cnt`, `cart_iodir`, `cart_iodat`, `eep_en`, `eep_do` and passes them to `icart`. With `eep_en` low the machine behaves as
  before (the machine bench `sim/machine` still gives the same frames). Nothing else of the copied files is changed. The savestate, rewind, cheat and
  overlay files stay in the design with their inputs tied off in `rtl/lynx_wrap.vhd` (cutting them out of `lynxTop.vhd` would touch every module's
  savestate bus; the cost of the tie-off is in `docs/plan.md`).

- **C2 (2026-12-25): three units have the prefix `lynx_`.** `timer`, `overlay` and the RAM `dpram` have the names of units of the host's gateware (USB timer,
  overlay, dual-port RAM). All VHDL of a build goes into one library, so Vivado replaced the host's units by these. The entities are now `lynx_timer`, `lynx_overlay` and
  `lynx_dpram`, and the files that instantiate them name them so. No logic is changed.

## Files written for this repository (GPL-3.0-or-later)

`cores/lynx/rtl/dpram.vhd`, `lynx_wrap.vhd` (the machine with vector ports and the tied-off inputs), `lynx_cregs.v`, `lynx_clk.v`, `lynx_cart.v`, `lynx_eeprom.v`, `lynx_audio.v`, `lynx_pad.v`, `lynx_frame.v`, `cores/lynx/lynx.xdc`, `cores/lynx/app/` (the library, the descriptor, the host test), `cores/lynx/logo/` (our own icon), `cores/lynx/sim/` (benches, the
test boot program and the test cartridge: written here, not Atari's boot ROM and no game), `docs/`. `lynx_eeprom.v` follows the 93Cxx data sheets and
the way the Lynx wires the chip as the emulators Handy and Mednafen document it; no code of them is used.

## Files from the kit and the example (kit-0.1.0, the example's `lynx_*` files)

`cores/lynx/rtl/lynx_regs.v` (the common register block: its PICTURE register is removed), `lynx_pixw.v` (the kit's frame writer, unchanged), `lynx_jrd.v`, `lynx_clk_load.v`
and `layer2_lynx.v` came from `trx64mc-cli init` (the example core's files, GPL-3.0-or-later); they are changed for the Lynx; the originals are in https://github.com/trx64-mc/core-example (`cores/example/`). The example's test picture
(`lynx_dots.v`, `lynx_video.v`) is removed. `cores/lynx/rtl/lynx_xfer.v` is `exelvision_xfer.v` of the Exelvision core (https://github.com/trx64-mc/exelvision, same authors, GPL-3.0-or-later), copied
under the name `lynx_xfer` and nothing else changed. `cores/lynx/sim/l2/tb_l2.cpp`, `l2.sh` and `unisim.v` are made from the example's layer2 bench (`cores/example/sim/l2/`, as the
Exelvision core made them), changed for this core. `tools/emu_round.sh` and `tools/emu_round_profile.py` are the Exelvision core's copies (adapted from core-example's `tests/coreapp/emu/core_round.sh`, `ab7db40`), unchanged. `blocks/` is the kit's, see `trx64.sources.toml`.

`cores/lynx/rtl/pix_layer.v` is the host's pixel layer, a copy of `blocks/host-platform/large-core-host/variants/vc20/pix_layer.v` of release kit-0.3.0 (commit
`1d023ea6b5ddbeea1caef5dc7848417640cc5408`, the same bytes as in kit-0.1.0, sha256 as taken `043eb7f89034817a5b1e5a0ffb5ca84f17f47135ce1ca07789199126dda20f19`), changed:

- **C3 (T399 D1, 2027-01-01): a steeper smoothing weight.** New module `pix_steep` and two registers `f_gh`, `f_gv` (the slope per axis, from the axis's step `f_qS` / `f_qSv`):
  the blend of two source pixels lies in the last quarter of a source pixel when the picture is enlarged 6 times or more, in the last half from 3 times, over the whole
  pixel below that (as in the kit's file). The two places that take the weight (`qq[1]`, `vwt`) read the steepened one. Nearest sampling and every other line are as taken.
  `cores/lynx/stage.toml` stages this file as `host/pix_layer.v`; the kit's file stays in `blocks/` and is not built.

`cores/lynx/build.tcl` is the kit's `large_core.tcl` (adapted
from core-example's `tools/build_core.tcl`, `ab7db40`).

`ci/`, the other files of `tools/` (without `homebrew.sh`), `tests/tools/`, `tests/coreapp/`, `vivado/`, `runners/`, `.github/` and `docs/upstream/` come from https://github.com/trx64-mc/sdk-foundation
with `trx64mc-cli` 0.3.0 (`repo/stage`, `repo/tools`, `repo/pipeline`); `trx64.sources.toml` names the version of each file. The host blocks `large-core-host`, `gideon-io-misc` and `sd-slow` (`blocks/host-platform/`) are those of release kit-0.3.0. The SDK is not in git: `sdk.pin` names its release and its SHA-256.

## Not in this repository

No boot ROM (Atari's 512 byte `lynxboot.img` is the person's own file, checked by SHA-1 in the app), no cartridge, no game, no artwork of Atari or of anyone else. The test boot program
and the two test cartridges (`cores/lynx/sim/machine/*.s`, `*.bin` made from them) are written here. `tests/test_provenance.py` checks the hashes of the imported files, that the
changed ones are named, and that no ROM-like file and not Atari's boot ROM is tracked. The free homebrew for the board test is built from the source of cc65
(https://github.com/cc65/cc65, commit `568b49d4794efd9e65b376452a2ea2883dde4363`, zlib licence) by `tools/homebrew.sh`; its output is not committed.
