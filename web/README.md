# Donghua — web build

The same island and the same episode as the Godot project, running in a browser
with three.js. No build step, no server framework: three module files and a
static server.

```bash
python3 web/serve.py 8080     # http://localhost:8080
```

## What is here

| File | Role |
|---|---|
| `world.js` | A port of `scripts/noise_field.gd` + the terrain formula, so the island is bit-for-bit the Godot one (height range -26 m … 420 m). |
| `scene.js` | Terrain mesh with per-vertex ground colours, water, palace, pavilions, vault, rift, fire, characters, shockwave, pillar of light, sky shader. |
| `story.js` | The director: the six shots of episode 1, camera keyframes, sets, time of day, effects. |
| `main.js` | Renderer, sun, loading screen, HUD wiring, the render loop. |
| `environment.js` | Grass tufts and pines as instanced meshes with a wind vertex shader, rock outcrops, drifting cloud sprites, circling birds. |
| `snake.js` | A fully procedural 3D serpent: tube body on a travelling wave, shader-drawn scales and pale belly, horned head, burning gold eyes, flicking forked tongue. |
| `render.js` | Post-processing: bloom, ACES tone map, and a cinematic grade (teal/orange split, vignette, animated film grain). |
| `vendor/` | three.js r187 (MIT) plus the post-processing addons, vendored so the page works offline. |

## Look

* physically-based clear-coated lacquer on the palace pillars, bronze-gold on
  the roof ridges, sky reflection in the water and metals (PMREM env map)
* animated water shader: two scrolling noise layers, Fresnel sky mix, sun glint,
  crest foam
* wind on every plant, cloud sprites drifting across the island, birds circling
  the summit, and the serpent swimming round the rift
* 2 m terrain vertices with a triplanar detail shader so the ground is not a
  flat wash of colour up close
* letterboxed HUD, per-shot title animation, live FPS readout

## Controls

| Key | Action |
|---|---|
| **1** – **6** | jump to a shot |
| **Space** | play / pause |
| **C** | free orbit camera around the island |
| speed menu | 0.5× – 2× |

## Deploying

Anything that serves static files works — the folder is self-contained:

* **Vercel** — `vercel --prod` from `web/` (add `{"cleanUrls": true}` only if you
  want extensionless URLs), or set the project root to `web`.
* **Netlify / GitHub Pages / S3** — upload `web/` as-is; `index.html` is the entry.
* **Dropbox** — no, Dropbox does not serve HTML.

ES modules require HTTP(S); opening `index.html` via `file://` will not work.
