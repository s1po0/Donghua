#!/usr/bin/env python3
"""Render episode 1 to an MP4 file, with no GPU and no browser.

The sandbox has no display and no Chromium, so this renders the *procedural
world* itself: the same Python noise field the game uses, marched per pixel by
the little software renderer in tools/storyboard.py. Each shot animates the
camera along its keyframes, so the result is a real fly-through, not a
slideshow.

Audio is synthesised too: a drone + low pass wind, so the file plays anywhere
without needing a soundtrack to be sourced.

Usage:
    python3 tools/render_video.py                       # docs/story/episode1.mp4
    python3 tools/render_video.py --fps 24 --scale 0.6  # lighter draft
    python3 tools/render_video.py --shot 5              # one shot only
"""

from __future__ import annotations

import argparse
import math
import os
import re
import struct
import subprocess
import sys
import tempfile
import wave

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from storyboard import (  # noqa: E402
    Camera, PEAK, SEA, WORLD_HALF, build_heightfield, sample_height_vec, shade,
)
import sets  # noqa: E402

# ---------------------------------------------------------------------------
# Shots: duration, camera path, light and weather.
# Coordinates follow web/story.js and the script's six time blocks.
# ---------------------------------------------------------------------------

# Where the sets stand. Both sit on levelled shelves carved into the height
# field (see build_heightfield(flatten=...)), so the buildings can never end up
# buried inside a ridge.
FPS_DEFAULT = 24
PALACE = (0.0, 0.0)            # world x, z
PALACE_Y = 262.0               # shelf height, metres
ESTATE = (430.0, 400.0)
ESTATE_Y = 150.0

SHELVES = [
    (PALACE[0], PALACE[1], 260.0, PALACE_Y),
    (ESTATE[0], ESTATE[1], 300.0, ESTATE_Y),
]

SHOTS = [
    dict(
        name="01-transmigration",
        title="Transmigration",
        duration=6.0,
        cam0=(1250, 780, 1450), cam1=(620, 560, 760),
        look0=(0, 520, -180), look1=(0, 600, -260),
        sun=(26, 300), sun_col=(1.0, 0.55, 0.72),
        top=(0.03, 0.04, 0.10), hor=(0.26, 0.20, 0.34),
        fog=(0.18, 0.16, 0.28), fd=0.00004, exp=1.05,
        fov0=58, fov1=44,
    ),
    dict(
        name="02-rebirth",
        title="Rebirth in the Lin Clan Palace",
        duration=6.0,
        cam0=(640, 430, 730), cam1=(300, 340, 350),
        look0=(0, PALACE_Y + 10, 0), look1=(0, PALACE_Y + 40, 0),
        sun=(34, 100), sun_col=(1.0, 0.86, 0.66),
        top=(0.09, 0.16, 0.30), hor=(0.62, 0.72, 0.84),
        fog=(0.72, 0.78, 0.86), fd=0.00006, exp=0.95,
        fov0=58, fov1=40,
    ),
    dict(
        name="03-vault",
        title="Clan Wealth and Hidden Secrets",
        duration=5.0,
        cam0=(-4.4, 3.2, 11.5), cam1=(-1.2, 2.4, 6.0),
        look0=(0.2, 2.0, -1.0), look1=(0.4, 2.3, 0.5),
        sun=(62, 40), sun_col=(1.0, 0.78, 0.45),
        top=(0.02, 0.03, 0.05), hor=(0.05, 0.08, 0.10),
        fog=(0.04, 0.06, 0.08), fd=0.02, exp=1.15,
        fov0=62, fov1=46,
    ),
    dict(
        name="04-plot",
        title="The Enemies' Plot",
        duration=5.0,
        cam0=(880, 400, 1080), cam1=(560, 300, 700),
        look0=(430, ESTATE_Y + 30, 400), look1=(430, ESTATE_Y + 25, 400),
        sun=(12, 260), sun_col=(0.55, 0.62, 1.0),
        top=(0.02, 0.03, 0.07), hor=(0.16, 0.14, 0.19),
        fog=(0.10, 0.11, 0.16), fd=0.00006, exp=1.05,
        fov0=56, fov1=38,
    ),
    dict(
        name="05-raid",
        title="Night of the Raid and Fire",
        duration=6.0,
        cam0=(1080, 450, 1300), cam1=(660, 330, 820),
        look0=(430, ESTATE_Y + 40, 400), look1=(430, ESTATE_Y + 35, 400),
        sun=(4, 250), sun_col=(1.0, 0.42, 0.14),
        top=(0.015, 0.02, 0.045), hor=(0.38, 0.13, 0.06),
        fog=(0.28, 0.11, 0.07), fd=0.00008, exp=1.1,
        fov0=58, fov1=42,
    ),
    dict(
        name="06-awakening",
        title="Awakening of True Power",
        duration=7.0,
        cam0=(980, 620, 1180), cam1=(560, 470, 660),
        look0=(0, PALACE_Y + 210, 0), look1=(0, PALACE_Y + 250, 0),
        sun=(6, 265), sun_col=(1.0, 0.62, 0.24),
        top=(0.02, 0.03, 0.06), hor=(0.44, 0.15, 0.07),
        fog=(0.34, 0.13, 0.08), fd=0.00009, exp=1.15,
        fov0=58, fov1=34,
    ),
]


FADE = 0.5          # seconds of black between shots


def lerp(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(len(a)))


def ease(t: float) -> float:
    return t * t * (3.0 - 2.0 * t)


def render_frame(shot: dict, t: float, field: np.ndarray, w: int, h: int) -> np.ndarray:
    """One frame of one shot at local time `t` in [0, 1]."""
    k = ease(t)
    cam_pos = lerp(shot["cam0"], shot["cam1"], k)
    look = lerp(shot["look0"], shot["look1"], k)
    fov = shot["fov0"] + (shot["fov1"] - shot["fov0"]) * k

    elev, azim = shot["sun"]
    er, ar = math.radians(elev), math.radians(azim)
    sun_dir = (math.cos(ar) * math.cos(er), math.sin(er), math.sin(ar) * math.cos(er))

    name = shot["name"]
    cam = Camera(cam_pos, look, fov_deg=fov, aspect=w / h)

    if name == "03-vault":
        # An interior: no terrain, no sky. Its own room, lit by lamps.
        img, depth = sets.vault_interior(cam, w, h, t * shot["duration"])
        sp = sets.SetPass(cam, w, h, sun_dir, shot["sun_col"],
                          (0.05, 0.04, 0.04), 0.006, exposure=1.25,
                          cull=False, ambient=(0.34, 0.40, 0.52))
        sets.vault(sp, t)
        return sp.render(img, depth)

    img, depth = shade(field, cam, w, h, sun_dir, shot["sun_col"],
                       shot["top"], shot["hor"], shot["fog"], shot["fd"],
                       exposure=shot["exp"], name=name, return_depth=True)

    sp = sets.SetPass(cam, w, h, sun_dir, shot["sun_col"],
                      shot["fog"], shot["fd"], exposure=shot["exp"])
    if name == "01-transmigration":
        sets.rift_pillar(sp, t, base=PALACE_Y)
    elif name == "02-rebirth":
        sets.lin_palace(sp, ground=PALACE_Y)
    elif name == "04-plot":
        sets.wang_estate(sp, t, assassins=True, ground=ESTATE_Y, lit=True)
    elif name == "05-raid":
        sets.wang_estate(sp, t, fires=True, ground=ESTATE_Y)
    elif name == "06-awakening":
        sets.lin_palace(sp, ground=PALACE_Y)
        sets.shockwave(sp, max(0.0, (t - 0.32) / 0.55), ground=PALACE_Y)
    img = sp.render(img, depth)
    if name == "01-transmigration":
        img = sets.rift_glow(img, cam, w, h, t, base=PALACE_Y)
    elif name == "06-awakening":
        grow = max(0.0, (t - 0.32) / 0.55)
        if grow > 0.0:
            img = sets.add_glow(img, cam, w, h,
                                (0, PALACE_Y + 220, 0), 460.0 * grow + 90.0,
                                (0.36, 0.26, 0.10), 0.55 * (1 - grow) + 0.18,
                                falloff=2.4)
    return img


def _draw_awakening(img, cam, w, h, t):
    """A golden shockwave that expands out of the palace at the climax."""
    grow = min(max((t - 0.35) / 0.6, 0.0), 1.0)
    if grow <= 0.0:
        return
    radius = 40.0 + grow * 420.0
    cx, cy, cz = 0.0, 240.0, 0.0
    pts = []
    for i in range(96):
        a = i / 96 * math.tau
        pts.append((cx + math.cos(a) * radius, cy + math.sin(a) * radius * 0.06,
                    cz + math.sin(a) * radius))
    th = math.tan(cam.fov * 0.5)
    strength = (1.0 - grow) ** 1.6
    col = np.array((1.0, 0.86, 0.42)) * 255
    for i in range(len(pts) - 1):
        for p in (pts[i], pts[i + 1]):
            v = np.array(p) - cam.pos
            z = v @ cam.fwd
            if z <= 0.5:
                continue
            px = (v @ cam.right) / (z * th * cam.aspect)
            py = (v @ cam.up) / (z * th)
            sx = int((px + 1) * 0.5 * w)
            sy = int((1 - py) * 0.5 * h)
            r = max(int(6 * strength), 1)
            y0, y1 = max(sy - r, 0), min(sy + r, h)
            x0, x1 = max(sx - r, 0), min(sx + r, w)
            if y1 > y0 and x1 > x0:
                patch = img[y0:y1, x0:x1].astype(np.float32)
                patch = patch * (1 - strength * 0.85) + col * (strength * 0.85)
                img[y0:y1, x0:x1] = np.clip(patch, 0, 255).astype(np.uint8)


# ---------------------------------------------------------------------------
# Audio: a drone that follows the shots
# ---------------------------------------------------------------------------

def build_audio(total_seconds: float, shot_spans, sample_rate: int = 22050) -> str:
    """Writes a WAV of a low drone + wind, returns the path."""
    n = int(total_seconds * sample_rate)
    t = np.arange(n) / sample_rate

    # A minor drone: root, fifth, octave, gently detuned.
    drone = (np.sin(2 * np.pi * 55.0 * t) * 0.22
             + np.sin(2 * np.pi * 82.5 * t) * 0.14
             + np.sin(2 * np.pi * 110.0 * t) * 0.09
             + np.sin(2 * np.pi * 164.8 * t) * 0.05)

    # Slow amplitude breathing.
    drone *= 0.65 + 0.35 * np.sin(2 * np.pi * 0.07 * t)

    # Wind: filtered noise, louder in the storm shots.
    rng = np.random.default_rng(7)
    noise = rng.standard_normal(n)
    # One-pole low pass.
    alpha = 0.02
    wind = np.empty_like(noise)
    acc = 0.0
    for i in range(n):
        acc += alpha * (noise[i] - acc)
        wind[i] = acc
    wind /= max(np.abs(wind).max(), 1e-6)

    env = np.zeros(n)
    for start, end, level in shot_spans:
        i0, i1 = int(start * sample_rate), min(int(end * sample_rate), n)
        env[i0:i1] = level
    # Smooth the envelope so shots do not click.
    kern = np.ones(int(sample_rate * 0.4)) / max(int(sample_rate * 0.4), 1)
    env = np.convolve(env, kern, mode="same")

    mix = drone * (0.7 + env * 0.5) + wind * env * 0.35
    # Soft clip and fade in/out.
    mix = np.tanh(mix * 1.6)
    fade = int(sample_rate * 1.2)
    if fade * 2 < n:
        ramp = np.linspace(0, 1, fade)
        mix[:fade] *= ramp
        mix[-fade:] *= ramp[::-1]

    pcm = (np.clip(mix, -1, 1) * 32767).astype("<i2")
    path = tempfile.mktemp(suffix=".wav")
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(pcm.tobytes())
    return path


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Parallel frame rendering
# ---------------------------------------------------------------------------

_STATE = {}


def _worker_init(field_n: int, w: int, h: int, fps: int, smooth: int = 2) -> None:
    _STATE["field"] = build_heightfield(field_n, flatten=SHELVES, smooth=smooth)
    _STATE["w"] = w
    _STATE["h"] = h
    _STATE["fps"] = fps


def _render_task(task):
    """Render one frame in a worker process and return it as PNG bytes."""
    si, f, first, n_frames = task
    shot = SHOTS[si]
    w, h = _STATE["w"], _STATE["h"]
    t = f / max(n_frames - 1, 1)
    img = render_frame(shot, t, _STATE["field"], w, h)
    return first + f, _png_bytes(_fade(img, f, n_frames, _STATE["fps"]))


def _fade(img, f, n_frames, fps):
    edge = min(f / fps, (n_frames - 1 - f) / fps)
    if edge < FADE:
        k = edge / FADE
        return (img.astype(np.float32) * k).astype(np.uint8)
    return img


def _collect(results, total_frames, frames_dir):
    done = 0
    for index, png in results:
        with open(os.path.join(frames_dir, f"{index:06d}.png"), "wb") as fh:
            fh.write(png)
        done += 1
        if done % 6 == 0 or done == total_frames:
            pct = 100.0 * done / total_frames
            print(f"\r  {done}/{total_frames} frames  {pct:5.1f}%", end="", flush=True)
    return done


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--fps", type=int, default=FPS_DEFAULT)
    ap.add_argument("--width", type=int, default=960)
    ap.add_argument("--field", type=int, default=360)
    ap.add_argument("--out", default="docs/story/episode1.mp4")
    ap.add_argument("--shot", type=int, default=0)
    ap.add_argument("--no-audio", action="store_true")
    ap.add_argument("--crf", type=int, default=23)
    ap.add_argument("--smooth", type=int, default=2,
                    help="blur passes on the height field (0 = raw ridged noise)")
    args = ap.parse_args()

    w = args.width - (args.width % 2)
    h = int(w * 9 / 16)
    h -= h % 2

    print(f"height field {args.field}x{args.field} ...", flush=True)

    shots = SHOTS if args.shot == 0 else [SHOTS[args.shot - 1]]

    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    frames_dir = tempfile.mkdtemp(prefix="donghua-frames-")
    print(f"frames -> {frames_dir}", flush=True)

    # Work out the global frame index of every shot up front, so shots can be
    # rendered in parallel and still land in the right order.
    spans = []
    plan = []          # (shot_idx, first_global_frame, n_frames)
    clock = 0.0
    idx = 0
    for si, shot in enumerate(shots):
        n_frames = int(shot["duration"] * args.fps)
        spans.append((clock, clock + shot["duration"], 0.4 + (si % 3) * 0.25))
        plan.append((si, idx, n_frames))
        clock += shot["duration"]
        idx += n_frames
    total_frames = idx

    tasks = [(si, f, first, n_frames)
             for si, first, n_frames in plan
             for f in range(n_frames)]

    workers = min(os.cpu_count() or 1, 4)
    done = 0
    if workers > 1:
        import concurrent.futures as cf
        with cf.ProcessPoolExecutor(
            max_workers=workers, initializer=_worker_init,
            initargs=(args.field, w, h, args.fps, args.smooth),
        ) as pool:
            done = _collect(pool.map(_render_task, tasks, chunksize=2),
                            total_frames, frames_dir)
    else:
        _worker_init(args.field, w, h, args.fps, args.smooth)
        done = _collect(map(_render_task, tasks), total_frames, frames_dir)
    print(flush=True)

    print("encoding ...", flush=True)
    ffmpeg = _ffmpeg()
    audio = None
    cmd = [ffmpeg, "-y", "-loglevel", "error",
           "-framerate", str(args.fps), "-start_number", "0",
           "-i", os.path.join(frames_dir, "%06d.png")]
    if not args.no_audio:
        audio = build_audio(clock, spans)
        cmd += ["-i", audio]
    cmd += ["-c:v", "libx264", "-preset", "medium", "-crf", str(args.crf),
            "-pix_fmt", "yuv420p", "-movflags", "+faststart"]
    if not args.no_audio:
        cmd += ["-c:a", "aac", "-b:a", "128k", "-shortest"]
    cmd.append(args.out)
    print("  " + " ".join(cmd[:6]) + " ...")
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        print("ffmpeg failed:\n" + res.stderr[-3000:])
        sys.exit(1)

    dur = _duration(args.out, ffmpeg)
    if dur and dur < clock * 0.9:
        print(f"WARNING: encoded {dur:.1f}s but expected {clock:.1f}s")

    size = os.path.getsize(args.out) / 1e6
    print(f"wrote {args.out}  ({size:.1f} MB, {clock:.0f} s)")

    for f in os.listdir(frames_dir):
        os.remove(os.path.join(frames_dir, f))
    os.rmdir(frames_dir)
    if audio and os.path.exists(audio):
        os.remove(audio)


def _duration(path: str, ffmpeg: str) -> float:
    try:
        out = subprocess.run([ffmpeg, "-i", path], capture_output=True, text=True).stderr
        m = re.search(r"Duration: (\d+):(\d+):(\d+\.\d+)", out)
        if m:
            return int(m[1]) * 3600 + int(m[2]) * 60 + float(m[3])
    except Exception:
        pass
    return 0.0


def _ffmpeg() -> str:
    try:
        import imageio_ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        return "ffmpeg"


def _write_png(path: str, arr: np.ndarray) -> None:
    with open(path, "wb") as f:
        f.write(_png_bytes(arr))


def _png_bytes(arr: np.ndarray) -> bytes:
    import zlib
    h, w, _ = arr.shape
    raw = b"".join(b"\x00" + arr[y].tobytes() for y in range(h))

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 3))
    png += chunk(b"IEND", b"")
    return png


if __name__ == "__main__":
    main()
