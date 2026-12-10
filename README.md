# Donghua — Ink Peaks · دۆنخوا — لووتکەکانی مەرەکەب

A small, self-contained **3D "donghua" landscape** for **Godot 4.5+**.

Everything you see is generated at runtime from one seed: the island, mountains
with ink-painting ridges, the texture map that decides where grass / rock / moss
/ snow / sand appear, all ground textures, the grass and pine cards, thousands of
foliage instances, the water, the sky, the sun and the drifting mist.
**No imported models, no downloaded textures, no asset packs.**

## 🎬 Episode 1 — video

`docs/story/episode1.mp4` — 35 seconds, 960×540, 24 fps, with a synthesised
drone soundtrack. Rendered entirely by code, frame by frame, with no GPU, no
browser and no footage:

* `tools/render_video.py` — the six shots, camera moves, fades, the encode.
* `tools/storyboard.py` — software ray marcher for the terrain (the same seed
  and noise field the game uses) with sky, sun, fog and tonemapping.
* `tools/sets.py` — a small z-buffered box rasteriser, so the palace, the
  vault, the Wang estate and the rift are real geometry: lit, occluded by the
  hills, and flyable-past. The vault is a closed interior with lamp pools, the
  raid has animated flames, the climax has an expanding shockwave ring.

```bash
python3 tools/render_video.py                         # full episode
python3 tools/render_video.py --shot 5 --width 640    # one shot, quick draft
python3 tools/render_video.py --width 960 --fps 24     # what the committed file used
```

The terrain is carved with level shelves under the palace and the estate
(`SHELVES` in `render_video.py`) so the buildings sit on flat ground instead of
half-buried in a ridge.

## 🎨 Episode 1 — concept art (AI-generated, **not** screenshots)

> ⚠️ **These images are AI-generated concept art.** They show the art direction
> for each shot, not what the game renders. The real thing is built from code
> (three.js in the browser, GDScript in Godot) and looks considerably simpler.

![concept vs render](docs/story/compare-concept-vs-render.png)

*Concept art (left) versus what the code actually renders (right).*

Six illustrated stills, one per shot:

![concepts](docs/story/concepts.png)

Open `docs/story/index.html` for the full-size gallery (served at `/docs/story/`
by the preview server).

![preview](docs/preview.png)

*The map above is rendered by `tools/preview.py`, a pure-Python port of the very
same noise the game uses — so it is an accurate picture of the island you get.*

---

## ⚡ Run it — three ways

### 0) In a browser, right now

```bash
python3 web/serve.py 8080      # then open http://localhost:8080
```

A self-contained three.js build lives in `web/`: the same island (same noise,
same formula, same -26 m … 420 m range) and the same six-shot episode, no
install and no build step. See `web/README.md` for deployment (Vercel, Netlify,
GitHub Pages — any static host).

### A) Zero setup (stock Godot, nothing else)

1. Download **Godot 4.5+ standard** from <https://godotengine.org/download> and
   unzip it.
2. Import this folder (`project.godot`) and press **F5**.

That's it. The game detects that the Terrain3D addon is not installed and builds
the island with its own chunked-mesh terrain + collision (`scripts/fallback_terrain.gd`).
You get the full island, textures, water, foliage, flight and weather.

### B) With Terrain3D (recommended — far faster, better LOD, built-in painting)

The Terrain3D *addon source* is already vendored in `addons/terrain_3d/`. Only
its compiled native library is missing (~13 MB, platform specific):

```bash
./tools/install_terrain_bin.sh      # downloads Terrain3D v1.1.0-stable
```

Or by hand: download `Terrain3D_v1.1.0-stable.zip` from
<https://github.com/TokisanGames/Terrain3D/releases> and copy its
`addons/terrain_3d/bin/` folder into `addons/terrain_3d/bin/` here.

Restart the project. The HUD will report `Terrain3D: on` and the same world is
rebuilt on the extension (the generator code is shared — only the backend
changes).

> **Why the split?** Terrain3D's binaries come from a GitHub *release*, which
> some sandboxed/proxied networks block. Godot itself is a single zip. The
> fallback means "download Godot, press F5" always works; Terrain3D is an
> optional upgrade you can add later without touching the code.

---

## 🎮 Controls

| Key | Action |
|---|---|
| **W A S D** / arrows | move |
| **Shift** | sprint · fly boost |
| **Space** | jump · fly up |
| **Ctrl** | fly down |
| **F** | toggle walk ⇄ **sword flight** |
| **V** | first person ⇄ third person |
| **Mouse** | look (click to capture) |
| **I** or **Esc** | open panel (time of day, weather, new world) |
| **C** | automatic fly-through ⇄ manual |
| **R** | respawn |

### 🎬 Episode 1 — "Born Within the Tempest"

The project now opens on **the episode itself**, built from the uploaded script
(`docs/episode1.txt`). `scripts/story.gd` is the director: six shots, each with
its own location, camera move and lighting, playing back to back.

| # | Time | Shot | Set |
|---|---|---|---|
| 1 | 00:00–01:30 | The rift opens, the soul is pulled through | storm clouds + golden/violet portal |
| 2 | 01:30–03:30 | Rebirth, pillar of golden light, the clan head | Lin palace on the summit |
| 3 | 03:30–05:30 | Age 5: spirit stones, elixirs, secret cultivation | vault under the palace |
| 4 | 05:30–07:30 | The Wang clan plots, assassins sharpen blades | dark rival estate |
| 5 | 07:30–10:00 | The raid: qinggong glides, fire, the mother is wounded | estate → palace, burning |
| 6 | 10:00–12:00 | Awakening: gold eyes, shockwave, father descends | palace courtyard, freeze-frame |

Press **1–6** to jump to a shot, **P** to replay, **C** to take over and walk
the island. The panel has the same buttons.

Everything on screen is procedural: the palace's tiered roofs with upturned
eaves, red lacquer pillars, lanterns, the spirit-stone vault, the rival estate,
fire particles, the rift shader, the pillar-of-light shader, and the characters
(cultivators, assassins) built from primitives in `scripts/props.gd`.

**Playback speed** — `world_params.story_time_scale = 8.0` fits the 12-minute
episode into 90 seconds. Set it to `1.0` to watch it at the scripted pace, or
raise it to skim.

### 🎥 The fly-through

The project **starts in automatic mode**: `scripts/cinematic.gd` flies a camera
around the whole island on a closed, seamless loop (96 s), then repeats forever.
Nothing is tweened — position, look direction, sun height and fog are all pure
functions of the loop time, so the motion is smooth and never drifts.

* the path climbs and dives with the terrain, banking slightly into the turns
* the sun travels from dawn to dusk across one loop, and mist rolls in
* the FOV breathes gently (62°–68°) like a hand-held shot
* press **C** (or the panel button) to take over and walk the island yourself,
  press **C** again to let the camera fly on

Tune it in `scripts/world_params.gd` (`cinematic_autostart`) or in the script
itself (`duration`, `clearance`, `look_ahead`, `start_hour`, `day_span`).

The panel shows live stats: grass/tree counts, height range, generation time.

---

## 🧠 How it works

| File | Role |
|---|---|
| `scripts/world_generator.gd` | The heart: heightmap → control map → terrain → textures → foliage → water → weather. Picks the Terrain3D backend or the built-in one. |
| `scripts/fallback_terrain.gd` | Chunked `ArrayMesh` terrain + `HeightMapShape3D` collision + 5-texture blend shader. Used when Terrain3D is missing. |
| `scripts/noise_field.gd` | Seeded, table-free gradient noise, fBm and ridged multifractal. Identical results on every platform. |
| `scripts/proc_textures.gd` | Draws the five ground texture sets (tileable, with normals) and the alpha cards for grass and pines. |
| `scripts/player.gd` | Walking, gravity, sword flight, third-person cultivator, mouse look. |
| `scripts/cinematic.gd` | The automatic camera: a closed sine-sum flight path, animated sun and fog, gentle FOV breathing. |
| `scripts/hud.gd` | Loading screen + Kurdish/English control panel (bundled Noto Naskh Arabic). |
| `scripts/world_params.gd` | Every tunable in one place. |
| `tools/preview.py` | Pure-Python port of the height field → PNG island map. Iterate without Godot. |
| `tools/test_world.gd` | Headless tests: noise, control-map bits, textures, foliage data. |
| `tools/install_terrain_bin.sh` | Fetches the Terrain3D native library. |

### Height field

```
n  = base² · 1.15            smooth massif (5-octave fBm)
   + ridge² · 1.05 · 0.9     ridged multifractal → sharp ink peaks
   + detail · 0.08           high-frequency erosion
   × coast warp              radius warped ±24 % → irregular shoreline
   − valley · 0.22           river beds along a noise band
h  = lerp(−26 m, peak, percentile_remap(n))
```

`percentile_remap` samples the field once and maps the **21st percentile to sea
level** and the **99.5th to the peak**, so changing `peak_height` never drowns
the island and never flattens the summit.

### Texture control map

With Terrain3D, texturing is stored as a 32-bit integer per pixel (base texture,
overlay texture, blend, UV rotation/scale, holes, navigation, autoshader flag) —
every pixel is painted manually from altitude **and** slope:

| height | base | overlay | blend |
|---|---|---|---|
| > 72 % of peak | snow | rock | steep → rock |
| > 55 % of peak | moss | rock | steep → rock |
| < sea + 3.5 m | sand | grass | fades inland |
| else | grass | rock | cliffs → rock |

The built-in backend reads the same ids/blends into vertex colours and blends
five samplers in `terrain_shader`, so both backends look the same.

---

## 🔧 Tweak it

```gdscript
# scripts/world_params.gd
var peak_height   := 420.0   # taller mountains
var world_size    := 3       # 1..4 × 1024 m
var sea_level     := 0.0
var grass_density := 2       # × 2048 instances
var tree_count    := 2400
var time_of_day   := 8.5
var weather       := 0       # 0 clear · 1 mist · 2 rain · 3 storm
var wind_strength := 0.35
var seed          := 20240118
```

Preview a new island instantly, without opening Godot:

```bash
python3 tools/preview.py --seed 7 --peak 600 --out /tmp/seed7.png
```

---

## ✅ Test

```bash
godot --headless --path . --script tools/test_world.gd
```

Checks noise ranges/determinism, control-map bit packing, procedural textures,
and generates a real 1024 m world (on whichever backend is available) to verify
height statistics. Exit code 0 = all good.

---

## 📝 Notes

* **Renderer** — Forward+ (default). Compatibility works but shadows and
  volumetric fog are reduced.
* **First load** — the maps are 3072² pixels; on the built-in backend expect a
  few seconds of "Raising the massif". Set `world_size = 1` for a 1 km test
  island.
* **Fonts** — `assets/fonts/NotoNaskhArabic-*.ttf`, SIL OFL (see `OFL.txt`).
* **Terrain3D** — MIT, vendored addon under `addons/terrain_3d/`.

---

## 🇮🇶 کوردی — بە کورتی

**دۆنخوا — لووتکەکانی مەرەکەب**: دیمەنێکی سێ ڕەهەندی، هەموو شتێک لە کاتی
کارپێکردن لە یەک seed دروست دەکرێت (دوورگە، شاخ، تێکستەر، گیا، دار، ئاو،
ئاسمان و تەم). هیچ مۆدێل یان تێکستەرێکی دەرەکی پێویست نییە.

**بۆ کارپێکردن — تەنها دوو هەنگاو:**

1. Godot 4.5+ لە <https://godotengine.org/download> دابگرە و بیکەرەوە.
2. ئەم فۆڵدەرە بکەرەوە (Import → `project.godot`) و **F5** دابگرە.

هیچ شتێکی تر پێویست نییە — یارییەکە خۆی دەبینێت کە addonـی Terrain3D نییە و
دوورگەکە بە تێرەینی ناوخۆیی دروست دەکات.

**ئەگەر دەتەوێت خێراتر و بەهێزتر بێت** (Terrain3D):

```bash
./tools/install_terrain_bin.sh
```

یان بە دەست: `Terrain3D_v1.1.0-stable.zip` لە
<https://github.com/TokisanGames/Terrain3D/releases> دابگرە و فۆڵدەری
`addons/terrain_3d/bin/` بخە ناو پڕۆژەکە. پاشان پڕۆژەکە دووبارە بکەرەوە.

**کۆنترۆل:** WASD ڕۆیشتن · Shift خێرا · Space بازدان · **F** فڕین بە شمشێر ·
**V** کامێرا · **I / Esc** پانێڵی کات و کەشوهەوا · **R** گەڕانەوە.

**ئەنیمەیشن:** پڕۆژەکە خۆی بە شێوەی ئۆتۆماتیک کامێرایەکی دەجووڵێنێت کە بە
دەوری دوورگەکەدا دەفڕێت و خۆریش لە بەیانی بۆ ئێوارە دەگوازێتەوە (٩٦ چرکە،
لوپ). **C** دابگرە بۆ وەرگرتنی کۆنترۆل و ڕۆیشتن بە پێ.

---

Made for fun — long mountains, cold mist and ink.
