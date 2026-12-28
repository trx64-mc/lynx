#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The machine as Verilog for the layer2 bench (Verilator does not read VHDL): lynx_wrap and everything under it, through the GHDL front end of yosys,
# coarse cells (no technology mapping), one Verilog file. Usage: mkmachine.sh OUT.v   (in the sim image: GHDL 7 + yosys)
set -e
here=$(cd "$(dirname "$0")" && pwd)
rtl=$here/../../rtl
M=$rtl/mister
out=$(realpath -m "${1:-lynx_machine.v}")
files="$rtl/dpram.vhd $M/registerpackage.vhd $M/export.vhd $M/reg_mikey.vhd $M/reg_suzy.vhd $M/SyncRamDual.vhd $M/SyncFifoFallThrough.vhd $M/bus_savestates.vhd $M/reg_savestates.vhd $M/statemanager.vhd $M/savestates.vhd $M/dummyregs.vhd $M/timer_module.vhd $M/timer.vhd $M/sound_module.vhd $M/sound.vhd $M/display_dma.vhd $M/cart.vhd $M/math.vhd $M/joypad.vhd $M/serial.vhd $M/gpu.vhd $M/cpu.vhd $M/lynxboot.vhd $M/memorymux.vhd $M/overlay.vhd $M/fpsoverlay.vhd $M/header.vhd $M/lynx_cheats.vhd $M/lynxTop.vhd $rtl/lynx_wrap.vhd"
yosys -q -m ghdl -p "ghdl --std=08 -frelaxed $files -e lynx_wrap; hierarchy -top lynx_wrap; proc; flatten; opt_clean; write_verilog -noattr $out" 
