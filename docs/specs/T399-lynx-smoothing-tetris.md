# T399 — The Lynx picture with Smoothing is sharp, and two faults that can keep a game from starting are gone

**Status:** PROPOSED (2026-12-30). Architect: PASS with notes, worked in. D2 and D3 are built, D1 waits for Alex.
**Repo:** this one (trx64-mc/lynx): `cores/lynx/` (gateware, app library, benches). Nothing in the SDK or in the MultiCore host.
**Number:** T399 (registry: `TODO.md` of TRX64U-MultiCore).
**Origin:** issue Jondalar/TRX64U-MultiCore#561, from #536. Elrondo46: "Can you adjust a form of smoothing more clear, the smoothing is very hard blurry."
"Tetris does not start" (board, 2026-12-25, T361: Roadblasters and the diagnostic cartridge start, Tetris does not).
**Depends on:** D1 needs Alex's answers before it is built (the two open questions in §3).
**Milestone:** M3.

---

## §1 The problem

- **P1 Smoothing is very blurry.** The base row `Smoothing` (Off / On, default Off) sets PX_CTRL b6. Off = nearest sample. On = plain bilinear in
  the pixel layer (`pix_layer.v`, the Lynx builds `blocks/host-platform/large-core-host/variants/vc20/pix_layer.v`, `cores/lynx/stage.toml`): the
  weight of the next source pixel is the fraction of `x * W / OW`, so the blend spans a whole source pixel. The Lynx picture is 160 x 102 and is
  shown 6 to 10 times larger: every edge is a ramp of 6 to 10 screen pixels. There is nothing between the two values.
- **P2 The machine does not hear what it sends on ComLynx.** `rtl/lynx_wrap.vhd` ties `comm_rx => '1'`. ComLynx is one open-collector wire: a
  Lynx receives its own bytes. The source core does that (`AtariLynx.sv` at fa30cfc: `comlynx_rx = USER_IN[0] & comlynx_tx & ...`, with nothing
  connected = `comlynx_tx`). `serial.vhd` sets RXRDY only from `comm_rx`: a program that sends and waits for its echo waits for ever.
- **P3 A `.lnx` shorter than its bank gets another page size.** Header bytes 4-5 are the page size; the bank is 256 pages and `cart.vhd` shifts
  the block number by it. `load_begin` (`app/lib/lynx.cc`) cuts the bank to the file's length (`if (bank > j.data_len) bank = j.data_len`), rounds
  up to 64 / 128 / 256 / 512 KB and writes that back into the header word. Example: page size 1024 (256 KB bank), file 40 KB -> the machine is told
  256 bytes a page: block 1 is read from offset 256 instead of 1024, and the counter wraps at 256. The source core takes the header's value
  unchanged (`header.vhd`), as does Handy (`cart.cpp`, the rest of the bank stays 0xFF). cc65 writes page size 1024 by default (`cfg/lynx.cfg`)
  and does not pad the file, so small homebrew is hit (by reading; `tools/homebrew.sh`'s samples were not run against it).
- **P4 Which of this is Tetris: not known.** As far as a web search shows there is no official Lynx Tetris; the file on the board is a homebrew or something else. P2 and P3 are
  faults proven by reading the code; that either one is why this file does not start is **a guess**. P2 is the likelier one if it is T-Tris
  (two players over ComLynx) and the file is a full-size dump; P3 if the file is at most half of the bank its header
  names. Also possible and not examined by any test: a headerless `.lyx` / `.o` (page size guessed from the file size, the same guess as the
  source core; BS93 load path never run on the board).

Read and found in order: two banks and more than 512 KB are refused with a message (not a silent failure); a header without an EEPROM leaves the
data pin at 1 (no wait loop on the core's side); rotation does not touch the start; the boot ROM is checked by SHA-1.

## §2 Scenarios

| # | Solves | Scenario | Test | Where it runs |
|---|---|---|---|---|
| S1 | P1 | With Smoothing On a picture enlarged 7 or 10 times has flat pixels and an edge blend of at most 3 screen pixels. | one-off run of MultiCore's `host/sim/pixlayer` bench against the new file, its reference model given the same formula (scratch, not committed) | by hand, container |
| S2 | P1 | With Smoothing Off the picture is what it was. | the nearest cases of the same run | by hand, container |
| S3 | P1 | The bitstreams (50T and 100T) keep WNS >= 0 and the DSP and block RAM counts. | Vivado report | builder (coordinator) |
| S4 | P1 | On HDMI the Lynx's letters are sharp with Smoothing On. | board, photo Off and On | tester / Alex |
| S5 | P2 | The test cartridge sends one byte on SERDAT, waits for RXRDY with a timeout, reads the same byte and draws it in the last line of the picture (pixels 14, 15; no echo = 0). | `cores/lynx/sim/machine/prog.s` (shared by both benches; 56 of its 512 bytes were free), `sim/machine/tb_lynx.vhd` (`comm_rx => comm_tx`) with the reference `sim/machine/check.py` `expect()`; `sim/l2` (has `lynx_wrap`) with the reference `sim/l2/tb_l2.cpp` `pidx()` | container |
| S6 | P3 | A `.lnx` with page size 1024 and 40 KB of data: the header word stays 1024, the window holds 256 KB (the data repeated, as today). A 160 KB bank still becomes 256 KB; page size 0 still comes from the file's length. | `app/tests/test_lynx.cc` | app test |
| S7 | P4 | Tetris starts. | board, the person's own file | tester / Alex |

## §3 Decision

- **D1 Sharp smoothing (open, Alex: it changes what `Smoothing: On` shows on the Lynx today).**
  Recommended: the Lynx's own copy of the pixel layer, `cores/lynx/rtl/pix_layer.v` (`stage.toml` row `host/pix_layer.v` pointed at it; not added
  to `rtl` in `core.toml`). The two blend weights (10 bits) are steepened before they are used, and the ramp lies at the END of the source pixel
  (a ramp around the middle would move every edge by half a Lynx pixel). `g` per axis from the divider's step `qS = 1024 * W / OW`, held in a
  register set once a frame: `g = 4` for `qS <= 170` (6 times and more), `g = 2` for `qS <= 341` (3 times and more), else 1 (= today).
  `g = 4`: `q' = (q[9:8] == 3) ? {q[7:0], 2'b00} : 0`. `g = 2`: `q' = q[9] ? {q[8:0], 1'b0} : 0`. No adder, no clamp, no DSP, no block RAM, in
  front of the registers `qq[1]` and `vwt`. Same switch, same row, no app and no SDK change. 10 times: a ramp of 2.5 screen pixels, 7 times: 1.75.
  The positions read stay as they are; what shows of a source pixel changes: it stays flat over the first three quarters (half) of its width.
  PROVENANCE names for the copy: its path (`blocks/host-platform/large-core-host/variants/vc20/pix_layer.v`), the release kit-0.1.0, commit
  082106aa, the sha256 and the change.
  Lost: a third value `Sharp` of the base's `Smoothing` row - generic for all cores, but base UI, app and host gateware (SDK and MultiCore) for
  one core's wish. Lost: the frame writer doubling or tripling the picture and the host smoothing that - core only, but Integer scaling gets
  coarser steps (480 x 306 fits 720p only twice). Lost: application only - no register of the pixel layer changes the weights, and scaling on the
  RISC-V CPU is too slow for 50 to 79 frames a second.
  **Open beside it (Alex):** only the Lynx, or the Game Boy too (same `pix_layer.v`)? For both, the change belongs in the foundation
  (trx64-mc/sdk-foundation), not in this repository.
- **D2 ComLynx loopback:** `lynx_wrap.vhd`: `comm_rx => tx`. Nothing else is on the wire (ComLynx to another device stays out, T361 §4). Its header
  comment and `docs/plan.md` where they say "idle" are corrected.
- **D3 Page size from the header:** `load_begin`: for a `.lnx` with page size > 0 the bank is the header's (rounded up to the four sizes), not cut to
  the file. `load_finish` fills the window up to it as today. Page size 0: the file's length, as today. Application only.

D2 and D3 are one version (0.2.2). D1 goes in if it is answered before the bitstream build, otherwise into the next version.

## §4 Out

- ComLynx between two machines.
- The other cores' smoothing (they have the same plain bilinear), unless the open question of D1 is answered with the foundation.
- Page size for headerless `.lyx` files (stays the guess of the source core).
- Two-bank cartridges and AUDIN bank switching (as before).

**If Tetris still does not start** after D2 and D3, the tester sends, not the game itself: the file's name, its size in bytes, the first 64 bytes
(`xxd -l 64 "file.lnx"`; for a `.lyx` or `.o` the first 16), the SHA-1 (`shasum file`), what the screen shows after Play (black, a still picture,
garbage) and any message of the menu, and whether the same file runs in Handy or Mednafen.

## §5 Decisions taken while building

- 2026-12-30: D2 (`6d98ccd`) and D3 (`178a5a6`) are built as version 0.2.2 (`de556e4`). D1 waits for Alex's two questions.
- S5: the machine bench passes with `run.sh 12000000 11`: frames 6 to 10 equal the reference with the echo `$A5`, 59.90 Hz. The layer2 bench was green up to the joystick checks on the Mac and was stopped there; the pipeline runs it whole
  (run 52854169375, with S6 and the app build).
