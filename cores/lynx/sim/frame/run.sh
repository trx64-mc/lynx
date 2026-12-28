#!/bin/bash
# The picture path bench: iverilog in a simulation image. Usage: run.sh [OUTDIR]; runs the three orientations.
set -e
here=$(cd "$(dirname "$0")" && pwd); rtl=$here/../../rtl
out=${1:-$here/out}; mkdir -p "$out"; cd "$out"
iverilog -g2012 -o tb_frame "$here/tb_frame.v" "$rtl/lynx_frame.v" "$rtl/lynx_pixw.v"
for r in 0 1 2; do
  mkdir -p r$r; (cd r$r && vvp ../tb_frame +rot=$r | tee run.log | grep -v "^VCD") ; python3 -I "$here/check.py" $r r$r
done
