# SPDX-License-Identifier: GPL-3.0-or-later
# Timing of the Lynx core's own clock (rtl/lynx_clk.v: the MMCM lynx_mmcm, 64 MHz from the host's 100 MHz cpu_clk). cores/lynx/build.tcl reads every *.xdc of the
# core's folder after the host's. Vivado would derive the clock as related to cpu_clk (ratio 100 : 64) and time every path between the domains against the worst
# edge pair. None of those paths is timed: the domains meet only where a synchroniser or a toggle stands, or where the data is quasi-static by construction:
#   - the app's registers into the machine (lynx_cregs.v: the BIOS byte, the header word, the flush, the pad word, the EEPROM type, ROMSIZE): data set before a
#     toggle moves, the toggle through three flops of the machine clock; the other values are static while the machine runs;
#   - the statistics back (lynx_cregs.v): two samples in a row must agree; the frame counter and the picture's latest/seq likewise (lynx_regs.v);
#   - the cartridge cache (lynx_cart.v): the DDR2 side and the machine side meet at toggles, the line is written before its toggle moves;
#   - the sound (lynx_audio.v): the host's tick crosses as a toggle, the value taken at the next tick stood still for a whole period;
#   - the frame writer (lynx_pixw.v): its line toggle, as in every core of the kit; the EEPROM's second port is the machine clock's own;
#   - the host's keyboard and joystick lines, the reset hold and the halt: two flops (lynx_pad.v, layer2_lynx.v).
set_clock_groups -asynchronous -group [get_clocks -of_objects [get_pins -hier -filter {NAME =~ *lynx_mmcm/CLKOUT0}]]
