# Plan of the Atari Lynx core (T361)

Facts below are read from the source core (MiSTer-devel/AtariLynx_MiSTer, commit fa30cfc, `cores/lynx/rtl/mister/`), from the host contract
(`blocks/host-platform/large-core-host/contract/layer2_ports.txt`) and from the GBA core of trx64-mc/gameboy (its layer2 and rtl are the
pattern for DDR2 cartridge, frame writer and sound). Numbers marked "est." are yosys estimates (see Resources), not Vivado.

## Clocks
- The machine takes `clk` = 64 MHz and a clock enable of every fourth clock (`lynxTop.vhd`: `ce_counter = "11"`): the Lynx's 16 MHz master
  clock; the 65SC02 runs at 4 MHz of it (ce / 4 inside `cpu.vhd`).
- Our cores take a clock from `cpu_clk` (100 MHz). The fifth MMCM of the XC7A50T is free (the GBA core uses it the same way): VCO
  100 MHz x 8 / 1 = 800 MHz, CLKOUT0 divide 12.5 gives exactly 64 MHz. `rtl/lynx_clk.v`, the machine clock is asynchronous to every other
  clock (xdc: asynchronous clock group); every crossing is a synchroniser or a toggle.
- The machine's own turbo/fast-forward (`ce_fast`) is not used (inputs tied low). The pause (`pause_in`) is the host's halt (Freeze).
- Risk: 64 MHz for `gpu.vhd` / `math.vhd` on a -1 part; the source closes it on a Cyclone V. If WNS < 0, the fallback is a generic in
  `lynxTop.vhd` (ce every second clock at 32 MHz); that would be a change of a copied file and goes into PROVENANCE.

## Memory map
- RAM 64 KB (`memorymux.vhd`, `dpram` of 16 address bits x 8, true dual port: port B only serves savestates and the BS93 loader): 16 RAMB36.
  Reg shadow 512 B. The boot ROM (`lynxboot.vhd`, 512 B) is a RAM the app fills through `bios_wr` (register window); nothing is built in.
- Cartridge: the machine reads one byte per request (`rom_addr` 20 bits, `rom_req`, `rom_ack`, `rom_byte`; `cart.vhd`). `cart.vhd` has bank 0
  only ("cart1 missing!" in its entity line; `bank1size` is tied to 0) and masks the address to 512 KB; `hasHeader` adds 64 for a `.lnx` header.
  So the source supports a cartridge of at most 512 KB (+64 B header); a two-bank cartridge is not supported by it (open question).
- The image sits in the DDR2 at 0x02000000 (as the GBA core), put there by the app (the RISC-V CPU shares the DDR2). The core reads it through
  the port `c_*` behind a small line cache (`rtl/lynx_cart.v`): 16-byte lines, a few lines of block RAM, the next line prefetched, since the
  machine reads the cartridge sequentially (the address counter in `cart.vhd` counts up by 1 per strobe).
- EEPROM (93C46/56/66/76/86, up to 2 KB) is not in the source (README: "custom external EEPROM not supported"). We write it: a microwire
  slave on the cartridge's pins (`rtl/lynx_eeprom.v`), contents in one RAMB18, read and written by the app through the register window.
- Registers window (0x101A0000): `ddt_regs`-style block (`rtl/lynx_regs.v`, from the kit's example) plus the core's own.

## DDR2 latency against what the machine needs
- ui_clk is 75 MHz (`top.v`: "MIG's app_* interface, ui_clk 75 MHz"). A read through the port is a command, then 128 bits back on
  `c_rd_valid`; the GBA core's cache report counts a miss at several hundred ns, which is the figure to expect (not yet measured on this core).
- The Lynx reads the cartridge at most once per cart strobe sequence; a game reads RCART0 in a loop of a few CPU cycles of 4 MHz (>= 250 ns per
  byte). `cart.vhd` waits (`readwait` / `cart_wait`) for `rom_ack`, so a slow answer stalls the machine, it does not corrupt. With 16-byte
  lines and prefetch of the next line, only the first byte of a new line after a seek can wait; the bench (step C/D) measures the stall count.
- Machine RAM is in block RAM, so the DDR2 is touched only for cartridge lines and the frame buffers.

## Frame path
- The machine writes pixels, not a raster: `pixel_out_addr` (0..16319 = y x 160 + x), `pixel_out_data` (12 bit RGB), `pixel_out_we`, in the
  order of the display DMA (line by line, 102 lines of 160). The machine's frame rate is 50 to 79 Hz (timer settings; games switch it).
- `rtl/lynx_frame.v`: two RAMs of 16384 x 12 (ping-pong). The machine writes one; when its address 16319 is written the buffers swap and the
  scanner starts. The scanner reads the finished frame in the order of a fixed 160 x 160 canvas (the square that holds both
  orientations) and feeds the kit-example frame writer (`lynx_pixw`, COLS 160, LINES 160, RGB565, 20 words a row) with a raster
  (dotst, hblank, vblank). Rotation is the scanner's address order: 0 degrees, 90 or 270 degrees (the cartridge header's rotation byte,
  or the person's choice); the unused strip is black. The picture is 12 bit RGB expanded to 565 by repeating the high bits.
- The writer puts the frame into one of four DDR2 buffers (0x01C00000, the GBA layout) and reports `latest`/`seq`; the host's pixel layer
  reads the newest finished buffer at the HDMI rate. That is the triple buffer: the machine's rate and the screen's rate are independent,
  the screen shows whole frames only (S4 "without a torn picture"), cost one frame of latency. The ping-pong BRAM keeps the scanner from
  reading a frame that the machine is already overwriting.
- Canvas 160 x 160 is fixed by `app/desc.toml [video]` (w, h, scale); the layer does not change geometry at run time (`svc_screen.h`:
  a geometry change tears). Scale 6 at 1080p = 960 x 960; the real pixels of the Lynx are almost square (160 : 102 = 1.57 : 1), so no
  aspect correction. HDMI 480p / 720p scale is the host's.
- The A/V port / HDMI raster signal (`pix_x`, `pix_y`, `pix_color`): the same unrelated raster as the example core and the GBA core (VMODE sets 50 or 60 Hz).

## Sound
- `sound.vhd` outputs two 16-bit signed samples updated on every `ce` (16 MHz; four voices summed per side, scaled x2). `rtl/lynx_audio.v` makes the mean over each 1333.33 clocks of the
  64 MHz machine clock (a counter adds 3 a clock and wraps at 4000: 48 kHz of machine time) and keeps the last two means. The host's 48 kHz tick (`audio_sample_en`, `mclk`) crosses as a
  toggle; the output is the straight line between the two means at the fraction of the interval that has gone by, taken at the next tick (one sample of delay). There is no lock between the machine's
  clock and the host's and no FIFO: a host sample is a point of a continuous line, never a repeat or a skip of a machine sample, so the clocks may drift without a click. Output `audio_l/audio_r`
  (24 bit) = sample << 8. `sim/audio` proves it with a tone of 0.5 s at 500, 1000, 3000 and 6000 Hz and the two clocks 1000 ppm apart (also minus 1000): the biggest jump between two
  host samples is the tone's own step; the control that holds the previous mean instead (INTERP = 0) has jumps of two steps and fails the same test.

## Inputs
- The machine takes `JoyUP/Down/Left/Right`, `Option1`, `Option2`, `KeyA`, `KeyB`, `KeyPause`. Sources: the app's USB pad word, `c64_joy1`,
  `c64_joy2` and `c64_keys` (the C64 matrix; the table is the app's, as the GBA's `gba_pad.v`). Rotation of the picture rotates the
  directions the way the MiSTer top does (`AtariLynx.sv`: orientation 1 and 2 permute the four directions); the rotation is a register.
- Option 1, Option 2, Pause on one pad; the Lynx's built-in rotate (Option 2 + Pause) is the game's own, done by the machine.

## Resources (est.)
- `yosys synth_xilinx -flatten` on the machine alone (`lynxTop` with our dpram, GHDL 7 front end, 2026-12-25): 9,720 LUT (LUT2..6), 7,167 FF,
  584 CARRY4, 13 DSP48E1, 16 RAMB36 + 7 RAMB18, 15 SRL. Vivado maps tighter than yosys, so this is an upper estimate.
- Ours: ping-pong frame RAM 2 x (16384 x 12) = about 12 RAMB18 (6 tiles) or 2 x 6 RAMB36; line buffer of the frame writer 1 RAMB36 (128 x 128);
  cartridge line cache 1 RAMB18; EEPROM 1 RAMB18; audio FIFO and registers in LUT. About 1,500 LUT.
- XC7A50T: 32,600 LUT, 65,200 FF, 75 RAMB36 tiles (150 RAMB18), 120 DSP. The host without a core is several thousand LUT and tens of tiles
  (the Exelvision core, with host, closed at 23,583 LUT, 54.5 tiles, 57 DSP: its machine is larger than this one in DSP, smaller in BRAM).
  Expected total: about 11,000 LUT and 24 to 30 tiles for the core, plus the host. Block RAM is the tight part: 16 tiles of RAM + 7 + ours.
  Vivado decides (S9); not claimed here.

## Picture size
- The buffer is 160 x 160 and the picture lies at its top left; the app cuts the host's layer to it (`app/lib/lynx_view.cc`: `Video::set_rows` and `Video::set_view`). Computed
  from the layer's rules (Integer: the largest whole factor, Fit: the largest factor that keeps the aspect), not measured on a board:

  | Case | 720p Integer | 720p Fit | 1080p Integer | 1080p Fit |
  |---|---|---|---|---|
  | unrotated, 160 x 102 | 7 x: 1120 x 714 | 7.06 x: 1129 x 720 | 10 x: 1600 x 1020 | 10.6 x: 1694 x 1080 |
  | rotated, 102 x 160 | 4 x: 408 x 640 | 4.5 x: 459 x 720 | 6 x: 612 x 960 | 6.75 x: 689 x 1080 |

## Resources (yosys, the whole core, 2026-12-25; not Vivado)
`sim/synth/yosys.sh`, `synth_xilinx -flatten` on `layer2_lynx` with every file of `core.toml`'s `rtl` list: 9,317 LUT (LUT1 to LUT6), 8,302 flip-flops, 666 CARRY4,
21 DSP48E1, 30 RAMB36 + 3 RAMB18, 35 SRL16E, one MMCME2_ADV, 5 BUFG; the elaboration of the whole design passes without a problem. The XC7A50T has 32,600 LUT, 65,200 FF,
75 RAMB36 tiles and 120 DSP; the host with its blocks comes on top. Block RAM is the tight part (30 + 1.5 tiles for the core).
The tied-off savestate files (decision 6: cutting them out of `lynxTop.vhd` would touch every module's savestate bus, so they are tied off in `rtl/lynx_wrap.vhd`): as modules
on their own (`yosys.sh hier`, the most they can cost) `savestates` 403 LUT / 285 FF, `statemanager` 136 / 93, `lynx_cheats` 1,103 / 816, `fpsoverlay` with its five overlays
about 60 LUT and 5 RAMB18 (the character ROM), the `eReg_SS` banks about 30 LUT each in two dozen places: together at most about 2,400 LUT, 1,400 FF and 5 RAMB18. With the inputs
tied off the flat netlist's constants remove most of it; how much is left only Vivado's report shows (S9).
