#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The whole core through yosys (GHDL front end for the VHDL, Xilinx 7 series mapping), no place and route: it elaborates layer2_lynx with the files of core.toml's `rtl` list
# and counts LUTs, flip-flops, block RAM and DSP. An estimate (Vivado maps tighter); the check that the design elaborates as a whole and the numbers for docs/plan.md.
# Usage: yosys.sh [OUTDIR] [flatten|hier]   in the sim image (yosys with the ghdl plugin); `hier` keeps the modules apart to see what each costs.
set -e
here=$(cd "$(dirname "$0")" && pwd); core=$here/../..
out=${1:-$here/out}; mode=${2:-flatten}; mkdir -p "$out"
v=$(python3 -I -c '
import sys, tomllib
for f in tomllib.load(open(sys.argv[1], "rb"))["rtl"]:
    if not f.endswith(".vhd"): print(sys.argv[2] + "/" + f)' "$core/core.toml" "$core")
vh=$(python3 -I -c '
import sys, tomllib
for f in tomllib.load(open(sys.argv[1], "rb"))["rtl"]:
    if f.endswith(".vhd"): print(sys.argv[2] + "/" + f)' "$core/core.toml" "$core")
cd "$out"
fl=""; [ "$mode" = flatten ] && fl="-flatten"
yosys -m ghdl -l "yosys_$mode.log" -p "
ghdl --std=08 -frelaxed $(echo $vh) -e lynx_wrap
read_verilog -sv $(echo $v) $core/layer2_lynx.v
hierarchy -top layer2_lynx
synth_xilinx -family xc7 $fl -top layer2_lynx
stat
tee -o cost_savestates.txt select -count t:LUT* t:FD* %u t:RAMB* %u t:DSP* %u c:*iSS_* c:*isavestates* %u c:*istatemanager* %u c:*ilynx_cheats* %u c:*ifpsoverlay* %u %i
tee -o cost_machine.txt select -count t:LUT* t:FD* %u t:RAMB* %u t:DSP* %u c:*imachine.* %i
" > /dev/null 2>&1 || { tail -20 "yosys_$mode.log"; exit 1; }
grep -A60 "design hierarchy\|Number of cells\|=== layer2_lynx ===" "yosys_$mode.log" | tail -70
