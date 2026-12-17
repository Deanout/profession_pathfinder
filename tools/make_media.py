#!/usr/bin/env python3
"""Generate UI textures (uncompressed 32-bit TGA, power-of-two sizes as WoW requires).

Usage: python3 -I tools/make_media.py
"""
import math
import os
import struct

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "ProfitPathfinder", "Media")


def write_tga(path, size, alpha_fn):
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 8 | 0x20)
    pixels = bytearray()
    for y in range(size):
        for x in range(size):
            a = max(0, min(255, round(alpha_fn(x + 0.5, y + 0.5) * 255)))
            pixels += bytes((255, 255, 255, a))  # BGRA, white; tinted in game with SetVertexColor
    with open(path, "wb") as f:
        f.write(header + pixels)


def circle(size, feather=1.0):
    r = size / 2

    def fn(x, y):
        d = math.hypot(x - r, y - r)
        return max(0.0, min(1.0, (r - d) / feather + 0.5))
    return fn


def rounded_square(size, radius, feather=1.0):
    def fn(x, y):
        # distance outside the inner rectangle shrunk by radius
        dx = max(radius - x, 0, x - (size - radius))
        dy = max(radius - y, 0, y - (size - radius))
        d = math.hypot(dx, dy)
        return max(0.0, min(1.0, (radius - d) / feather + 0.5))
    return fn


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    write_tga(os.path.join(OUT, "Circle.tga"), 64, circle(64))
    write_tga(os.path.join(OUT, "RoundSquare.tga"), 64, rounded_square(64, 12))
    print("wrote Media/Circle.tga, Media/RoundSquare.tga")
