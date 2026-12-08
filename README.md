# Donghua — Ink Peaks · دۆنخوا — لووتکەکانی مەرەکەب

A small, self-contained **3D "donghua" landscape** made with **Godot 4.5+** and
**[Terrain3D](https://github.com/TokisanGames/Terrain3D)**.

Everything you see is generated at runtime from one seed:
the island, mountains with ink-painting ridges, the control map that decides
where grass / rock / moss / snow / sand appear, all ground textures, the grass
and pine cards, thousands of foliage instances, the water, the sky, the sun and
the drifting ink mist. **No imported models, no downloaded textures.**

```
┌─ donghua ───────────────────────────────────────────────┐
│  Peak:   420 m    world: 3 × 1024 m regions             │
│  Land:   66 %     generation: single-threaded ~2-6 s    │
│  Textures: 5 procedural (albedo + normal + height)      │
│  Foliage:  ~4 000 grass cards · ~2 400 pines            │
└─────────────────────────────────────────────────────────┘
```

![preview](docs/preview.png)

*The preview above is rendered by `tools/preview.py`, a pure-Python port of the
same noise the game uses — so it is an accurate map of what the generator makes.*

---

## 1. Run it (quick start)

You need **Godot 4.5 – 4.8** (standard build, **not** .NET) and the Terrain3D
native library for your OS.

### Step 1 — Godot

Download from <https://godotengine.org/download> and unzip it somewhere. That is
the whole "install".

### Step 2 — Terrain3D binaries (one command)

The addon (`addons/terrain_3d/`, GDScript + shaders) is already in this repo.
Only the compiled GDExtension libraries (~13 MB per platform, platform specific)
are not, so run once:

```bash
./tools/install_terrain_bin.sh          # downloads Terrain3D v1.1.0-stable
```

Or do it by hand: download `Terrain3D_v1.1.0-stable.zip` from
<https://github.com/TokisanGames/Terrain3D/releases>, then copy its
`addons/terrain_3d/bin/` folder into `addons/terrain_3d/bin/` here.

<details>
<summary>No-terminal alternative (Godot editor only)</summary>

1. Project → Manage Export Templates is *not* needed.
2. Open the project, then **AssetLib → search "Terrain3D" → Download → Install**.
3. When Godot offers to overwrite `addons/terrain_3d`, choose **Yes** — the
   release also carries the `bin/` folder.
4. Enable the plugin: **Project → Project Settings → Plugins → Terrain3D → On**.

</details>

### Step 3 — Play

```bash
# open the editor
godot --path .

# or run the game directly
godot --path . --main-pack "" res://scenes/main.tscn
# (or just press F5 in the editor)
```

The first run shows a loading screen while the island is carved (a few seconds),
then drops you on a mountainside.

---

## 2. Controls

| Key | Action |
|---|---|
| **W A S D** | walk |
| **Shift** | sprint (on foot) / boost (flying) |
| **Space** | jump · fly up |
| **Ctrl** | fly down |
| **F** | toggle walk ⇄ **sword flight** |
| **Mouse** | look (click to capture, **Esc** to release) |
| **R** | respawn on the terrain |
| **Esc** | release mouse + open the panel (time of day, weather) |

The panel also shows live stats: grass/tree counts, height range and how long
generation took.

---

## 3. How it works

| File | What it does |
|---|---|
| `scripts/world_generator.gd` | The heart. Builds heightmap → control map → terrain → textures → foliage → water → weather. |
| `scripts/noise_field.gd` | Seeded, table-free gradient noise + fBm + ridged multifractal. Deterministic on every platform. |
| `scripts/proc_textures.gd` | Draws grass / rock / sand / snow / moss albedo-normal pairs and the alpha cards for grass and pine trees. |
| `scripts/player.gd` | Character body with walking, gravity and free flight. |
| `scripts/hud.gd` | Loading screen + control panel, uses the bundled Noto Naskh Arabic font. |
| `scripts/main.gd` | Wiring + spawn point search. |
| `scripts/world_params.gd` | All tunables (peak height, world size, sea level, forest density, weather, seed). |
| `tools/preview.py` | Pure-Python port of the height field → PNG map. Iterate on the island without opening Godot. |
| `tools/test_world.gd` | Headless test suite (noise, control-map bit packing, textures, and a real 1 km Terrain3D build). |
| `tools/install_terrain_bin.sh` | Fetches the Terrain3D native binaries. |

### The height field

```
n  = base² · 1.15            smooth massif (5 octave fBm)
   + ridge² · 1.05 · 0.9     ridged multifractal → sharp ink peaks
   + detail · 0.08           high-frequency erosion
   × coast warp              radius warped ±24 % → irregular shoreline
   − valley · 0.22           river beds carved along a noise band
h  = lerp(−26 m, peak, percentile_remap(n))
```

`percentile_remap` samples the field once and maps the **21st percentile to sea
level** and the **99.5th to the peak**, so changing `peak_height` never drowns
the island and never flattens the summit (the first version did both — that is
what `tools/preview.py` exists to catch).

### The control map

Terrain3D stores texturing in a 32-bit integer per pixel ("control map"):
base texture, overlay texture, blend, UV rotation/scale, holes, navigation,
autoshader flag. This project paints **every pixel manually** so textures follow
altitude *and* slope:

| height | base | overlay | blend |
|---|---|---|---|
| > 72 % of peak | snow | rock | steep slopes → rock |
| > 55 % of peak | moss | rock | steep slopes → rock |
| < sea + 3.5 m | sand | grass | fades inland |
| else | grass | rock | cliffs → rock |

Bit packing is unit-tested in `tools/test_world.gd` because getting it wrong is
a silent, ugly failure (everything turns into one texture).

### Foliage

`Terrain3DInstancer` gets two `TERRAIN3D_MESH_ASSET` "texture card" types
(grass, pine). Instances are scattered by rejection sampling: below the snow
line, above the shore, slope < 48°, thinned out near the map border.

---

## 4. Tweak it

Open `scripts/world_params.gd`:

```gdscript
var peak_height  := 420.0   # taller mountains
var world_size   := 3       # 1..4 regions of 1024 m
var sea_level    := 0.0
var grass_density := 2      # × 2048 instances
var tree_count   := 2400
var time_of_day  := 8.5
var weather      := 0       # 0 clear · 1 mist · 2 rain · 3 storm
var seed         := 20240118
```

Preview a new seed/shape instantly:

```bash
python3 tools/preview.py --seed 7 --peak 600 --out /tmp/seed7.png
```

---

## 5. Test

```bash
# headless, Godot 4.5+
godot --headless --path . --script tools/test_world.gd
```

Checks noise ranges/determinism, the control-map bit layout, procedural texture
validity, and — if Terrain3D is loaded — generates a real 1024 m world and
verifies its height statistics. Exit code 0 means everything passed.

---

## 6. Notes & troubleshooting

* **"Terrain3D extension not loaded"** — run `tools/install_terrain_bin.sh`
  (or copy the `bin/` folder from the release zip). The game shows this message
  in-game too instead of crashing.
* **Long first load** — the maps are 3072² pixels. Lower `world_size` to `2`
  or `1` in `world_params.gd` for a faster start.
* **Looks flat / no textures** — make sure you are on the **Forward+** renderer
  (project setting `rendering/renderer/rendering_method`), not Compatibility.
* **Fonts** — `assets/fonts/NotoNaskhArabic-*.ttf` are OFL licensed (see
  `assets/fonts/OFL.txt`), converted from the Fontsource woff2 files.
* **Terrain3D license** — the vendored addon is MIT; see
  `addons/terrain_3d/` and its upstream repository.

---

## 7. کوردی — بە کورتی

ئەمە پڕۆژەیەکی بچووک و تەواوی **دیمەنێکی سێ ڕەهەندی بە شێوازی دۆنخوا**یە، بە
**Godot 4.5+** و **Terrain3D** دروستکراوە. هەموو شتێک لە کاتی کارپێکردن لە یەک
سید (seed) دروست دەکرێت: دوورگە، شاخەکان، تێکستەرەکان، گیا و دارەکان، ئاو،
ئاسمان و تەم. هیچ مۆدێل و تێکستەرێکی دەرەکی پێویست نییە.

**بۆ کارپێکردن:**

1. Godot 4.5+ لە <https://godotengine.org/download> دابگرە و بیکەرەوە.
2. لە ڕووتەرمیناڵ (لە ناو فۆڵدەری پڕۆژەکە):
   ```bash
   ./tools/install_terrain_bin.sh
   ```
   ئەمە فایلە پێویستەکانی Terrain3D دادەگرێت. (یان بە دەست: `Terrain3D_v1.1.0-stable.zip`
   دابگرە و فۆڵدەری `addons/terrain_3d/bin/` بخە ناو پڕۆژەکە.)
3. پڕۆژەکە بکەرەوە و **F5** دابگرە — یاری دەست پێدەکات.

**کۆنترۆل:** WASD ڕۆیشتن · Shift خێرا · Space بازدان · **F** فڕین بە شمشێر ·
Esc ماوس ئازاد بکە و پانێڵی کات/کەشوهەوا بکەرەوە · R گەڕانەوە بۆ سەر زەوی.

**تێبینی:** ئەگەر لە یارییەکەدا نامەی "Terrain3D extension not loaded" بینی،
واتە فایلەکانی `bin/` نەخراونەتەوە — هەنگاوی 2 دووبارە بکە.

---

Made for fun, in the spirit of long mountains, cold mist and ink.
