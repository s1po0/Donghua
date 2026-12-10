#!/usr/bin/env python3
"""Render storyboard stills of episode 1 without a GPU.

The sandbox has no display, no GPU and no Chromium, so the browser build cannot
be screenshotted. Instead this tool renders the *same world* (the Python port of
the noise field in tools/preview.py) with a small software rasteriser: a
z-buffered terrain, a sky gradient with sun disc, height fog, plus stylised
silhouettes for the sets (palace, vault, rift, estate, characters, snake).

The result is not a frame from the game - it is a mood board / storyboard that
shows the composition of each shot: where the camera stands, what it looks at,
the light, the weather.

Usage:
    python3 tools/storyboard.py                  # writes docs/story/*.png
    python3 tools/storyboard.py --size 1280 --shot 1
"""

from __future__ import annotations

import argparse
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from preview import NoiseField, TAU  # noqa: E402  (same noise kernel)

SEA = 0.0
FLOOR = -26.0
PEAK = 420.0
RIDGE = 1.05
SCALE = 0.0016
LAND_PCT = 21.0
PEAK_PCT = 99.5
SEED = 20240118


# ---------------------------------------------------------------------------
# Height field (identical to world_generator.gd / web/world.js)
# ---------------------------------------------------------------------------

def raw_field(nf: NoiseField, wx: float, wz: float, half: float) -> float:
    s = SCALE
    r = min(max(math.hypot(wx, wz) / half, 0.0), 1.0)
    base = nf.fbm(wx * s, wz * s, 5, 2.0, 0.5, 0) * 0.5 + 0.5
    ridges = nf.ridged(wx * s * 1.7, wz * s * 1.7, 4, 11)
    detail = nf.fbm(wx * s * 6.0, wz * s * 6.0, 3, 2.0, 0.45, 31) * 0.08

    n = base * base * 1.15 + ridges * ridges * RIDGE * 0.9 + detail

    ang = math.atan2(wz, wx)
    warp = nf.noise_2d(math.cos(ang) * 2.2 + 9.1, math.sin(ang) * 2.2 - 3.4, 41)
    rr = min(1.0, r * (1.0 + 0.24 * warp))
    n *= 1.0 - _smoothstep(0.55, 1.0, rr)

    band = abs(nf.fbm(wx * s * 0.8 + 4.2, wz * s * 0.8 - 1.7, 3, 2.0, 0.5, 71))
    valley = 1.0 - _smoothstep(0.0, 0.16, band)
    n -= valley * 0.22 * (1.0 - rr)
    return n


def _smoothstep(e0: float, e1: float, x: float) -> float:
    if e0 == e1:
        return 0.0 if x < e0 else 1.0
    t = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def build_heightfield(size: int, world_half: float = 1536.0,
                      flatten=None, smooth: int = 0) -> np.ndarray:
    """Returns a size x size float array of metres.

    `size` is the sampling grid; `world_half` is the island's half-extent in
    metres (the game uses 1024 * 3 / 2 = 1536), so a coarse grid still maps onto
    a full-size island.
    """
    nf = NoiseField(SEED)
    half = world_half

    # Coarse calibration -> percentile remap.
    samples = 72
    step = (half * 2.0) / (samples - 1)
    vals = []
    for j in range(samples):
        wz = -half + j * step
        for i in range(samples):
            wx = -half + i * step
            vals.append(raw_field(nf, wx, wz, half))
    vals.sort()
    lo = vals[int(len(vals) * LAND_PCT / 100.0)]
    hi = vals[min(len(vals) - 1, int(len(vals) * PEAK_PCT / 100.0))]
    hi = max(hi, lo + 1e-4)

    out = np.empty((size, size), dtype=np.float32)
    texel = (half * 2.0) / (size - 1)
    for j in range(size):
        wz = -half + j * texel
        row = out[j]
        for i in range(size):
            wx = -half + i * texel
            n = raw_field(nf, wx, wz, half)
            e = min(max((n - lo) / (hi - lo), 0.0), 1.0)
            row[i] = SEA + FLOOR + (SEA + PEAK - (SEA + FLOOR)) * e

    # A light separable blur knocks the needle-sharp spikes off the ridged
    # noise: mountains keep their shape but read as rock, not as a pincushion.
    for _ in range(smooth):
        out = (np.roll(out, 1, 0) + 2.0 * out + np.roll(out, -1, 0)) * 0.25
        out = (np.roll(out, 1, 1) + 2.0 * out + np.roll(out, -1, 1)) * 0.25

    # Level shelves for the sets. flatten = [(x, z, radius, target|None), ...]
    if flatten:
        gx = np.linspace(-half, half, size)
        X, Z = np.meshgrid(gx, gx)
        for (fx, fz, radius, target) in flatten:
            d = np.hypot(X - fx, Z - fz)
            inner = d <= radius
            if target is None:
                target = float(np.median(out[d <= radius * 1.1])) if inner.any() else 0.0
            w = 1.0 - np.clip((d - radius) / (radius * 0.55), 0.0, 1.0)
            w = w * w * (3.0 - 2.0 * w)
            # Keep the rim from folding back on itself: blend toward the shelf.
            out = out + (target - out) * w
    return out


WORLD_HALF = 1536.0


def sample_height_vec(field: np.ndarray, x: np.ndarray, z: np.ndarray) -> np.ndarray:
    """Vectorised bilinear lookup; same result as sample_height()."""
    size = field.shape[0]
    half = WORLD_HALF
    texel = (half * 2.0) / (size - 1)
    px = np.clip((x + half) / texel, 0.0, size - 2.0)
    pz = np.clip((z + half) / texel, 0.0, size - 2.0)
    x0 = px.astype(np.int32)
    z0 = pz.astype(np.int32)
    fx = px - x0
    fz = pz - z0
    h00 = field[z0, x0]
    h10 = field[z0, x0 + 1]
    h01 = field[z0 + 1, x0]
    h11 = field[z0 + 1, x0 + 1]
    a = h00 + (h10 - h00) * fx
    b = h01 + (h11 - h01) * fx
    return a + (b - a) * fz


def sample_height(field: np.ndarray, x: float, z: float) -> float:
    size = field.shape[0]
    half = WORLD_HALF
    texel = (half * 2.0) / (size - 1)
    px = min(max((x + half) / texel, 0.0), size - 2.0)
    pz = min(max((z + half) / texel, 0.0), size - 2.0)
    x0, z0 = int(px), int(pz)
    fx, fz = px - x0, pz - z0
    h00 = field[z0, x0]
    h10 = field[z0, x0 + 1]
    h01 = field[z0 + 1, x0]
    h11 = field[z0 + 1, x0 + 1]
    a = h00 + (h10 - h00) * fx
    b = h01 + (h11 - h01) * fx
    return float(a + (b - a) * fz)


def ground_color(h: float, slope: float) -> tuple[float, float, float]:
    sand = (0.72, 0.66, 0.51)
    grass = (0.30, 0.42, 0.24)
    moss = (0.24, 0.35, 0.27)
    rock = (0.42, 0.40, 0.37)
    snow = (0.91, 0.94, 0.96)
    bed = (0.10, 0.16, 0.15)

    if h < SEA - 4:
        c = bed
    elif h < SEA + 3.5:
        c = sand
    elif h > SEA + PEAK * 0.72:
        c = snow
    elif h > SEA + PEAK * 0.55:
        c = moss
    else:
        c = grass

    if h >= SEA - 1.0:
        k = min(max((slope - 0.35) * 2.4, 0.0), 1.0)
        c = (c[0] + (rock[0] - c[0]) * k,
             c[1] + (rock[1] - c[1]) * k,
             c[2] + (rock[2] - c[2]) * k)
    return c


# ---------------------------------------------------------------------------
# Camera
# ---------------------------------------------------------------------------

class Camera:
    def __init__(self, pos, target, fov_deg=52.0, aspect=16 / 9):
        self.pos = np.array(pos, dtype=np.float64)
        fwd = np.array(target, dtype=np.float64) - self.pos
        fwd /= np.linalg.norm(fwd)
        up = np.array([0.0, 1.0, 0.0])
        right = np.cross(fwd, up)
        right /= np.linalg.norm(right)
        true_up = np.cross(right, fwd)
        self.fwd, self.right, self.up = fwd, right, true_up
        self.aspect = aspect
        self.fov = math.radians(fov_deg)

    def rays(self, w: int, h: int):
        """Returns (dx, dy, dz) arrays of unit ray directions."""
        th = math.tan(self.fov * 0.5)
        xs = (np.arange(w) + 0.5) / w * 2.0 - 1.0
        ys = 1.0 - (np.arange(h) + 0.5) / h * 2.0
        xs = xs * th * self.aspect
        ys = ys * th
        X, Y = np.meshgrid(xs, ys)
        d = (self.fwd[None, None, :]
             + self.right[None, None, :] * X[..., None]
             + self.up[None, None, :] * Y[..., None])
        d /= np.linalg.norm(d, axis=2, keepdims=True)
        return d


def raycast_terrain(field: np.ndarray, cam: Camera, w: int, h: int,
                    max_dist: float = 6000.0, steps: int = 180):
    """March the height field. Returns hit mask, distance, height."""
    d = cam.rays(w, h)
    dx, dy, dz = d[..., 0], d[..., 1], d[..., 2]

    t = np.full((h, w), 2.0, dtype=np.float64)
    step = np.full((h, w), 20.0, dtype=np.float64)
    hit = np.zeros((h, w), dtype=bool)
    hit_t = np.full((h, w), np.inf)
    hit_h = np.zeros((h, w))

    ox, oy, oz = cam.pos
    for _ in range(steps):
        active = (~hit) & (t < max_dist)
        if not active.any():
            break
        x = ox + dx * t
        z = oz + dz * t
        y = oy + dy * t
        gh = sample_height_vec(field, x, z)
        below = (y <= gh) & active
        if below.any():
            hit_t[below] = t[below]
            hit_h[below] = gh[below]
            hit[below] = True
        # Adaptive step: far away, step harder; also speed up when high above.
        above_ratio = np.clip((y - gh) / 40.0, 1.3, 30.0)
        t = np.where(active, t + step * above_ratio, t)
    return hit, hit_t, hit_h


def shade(field, cam, w, h, sun_dir, sun_col, sky_top, sky_hor,
          fog_col, fog_density, exposure=1.0, name="", return_depth=False):
    d = cam.rays(w, h)
    hit, t, gh = raycast_terrain(field, cam, w, h)

    # --- Sky ---
    ydir = np.clip(d[..., 1], -1.0, 1.0)
    sky_mix = np.clip(ydir * 1.6 + 0.15, 0.0, 1.0) ** 0.75
    img = (np.array(sky_hor)[None, None, :]
           + (np.array(sky_top) - np.array(sky_hor))[None, None, :] * sky_mix[..., None])

    # Sun disc + halo
    cosang = d @ np.array(sun_dir)
    sun_mask = np.clip(cosang, 0.0, 1.0)
    img += np.array(sun_col)[None, None, :] * (sun_mask ** 900.0)[..., None] * 6.0
    img += np.array(sun_col)[None, None, :] * (sun_mask ** 14.0)[..., None] * 0.22

    # --- Terrain ---
    if hit.any():
        hx = cam.pos[0] + d[..., 0] * t
        hz = cam.pos[2] + d[..., 2] * t

        # Normal from finite differences of the height field.
        # eps must be at least one texel, otherwise the noise turns into spikes.
        # A long baseline gives the slope a viewer actually perceives; a
        # texel-sized one picks up fractal detail and turns everything to rock.
        eps = 26.0
        hxp = sample_height_vec(field, hx + eps, hz)
        hzp = sample_height_vec(field, hx, hz + eps)
        nx = -(hxp - gh) / eps
        nz = -(hzp - gh) / eps
        n = np.stack([nx, np.ones_like(nx), nz], axis=2)
        n /= np.linalg.norm(n, axis=2, keepdims=True)

        # Tangent of the slope, as an angle in radians (0 = flat, 1.57 = cliff).
        slope = np.arctan(np.sqrt(nx * nx + nz * nz))

        lmb = np.clip((n * np.array(sun_dir)[None, None, :]).sum(axis=2), 0.0, 1.0)
        lmb = lmb ** 0.8
        # Sky dome fill: strongest facing up, plus a softer wrap-around term so
        # faces turned away from the sun are not pitch black.
        up_dot = np.clip(n[..., 1], 0.0, 1.0)
        amb = 0.26 + 0.34 * up_dot

        colors = np.zeros((h, w, 3))
        # Vectorised ground colour by band.
        def band(mask, col):
            colors[mask] = np.array(col)[None, :]

        sea_mask = hit & (gh < SEA - 4)
        beach = hit & (gh >= SEA - 4) & (gh < SEA + 3.5)
        snow = hit & (gh > SEA + PEAK * 0.88) & (slope < 0.55)
        mossb = hit & (gh > SEA + PEAK * 0.62) & ~snow
        grassb = hit & ~sea_mask & ~beach & ~snow & ~mossb

        band(hit, (0.26, 0.40, 0.22))
        band(beach, (0.72, 0.66, 0.51))
        band(sea_mask, (0.10, 0.16, 0.15))
        band(snow, (0.91, 0.94, 0.96))
        band(mossb, (0.22, 0.33, 0.25))
        band(grassb, (0.26, 0.40, 0.22))

        rockmix = np.clip((slope - 0.95) * 2.6, 0.0, 1.0) * hit
        colors = colors + (np.array((0.42, 0.40, 0.37))[None, None, :] - colors) * rockmix[..., None]

        lit = colors * (lmb[..., None] * np.array(sun_col)[None, None, :] * 1.35
                        + amb[..., None] * np.array((0.46, 0.56, 0.68))[None, None, :])

        # Water elsewhere: fill below sea with a flat shaded plate.
        # (Done after fog so the horizon reads correctly.)

        # Distance fog on the terrain.
        fog = 1.0 - np.exp(-fog_density * t)
        fog = np.clip(fog, 0.0, 1.0) ** 0.75
        lit = lit + (np.array(fog_col)[None, None, :] - lit) * fog[..., None]

        img = np.where(hit[..., None], lit, img)

        # --- Sea plate: where the ray missed but points below the horizon ---
        below_horizon = (~hit) & (d[..., 1] < -0.001)
        if below_horizon.any():
            tt = np.where(below_horizon, -cam.pos[1] / np.minimum(d[..., 1], -1e-4), np.inf)
            valid = below_horizon & (tt < 60000.0)
            water_col = np.array((0.10, 0.21, 0.24))
            # Fresnel-ish: grazing angles pick up the sky.
            graz = np.clip(-d[..., 1], 0.0, 1.0)
            sky_ref = np.array(sky_hor)
            wc = water_col[None, None, :] + (sky_ref[None, None, :] - water_col[None, None, :]) * (1.0 - graz[..., None]) * 0.8
            # Sun glitter
            spec = np.clip(d @ np.array(sun_dir), 0.0, 1.0) ** 300.0
            wc = wc + np.array(sun_col)[None, None, :] * spec[..., None] * 3.0
            fw = 1.0 - np.exp(-fog_density * tt)
            wc = wc + (np.array(fog_col)[None, None, :] - wc) * np.clip(fw, 0.0, 1.0)[..., None]
            img = np.where(valid[..., None], wc, img)

    img = img * exposure
    # Saturation boost: keep the ink-and-jade palette from turning to grey.
    lum = img @ np.array([0.2126, 0.7152, 0.0722])
    img = lum[..., None] + (img - lum[..., None]) * 1.35
    # Filmic-ish tonemap + vignette.
    img = img / (1.0 + img)
    img = np.clip(img, 0.0, 1.0) ** (1 / 2.2)

    yy, xx = np.mgrid[0:h, 0:w]
    vx = (xx - w * 0.5) / (w * 0.5)
    vy = (yy - h * 0.5) / (h * 0.5)
    vig = 1.0 - 0.35 * (vx * vx + vy * vy) * 0.5
    img = np.clip(img * vig[..., None], 0.0, 1.0)
    out = (img * 255).astype(np.uint8)
    if return_depth:
        return out, t
    return out


# ---------------------------------------------------------------------------
# Silhouette overlays (sets + cast)
# ---------------------------------------------------------------------------

def draw_rect(img, cam, w, h, center, size, color, depth_hint=True):
    """Draws an axis-aligned box as a screen-space silhouette."""
    cx, cy, cz = center
    sx, sy, sz = size
    corners = []
    for dx in (-0.5, 0.5):
        for dy in (0.0, 1.0):
            for dz in (-0.5, 0.5):
                corners.append((cx + dx * sx, cy + dy * sy, cz + dz * sz))
    pts = []
    for p in corners:
        v = np.array(p) - cam.pos
        z = v @ cam.fwd
        if z <= 0.5:
            return
        th = math.tan(cam.fov * 0.5)
        px = (v @ cam.right) / (z * th * cam.aspect)
        py = (v @ cam.up) / (z * th)
        pts.append(((px + 1) * 0.5 * w, (1 - py) * 0.5 * h))
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    x0, x1 = int(max(min(xs), 0)), int(min(max(xs), w - 1))
    y0, y1 = int(max(min(ys), 0)), int(min(max(ys), h - 1))
    if x1 <= x0 or y1 <= y0:
        return
    img[y0:y1, x0:x1] = (img[y0:y1, x0:x1] * 0.45
                         + np.array(color)[None, None, :] * 255 * 0.55)


def draw_disc(img, cam, w, h, center, radius, color):
    v = np.array(center) - cam.pos
    z = v @ cam.fwd
    if z <= 0.5:
        return
    th = math.tan(cam.fov * 0.5)
    px = (v @ cam.right) / (z * th * cam.aspect)
    py = (v @ cam.up) / (z * th)
    cx = (px + 1) * 0.5 * w
    cy = (1 - py) * 0.5 * h
    r = radius / (z * th) * h * 0.5
    yy, xx = np.mgrid[0:h, 0:w]
    mask = (xx - cx) ** 2 + (yy - cy) ** 2 < r * r
    img[mask] = np.array(color) * 255


def draw_snake(img, cam, w, h, origin, t, segments=40, length=130.0):
    pts = []
    for i in range(segments):
        u = i / (segments - 1)
        x = math.sin(u * 6.2 + t * 1.35) * length * 0.30 * u
        y = math.sin(u * 3.9 - t * 0.85) * length * 0.16 * u + math.sin(u * 10.0 + t * 2.1) * 4
        z = -u * length
        pts.append(np.array([origin[0] + x, origin[1] + y, origin[2] + z]))
    th = math.tan(cam.fov * 0.5)
    prev = None
    for i, p in enumerate(pts):
        v = p - cam.pos
        zz = v @ cam.fwd
        if zz <= 0.5:
            prev = None
            continue
        px = (v @ cam.right) / (zz * th * cam.aspect)
        py = (v @ cam.up) / (zz * th)
        sx = int((px + 1) * 0.5 * w)
        sy = int((1 - py) * 0.5 * h)
        if prev is not None:
            x0, y0 = prev
            n = max(abs(sx - x0), abs(sy - y0), 1)
            r = max(int(2.2 * (1 - i / segments) * 6), 1)
            for k in range(n + 1):
                xx = int(x0 + (sx - x0) * k / n)
                yy = int(y0 + (sy - y0) * k / n)
                y0c, y1c = max(yy - r, 0), min(yy + r, h)
                x0c, x1c = max(xx - r, 0), min(xx + r, w)
                if y1c > y0c and x1c > x0c:
                    img[y0c:y1c, x0c:x1c] = np.array((0.12, 0.42, 0.29)) * 255
        prev = (sx, sy)


# ---------------------------------------------------------------------------
# Shots
# ---------------------------------------------------------------------------

def write_png(path: str, arr: np.ndarray) -> None:
    """Minimal PNG writer (no PIL needed)."""
    import struct
    import zlib

    h, w, _ = arr.shape
    raw = b"".join(b"\x00" + arr[y].tobytes() for y in range(h))

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 6))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


SHOTS = [
    # id, title, camera pos, look target, sun elev/azim, sky top, horizon,
    # fog colour, fog density, exposure, extras
    dict(i=1, name="01-transmigration",
         cam=(1500, 900, 1700), look=(0, 520, -180),
         sun=(26, 300), top=(0.03, 0.04, 0.10), hor=(0.26, 0.20, 0.34),
         fog=(0.18, 0.16, 0.28), fd=0.00004, exp=0.9,
         extras=dict(rift=(0, 640, -520), snake=True)),
    dict(i=2, name="02-rebirth",
         cam=(1180, 780, 1320), look=(0, 150, 0),
         sun=(36, 100), top=(0.09, 0.16, 0.30), hor=(0.62, 0.72, 0.84),
         fog=(0.72, 0.78, 0.86), fd=0.00005, exp=0.82,
         extras=dict(palace=True, pillar=True)),
    dict(i=3, name="03-vault",
         cam=(-9, 6.5, 9), look=(0, 3.0, 0),
         sun=(70, 40), top=(0.02, 0.03, 0.05), hor=(0.05, 0.08, 0.10),
         fog=(0.04, 0.06, 0.08), fd=0.02, exp=0.95,
         extras=dict(vault=True)),
    dict(i=4, name="04-plot",
         cam=(1450, 820, -1350), look=(0, 130, 0),
         sun=(12, 260), top=(0.02, 0.03, 0.07), hor=(0.16, 0.14, 0.19),
         fog=(0.10, 0.11, 0.16), fd=0.00006, exp=0.95,
         extras=dict(estate=True, assassins=True)),
    dict(i=5, name="05-raid",
         cam=(1500, 760, -1420), look=(120, 120, 60),
         sun=(4, 250), top=(0.015, 0.02, 0.045), hor=(0.38, 0.13, 0.06),
         fog=(0.28, 0.11, 0.07), fd=0.0003, exp=1.0,
         extras=dict(estate=True, palace=True, assassins=True, fires=True)),
    dict(i=6, name="06-awakening",
         cam=(560, 470, 700), look=(0, 250, 20),
         sun=(6, 265), top=(0.02, 0.03, 0.06), hor=(0.44, 0.15, 0.07),
         fog=(0.34, 0.13, 0.08), fd=0.00009, exp=0.95,
         extras=dict(palace=True, gold=True, fires=True)),
]


def render_shot(shot: dict, field: np.ndarray, w: int, h: int) -> np.ndarray:
    elev, azim = shot["sun"]
    er = math.radians(elev)
    ar = math.radians(azim)
    sun_dir = (math.cos(ar) * math.cos(er), math.sin(er), math.sin(ar) * math.cos(er))
    sun_col = (1.0, 0.72, 0.48) if elev < 12 else (1.0, 0.94, 0.86)

    cam = Camera(shot["cam"], shot["look"], fov_deg=52.0, aspect=w / h)
    img = shade(field, cam, w, h, sun_dir, sun_col,
                shot["top"], shot["hor"], shot["fog"], shot["fd"],
                exposure=shot["exp"], name=shot["name"])

    ex = shot.get("extras", {})

    if ex.get("rift"):
        draw_disc(img, cam, w, h, ex["rift"], 96, (1.0, 0.82, 0.42))
    if ex.get("snake"):
        draw_snake(img, cam, w, h, (0, 620, -520), t=2.0)
    if ex.get("palace"):
        draw_rect(img, cam, w, h, (0, 248, 0), (150, 78, 120), (0.42, 0.12, 0.10))
        draw_rect(img, cam, w, h, (0, 292, 0), (96, 22, 70), (0.14, 0.15, 0.18))
        if ex.get("gold"):
            for dx in (-26, -9, 9, 26):
                draw_rect(img, cam, w, h, (dx, 232, 46), (7, 44, 7), (0.86, 0.72, 0.30))
    if ex.get("pillar"):
        draw_rect(img, cam, w, h, (0, 660, -8), (13, 420, 13), (1.0, 0.94, 0.68))
        draw_rect(img, cam, w, h, (0, 660, -8), (26, 420, 26), (0.85, 0.72, 0.40))
    if ex.get("estate"):
        draw_rect(img, cam, w, h, (420, 88, 380), (150, 40, 150), (0.20, 0.10, 0.10))
    if ex.get("assassins"):
        for k in range(8):
            a = TAU * k / 8
            draw_rect(img, cam, w, h,
                      (420 + math.cos(a) * 70, 96, 380 + math.sin(a) * 70),
                      (5, 26, 5), (0.07, 0.07, 0.09))
    if ex.get("fires"):
        for k in range(6):
            a = TAU * k / 6 + 0.3
            draw_disc(img, cam, w, h,
                      (420 + math.cos(a) * 90, 92, 380 + math.sin(a) * 90),
                      26, (1.0, 0.52, 0.16))
    if ex.get("vault"):
        draw_rect(img, cam, w, h, (0, 4.5, -9), (18, 9, 1), (0.16, 0.16, 0.20))
        for side in (-1, 1):
            draw_rect(img, cam, w, h, (side * 7.4, 5.0, 0), (2.4, 6.5, 14), (0.20, 0.14, 0.10))
            for lvl in range(4):
                for k in range(7):
                    draw_disc(img, cam, w, h,
                              (side * 7.9, 2.1 + lvl * 1.7, -7 + k * 2.3),
                              0.26, (0.45, 0.85, 1.0))
    return img


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", type=int, default=720, help="render width in px")
    ap.add_argument("--field", type=int, default=512, help="height field resolution")
    ap.add_argument("--out", default="docs/story")
    ap.add_argument("--shot", type=int, default=0, help="render a single shot")
    args = ap.parse_args()

    os.makedirs(args.out, exist_ok=True)
    print(f"building {args.field}x{args.field} height field ...")
    field = build_heightfield(args.field)
    print(f"  land: {(field > SEA).mean() * 100:.1f} %   "
          f"range {field.min():.0f} .. {field.max():.0f} m")

    w = args.size
    h = int(w * 9 / 16)
    todo = SHOTS if args.shot == 0 else [s for s in SHOTS if s["i"] == args.shot]
    for shot in todo:
        img = render_shot(shot, field, w, h)
        path = os.path.join(args.out, f"{shot['name']}.png")
        write_png(path, img)
        print(f"  wrote {path}  ({w}x{h})")


if __name__ == "__main__":
    main()
