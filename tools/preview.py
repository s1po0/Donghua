#!/usr/bin/env python3
"""Render a PNG preview of the island the game generates.

This is a pure-Python port of scripts/noise_field.gd and the height field in
scripts/world_generator.gd (they are kept in sync by hand - if you change the
formula in one place, change it in the other; the GDScript side is the game).

Usage:
    python3 tools/preview.py                 # writes docs/preview.png
    python3 tools/preview.py --peak 600 --seed 7 --out /tmp/big.png
"""
from __future__ import annotations

import argparse
import math
import struct
import zlib

TAU = math.pi * 2.0

# ---------------------------------------------------------------------------
# noise_field.gd port
# ---------------------------------------------------------------------------


class NoiseField:
    """Table-free gradient noise; identical to scripts/noise_field.gd."""

    def __init__(self, seed: int = 1337) -> None:
        self.seed = seed

    def _hash(self, x: int, y: int, salt: int) -> int:
        h = x * 374761393 + y * 668265263 + salt * 1274126177
        h &= 0xFFFFFFFFFFFFFFFF
        h = (h ^ (h >> 13)) & 0xFFFFFFFF
        h = (h * 1274126177) & 0xFFFFFFFF
        return (h ^ (h >> 16)) & 0xFFFF

    def _grad(self, x: int, y: int, salt: int):
        angle = self._hash(x, y, salt + self.seed) * (TAU / 65536.0)
        return math.cos(angle), math.sin(angle)

    @staticmethod
    def _fade(t: float) -> float:
        return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)

    def noise_2d(self, x: float, y: float, salt: int = 0) -> float:
        xi, yi = math.floor(x), math.floor(y)
        fx, fy = x - xi, y - yi
        g00 = self._grad(xi, yi, salt)
        g10 = self._grad(xi + 1, yi, salt)
        g01 = self._grad(xi, yi + 1, salt)
        g11 = self._grad(xi + 1, yi + 1, salt)
        v00 = g00[0] * fx + g00[1] * fy
        v10 = g10[0] * (fx - 1.0) + g10[1] * fy
        v01 = g01[0] * fx + g01[1] * (fy - 1.0)
        v11 = g11[0] * (fx - 1.0) + g11[1] * (fy - 1.0)
        u, v = self._fade(fx), self._fade(fy)
        nx0 = v00 + (v10 - v00) * u
        nx1 = v01 + (v11 - v01) * u
        return nx0 + (nx1 - nx0) * v

    def fbm(self, x: float, y: float, octaves: int = 5, lacunarity: float = 2.0,
            gain: float = 0.5, salt: int = 0) -> float:
        amp, freq, total, norm = 1.0, 1.0, 0.0, 0.0
        for o in range(octaves):
            total += amp * self.noise_2d(x * freq, y * freq, salt + o * 101)
            norm += amp
            amp *= gain
            freq *= lacunarity
        return total / norm if norm > 0 else 0.0

    def ridged(self, x: float, y: float, octaves: int = 4, salt: int = 0) -> float:
        amp, freq, total, norm = 0.5, 1.0, 0.0, 0.0
        for o in range(octaves):
            n = 1.0 - abs(self.noise_2d(x * freq, y * freq, salt + o * 37))
            total += n * n * amp
            norm += amp
            amp *= 0.5
            freq *= 2.0
        return max(0.0, min(1.0, total / max(norm, 1e-4)))

    @staticmethod
    def smoothstep(e0: float, e1: float, x: float) -> float:
        if e0 == e1:
            return 0.0 if x < e0 else 1.0
        t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
        return t * t * (3.0 - 2.0 * t)


# ---------------------------------------------------------------------------
# Height field (mirror of WorldGenerator)
# ---------------------------------------------------------------------------

SCALE = 0.0016
RIDGE = 1.05
FLOOR = -26.0
SEA = 0.0
LAND_PERCENTILE = 21.0     # percentile of the raw field that becomes sea level
PEAK_PERCENTILE = 99.5


def raw_field(nf: NoiseField, wx: float, wz: float, half: float, ridge: float) -> float:
    """Unscaled terrain 'potential'; higher = higher land."""
    r = min(1.0, math.hypot(wx, wz) / half)

    base = nf.fbm(wx * SCALE, wz * SCALE, 5, 2.0, 0.5, 0) * 0.5 + 0.5
    ridges = nf.ridged(wx * SCALE * 1.7, wz * SCALE * 1.7, 4, 11)
    detail = nf.fbm(wx * SCALE * 6.0, wz * SCALE * 6.0, 3, 2.0, 0.45, 31) * 0.08

    n = base * base * 1.15 + ridges * ridges * ridge * 0.9 + detail

    # Irregular coastline: warp the radius with low frequency noise.
    ang = math.atan2(wz, wx)
    warp = nf.noise_2d(math.cos(ang) * 2.2 + 9.1, math.sin(ang) * 2.2 - 3.4, 41)
    rr = min(1.0, r * (1.0 + 0.24 * warp))
    n *= 1.0 - nf.smoothstep(0.55, 1.0, rr)

    # River valleys.
    band = abs(nf.fbm(wx * SCALE * 0.8 + 4.2, wz * SCALE * 0.8 - 1.7, 3, 2.0, 0.5, 71))
    valley = 1.0 - nf.smoothstep(0.0, 0.16, band)
    n -= valley * 0.22 * (1.0 - rr)
    return n


def calibrate(nf: NoiseField, half: float, ridge: float, samples: int = 96):
    """Returns (lo, hi) so the map always fills [FLOOR, peak_height] nicely."""
    vals = []
    step = (half * 2.0) / (samples - 1)
    for y in range(samples):
        wz = -half + y * step
        for x in range(samples):
            wx = -half + x * step
            vals.append(raw_field(nf, wx, wz, half, ridge))
    vals.sort()
    lo = vals[int(len(vals) * LAND_PERCENTILE / 100.0)]
    hi = vals[min(len(vals) - 1, int(len(vals) * PEAK_PERCENTILE / 100.0))]
    return lo, hi


def height_at(nf: NoiseField, wx: float, wz: float, half: float,
              peak: float, ridge: float, lo: float, hi: float) -> float:
    n = raw_field(nf, wx, wz, half, ridge)
    e = max(0.0, min(1.0, (n - lo) / max(hi - lo, 1e-6)))
    return FLOOR + (peak - FLOOR) * e


# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

RAMP = [
    (0.00, (14, 38, 54)),      # deep water
    (0.09, (32, 74, 88)),      # shallow water
    (0.10, (198, 188, 160)),   # sand
    (0.18, (104, 132, 72)),    # grass
    (0.36, (72, 100, 58)),     # high grass
    (0.52, (86, 92, 74)),      # moss / slope
    (0.66, (132, 128, 118)),   # rock
    (0.80, (214, 222, 232)),   # snow
    (1.00, (252, 254, 255)),
]


def ramp(c: float) -> tuple[int, int, int]:
    c = max(0.0, min(1.0, c))
    for i in range(len(RAMP) - 1):
        a, ca = RAMP[i]
        b, cb = RAMP[i + 1]
        if a <= c <= b:
            t = (c - a) / (b - a)
            return tuple(int(ca[k] + (cb[k] - ca[k]) * t) for k in range(3))
    return RAMP[-1][1]


def write_png(path: str, width: int, height: int, pixels: bytearray) -> None:
    raw = bytearray()
    stride = width * 3
    for y in range(height):
        raw.append(0)
        raw += pixels[y * stride:(y + 1) * stride]

    def chunk(tag: bytes, data: bytes) -> bytes:
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def render(out: str, size: int, peak: float, ridge: float, seed: int,
           world_pixels: int) -> None:
    nf = NoiseField(seed)
    half = world_pixels * 0.5
    lo, hi = calibrate(nf, half, ridge)
    step = (half * 2.0) / size
    n = size + 1

    hs = [[0.0] * n for _ in range(n)]
    for y in range(n):
        wz = -half + y * step
        for x in range(n):
            wx = -half + x * step
            hs[y][x] = height_at(nf, wx, wz, half, peak, ridge, lo, hi)

    pixels = bytearray(size * size * 3)
    lx, ly, lz = -0.42, 0.80, -0.43
    for y in range(size):
        for x in range(size):
            h = (hs[y][x] + hs[y][x + 1] + hs[y + 1][x] + hs[y + 1][x + 1]) * 0.25
            dx = (hs[y][x + 1] - hs[y][x]) / step
            dy = (hs[y + 1][x] - hs[y][x]) / step
            if h < SEA:
                r, g, b = ramp(0.02 + 0.08 * min(1.0, (SEA - h) / 40.0))
                light = 1.0
            else:
                t = min(1.0, h / max(peak, 1.0))
                r, g, b = ramp(0.11 + 0.89 * (t ** 0.95))
                nx, ny, nz = -dx * 0.02, 1.0, -dy * 0.02
                ln = math.sqrt(nx * nx + ny * ny + nz * nz)
                lam = max(0.0, (nx * lx + ny * ly + nz * lz) / ln)
                light = 0.58 + 0.62 * lam
            i = (y * size + x) * 3
            pixels[i] = min(255, int(r * light))
            pixels[i + 1] = min(255, int(g * light))
            pixels[i + 2] = min(255, int(b * light))

    write_png(out, size, size, pixels)
    flat = [hs[y][x] for y in range(n) for x in range(n)]
    land = sum(1 for v in flat if v > SEA) / len(flat)
    print(f"wrote {out} ({size}x{size}, 1 px = {step:.2f} m)")
    print(f"height range {min(flat):.1f} .. {max(flat):.1f} m, "
          f"land {land * 100:.1f} %")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--size", type=int, default=900)
    ap.add_argument("--peak", type=float, default=420.0)
    ap.add_argument("--ridge", type=float, default=RIDGE)
    ap.add_argument("--seed", type=int, default=20240118)
    ap.add_argument("--world-pixels", type=int, default=3072)
    ap.add_argument("--out", default="docs/preview.png")
    args = ap.parse_args()
    render(args.out, args.size, args.peak, args.ridge, args.seed, args.world_pixels)


if __name__ == "__main__":
    main()
