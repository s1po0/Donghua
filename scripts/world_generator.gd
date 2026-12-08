extends Node3D
## WorldGenerator - builds the whole world at runtime with Terrain3D.
##
## * Generates a heightmap (massif + eroded ridges + river valleys)
## * Paints the control map so textures follow altitude and slope
## * Creates procedural ground textures, grass cards and pine cards
## * Scatters thousands of foliage instances through Terrain3DInstancer
## * Spawns drifting "ink mist" particles
##
## Everything is created in code: no imported meshes, no baked data files.

signal world_ready

const NoiseField := preload("res://scripts/noise_field.gd")
const ProcTextures := preload("res://scripts/proc_textures.gd")
const TerrainCheck := preload("res://scripts/terrain_check.gd")

## Populated by Main before this node enters the tree.
var params: RefCounted
## Called as progress_handler.call(step, fraction) - set by Main.
var progress_handler: Callable = Callable()

## Texture ids on the control map.
const TEX_GRASS := 0
const TEX_ROCK := 1
const TEX_SAND := 2
const TEX_SNOW := 3
const TEX_MOSS := 4

const COLLISION_DYNAMIC_GAME := 1

## Bottom of the sea floor relative to sea_level, in metres.
const FLOOR_HEIGHT := -26.0
## Percentile of the raw field that becomes sea level (higher = more water).
const LAND_PERCENTILE := 21.0
## Percentile that becomes the highest peak.
const PEAK_PERCENTILE := 99.5

var terrain: Node3D          # Terrain3D when available, else the fallback
var using_terrain3d: bool = false
var water: MeshInstance3D
var world_env: WorldEnvironment
var sun: DirectionalLight3D
var mist: GPUParticles3D

var stats := {
	"height_min": 0.0,
	"height_max": 0.0,
	"grass_count": 0,
	"tree_count": 0,
	"generation_ms": 0,
}

var _nf: RefCounted
var _tex_gen: RefCounted
var _rng := RandomNumberGenerator.new()

var _height_image: Image
var _slope_image: Image
var _control_image: Image
# Raw arrays shared by both backends (Terrain3D and the fallback mesh).
var _heights := PackedFloat32Array()
var _base_ids := PackedByteArray()
var _overlay_ids := PackedByteArray()
var _blends := PackedByteArray()
var _world_pixels: int = 0
var _world_origin: Vector3 = Vector3.ZERO


func _ready() -> void:
	if params == null:
		params = preload("res://scripts/world_params.gd").new()
	_rng.seed = params.seed
	_nf = NoiseField.new(params.seed)
	_tex_gen = ProcTextures.new(params.seed)

	if not TerrainCheck.is_available():
		TerrainCheck.show_missing_message(self)

	var t0 := Time.get_ticks_msec()
	_build_environment()
	await _build_terrain()
	_build_foliage()
	_build_weather()
	stats.generation_ms = Time.get_ticks_msec() - t0
	world_ready.emit()


# ---------------------------------------------------------------------------
# Environment + sun
# ---------------------------------------------------------------------------

func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("16233d")
	sky_mat.sky_horizon_color = Color("cfdae4")
	sky_mat.ground_bottom_color = Color("0d131b")
	sky_mat.ground_horizon_color = Color("a7b6c4")
	sky_mat.sun_angle_max = 12.0
	sky_mat.sun_curve = 0.12
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.9
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.1
	env.fog_enabled = true
	env.fog_light_color = Color("bccbd8")
	env.fog_density = 0.0012
	env.fog_aerial_perspective = 0.6
	env.fog_sky_affect = 0.3
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.006
	env.volumetric_fog_albedo = Color("dae4ef")
	env.volumetric_fog_length = 450.0
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 900.0
	sun.light_energy = 1.35
	add_child(sun)
	set_time_of_day(params.time_of_day)


func set_time_of_day(hour: float) -> void:
	params.time_of_day = fposmod(hour, 24.0)
	if sun == null:
		return
	var t: float = (params.time_of_day - 6.0) / 12.0
	var elevation: float = sin(clampf(t, 0.0, 1.0) * PI) * 62.0
	var azimuth: float = lerpf(95.0, 265.0, clampf(t, 0.0, 1.0))
	sun.rotation_degrees = Vector3(-maxf(elevation, 1.0), azimuth, 0.0)
	var noon: float = clampf(elevation / 55.0, 0.0, 1.0)
	sun.light_energy = lerpf(0.12, 1.5, noon)
	sun.light_color = Color("ffb37a").lerp(Color("fff6e8"), noon)
	if world_env != null and world_env.environment != null:
		world_env.environment.ambient_light_energy = lerpf(0.1, 0.6, noon)


# ---------------------------------------------------------------------------
# Terrain
# ---------------------------------------------------------------------------

func _build_terrain() -> void:
	_progress("Preparing the canvas", 0.02)
	using_terrain3d = TerrainCheck.is_available()
	if using_terrain3d:
		_setup_terrain3d()
	else:
		_setup_fallback()

	var map_size: int = 1024 * params.world_size
	_world_pixels = map_size
	var half: float = float(map_size) * 0.5
	_world_origin = Vector3(-half, 0.0, -half)

	_progress("Raising the massif", 0.12)
	await _generate_maps_async(map_size)

	_progress("Importing regions", 0.8)
	if using_terrain3d:
		terrain.data.import_images([_height_image, _control_image, null], _world_origin, 0.0, 1.0)
		terrain.data.update_maps(3, true, true)
		terrain.collision.mode = COLLISION_DYNAMIC_GAME
	else:
		_build_fallback_mesh()

	_progress("Filling the lake", 0.86)
	_build_water()


func _setup_terrain3d() -> void:
	terrain = ClassDB.instantiate("Terrain3D")
	terrain.name = "Terrain3D"
	add_child(terrain)
	terrain.region_size = 1024
	terrain.vertex_spacing = 1.0
	# In-memory data: nothing is written to disk, so the world is always rebuilt
	# from the seed (and no stale region files can leak between runs).
	terrain.data_directory = ""
	terrain.free_editor_textures = false

	var mat: Object = terrain.material
	mat.world_background = 0 # Terrain3DMaterial.NONE (we draw our own sky)
	mat.auto_shader_enabled = true
	mat.set_shader_param("auto_slope", 2.5)
	mat.set_shader_param("auto_height_reduction", 0.25)
	mat.set_shader_param("auto_base_texture", TEX_GRASS)
	mat.set_shader_param("auto_overlay_texture", TEX_ROCK)
	mat.set_shader_param("blend_sharpness", params.blend_sharpness)

	_progress("Weaving textures", 0.06)
	_create_assets()


func _setup_fallback() -> void:
	terrain = Node3D.new()
	terrain.name = "FallbackTerrain"
	add_child(terrain)
	push_warning("Terrain3D not found - using the built-in GDScript terrain.")


## Builds chunked meshes + collision from the generated maps (no addon needed).
func _build_fallback_mesh() -> void:
	_progress("Building meshes", 0.8)
	var textures: Array = []
	for style in ["grass", "rock", "sand", "snow", "moss"]:
		textures.append(_tex_gen.make_ground(style, 256)["albedo"])
	var fb: Node3D = preload("res://scripts/fallback_terrain.gd").new()
	fb.name = "FallbackTerrainMesh"
	terrain.add_child(fb)
	fb.chunks = 6 if params.world_size >= 3 else 4
	fb.sample_step = 2 if params.world_size >= 3 else 1
	fb.build(_heights, _world_pixels, _base_ids, _overlay_ids, _blends, textures)


## Height + slope + control maps are expensive (millions of noise samples), so
## they are built on a worker thread while the loading screen keeps animating.
func _generate_maps_async(map_size: int) -> void:
	var task := WorkerThreadPool.add_task(_generate_maps_task.bind(map_size), false, "Terrain maps")
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	if _generation_error != "":
		push_error("World generation failed: " + _generation_error)


func _generate_maps_task(map_size: int) -> void:
	_generate_heightmap(map_size)
	_generate_controlmap(map_size)


func _create_assets() -> void:
	var defs := [
		[_tex_gen.make_ground("grass", 256), "Grass", 0.08, 0.0],
		[_tex_gen.make_ground("rock", 256), "Rock", 0.11, 1.4],
		[_tex_gen.make_ground("sand", 256), "Sand", 0.14, 0.2],
		[_tex_gen.make_ground("snow", 256), "Snow", 0.07, 0.6],
		[_tex_gen.make_ground("moss", 256), "Moss", 0.1, 0.9],
	]
	for i in defs.size():
		var d: Array = defs[i]
		var ta: Object = ClassDB.instantiate("Terrain3DTextureAsset")
		ta.name = d[1]
		ta.albedo_texture = ImageTexture.create_from_image(d[0]["albedo"])
		ta.normal_texture = ImageTexture.create_from_image(d[0]["normal"])
		ta.uv_scale = float(d[2]) * params.texture_scale
		ta.normal_depth = 1.0
		ta.roughness = 0.0
		ta.displacement_scale = float(d[3])
		terrain.assets.set_texture_asset(i, ta)

	terrain.assets.set_mesh_asset(0, _make_card_asset(
		"Grass", _tex_gen.make_grass_card(256), Vector2(1.7, 1.15), 0.8))
	terrain.assets.set_mesh_asset(1, _make_card_asset(
		"Pine", _tex_gen.make_pine_card(256), Vector2(8.0, 9.0), 0.95))


func _make_card_asset(asset_name: String, image: Image, card_size: Vector2, offset_ratio: float) -> Object:
	var ma: Object = ClassDB.instantiate("Terrain3DMeshAsset")
	ma.name = asset_name
	ma.set_generated_type(1) # TYPE_TEXTURE_CARD
	ma.generated_size = card_size
	ma.generated_faces = 2
	ma.height_offset = card_size.y * offset_ratio
	ma.density = 10.0
	ma.lod0_range = 220.0
	ma.last_lod = 0
	ma.last_shadow_lod = 0

	var mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = FOLIAGE_SHADER
	mat.shader = shader
	mat.set_shader_parameter("albedo_tex", ImageTexture.create_from_image(image))
	mat.set_shader_parameter("alpha_scissor_threshold", 0.42)
	mat.set_shader_parameter("tint", Color(1.0, 1.0, 1.0))
	mat.set_shader_parameter("backlight_color", Color(0.35, 0.42, 0.30))
	mat.set_shader_parameter("wind_strength", params.wind_strength)
	mat.set_shader_parameter("wind_speed", 1.1)
	ma.material_override = mat
	return ma


## Unscaled "terrain potential" for one world position. Higher = higher land.
## Mirrors tools/preview.py:raw_field() - keep the two in sync.
func _raw_field(world_x: float, world_z: float, half: float, ridge_amt: float) -> float:
	var s: float = params.scale
	var r: float = clampf(sqrt(world_x * world_x + world_z * world_z) / half, 0.0, 1.0)

	# Big smooth massif.
	var base: float = _nf.fbm(world_x * s, world_z * s, 5, 2.0, 0.5, 0) * 0.5 + 0.5
	# Ridged spires (the ink-painting peaks).
	var ridges: float = _nf.ridged(world_x * s * 1.7, world_z * s * 1.7, 4, 11)
	# High frequency erosion detail.
	var detail: float = _nf.fbm(world_x * s * 6.0, world_z * s * 6.0, 3, 2.0, 0.45, 31) * 0.08

	var n: float = base * base * 1.15 + ridges * ridges * ridge_amt * 0.9 + detail

	# Irregular coastline: warp the radius with low frequency noise.
	var ang: float = atan2(world_z, world_x)
	var warp: float = _nf.noise_2d(cos(ang) * 2.2 + 9.1, sin(ang) * 2.2 - 3.4, 41)
	var rr: float = minf(1.0, r * (1.0 + 0.24 * warp))
	n *= 1.0 - _nf.smoothstep(0.55, 1.0, rr)

	# River valleys where a low-frequency band is flat.
	var band: float = absf(_nf.fbm(world_x * s * 0.8 + 4.2, world_z * s * 0.8 - 1.7, 3, 2.0, 0.5, 71))
	var valley: float = 1.0 - _nf.smoothstep(0.0, 0.16, band)
	n -= valley * 0.22 * (1.0 - rr)
	return n


## Samples the raw field on a coarse grid and returns [lo, hi] so the island
## always spans the full height range (no flat lid at peak_height, no drowned
## continent). Percentiles keep a little water around the coast.
func _calibrate(half: float, ridge_amt: float) -> Vector2:
	var samples: int = 96
	var step: float = (half * 2.0) / float(samples - 1)
	var vals := PackedFloat32Array()
	vals.resize(samples * samples)
	for y in samples:
		var wz: float = -half + float(y) * step
		for x in samples:
			var wx: float = -half + float(x) * step
			vals[y * samples + x] = _raw_field(wx, wz, half, ridge_amt)
	# Partial selection sort is overkill; PackedFloat32Array sorts in place.
	vals.sort()
	var lo: float = vals[int(vals.size() * LAND_PERCENTILE / 100.0)]
	var hi: float = vals[mini(vals.size() - 1, int(vals.size() * PEAK_PERCENTILE / 100.0))]
	return Vector2(lo, hi)


var _generation_error: String = ""


func _generate_heightmap(map_size: int) -> void:
	_height_image = Image.create_empty(map_size, map_size, false, Image.FORMAT_RF)
	_slope_image = Image.create_empty(map_size, map_size, false, Image.FORMAT_R8)

	var half: float = float(map_size) * 0.5
	var peak: float = params.peak_height
	var sea: float = params.sea_level
	var ridge_amt: float = params.ridge_strength
	var spacing: float = maxf(terrain.vertex_spacing, 0.001)

	var range: Vector2 = _calibrate(half, ridge_amt)
	var lo: float = range.x
	var hi: float = maxf(range.y, lo + 0.0001)

	# Pass 1: heights as floats (fast), plus neighbouring samples for slope.
	var heights := PackedFloat32Array()
	heights.resize(map_size * map_size)
	var min_h := 1.0e20
	var max_h := -1.0e20
	for y in map_size:
		var world_z: float = float(y) - half
		for x in map_size:
			var world_x: float = float(x) - half
			var n: float = _raw_field(world_x, world_z, half, ridge_amt)
			var e: float = clampf((n - lo) / (hi - lo), 0.0, 1.0)
			var h: float = lerpf(sea + FLOOR_HEIGHT, sea + peak, e)
			heights[y * map_size + x] = h
			min_h = minf(min_h, h)
			max_h = maxf(max_h, h)

	# Pass 2: write RF height + slope images.
	for y in map_size:
		var y1: int = mini(y + 1, map_size - 1)
		for x in map_size:
			var idx: int = y * map_size + x
			var h: float = heights[idx]
			_height_image.set_pixel(x, y, Color(h, 0.0, 0.0, 1.0))
			var x1: int = mini(x + 1, map_size - 1)
			var dx: float = heights[y * map_size + x1] - h
			var dy: float = heights[y1 * map_size + x] - h
			var slope: float = atan(sqrt(dx * dx + dy * dy) / spacing)
			_slope_image.set_pixel(x, y, Color(clampf(slope / (PI * 0.5), 0.0, 1.0), 0.0, 0.0, 1.0))

	_heights = heights
	stats.height_min = min_h
	stats.height_max = max_h


## Packs the Terrain3D control bitfield into the float bits of an RF image.
## Bit layout (see Terrain3D "Control Map Format"):
##   base 27-32 | overlay 23-27 | blend 15-22 | angle 11-14 | scale 8-10 |
##   hole 2 | navigation 1 | autoshader 0
func _pack_control(base_id: int, overlay_id: int, blend: int, rot: int, uv_scale: int) -> float:
	var bits: int = 0
	bits |= (base_id & 0x1F) << 27
	bits |= (overlay_id & 0x1F) << 22
	bits |= (blend & 0xFF) << 14
	bits |= (rot & 0xF) << 10
	bits |= (uv_scale & 0x7) << 7
	bits |= 1 << 1 # navigation on
	var bytes := PackedByteArray()
	bytes.resize(4)
	bytes.encode_u32(0, bits)
	return bytes.decode_float(0)


func _generate_controlmap(map_size: int) -> void:
	_control_image = Image.create_empty(map_size, map_size, false, Image.FORMAT_RF)
	_base_ids.resize(map_size * map_size)
	_overlay_ids.resize(map_size * map_size)
	_blends.resize(map_size * map_size)
	var sea: float = params.sea_level
	var snow_line: float = sea + params.peak_height * 0.72
	var high_line: float = sea + params.peak_height * 0.55
	var half := PI * 0.5

	for y in map_size:
		for x in map_size:
			var h: float = _height_image.get_pixel(x, y).r
			var slope: float = _slope_image.get_pixel(x, y).r * half

			var base_id: int = TEX_GRASS
			var overlay_id: int = TEX_ROCK
			var blend: float = 0.0

			if h > snow_line:
				base_id = TEX_SNOW
				overlay_id = TEX_ROCK
				blend = clampf((slope - 0.72) / 0.4, 0.0, 1.0)
			elif h > high_line:
				base_id = TEX_MOSS
				overlay_id = TEX_ROCK
				blend = clampf((slope - 0.62) / 0.45, 0.0, 1.0)
			elif h < sea + 3.5:
				base_id = TEX_SAND
				overlay_id = TEX_GRASS
				blend = clampf((h - sea) / 3.5, 0.0, 1.0)
			else:
				blend = clampf((slope - 0.68) / 0.4, 0.0, 1.0)

			var rot: int = int(_nf.noise_2d(float(x) * 0.03, float(y) * 0.03, 5) * 7.0 + 7.5) % 16
			var blend_byte: int = int(blend * 255.0)
			var packed: float = _pack_control(base_id, overlay_id, blend_byte, rot, 4)
			_control_image.set_pixel(x, y, Color(packed, 0.0, 0.0, 1.0))
			var i: int = y * map_size + x
			_base_ids[i] = base_id
			_overlay_ids[i] = overlay_id
			_blends[i] = blend_byte


# ---------------------------------------------------------------------------
# Water
# ---------------------------------------------------------------------------

## A subdivided water plane with gentle animated waves. It is its own mesh so
## the game looks right even if Terrain3D's optional ocean mesh is disabled.
func _build_water() -> void:
	if not params.ocean_enabled:
		return
	water = MeshInstance3D.new()
	water.name = "Lake"
	var plane := PlaneMesh.new()
	var extent: float = float(_world_pixels) * 1.6
	plane.size = Vector2(extent, extent)
	plane.subdivide_width = 256
	plane.subdivide_depth = 256
	water.mesh = plane
	water.material_override = _make_water_material()
	water.position = Vector3(0.0, params.sea_level, 0.0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.extra_cull_margin = 2.0
	add_child(water)


func _make_water_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = WATER_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("deep_color", Color("0c1a24"))
	mat.set_shader_parameter("shallow_color", Color("2c5d68"))
	mat.set_shader_parameter("foam_color", Color("e8f2f5"))
	mat.set_shader_parameter("wave_height", 0.32)
	return mat


const FOLIAGE_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, alpha_scissor, diffuse_burley;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.42;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 backlight_color : source_color = vec3(0.35, 0.42, 0.30);
uniform float wind_strength : hint_range(0.0, 3.0) = 0.35;
uniform float wind_speed : hint_range(0.0, 4.0) = 1.2;

void vertex() {
	// Cards bend more the higher up the texture they are (UV.y = 0 at the base).
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = TIME * wind_speed + world.x * 0.11 + world.z * 0.07;
	float bend = sin(phase) * 0.7 + sin(phase * 2.3 + 1.7) * 0.3;
	float h = UV.y * UV.y;
	VERTEX.x += bend * wind_strength * h * 1.4;
	VERTEX.z += bend * wind_strength * h * 0.8;
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	ALBEDO = tex.rgb * tint * COLOR.rgb;
	ALPHA = tex.a * COLOR.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;
	ROUGHNESS = 0.92;
	SPECULAR = 0.15;
	BACKLIGHT = backlight_color;
}
"""

const WATER_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 deep_color : source_color = vec3(0.05, 0.10, 0.15);
uniform vec3 shallow_color : source_color = vec3(0.18, 0.37, 0.42);
uniform vec3 foam_color : source_color = vec3(0.91, 0.95, 0.96);
uniform float wave_height : hint_range(0.0, 4.0) = 0.32;
uniform float wave_speed : hint_range(0.0, 4.0) = 0.45;

varying vec3 world_pos;
varying float wave_h;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
	           mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	float h = vnoise(w.xz * 0.035 + vec2(t, t * 0.7)) * wave_height
	        + vnoise(w.xz * 0.11 - vec2(t * 1.7, t)) * wave_height * 0.35;
	VERTEX.y += h;
	wave_h = h;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	vec3 view_dir = normalize(world_pos - cam_pos);
	float fres = pow(1.0 - clamp(-view_dir.y, 0.0, 1.0), 3.0);

	float crest = smoothstep(0.55, 0.95, wave_h / max(wave_height, 0.0001) * 0.5 + 0.5);
	float dist = length(world_pos - cam_pos);
	float foam = crest * (1.0 - smoothstep(0.0, 320.0, dist));

	vec3 col = mix(deep_color, shallow_color, clamp(crest * 0.7 + fres * 0.6, 0.0, 1.0));
	col = mix(col, foam_color, foam * 0.5);

	ALBEDO = col;
	ROUGHNESS = mix(0.06, 0.4, foam);
	METALLIC = 0.0;
	SPECULAR = 0.6;
	NORMAL = normalize(vec3(0.0, 1.0, 0.0) + vec3(
		vnoise(world_pos.xz * 0.9 + vec2(TIME * 0.6, 0.0)) - 0.5,
		0.0,
		vnoise(world_pos.xz * 0.9 - vec2(0.0, TIME * 0.6)) - 0.5) * 0.3);
}
"""


# ---------------------------------------------------------------------------
# Foliage
# ---------------------------------------------------------------------------

func _build_foliage() -> void:
	_progress("Planting the forest", 0.86)
	var grass_transforms: Array[Transform3D] = []
	var pine_transforms: Array[Transform3D] = []
	var pine_colors := PackedColorArray()

	var sea: float = params.sea_level
	var snow_line: float = sea + params.peak_height * 0.72
	var half: float = float(_world_pixels) * 0.5
	var tree_target: int = params.tree_count
	var grass_target: int = params.grass_density * 2048
	var attempts: int = 0
	var max_attempts: int = 600000
	var placed_grass: int = 0
	var placed_trees: int = 0

	while (placed_grass < grass_target or placed_trees < tree_target) and attempts < max_attempts:
		attempts += 1
		var px: int = _rng.randi_range(0, _world_pixels - 1)
		var py: int = _rng.randi_range(0, _world_pixels - 1)
		var h: float = _height_image.get_pixel(px, py).r
		var slope: float = _slope_image.get_pixel(px, py).r * (PI * 0.5)
		if h < sea + 1.2 or h > snow_line or slope > 0.85:
			continue

		# Fade foliage out near the map border so the edge is not a hard line.
		var edge: float = maxf(absf(float(px) - half), absf(float(py) - half)) / half
		if edge > 0.94 and _rng.randf() < 0.85:
			continue

		var world := Vector3(float(px) - half, h, float(py) - half)

		if placed_trees < tree_target and attempts % 3 == 0:
			var yaw: float = _rng.randf_range(0.0, TAU)
			var sc: float = _rng.randf_range(0.7, 1.6)
			var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3(sc, sc, sc))
			pine_transforms.push_back(Transform3D(basis, world + Vector3(0.0, -0.3, 0.0)))
			var c: float = _rng.randf_range(0.0, 1.0)
			pine_colors.push_back(Color(0.52 + c * 0.3, 0.64 + c * 0.25, 0.52 + c * 0.2, 1.0))
			placed_trees += 1
		elif placed_grass < grass_target:
			grass_transforms.push_back(Transform3D(
				Basis.from_euler(Vector3(
					_rng.randf_range(-0.12, 0.12),
					_rng.randf_range(0.0, TAU),
					_rng.randf_range(-0.12, 0.12))),
				world))
			placed_grass += 1

	if using_terrain3d:
		if terrain.instancer == null:
			return
		terrain.instancer.add_transforms(0, grass_transforms, PackedColorArray(), false)
		terrain.instancer.add_transforms(1, pine_transforms, pine_colors, true)
	else:
		_progress("Placing foliage", 0.92)
		_add_multimesh("Grass", grass_transforms, _tex_gen.make_grass_card(128), Vector2(1.7, 1.15))
		_add_multimesh("Pine", pine_transforms, _tex_gen.make_pine_card(128), Vector2(8.0, 9.0))
	stats.grass_count = grass_transforms.size()
	stats.tree_count = pine_transforms.size()


## Fallback foliage: one MultiMeshInstance3D per species (no addon needed).
func _add_multimesh(label: String, xforms: Array[Transform3D], card: Image, card_size: Vector2) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = card_size
	quad.center_offset = Vector3(0.0, card_size.y * 0.5, 0.0)
	mm.mesh = quad
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, Color(1, 1, 1))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = label
	mmi.multimesh = mm
	mmi.material_override = _make_foliage_material(card)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	terrain.add_child(mmi)


func _make_foliage_material(card: Image) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = FOLIAGE_SHADER
	mat.shader = shader
	mat.set_shader_parameter("albedo_tex", ImageTexture.create_from_image(card))
	mat.set_shader_parameter("alpha_scissor_threshold", 0.42)
	mat.set_shader_parameter("tint", Color(1, 1, 1))
	mat.set_shader_parameter("backlight_color", Color(0.35, 0.42, 0.30))
	mat.set_shader_parameter("wind_strength", params.wind_strength)
	mat.set_shader_parameter("wind_speed", 1.1)
	return mat


# ---------------------------------------------------------------------------
# Weather
# ---------------------------------------------------------------------------

func _build_weather() -> void:
	mist = GPUParticles3D.new()
	mist.name = "InkMist"
	mist.amount = 200
	mist.lifetime = 26.0
	mist.preprocess = 12.0
	mist.visibility_aabb = AABB(Vector3(-2000, -200, -2000), Vector3(4000, 800, 4000))
	mist.emitting = true

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(1400, 60, 1400)
	pm.direction = Vector3(1.0, 0.15, 0.3)
	pm.spread = 30.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 5.0
	pm.gravity = Vector3(0.05, 0.15, 0.02)
	pm.scale_min = 6.0
	pm.scale_max = 26.0
	pm.color = Color(0.88, 0.92, 0.96, 0.18)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.7
	pm.turbulence_noise_scale = 8.0
	mist.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(48, 48)
	var mist_mat := StandardMaterial3D.new()
	mist_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mist_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mist_mat.vertex_color_use_as_albedo = true
	mist_mat.disable_receive_shadows = true
	mist_mat.albedo_color = Color(1, 1, 1, 0.5)
	quad.material = mist_mat
	mist.draw_pass_1 = quad
	mist.position = Vector3(0.0, params.sea_level + 120.0, 0.0)
	add_child(mist)
	set_weather(params.weather)


func set_weather(mode: int) -> void:
	params.weather = mode
	if mist == null or world_env == null or world_env.environment == null:
		return
	var env := world_env.environment
	match mode:
		1: # mist
			env.fog_density = 0.0045
			env.volumetric_fog_density = 0.018
			mist.emitting = true
		2: # rain
			env.fog_density = 0.003
			env.volumetric_fog_density = 0.013
			mist.emitting = false
		3: # storm
			env.fog_density = 0.0055
			env.volumetric_fog_density = 0.024
			mist.emitting = false
		_: # clear
			env.fog_density = 0.0012
			env.volumetric_fog_density = 0.006
			mist.emitting = true


# ---------------------------------------------------------------------------
# Queries used by the player / camera
# ---------------------------------------------------------------------------

func height_at(x: float, z: float) -> float:
	if terrain == null:
		return params.sea_level
	if using_terrain3d:
		return terrain.data.get_height(Vector3(x, 0.0, z))
	# Fallback: bilinear lookup in the generated height array.
	if _heights.is_empty():
		return params.sea_level
	var half: float = float(_world_pixels) * 0.5
	var px: float = clampf(x + half, 0.0, float(_world_pixels - 2))
	var pz: float = clampf(z + half, 0.0, float(_world_pixels - 2))
	var x0: int = int(px)
	var z0: int = int(pz)
	var fx: float = px - float(x0)
	var fz: float = pz - float(z0)
	var wp: int = _world_pixels
	var h00: float = _heights[z0 * wp + x0]
	var h10: float = _heights[z0 * wp + x0 + 1]
	var h01: float = _heights[(z0 + 1) * wp + x0]
	var h11: float = _heights[(z0 + 1) * wp + x0 + 1]
	return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fz)


func world_bounds() -> float:
	return float(_world_pixels) * 0.5


func _progress(step: String, fraction: float) -> void:
	if progress_handler.is_valid():
		progress_handler.call(step, fraction)


## Throws the current island away and rebuilds everything (new seed if the
## caller changed params.seed). Used by the pause panel's "New world" button.
func regenerate() -> void:
	for child in get_children():
		if child == world_env or child == sun:
			continue
		remove_child(child)
		child.queue_free()
	terrain = null
	water = null
	mist = null
	_nf = NoiseField.new(params.seed)
	_tex_gen = ProcTextures.new(params.seed)
	_rng.seed = params.seed

	var t0 := Time.get_ticks_msec()
	await _build_terrain()
	_build_foliage()
	_build_weather()
	stats.generation_ms = Time.get_ticks_msec() - t0
	world_ready.emit()
