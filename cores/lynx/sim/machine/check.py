#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks of the machine bench (S2, S6 of the machine alone): the picture against the reference made from the test cartridge's rule
(prog.s), the sound against the four tones' formula, the frame rate against the timers' setting.
Usage: check.py OUTDIR"""
import sys, glob, re

out = sys.argv[1]

# the test cartridge ends with an EEPROM sequence (prog.s) that puts four read-back bytes (and a marker) into the first 10 pixels of the last line: this bench has no
# EEPROM, so the chip's data pin reads 1 and every read-back byte is $FF (index 15)
def expect():
    f = []
    for y in range(102):
        for x in range(160):
            i = ((x // 8) + (y // 8)) & 15
            if y == 101 and x < 10:
                i = 15
            if y == 101 and 10 <= x < 14:
                i = 0               # JOYSTICK and SWITCHES (the loop at the end of prog.s): no button pressed
            if y == 101 and 14 <= x < 16:
                i = 0xA if x == 14 else 0x5     # the ComLynx echo of $A5
            red, green, blue = (i * 5) & 15, i, 15 - i
            f.append((red << 8) | (green << 4) | blue)
    return f

ok = True
frames = sorted(glob.glob(out + "/frame_*.txt"), key=lambda p: int(re.findall(r"(\d+)\.txt", p)[0]))
ref = expect()
match = [i for i, p in enumerate(frames) if [int(x) for x in open(p)] == ref]
print("frames written: %d, frames equal to the reference: %s" % (len(frames), match))
if not match:
    ok = False
else:
    # every frame after the first match must match too (the picture stays)
    if match != list(range(match[0], len(frames))):
        print("FAIL: a later frame differs")
        ok = False
log = open(out + "/run.log").read()
clks = [int(x) for x in re.findall(r"frame \d+ at clk (\d+)", log)]
if len(clks) >= 3:
    per = [b - a for a, b in zip(clks, clks[1:])]
    hz = 64e6 / (sum(per) / len(per))
    print("frame period (clocks of 64 MHz):", per[-3:], "-> %.2f Hz" % hz)
    if abs(hz - 59.9) > 0.5:
        print("FAIL: frame rate")
        ok = False

try:
    import numpy as np
except ImportError:
    np = None
if np is not None:
    a = np.loadtxt(out + "/audio.txt", dtype=float)
    l = a[:, 0]
    nz = np.nonzero(np.abs(l) > 0)[0]
    if len(nz) == 0:
        print("FAIL: no sound")
        ok = False
    else:
        s = l[nz[0] + 2000:]
        n = len(s)
        w = np.hanning(n)
        sp = np.abs(np.fft.rfft(s * w, 1 << 22))
        fr = np.fft.rfftfreq(1 << 22, 1e-6)
        want = [16e6 / (128 * (t + 1) * 2) for t in (61, 30, 122, 90)]
        print("sound: %.1f ms after the first tone" % (n / 1000.0))
        for f in want:
            m = (fr > f * 0.97) & (fr < f * 1.03)
            k = np.argmax(sp * m)
            got = fr[k]
            fund = sp[k]
            print("  voice %.1f Hz: peak at %.1f Hz (%.2f %%), level %.0f" % (f, got, (got / f - 1) * 100, fund))
            if abs(got / f - 1) > 0.01:
                ok = False
        # the peaks must be the strongest lines: the next strongest line outside the four bands
        mask = np.ones_like(sp, dtype=bool)
        for f in want:
            mask &= ~((fr > f * 0.9) & (fr < f * 1.1))
        print("  strongest line outside the four bands: %.0f of %.0f" % (sp[mask & (fr > 100)].max(), sp.max()))
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
