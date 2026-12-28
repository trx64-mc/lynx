#!/bin/bash
# The machine bench: GHDL (VHDL-2008) in a simulation image. Usage: run.sh [MAX_CLKS] [MAX_FRAMES] [extra ghdl -g options]
# Env: IMAGE (default trx64-sim-env:5; the GHDL of oss-cad-suite).  Output: frame_N.txt, audio.txt, run.log in ./out
set -e
here=$(cd "$(dirname "$0")" && pwd)
rtl=$here/../../rtl
M=$rtl/mister
out=${OUT:-$here/out}
mkdir -p "$out"
(cd "$here" && 64tass -a -b boot.s -o "$out/boot.bin" && 64tass -a -b prog.s -o "$out/prog.bin")
python3 -I - "$out" <<'PY'
import sys
o = sys.argv[1]
open(o + "/boot.hex", "w").write("".join("%02x\n" % b for b in open(o + "/boot.bin", "rb").read()))
p = open(o + "/prog.bin", "rb").read()
p = p + bytes(512 - len(p))
open(o + "/cart.hex", "w").write("".join("%02x\n" % b for b in p))
PY
files="$rtl/dpram.vhd $M/registerpackage.vhd $M/export.vhd $M/reg_mikey.vhd $M/reg_suzy.vhd $M/SyncRamDual.vhd $M/SyncFifoFallThrough.vhd $M/bus_savestates.vhd $M/reg_savestates.vhd $M/statemanager.vhd $M/savestates.vhd $M/dummyregs.vhd $M/timer_module.vhd $M/timer.vhd $M/sound_module.vhd $M/sound.vhd $M/display_dma.vhd $M/cart.vhd $M/math.vhd $M/joypad.vhd $M/serial.vhd $M/gpu.vhd $M/cpu.vhd $M/lynxboot.vhd $M/memorymux.vhd $M/overlay.vhd $M/fpsoverlay.vhd $M/header.vhd $M/lynx_cheats.vhd $M/lynxTop.vhd $here/tb_lynx.vhd"
cd "$out"
rm -rf work && mkdir work
ghdl -a --std=08 -frelaxed --workdir=work $files
ghdl -e --std=08 -frelaxed --workdir=work -o tb_lynx tb_lynx
./tb_lynx -gMAX_CLKS=${1:-4000000} -gMAX_FRAMES=${2:-3} "${@:3}" 2>&1 | tee run.log | tail -20
