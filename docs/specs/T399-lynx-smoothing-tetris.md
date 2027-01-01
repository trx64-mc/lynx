# T399 — The Lynx picture with Smoothing is sharp, and two faults that can keep a game from starting are gone

**Status:** BUILDING (2027-01-01). Architect: PASS with notes, worked in. D1, D2 and D3 are built. Open: S3 (the bitstreams of D1), S4 (the picture on the board), S7 (the repaired file on the board).
**Repo:** this one (trx64-mc/lynx): `cores/lynx/` (gateware, app library, benches). Nothing in the SDK or in the MultiCore host.
**Number:** T399 (registry: `TODO.md` of TRX64U-MultiCore).
**Origin:** issue Jondalar/TRX64U-MultiCore#561, from #536. Elrondo46: "Can you adjust a form of smoothing more clear, the smoothing is very hard blurry."
"Tetris does not start" (board, 2026-12-25, T361: Roadblasters and the diagnostic cartridge start, Tetris does not).
**Depends on:** nothing.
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
- **P4 Which of this is Tetris: neither (found 2027-01-01, see D4).** The text below is the state of 2026-12-30, before the files were read. As far as a web search shows there is no official Lynx Tetris; the file on the board is a homebrew or something else. P2 and P3 are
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
| S7 | P4 | Tetris starts: the file with its halves put back in order (D4). | the machine in simulation with the real boot ROM and the person's own file (scratch, not committed); then the board | by hand; Alex |
| S8 | P4 | The file as it is does not start anywhere: the cause is in the file. | the same file in Handy and in the machine's simulation (scratch) | by hand |

## §3 Decision

- **D1 Sharp smoothing. Decided: the recommended way, the Lynx only** (coordinator, 2027-01-01; Alex said: build; he judges the picture on the board). Alex on the picture
  before it, translated: "somewhat blurry but not as blocky as before".
  Built: the Lynx's own copy of the pixel layer, `cores/lynx/rtl/pix_layer.v` (`stage.toml` row `host/pix_layer.v` pointed at it; not added
  to `rtl` in `core.toml`). The two blend weights (10 bits) are steepened before they are used, and the ramp lies at the END of the source pixel
  (a ramp around the middle would move every edge by half a Lynx pixel). `g` per axis from the divider's step `qS = 1024 * W / OW`, held in a
  register set once a frame: `g = 4` for `qS <= 170` (6 times and more), `g = 2` for `qS <= 341` (3 times and more), else 1 (= today).
  `g = 4`: `q' = (q[9:8] == 3) ? {q[7:0], 2'b00} : 0`. `g = 2`: `q' = q[9] ? {q[8:0], 1'b0} : 0`. No adder, no clamp, no DSP, no block RAM, in
  front of the registers `qq[1]` and `vwt`. Same switch, same row, no app and no SDK change. 10 times: a ramp of 2.5 screen pixels, 7 times: 1.75.
  The positions read stay as they are; what shows of a source pixel changes: it stays flat over the first three quarters (half) of its width.
  PROVENANCE names for the copy: its path (`blocks/host-platform/large-core-host/variants/vc20/pix_layer.v`), the release (kit-0.3.0, commit
  1d023ea6; the same bytes as in kit-0.1.0), the sha256 and the change (C3).
  Lost: a third value `Sharp` of the base's `Smoothing` row - generic for all cores, but base UI, app and host gateware (SDK and MultiCore) for
  one core's wish. Lost: the frame writer doubling or tripling the picture and the host smoothing that - core only, but Integer scaling gets
  coarser steps (480 x 306 fits 720p only twice). Lost: application only - no register of the pixel layer changes the weights, and scaling on the
  RISC-V CPU is too slow for 50 to 79 frames a second.
  The Game Boy has the same plain bilinear. For both, the change would belong in the foundation (trx64-mc/sdk-foundation), not in this repository.
- **D2 ComLynx loopback:** `lynx_wrap.vhd`: `comm_rx => tx`. Nothing else is on the wire (ComLynx to another device stays out, T361 §4). Its header
  comment and `docs/plan.md` where they say "idle" are corrected.
- **D3 Page size from the header:** `load_begin`: for a `.lnx` with page size > 0 the bank is the header's (rounded up to the four sizes), not cut to
  the file. `load_finish` fills the window up to it as today. Page size 0: the file's length, as today. Application only.

- **D4 Tetris: the files are bad copies of the cartridge; the core is not changed (2027-01-01).** Read in three files named "Tetris (1996)" `[b1]`, `[b2]`, `[b3]` (the game
  is T-Tris by B. Schick, 1993, as its picture says). The cartridge has 256 pages of 1024 bytes. The files hold the first 512 bytes of all pages one after the other, and then
  the second 512 bytes of all pages: byte `n` of page `p` lies at `p * 512 + n` for `n < 512` and at `131072 + p * 512 + n - 512` above. The header names 1024 bytes a page,
  so page 1 is read from the wrong place and the loader takes program bytes for a directory entry. A header of 512 bytes a page does not help: the program's own loader
  then counts 1024 bytes a page and stops with a flickering background.
  `[b1]` is complete: with the halves put back in order (`page p = first half p + second half p`) it starts and plays. `[b2]` and `[b3]` have lost 33 more bytes, each a 0
  that followed a 13 (a transfer in text mode); in order they still do not start, and the places of the lost bytes cannot be told from the file alone.
  Lost: the app recognising such a file and sorting it: code for one damaged file; no other emulator or core takes it either.

D2 and D3 came with 0.3.0. D1 is version 0.4.0 (built as 0.3.1, not released under that number).

## §4 Out

- ComLynx between two machines.
- The other cores' smoothing (they have the same plain bilinear).
- Repairing damaged cartridge files in the app (D4).
- Page size for headerless `.lyx` files (stays the guess of the source core).
- Two-bank cartridges and AUDIN bank switching (as before).

## §5 Decisions taken while building

- 2026-12-30: D2 (`6d98ccd`) and D3 (`178a5a6`) are built as version 0.2.2 (`de556e4`). D1 waited for Alex's two questions.
- S5: the machine bench passes with `run.sh 12000000 11`: frames 6 to 10 equal the reference with the echo `$A5`, 59.90 Hz. The layer2 bench was green up to the joystick checks on the Mac and was stopped there; the pipeline runs it whole
  (run 52854169375, with S6 and the app build).
- 2027-01-01, D1: `cores/lynx/rtl/pix_layer.v` (module `pix_steep`, registers `f_gh` / `f_gv`), staged as `host/pix_layer.v`. The slope registers follow the divider's results, which change
  once a frame in line 0.
- 2027-01-01, S1 and S2: MultiCore's `host/sim/pixscale` bench (the one with smoothing; `pixlayer` has none) against the new file, its model given the same formula. Source 160 x 102 in 576p, 720p and
  1080p, 102 x 160 in 1080p, 320 x 256 in 576p (slope 1), each Fill / Fit / Integer / smaller than the source: 20 nearest steps, every pixel exact (S2); 20 smoothed steps, no pixel more than 1 of 255
  from the model; no late line, no pixel wrong outside the picture. Blend measured in the output, screen pixels per Lynx pixel: 1 at 7 times, 2 at 10 times, 3 at 12 x 10.6 (1080p Fill). The one
  case above 3: a turned picture with Fill at 1080p (18.8 times across) has 5; before it was the whole 18.
- 2027-01-01, S8: Handy (libretro-handy `bc55d46`, real boot ROM) does not start any of the three files: the loader writes past the end of the memory and switches the machine off (SYSCTL1), again and
  again. The machine in simulation with `[b1]` as it is: the boot ROM's decryption ends, 106,170 bytes of the cartridge are
  read, the last picture is frame 224 and nothing follows up to 540 million clocks (8.4 s).
- 2027-01-01, S7 in simulation: the machine (`lynx_wrap` as Verilog, `sim/l2/mkmachine.sh`, Verilator) with the real boot ROM and the sorted `[b1]` shows "INSERT NAME" at frame 410 (447 million clocks of
  64 MHz, 7.0 s) and the game's field at frame 430, the same pictures as Handy with that file. In Handy the game was also played (pieces fall, turn and land). On a board: not yet.

**S3, 2027-01-01 (run 53204708570):** timing met on both parts, WNS 50T +0.224 ns (0.3.0: +0.164), 100T +0.306 ns (+0.193). DSP 43 and block RAM 56 as in 0.3.0, 34 and 26 LUTs more. S4 and S7 wait for the board.
