#!/usr/bin/env python3
"""Small z-buffered box rasteriser for the sets (palace, vault, raid, rift).

The storyboard's overlays were flat screen-space rectangles: fine for a mood
board, useless in motion. This draws real axis-aligned boxes with per-face
lighting and a depth test against the already-rendered terrain, so a wall
behind a hill is correctly hidden and the camera can fly past the sets.

Everything is numpy and pure CPU - no GPU, no OpenGL, no browser.
"""

from __future__ import annotations

import math

import numpy as np


def _rot_y(p, pivot, deg):
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    x, y, z = p[0] - pivot[0], p[1] - pivot[1], p[2] - pivot[2]
    return (pivot[0] + x * c + z * s, pivot[1] + y, pivot[2] - x * s + z * c)


# ---------------------------------------------------------------------------
# Procedural surface texture
# ---------------------------------------------------------------------------

def _h2(i, j):
    """Cheap deterministic hash -> [0, 1)."""
    h = (i * 374761393 + j * 668265263) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((h ^ (h >> 16)) & 0xFFFFFF) / 16777216.0


def _vn(x, z, scale):
    fx, fz = x / scale, z / scale
    x0, z0 = np.floor(fx), np.floor(fz)
    tx, tz = fx - x0, fz - z0
    tx = tx * tx * (3.0 - 2.0 * tx)
    tz = tz * tz * (3.0 - 2.0 * tz)
    x0 = x0.astype(np.int64)
    z0 = z0.astype(np.int64)
    a = _h2(x0, z0) + (_h2(x0 + 1, z0) - _h2(x0, z0)) * tx
    b = _h2(x0, z0 + 1) + (_h2(x0 + 1, z0 + 1) - _h2(x0, z0 + 1)) * tx
    return a + (b - a) * tz


def _surface(px, py, pz, n_world, lam):
    """Triplanar-ish detail in [0.72, 1.18]: grain, plaster mottle, coursing."""
    ax, ay, az = abs(n_world[0]), abs(n_world[1]), abs(n_world[2])
    # Pick the two world axes that lie *in* the face, per pixel.
    u = px * (1 - ax) + pz * ax
    v = py
    w = pz * az + px * (1 - az)
    grain = (_vn(u, v, 1.6) * 0.45 + _vn(u, w, 0.55) * 0.30
             + _vn(u * 0.5, v * 2.0, 4.5) * 0.25)
    # Horizontal coursing on vertical faces, like cut stone.
    course = 0.5 + 0.5 * np.sin(py * 2.2 + _h2(np.int64(0), np.int64(0)))
    base = 0.80 + 0.36 * grain
    stone = 0.94 + 0.10 * course
    k = np.clip(1.0 - ay, 0.0, 1.0)          # vertical faces get coursing
    return base * (1.0 - k * 0.6) + base * stone * (k * 0.6)

def plane_normal(a, b, c):
    n = np.cross(b - a, c - a)
    ln = np.linalg.norm(n)
    return n / ln if ln > 1e-9 else np.array((0.0, 1.0, 0.0))


def _raster_tri(out, zbuf, cam, w, h, th, aspect, tri_pts,
                n_world, lam, sun, sun_col, amb, color, glow, emissive, rough,
                fog_col, fog_density, exposure, _unused=None):
    """Z-tests and fills one triangle of world points."""
    v = [p - cam.pos for p in tri_pts]
    zs = [vv @ cam.fwd for vv in v]
    if min(zs) <= 0.35:
        return
    pts = []
    for vv, zz in zip(v, zs):
        px = (vv @ cam.right) / (zz * th * aspect)
        py = (vv @ cam.up) / (zz * th)
        pts.append(((px + 1) * 0.5 * w, (1 - py) * 0.5 * h))

    x0 = int(max(min(p[0] for p in pts), 0))
    x1 = int(min(max(p[0] for p in pts), w - 1))
    y0 = int(max(min(p[1] for p in pts), 0))
    y1 = int(min(max(p[1] for p in pts), h - 1))
    if x1 <= x0 or y1 <= y0:
        return

    p0, p1, p2 = pts
    yy, xx = np.mgrid[y0:y1 + 1, x0:x1 + 1]
    sx = xx.astype(np.float64) + 0.5
    sy = yy.astype(np.float64) + 0.5

    def edge(a, b):
        return ((b[0] - a[0]) * (sy - a[1]) - (b[1] - a[1]) * (sx - a[0]))

    area = ((p1[0] - p0[0]) * (p2[1] - p0[1])
            - (p1[1] - p0[1]) * (p2[0] - p0[0]))
    if abs(area) < 1e-9:
        return
    e0, e1, e2 = edge(p0, p1), edge(p1, p2), edge(p2, p0)
    if area < 0:
        e0, e1, e2 = -e0, -e1, -e2
    inside = (e0 >= 0) & (e1 >= 0) & (e2 >= 0)
    if not inside.any():
        return

    pn = plane_normal(np.array(tri_pts[0]), np.array(tri_pts[1]),
                      np.array(tri_pts[2]))
    d0 = pn @ tri_pts[0]
    denom = pn @ cam.fwd
    if abs(denom) < 1e-9:
        return
    dirs = (cam.fwd[None, None, :]
            + cam.right[None, None, :]
            * (((sx / w) * 2 - 1) * th * aspect)[..., None]
            + cam.up[None, None, :]
            * ((1 - (sy / h) * 2) * th)[..., None])
    tface = (d0 - pn @ cam.pos) / (dirs @ pn)
    tface = np.where(np.isfinite(tface), tface, np.inf)

    sub = zbuf[y0:y1 + 1, x0:x1 + 1]
    take = inside & (tface > 0.35) & (tface < sub)
    if not take.any():
        return

    # World position of each pixel: the plane hit, per pixel, so the surface
    # can be textured instead of being one flat colour.
    tsurf = np.where(np.isfinite(tface), tface, 0.0)
    ox, oy, oz = cam.pos
    px = ox + dirs[..., 0] * tsurf
    py = oy + dirs[..., 1] * tsurf
    pz = oz + dirs[..., 2] * tsurf

    fog = 1.0 - math.exp(-fog_density * float(np.median(tface[take])))
    fog = min(max(fog, 0.0), 1.0) ** 0.75
    if emissive:
        # Light sources keep their hue and run through a bright tonemap, so a
        # flame tip goes pale and hot instead of flat orange.
        shade_col = lam + (fog_col - lam) * (fog * 0.5)
        shade_col = shade_col / (1.0 + shade_col * 0.65)
        # then lift, so emitters still look brighter than the lit geometry
        shade_col = np.clip(shade_col * 1.45, 0.0, 1.0)
        shade_img = np.broadcast_to(np.clip(shade_col, 0.0, 1.0),
                                    px.shape + (3,)).copy()
    else:
        shade_col = lam + (fog_col - lam) * fog
        # Triplanar procedural surface: stone grain, plaster, timber, roof tiles.
        tex = _surface(px, py, pz, n_world, lam)
        shade_col = shade_col[None, None, :] * tex[..., None]
        shade_col = np.clip(shade_col * exposure, 0.0, 1.0) ** (1 / 2.2)
        shade_img = np.broadcast_to(np.clip(shade_col, 0.0, 1.0),
                                    px.shape + (3,)).copy()

    # A hairline darkening at the silhouette edge reads as a drawn ink line:
    # the thing that makes flat-shaded geometry look illustrated rather than
    # like untextured boxes.
    edge_soft = (e0 / max(abs(area), 1e-6), e1 / max(abs(area), 1e-6),
                 e2 / max(abs(area), 1e-6))
    rim = np.minimum(np.minimum(edge_soft[0], edge_soft[1]), edge_soft[2])
    ink = np.clip(rim / 0.035, 0.0, 1.0)[..., None]
    shade_img = shade_img * (0.55 + 0.45 * ink)

    target = out[y0:y1 + 1, x0:x1 + 1]
    target[take] = shade_img[take]
    sub[take] = tface[take]


class SetPass:
    """Accumulates boxes, then rasterises them in one go."""

    def __init__(self, cam, w, h, sun_dir, sun_col, fog_col, fog_density,
                 exposure=1.0, cull=True, ambient=None):
        self.cam = cam
        self.w, self.h = w, h
        self.sun = np.array(sun_dir, dtype=np.float64)
        self.sun /= np.linalg.norm(self.sun)
        self.sun_col = np.array(sun_col, dtype=np.float64)
        self.fog_col = np.array(fog_col, dtype=np.float64)
        self.fog_density = fog_density
        self.exposure = exposure
        self.cull = cull
        self.ambient = np.array(ambient if ambient is not None
                                else (0.30, 0.38, 0.50), dtype=np.float64)
        self.boxes = []

    # -- building -----------------------------------------------------------
    def box(self, center, size, color, yaw=0.0, pivot=None, glow=0.0,
            emissive=False, rough=1.0):
        """Adds an axis-aligned (optionally yaw-rotated) box.

        center: (x, y, z) of the box's *centre*.
        size:   (sx, sy, sz) full extents.
        glow:   0..1, adds self-illumination (lamps, lava, shockwave).
        """
        self.boxes.append((np.array(center, float), np.array(size, float),
                           np.array(color, float), float(yaw),
                           None if pivot is None else np.array(pivot, float),
                           float(glow), bool(emissive), float(rough)))
        return self

    def pyramid(self, base, size, color, h_parts=4, overhang=1.14, **kw):
        """A hipped roof: shrinking slabs on top of each other."""
        sx, height, sz = size
        y = base[1]
        for i in range(h_parts):
            f = 1.0 - i / h_parts * 0.72
            part_h = height / h_parts
            sp = overhang if i == 0 else 1.0
            self.box((base[0], y + part_h * 0.5, base[2]),
                     (sx * f * sp, part_h, sz * f * sp), color, **kw)
            y += part_h
        return self

    def stack(self, base, size, color, n=1, gap=0.0, **kw):
        """n boxes stacked upward from `base` (which is the bottom centre)."""
        for i in range(n):
            c = (base[0], base[1] + size[1] * 0.5 + i * (size[1] + gap), base[2])
            self.box(c, size, color, **kw)
        return self

    # -- rasterising --------------------------------------------------------
    def render(self, img, depth):
        if not self.boxes:
            return img
        out = img.astype(np.float64) / 255.0
        cam = self.cam
        th = math.tan(cam.fov * 0.5)
        aspect = cam.aspect
        w, h = self.w, self.h
        zbuf = np.asarray(depth, dtype=np.float64).copy()
        sky_depth = np.inf

        # Faces: (corner indices, normal)
        faces = (
            ((0, 1, 3, 2), (-1, 0, 0)),
            ((4, 6, 7, 5), (1, 0, 0)),
            ((0, 4, 5, 1), (0, 0, -1)),
            ((2, 3, 7, 6), (0, 0, 1)),
            ((0, 2, 6, 4), (0, -1, 0)),
            ((1, 5, 7, 3), (0, 1, 0)),
        )
        amb = self.ambient

        for center, size, color, yaw, pivot, glow, emissive, rough in self.boxes:
            hx, hy, hz = size * 0.5
            corners = []
            for dz in (-1, 1):
                for dy in (-1, 1):
                    for dx in (-1, 1):
                        p = (center[0] + dx * hx, center[1] + dy * hy,
                             center[2] + dz * hz)
                        if yaw:
                            p = _rot_y(p, pivot if pivot is not None else center, yaw)
                        corners.append(np.array(p, dtype=np.float64))
            # order: 0=(-,-,-) 1=(+,-,-) 2=(-,+,-) 3=(+,+,-)
            #        4=(-,-,+) 5=(+,-,+) 6=(-,+,+) 7=(+,+,+)
            rot = np.eye(3)
            if yaw:
                a = math.radians(yaw)
                rot = np.array([[math.cos(a), 0, math.sin(a)],
                                [0, 1, 0],
                                [-math.sin(a), 0, math.cos(a)]])

            for idx, nrm in faces:
                n_world = rot @ np.array(nrm, dtype=np.float64)
                centre_face = sum((corners[i] for i in idx),
                                  start=np.zeros(3)) / 4.0
                if self.cull and n_world @ (cam.pos - centre_face) <= 0.0:
                    continue                       # back face, never seen

                # Face lighting: flat shaded from the box's normal.
                if emissive:
                    # Display-space colour, kept saturated.
                    lam = color * (0.72 + 0.28 * glow) + color * glow * 0.22
                else:
                    # Key light, then a soft fill from the opposite side so no
                    # face is ever a flat silhouette, then the sky ambient.
                    ndl = max(float(n_world @ self.sun), 0.0) ** 0.85
                    ndf = max(float(n_world @ (-self.sun)), 0.0) ** 1.4
                    lam = (color * (ndl * self.sun_col * 1.35 + amb * 0.62 * rough)
                           + color * ndf * 0.16)
                    if glow > 0.0:
                        lam = lam + np.array((1.0, 0.80, 0.48)) * glow * 0.45

                # A quad is two triangles; rasterise both.
                for tri in ((0, 1, 2), (0, 2, 3)):
                    _raster_tri(
                        out, zbuf, cam, w, h, th, aspect,
                        [corners[idx[k]] for k in tri],
                        n_world, lam, self.sun, self.sun_col, amb,
                        color, glow, emissive, rough,
                        self.fog_col, self.fog_density, self.exposure,
                        np.array([plane_normal(corners[idx[0]], corners[idx[1]],
                                               corners[idx[2]])]),
                    )
        return np.clip(out * 255.0, 0, 255).astype(np.uint8)


# ---------------------------------------------------------------------------
# The sets, described as data so a shot can animate them
# ---------------------------------------------------------------------------

JADE = (0.11, 0.30, 0.24)
STONE = (0.30, 0.27, 0.24)
PALE = (0.52, 0.49, 0.44)
ROOF = (0.21, 0.22, 0.27)
RED = (0.46, 0.10, 0.09)
GOLD = (0.82, 0.66, 0.26)
LAMP = (1.0, 0.78, 0.42)
FIRE = (1.0, 0.44, 0.10)


def lin_palace(sp, t=0.0, lit=True, ground=262.0, k=2.1):
    """The Lin Clan palace: raised courtyard, three tiers, hipped roofs."""
    py = ground
    cw, cd = 330.0 * k / 2.0, 300.0 * k / 2.0        # courtyard half extents

    # Courtyard platform + low wall + broad stair up to it.
    sp.box((0, py + 3, 0), (cw * 2, 6, cd * 2), STONE)
    for dzs in (-1, 1):
        sp.box((0, py + 9, dzs * cd), (cw * 2, 12, 7), PALE)
    for dxs in (-1, 1):
        sp.box((dxs * cw, py + 9, 0), (7, 12, cd * 2), PALE)
    for i in range(7):
        sp.box((0, py + 1.0 + i * 0.9, cd + 8 + i * 5.5),
               (70, 1.8, 9), PALE)

    # Twin stair-side towers.
    for sx in (-1, 1):
        sp.stack((sx * 92 * k / 2.0, py + 6, cd + 4),
                 (34, 54, 34), PALE, n=1, gap=0)
        sp.pyramid((sx * 92 * k / 2.0, py + 60, cd + 4), (44, 26, 44),
                   ROOF, h_parts=3)

    # Main hall: base block, then three shrinking tiers with roofs between.
    sp.box((0, py + 26, 0), (250, 40, 210), PALE)
    tiers = ((176, 130, 44), (128, 92, 36), (84, 60, 30))
    y = py + 46
    for (sx, sz, hh) in tiers:
        y += hh * 0.5
        sp.box((0, y, 0), (sx, hh, sz), JADE)
        y += hh * 0.5
        sp.pyramid((0, y, 0), (sx * 1.20, 30, sz * 1.20), ROOF, h_parts=4)
        y += 30
        sp.box((0, y - 29, 0), (sx * 1.22, 2.4, sz * 1.22), GOLD, glow=0.45)

    # Corner towers on the main block.
    for sx in (-1, 1):
        for sz in (-1, 1):
            sp.stack((sx * 108, py + 46, sz * 88), (24, 44, 24), PALE, n=1)
            sp.pyramid((sx * 108, py + 90, sz * 88), (32, 22, 32), ROOF,
                       h_parts=3)

    # Finial.
    sp.box((0, y + 12, 0), (8, 24, 8), GOLD, glow=0.6)
    sp.box((0, y + 27, 0), (18, 7, 18), GOLD, glow=0.75)

    # Gold banners and lit windows along the front face.
    for dx in (-64, -44, -22, 0, 22, 44, 64):
        sp.box((dx, py + 62, 106), (12, 16, 3), LAMP if lit else GOLD,
               glow=0.9 if lit else 0.4, emissive=lit)
    for dx in (-30, -10, 10, 30):
        sp.box((dx, py + 30, 118), (3.6, 78, 3.6), GOLD, glow=0.55,
               emissive=True)
    return sp


def vault(sp, t=0.0):
    """Underground treasure vault - close in, shelves of jade, a lantern."""
    sp.box((0, -0.2, 0), (26, 0.4, 30), (0.13, 0.13, 0.15))          # floor
    sp.box((0, 9.0, 0), (26, 0.4, 30), (0.09, 0.09, 0.11))           # ceiling
    for x in (-13, 13):
        sp.box((x, 4.4, 0), (0.5, 8.8, 30), (0.20, 0.18, 0.16))
    # Shelves + loot, both sides
    for side in (-1, 1):
        for lvl in range(4):
            y = 1.4 + lvl * 2.0
            sp.box((side * 10.0, y, 0), (2.6, 0.22, 26), (0.30, 0.22, 0.14))
            for k in range(9):
                z = -11.5 + k * 2.9
                if (k + lvl) % 3 == 0:
                    sp.box((side * 10.0, y + 0.75, z), (1.3, 1.3, 1.3), GOLD,
                           glow=0.35)
                elif (k + lvl) % 3 == 1:
                    sp.box((side * 10.0, y + 0.55, z), (1.5, 0.9, 1.0), JADE)
                else:
                    sp.box((side * 10.0, y + 0.45, z), (0.9, 0.7, 0.9), LAMP,
                           glow=0.25)
    # The jade manual: a lit plinth in the middle of the room.
    sp.box((0.4, 0.9, 0), (2.4, 1.8, 2.4), (0.22, 0.20, 0.18))
    sp.box((0.4, 2.15, 0), (1.7, 0.7, 1.7), (0.24, 0.55, 0.42))
    sp.box((0.4, 2.62, 0), (1.1, 0.24, 1.1), (0.34, 0.72, 0.55), glow=0.85,
           emissive=True)
    # A candle-lit rail down each side of the aisle.
    for side in (-1, 1):
        for k in range(5):
            z = -9.0 + k * 4.5
            sp.box((side * 5.2, 1.1, z), (0.5, 2.2, 0.5), (0.24, 0.18, 0.12))
            sp.box((side * 5.2, 2.35, z), (0.55, 0.5, 0.55), LAMP, glow=1.0,
                   emissive=True)
    return sp


def wang_estate(sp, t=0.0, fires=False, assassins=False, ground=150.0,
                scale=1.15, lit=False):
    """Wang clan estate on the north slope: halls, walls, then fire."""
    gy = ground
    cx, cz = 430.0, 400.0
    k = scale
    # Main hall: walls, a heavy roof, a ridge beam, a gate.
    sp.box((cx, gy + 22 * k, cz), (170 * k, 44 * k, 150 * k), (0.30, 0.13, 0.11))
    sp.pyramid((cx, gy + 44 * k, cz), (210 * k, 46 * k, 190 * k), ROOF, h_parts=4)
    # Veranda posts along the front.
    for i in range(6):
        dx = (-70 + i * 28) * k
        sp.box((cx + dx, gy + 10 * k, cz + 78 * k), (5 * k, 20 * k, 5 * k),
               (0.52, 0.40, 0.24))
    # Flanking towers.
    for sx in (-1, 1):
        sp.stack((cx + sx * 105 * k, gy, cz - 60 * k), (26 * k, 52 * k, 26 * k),
                 PALE, n=2, gap=2 * k)
        sp.pyramid((cx + sx * 105 * k, gy + 104 * k, cz - 60 * k),
                   (36 * k, 26 * k, 36 * k), ROOF, h_parts=3)
    # Courtyard wall with a gate.
    for dz in (-120 * k, 120 * k):
        sp.box((cx, gy + 9 * k, cz + dz), (240 * k, 18 * k, 8 * k), (0.24, 0.12, 0.10))
    for dx in (-120 * k, 120 * k):
        sp.box((cx + dx, gy + 9 * k, cz), (8 * k, 18 * k, 240 * k), (0.24, 0.12, 0.10))
    sp.box((cx, gy + 15 * k, cz + 120 * k), (52 * k, 30 * k, 8 * k), (0.34, 0.14, 0.11))
    if lit:
        for i in range(7):
            dx = (-84 + i * 28) * k
            sp.box((cx + dx, gy + 16 * k, cz + 76 * k), (9 * k, 13 * k, 2.5 * k),
                   LAMP, glow=1.0, emissive=True)
    if assassins:
        for i in range(12):
            a = i / 12 * math.tau
            r = (86 + (i % 3) * 26) * k
            sp.box((cx + math.cos(a) * r, gy + 12 * k, cz + math.sin(a) * r),
                   (5 * k, 26 * k, 5 * k), (0.05, 0.06, 0.08))
    if fires:
        # Fires on the roof ridge and around the courtyard wall: big enough to
        # read against a dark sky, with the bloom added by `fires_glow`.
        spots = []
        for i in range(6):
            spots.append((cx + (-84 + i * 34) * k, gy + 52 * k,
                          cz + (18 - i * 7) * k, 1.0))
        for i in range(4):
            x = cx + (-1 if i % 2 else 1) * 118 * k
            z = cz + (-1 if i < 2 else 1) * 118 * k
            spots.append((x, gy + 12 * k, z, 0.85))
        for i, (fx, fy, fz, big) in enumerate(spots):
            flick = 0.5 + 0.5 * math.sin(t * 8.0 + i * 2.1)
            hgt = (46 + 34 * flick) * k * big
            w = (9 + 5 * (i % 3)) * k * big
            # Three tapering segments: wide and dull at the base, narrow and
            # hot at the tip, each one shorter than the last.
            sp.box((fx, fy + hgt * 0.22, fz), (w * 1.7, hgt * 0.44, w * 1.7),
                   (0.80, 0.26, 0.05), glow=0.85, emissive=True,
                   yaw=t * 30 + i * 31)
            sp.box((fx, fy + hgt * 0.55, fz), (w, hgt * 0.34, w),
                   (1.0, 0.50, 0.09), glow=1.0, emissive=True,
                   yaw=-t * 24 + i * 17)
            sp.box((fx, fy + hgt * 0.80, fz), (w * 0.5, hgt * 0.26, w * 0.5),
                   (1.0, 0.86, 0.48), glow=1.0, emissive=True,
                   yaw=t * 36 + i * 59)
    return sp


def add_glow(img, cam, w, h, point, radius_m, color, intensity=1.0,
             falloff=2.0):
    """Additive billboard bloom around a world point - drawn after the boxes.

    Real glow does not occlude what is behind it, so this is composited on top
    rather than depth-tested. Used for the rift, flames and the shockwave.
    """
    v = np.array(point, dtype=np.float64) - cam.pos
    z = v @ cam.fwd
    if z <= 1.0:
        return img
    th = math.tan(cam.fov * 0.5)
    sx = (v @ cam.right) / (z * th * cam.aspect) * 0.5 * w + w * 0.5
    sy = -(v @ cam.up) / (z * th) * 0.5 * h + h * 0.5
    r = radius_m / (z * th) * h * 0.5
    if r < 1.0 or sx < -r or sx > w + r or sy < -r or sy > h + r:
        return img
    x0, x1 = int(max(sx - r, 0)), int(min(sx + r + 1, w))
    y0, y1 = int(max(sy - r, 0)), int(min(sy + r + 1, h))
    if x1 <= x0 or y1 <= y0:
        return img
    yy, xx = np.mgrid[y0:y1, x0:x1]
    dd = np.hypot(xx + 0.5 - sx, yy + 0.5 - sy) / max(r, 1e-6)
    g = np.clip(1.0 - dd, 0.0, 1.0) ** falloff
    out = img.astype(np.float64) / 255.0
    out[y0:y1, x0:x1] += g[..., None] * np.array(color) * intensity
    return np.clip(out * 255.0, 0, 255).astype(np.uint8)


def rift_pillar(sp, t=0.0, base=262.0):
    """The tear the protagonist falls through: a thin bright shaft wrapped in
    orbiting shards. The bloom is added on top by `rift_glow`."""
    cx, cz = 0.0, -8.0
    h0 = base + 40.0

    # One slim, hot core - the glow sprites do the rest.
    sp.box((cx, h0 + 310, cz), (14, 640, 14), (1.0, 0.94, 0.70),
           glow=1.0, emissive=True, yaw=t * 14.0)
    sp.box((cx, h0 + 310, cz), (26, 660, 26), (1.0, 0.74, 0.34),
           glow=0.7, emissive=True, yaw=-t * 9.0)

    # Shards torn out of the world, orbiting at different heights.
    for i in range(18):
        a = i / 18 * math.tau + t * 1.1
        r = 52 + (i % 5) * 20
        yy = h0 + 70 + (i % 9) * 60
        sp.box((cx + math.cos(a) * r, yy, cz + math.sin(a) * r),
               (8 + (i % 3) * 4, 34 + (i % 4) * 20, 8 + (i % 3) * 4),
               (1.0, 0.88, 0.58), glow=0.8, emissive=True, yaw=-a * 57.0)

    # Where it meets the ground.
    sp.box((cx, h0 + 5, cz), (70, 10, 70), (1.0, 0.80, 0.46), glow=0.9,
           emissive=True, yaw=t * 20.0)

    # Storm slabs far away and low: they frame the shaft without hiding it.
    for i in range(10):
        a = -1.45 + i * 0.32
        r = 900 + (i % 4) * 120
        sp.box((cx + math.cos(a) * r, base - 120 + (i % 3) * 60,
                cz + math.sin(a) * r), (300, 150, 120),
               (0.07, 0.08, 0.14), yaw=-a * 57.0 + 12)
    return sp


def fires_glow(img, cam, w, h, t=0.0, ground=150.0, k=1.15):
    """Additive bloom over the raid fires."""
    cx, cz = 430.0, 400.0
    for i in range(6):
        fx = cx + (-84 + i * 34) * k
        fz = cz + (18 - i * 7) * k
        flick = 0.5 + 0.5 * math.sin(t * 8.0 + i * 2.1)
        img = add_glow(img, cam, w, h, (fx, ground + 70 * k, fz),
                       70.0 * k * (0.85 + 0.4 * flick),
                       (0.62, 0.28, 0.06), 0.65 + 0.30 * flick, falloff=1.9)
    for i in range(4):
        x = cx + (-1 if i % 2 else 1) * 118 * k
        z = cz + (-1 if i < 2 else 1) * 118 * k
        img = add_glow(img, cam, w, h, (x, ground + 40 * k, z), 55.0 * k,
                       (0.50, 0.21, 0.05), 0.55, falloff=2.0)
    # A little heat haze over the burning hall (kept low: a big additive blob
    # here just washes the whole frame out).
    img = add_glow(img, cam, w, h, (cx, ground + 90 * k, cz),
                   300.0 * k, (0.22, 0.09, 0.03), 0.20, falloff=2.8)
    return img


def rift_glow(img, cam, w, h, t=0.0, base=262.0):
    """The additive bloom on the rift: a hot column plus a wide halo."""
    cx, cz = 0.0, -8.0
    h0 = base + 40.0
    flick = 0.90 + 0.10 * math.sin(t * 9.0)
    img = add_glow(img, cam, w, h, (cx, h0 + 220, cz), 150.0,
                   (0.42, 0.26, 0.09), 0.9 * flick, falloff=2.2)
    for i in range(9):
        y = h0 + 60 + i * 70
        img = add_glow(img, cam, w, h, (cx, y, cz), 46.0 - i * 1.5,
                       (0.55, 0.40, 0.16), 0.75 * flick, falloff=1.8)
    img = add_glow(img, cam, w, h, (cx, h0 + 320, cz), 34.0,
                   (0.60, 0.50, 0.28), 0.75 * flick, falloff=1.6)
    img = add_glow(img, cam, w, h, (cx, h0 + 8, cz), 70.0,
                   (0.50, 0.30, 0.10), 0.8, falloff=2.0)
    return img


def shockwave(sp, t=0.0, ground=262.0):
    """Golden ring expanding from the palace at the climax (t in 0..1)."""
    if t <= 0.0:
        return sp
    radius = 70 + t * 300
    segs = 120
    fade = 0.40 + 0.60 * max(1.0 - t, 0.0) ** 0.8
    for k in range(segs):
        a = k / segs * math.tau
        x = math.cos(a) * radius
        z = math.sin(a) * radius
        sp.box((x, ground + 9, z), (18 + 10 * fade, 5 + 22 * fade,
                                    18 + 10 * fade),
               (1.0, 0.78, 0.34), glow=fade, emissive=True)
    # The pillar of power standing in the middle of the ring.
    # The pillar of power, drawn as a bright core inside a dim corona.
    sp.box((0, ground + 40 + 280, 0), (9, 560, 9), (1.0, 0.92, 0.62),
           glow=fade, emissive=True)
    sp.box((0, ground + 40 + 280, 0), (26, 620, 26), (0.72, 0.44, 0.12),
           glow=fade * 0.55, emissive=True)
    return sp


# ---------------------------------------------------------------------------
# Interiors
# ---------------------------------------------------------------------------

def vault_interior(cam, w, h, t=0.0, lamplight=(1.0, 0.72, 0.40)):
    """Renders the vault as a closed room: no terrain, its own sky and fog.

    Returns (image, depth) so further passes (or a fade) can composite on top.
    """
    room_x, room_z, room_h = 26.0, 30.0, 9.0
    floor_y = 0.0

    d = cam.rays(w, h)
    ox, oy, oz = cam.pos

    # Distances to the six planes of the room.
    def plane(p, n):
        denom = d @ np.array(n)
        num = p - (np.array(n) @ np.array((ox, oy, oz)))
        with np.errstate(divide="ignore", invalid="ignore"):
            tt = num / denom
        tt = np.where(np.abs(denom) < 1e-9, np.inf, tt)
        return np.where(tt > 0.05, tt, np.inf)

    tx = plane(room_x, (-1, 0, 0))
    tx = np.minimum(tx, plane(-room_x, (1, 0, 0)))
    tz = plane(room_z, (0, 0, -1))
    tz = np.minimum(tz, plane(-room_z, (0, 0, 1)))
    ty = plane(floor_y, (0, 1, 0))
    ty = np.minimum(ty, plane(room_h, (0, -1, 0)))

    # Which plane was hit.
    stacks = np.stack([tx, tz, ty], axis=0)
    which = np.argmin(stacks, axis=0)
    dist = np.min(stacks, axis=0)

    px = ox + d[..., 0] * dist
    py = oy + d[..., 1] * dist
    pz = oz + d[..., 2] * dist

    # Material by plane and by position: stone walls, a stone floor, an
    # inlaid jade band, and the shelves picked out in gold.
    col = np.zeros((h, w, 3))
    ground = np.array((0.15, 0.14, 0.13))
    wall = np.array((0.19, 0.18, 0.17))
    col[:] = wall

    floor_m = which == 2
    col[floor_m] = ground
    ceil_m = floor_m & (py > room_h * 0.5)
    col[ceil_m] = np.array((0.07, 0.07, 0.08))

    # Brick coursing on the walls (cheap stripes, breaks up the flatness).
    course = (np.floor((py * 1.6 + np.floor(px) * 0.5)) % 2.0)
    wall_m = which < 2
    col = np.where((wall_m & (course > 0.5))[..., None],
                   col * 1.12, col)

    # Pools of lamplight on the floor.
    for lx in (-9.0, 9.0):
        for lz in (-12.0, 0.0, 12.0):
            dd = np.hypot(px - lx, pz - lz) + np.abs(py - 1.0) * 0.8
            g = np.exp(-dd * dd / 26.0)
            col += np.array(lamplight) * g[..., None] * 0.55

    # Flicker in the lamplight, and the glowing jade manual in the centre.
    flick = 0.94 + 0.06 * math.sin(t * 11.0)
    dj = np.hypot(px - 0.4, pz) + np.abs(py - 2.6) * 0.6
    col += np.array((0.30, 0.95, 0.68)) * np.exp(-dj * dj / 12.0)[..., None] * (0.9 * flick)

    # Simple depth cue: the far wall is dimmer.
    shade = 1.15 - 0.40 * np.clip(dist / 34.0, 0.0, 1.0)
    img = col * shade[..., None]

    # Dust motes: a few bright specks that drift, so the shot has life.
    rng = np.random.default_rng(3)
    motes = rng.random((70, 3)) * np.array((room_x * 1.6, room_h * 0.8, room_z * 1.7))
    motes -= np.array((room_x * 0.8, 0.0, room_z * 0.85))
    motes[:, 1] += 0.6
    motes[:, 0] += math.sin(t * 0.6) * 0.4
    th = math.tan(cam.fov * 0.5)
    for mx, my, mz in motes:
        v = np.array((mx, my, mz)) - cam.pos
        z = v @ cam.fwd
        if z <= 0.6:
            continue
        sx = int((v @ cam.right) / (z * th * cam.aspect) * 0.5 * w + w * 0.5)
        sy = int(-(v @ cam.up) / (z * th) * 0.5 * h + h * 0.5)
        if 0 <= sx < w - 1 and 0 <= sy < h - 1:
            img[sy:sy + 2, sx:sx + 2] += np.array((1.0, 0.86, 0.58)) * 0.55

    img = img * 1.0
    lum = img @ np.array([0.2126, 0.7152, 0.0722])
    img = lum[..., None] + (img - lum[..., None]) * 1.22
    img = img / (1.0 + img)
    img = np.clip(img, 0.0, 1.0) ** (1 / 2.2)

    yy, xx = np.mgrid[0:h, 0:w]
    vx = (xx - w * 0.5) / (w * 0.5)
    vy = (yy - h * 0.5) / (h * 0.5)
    vig = 1.0 - 0.42 * (vx * vx + vy * vy) * 0.5
    img = np.clip(img * vig[..., None], 0.0, 1.0)
    return (img * 255).astype(np.uint8), dist
