# Atari Lynx core for TRX64 MultiCore

The Atari Lynx on the C64 Ultimate and U64 Elite II (xc7a50tfgg484-1), made with the gateware kit (`kit-0.1.0`, `trx64mc-cli` 0.2.1, SDK 0.8.1): the machine is the VHDL of
MiSTer's AtariLynx core (Robert Peip and contributors, GPL 2 or later, see `NOTICE`, `PROVENANCE.md`) on its own 64 MHz clock; the cartridge is read from the DDR2, the
picture and the sound go to the host's HDMI and A/V port. Spec: T361 of TRX64U-MultiCore.

## State (2026-12-25)

Experimental, never built into a bitstream and never on a board. What is proven in simulation: the whole layer2 with the real machine runs the
test cartridge (`cores/lynx/sim/l2`): the picture word for word in the host's buffers, the EEPROM, the four voices, the buttons, a second cartridge after the first; the app
library passes its host test (`bash tools/test.sh`). Vivado (S9) and the board are open.

## What you supply

- the boot ROM `lynxboot.img` (512 bytes, SHA-1 `e4ed47fae31693e016b081c6bda48da5b70d7ccb`) in the core's folder `roms/` (the menu names a missing or wrong file and what it expects);
- cartridges: `.lnx` (with header: bank size, rotation, EEPROM), `.lyx` (no header), `.o` (a BS93 program, runs without a cartridge). At most one bank of 512 KB: a header that names
  two banks or more is refused with the reason.
- EEPROM games: the type and width come from the `.lnx` header (byte 60); a header without it has no EEPROM (the settings "EEPROM" and "EEPROM width" name one by hand). The saves are
  `saves/<name>.eep`, written back by the base's write-back service (setting "Save Changed Cartridge").
- free homebrew for a first test: `bash tools/homebrew.sh` builds the cc65 Lynx samples (zlib licence) from source.

## Controls

USB pad: the d-pad, A and B, Select = Option 1, Start = Option 2, R = Pause (re-map in the menu). Joystick in either port: directions and fire = A. C64 or USB keyboard:
Space = B, F1 = Option 1, F3 = Option 2, P = Pause. A turned picture (setting "Rotation", Auto takes the cartridge's header) turns the directions with it.

## Picture

The machine's 160 x 102 picture is drawn into a 160 x 160 buffer (at the top left; turned by 90 degrees for rotated games), and the app cuts the host's pixel layer
to it, so it is shown as large as the video mode allows (see `docs/plan.md`, "Picture size").

## Repository

A TRX64 MultiCore core for c64u (xc7a50tfgg484-1), made with `trx64mc-cli init` (profile standard). Everything in this repository is
yours: change the HDL, the app, the scripts and the workflow as you need. Nothing here reads core-example or any other checkout.

| Path | What it is |
|---|---|
| `cores/lynx/` | the core: `core.toml` (build and package settings), `layer2_lynx.v`, `rtl/`, `app/` |
| `cores/lynx/stage.toml` | where the large-core build stages each input file (`[files]`: stage path = file of this repository) |
| `blocks/<group>/<name>/` | the kit components you imported (kit `kit-0.1.0`), with their notices; only the files `stage.toml` lists are built |
| `tools/` | the build, lint, test and package scripts (`bash tools/<stage>.sh`); CI runs the same scripts |
| `sdk.pin` | the exact App SDK release (`sdk-0.8.1`) |
| `trx64.toml` | repository settings (`[vivado]` host and image, `[registry]`) |
| `trx64.sources.toml` | where imported files came from (pristine sha256); only `trx64mc-cli update` reads it, the build never does |
| `trx64.answers.toml` | the answers this project was made from; `trx64mc-cli init --answers trx64.answers.toml --non-interactive --store STORE DIR` makes it again |
| `tests/` | the project's own checks (`bash tools/test.sh`) |

## Local commands

```sh
git add -A && git commit -m "Initial project"   # your first commit; managed updates need a clean checkout with it
trx64mc-cli doctor                               # tools, caches, the pinned SDK's requirements, wiring, paths; changes nothing
trx64mc-cli restore                              # the pinned SDK into .sdk/ (once; then offline)
bash tools/lint.sh && bash tools/test.sh         # or: trx64mc-cli lint / trx64mc-cli test
bash tools/build.sh                              # Vivado in your vivado-env image (trx64.toml [vivado] image), then the .cor
bash tools/package.sh build/lynx/out/lynx.bit   # the .cor from an existing bitstream
trx64mc-cli outdated                             # newer kit, SDK, the tools version; the pinned SDK's requirements
```

`bash tools/build.sh` stages the project from `cores/lynx/stage.toml` with `tools/stage_core.py` (or runs your own `tools/build_core.sh`
or `cores/lynx/build.tcl`). `bash tools/build.sh --stage-only` previews the stage without Vivado. `bash tools/test.sh` runs the C++ app
tests of `cores/lynx/app/tests` against the SDK restored by `trx64mc-cli restore`; `bash tools/test.sh --require-sdk` fails without it.

Only the files `stage.toml` lists (and the core's own files `core.toml` names) are built. The other files of an imported component, its
variants for example, are there for reference: editing one has no effect until a row of `stage.toml` maps it.

Building works before the first commit. `update` needs a git checkout with a committed HEAD and no uncommitted change.

## Troubleshooting

- `Missing SDK ... Run trx64mc-cli restore`: the SDK of `sdk.pin` is not in `.sdk/` yet. Restore once with the network, or
  `trx64mc-cli restore --archive trx64-sdk-<version>.tar.gz` from a copy.
- `Unable to find image` / `--pull=never`: build your Vivado image first (`trx64mc-cli setup vivado --dry-run` lists the steps).
- `Missing or failing WNS`: timing failed; see `build/lynx/out/timing.rpt` and `vivado.log`.
- A file `tests/test_project.py` (test_source_history, `bash tools/test.sh`) reports missing from `trx64.sources.toml`: restore it from
  git, or stop tracking it with `trx64mc-cli detach ID`.

## Registry (optional)

Publishing is off (`trx64.toml [registry] publish = false`). To list releases of this core in the TRX64 MultiCore registry, register
as a maintainer with `trx64mc-cli register --dry-run` first, then `trx64mc-cli publish` after a release.

## For coding agents

Work in this repository only. Run `trx64mc-cli doctor --json` first and follow its `next_steps`; a FAILED `build` check means
`bash tools/build.sh` has no flow. Build inputs are `cores/lynx/core.toml`,
`cores/lynx/stage.toml` and the files they name. Never edit `trx64.sources.toml` or `sdk.pin` by hand (`trx64mc-cli update` owns
them). Do not commit, push or create remote repositories unless the developer asks. Commands print JSON with `--json`
(`status`, `checks`, `next_steps`; exit 0 ok or notice, 1 failed, 2 invalid input).
