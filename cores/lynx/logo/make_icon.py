#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes icon.rgb565 beside this file: the 32 x 32 tile of the host menu (RGB565, little endian, 2048 bytes; record 4 of the .cor).
Our own drawing, no third-party artwork: a wide handheld seen from the front (dark body, a screen with a rising diagonal of colour, a cross and two buttons)."""
import os
import struct

W = H = 32
img = [[(16, 20, 40)] * W for _ in range(H)]          # background

def rect(x0, y0, x1, y1, c):
    for y in range(y0, y1):
        for x in range(x0, x1):
            img[y][x] = c

rect(1, 9, 31, 25, (70, 72, 84))                      # body
rect(2, 10, 30, 24, (46, 48, 58))
rect(10, 11, 22, 23, (10, 12, 14))                    # screen frame
for y in range(12, 22):                               # the screen: a diagonal of colours
    for x in range(11, 21):
        t = ((x - 11) + (21 - y)) * 255 // 18
        img[y][x] = (t, 255 - abs(t * 2 - 255), 255 - t)
rect(4, 15, 8, 16, (200, 200, 210))                   # the cross
rect(5, 14, 7, 18, (200, 200, 210))
rect(5, 14, 7, 18, (200, 200, 210))
rect(24, 14, 26, 16, (230, 60, 60))                   # two buttons
rect(27, 17, 29, 19, (240, 200, 60))
out = bytearray()
for row in img:
    for r, g, b in row:
        out += struct.pack("<H", ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3))
open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "icon.rgb565"), "wb").write(out)
