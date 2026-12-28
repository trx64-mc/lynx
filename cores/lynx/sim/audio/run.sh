#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The sound bench: Verilator in a simulation image. Usage: run.sh [OUTDIR]. A long tone at four pitches with an offset of the two clocks that makes the
# host skip a machine interval every few ms; each must keep its biggest jump to the tone's own step (rc 0). The control INTERP=0 (a hold of the previous
# mean instead of the line between two) must fail (rc 1).
set -e
here=$(cd "$(dirname "$0")" && pwd); rtl=$here/../../rtl
out=${1:-$here/out}; mkdir -p "$out"; cd "$out"
build() { # build <dir> <INTERP>
  verilator --cc --exe --build -O2 -Wno-fatal -Wno-lint -Wno-style --top-module lynx_audio -GINTERP=$2 -Mdir "$1" "$rtl/lynx_audio.v" "$here/tb_audio.cpp" -j 2 > "$1.log" 2>&1 || { tail -20 "$1.log"; exit 2; }
}
build obj1 1; build obj0 0
fail=0
for f in 500 1000 3000 6000; do
  ./obj1/Vlynx_audio $f 1000 0.5 || { echo "FAIL tone $f"; fail=1; }
done
./obj1/Vlynx_audio 1000 -1000 0.5 || { echo "FAIL tone 1000 at -1000 ppm"; fail=1; }
if ./obj0/Vlynx_audio 1000 1000 0.5; then echo "FAIL control: the hold passes"; fail=1; else echo "pass control: a hold of the previous mean fails the same test"; fi
[ $fail = 0 ] && echo "PASS audio" || echo "FAIL audio"
exit $fail
