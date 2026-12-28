#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the dumps of tb_frame.v against the rule of the canvas (lynx_frame.v header). Usage: check.py ROT DIR"""
import sys
rot = int(sys.argv[1]); d = sys.argv[2]
def pix(a, variant): return (a * 7 + variant * 1237 + (a // 160) * 31) & 0xFFF
def to565(p):
    r, g, b = (p >> 8) & 15, (p >> 4) & 15, p & 15
    return ((r << 1 | r >> 3) << 11) | ((g << 2 | g >> 2) << 5) | (b << 1 | b >> 3)
def expect(variant):
    out = []
    for r in range(160):
        for c in range(160):
            if rot == 0:
                ok = r < 102; x, y = c, r
            elif rot == 1:
                ok = c < 102; x, y = r, 101 - c
            else:
                ok = c < 102; x, y = 159 - r, c
            out.append(to565(pix(y * 160 + x, variant)) if ok else 0)
    return out
good = True
for name, variant in (("buf_a", 1), ("buf_b", 2), ("buf_c", 3)):
    got = [int(x) for x in open("%s/%s.txt" % (d, name))]
    exp = expect(variant)
    bad = sum(1 for g, e in zip(got, exp) if g != e)
    print("%s rot %d: %d of %d words differ" % (name, rot, bad, len(exp)))
    good &= bad == 0
print("PASS" if good else "FAIL")
sys.exit(0 if good else 1)
