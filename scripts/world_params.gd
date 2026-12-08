extends RefCounted
## WorldParams - all tunables of the procedural world in one place.
##
## WorldGenerator reads these values and turns them into terrain, water,
## forest and weather. They can be changed at runtime from the pause panel.

# --- Terrain -------------------------------------------------------------
## Height amplitude of the main massif, in metres.
var peak_height: float = 420.0
## How many 1024 m regions the island spans (1..4).
var world_size: int = 3
## Overall noise scale - smaller = bigger, smoother mountains.
var scale: float = 0.0016
## Strength of the ridged "mountain spire" layer.
var ridge_strength: float = 1.05
## Sea level, in metres. Terrain below this is underwater.
var sea_level: float = 0.0
## Enables the procedural water plane.
var ocean_enabled: bool = true

# --- Materials -----------------------------------------------------------
## Global texture scale multiplier for the ground textures.
var texture_scale: float = 1.0
## Blend sharpness (0 = very soft, 1 = hard edges between textures).
var blend_sharpness: float = 0.75

# --- Forest --------------------------------------------------------------
## Grass instances = grass_density * 2048.
var grass_density: int = 2
## Number of trees in the whole world.
var tree_count: int = 2400

# --- Weather -------------------------------------------------------------
var time_of_day: float = 8.5
var weather: int = 0   # 0 = clear, 1 = mist, 2 = rain, 3 = storm
## Strength of the wind animation on grass and trees (0 = still air).
var wind_strength: float = 0.35

# --- Presentation --------------------------------------------------------
## Start the automatic fly-through (scripts/cinematic.gd) as soon as the world is
## ready. Press C at any time to leave it and walk the island yourself.
var cinematic_autostart: bool = true
## Play episode 1 (the 6-shot story camera) as soon as the world is ready.
## Takes precedence over the fly-through. Press C to take over.
var story_autostart: bool = true
## Episode playback speed: 8 turns the 12-minute episode into 90 seconds.
var story_time_scale: float = 8.0

# --- Determinism ---------------------------------------------------------
var seed: int = 20240118
