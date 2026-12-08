extends RefCounted
## ProcTextures - every texture in the world is drawn procedurally here.
##
## No binary assets are needed: ground albedo/normal/height maps, grass blades,
## pine silhouettes and the sky are all generated from NoiseField so the project
## is fully self contained (and tiny in git).

const NoiseField := preload("res://scripts/noise_field.gd")

var _nf: RefCounted


func _init(p_seed: int = 7) -> void:
	_nf = NoiseField.new(p_seed)


# ---------------------------------------------------------------------------
# Ground textures
# ---------------------------------------------------------------------------

## Builds one ground texture set {albedo, normal, roughness}.
## `style` selects the look: "grass", "rock", "snow", "sand", "moss".
func make_ground(style: String, size: int = 256) -> Dictionary:
	var heights := PackedFloat32Array()
	heights.resize(size * size)
	var albedo := Image.create_empty(size, size, true, Image.FORMAT_RGBA8)

	var cfg := _style_config(style)
	var ramp: Array = cfg["ramp"]      # Array of Color
	var noise_freq: float = cfg["noise_freq"]
	var grain: float = cfg["grain"]
	var rough: float = cfg["roughness"]
	var salt: int = cfg["salt"]

	var tau: float = TAU
	for y in size:
		for x in size:
			var u := float(x) / float(size)
			var v := float(y) / float(size)
			# Map the unit square onto a torus so the texture tiles seamlessly
			# when Terrain3D repeats it across hundreds of metres.
			var a: float = u * tau
			var b: float = v * tau
			var ru: float = cos(a) * noise_freq / tau
			var rv: float = sin(a) * noise_freq / tau
			var su: float = cos(b) * noise_freq / tau
			var sv: float = sin(b) * noise_freq / tau
			var n1: float = _nf.fbm(ru + rv * 1.7, su + sv * 1.7, 4, 2.0, 0.5, salt)
			var n2: float = _nf.noise_2d(ru * 4.0 - sv, su * 4.0 + rv, salt + 3)
			var n3: float = _nf.ridged(ru * 0.5 + sv, su * 0.5 - rv, 3, salt + 7)
			var height: float = clampf(n1 * 0.6 + n2 * grain + n3 * 0.35, 0.0, 1.0)
			heights[y * size + x] = height

			var t: float = clampf(height * 1.15 - 0.05, 0.0, 1.0)
			var col: Color = _ramp_sample(ramp, t)
			# Add subtle per-pixel speckle so large surfaces do not band.
			var speckle: float = (n2 * 0.5 + 0.5) * 0.06
			col = Color(
				clampf(col.r + speckle, 0.0, 1.0),
				clampf(col.g + speckle, 0.0, 1.0),
				clampf(col.b + speckle, 0.0, 1.0),
				1.0
			)
			albedo.set_pixel(x, y, col)

	albedo.generate_mipmaps()
	var normal := _normal_map(heights, size, cfg["normal_strength"])
	return {
		"albedo": albedo,
		"normal": normal,
		"roughness": rough,
	}


func _style_config(style: String) -> Dictionary:
	match style:
		"rock":
			return {
				"ramp": [Color("2f2b28"), Color("57504a"), Color("8b8378"), Color("b8b2a6")],
				"noise_freq": 9.0, "grain": 0.35, "roughness": 0.85, "salt": 41,
				"normal_strength": 3.2,
			}
		"snow":
			return {
				"ramp": [Color("b9c6d8"), Color("dde6f2"), Color("f4f8ff")],
				"noise_freq": 5.0, "grain": 0.12, "roughness": 0.35, "salt": 23,
				"normal_strength": 1.1,
			}
		"sand":
			return {
				"ramp": [Color("9a8b6b"), Color("bfae8b"), Color("d9cdb1")],
				"noise_freq": 14.0, "grain": 0.18, "roughness": 0.8, "salt": 67,
				"normal_strength": 0.9,
			}
		"moss":
			return {
				"ramp": [Color("1f2a1c"), Color("35452c"), Color("4d6038")],
				"noise_freq": 8.0, "grain": 0.4, "roughness": 0.95, "salt": 89,
				"normal_strength": 2.4,
			}
		_: # grass
			return {
				"ramp": [Color("2d4023"), Color("435a2e"), Color("5c7a38"), Color("7d9648")],
				"noise_freq": 11.0, "grain": 0.42, "roughness": 0.9, "salt": 11,
				"normal_strength": 2.0,
			}


func _ramp_sample(ramp: Array, t: float) -> Color:
	if ramp.size() == 1:
		return ramp[0]
	var scaled: float = clampf(t, 0.0, 1.0) * float(ramp.size() - 1)
	var i: int = mini(floori(scaled), ramp.size() - 2)
	var f: float = scaled - float(i)
	return (ramp[i] as Color).lerp(ramp[i + 1], f)


func _normal_map(heights: PackedFloat32Array, size: int, strength: float) -> Image:
	var img := Image.create_empty(size, size, true, Image.FORMAT_RGBA8)
	for y in size:
		var y0: int = (y - 1 + size) % size
		var y1: int = (y + 1) % size
		for x in size:
			var x0: int = (x - 1 + size) % size
			var x1: int = (x + 1) % size
			var dx: float = heights[y * size + x1] - heights[y * size + x0]
			var dy: float = heights[y1 * size + x] - heights[y0 * size + x]
			var n := Vector3(-dx * strength, dy * strength, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5, 1.0))
	img.generate_mipmaps()
	return img


# ---------------------------------------------------------------------------
# Foliage textures
# ---------------------------------------------------------------------------

## A card of grass blades with alpha.
func make_grass_card(size: int = 256) -> Image:
	var img := Image.create_empty(size, size, true, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var blades: int = 26
	for b in blades:
		var base_x: float = rng.randf_range(6.0, float(size - 6))
		var blade_h: float = rng.randf_range(float(size) * 0.45, float(size) * 0.96)
		var lean: float = rng.randf_range(-0.45, 0.45)
		var width: float = rng.randf_range(1.5, 3.6)
		var tint: float = rng.randf_range(0.0, 1.0)
		var dark: Color = Color(0.13, 0.2, 0.1).lerp(Color(0.22, 0.32, 0.15), tint)
		var light: Color = Color(0.4, 0.55, 0.26).lerp(Color(0.62, 0.72, 0.38), tint)
		for y in int(blade_h):
			var t: float = float(y) / blade_h
			var cx: float = base_x + lean * blade_h * t * t
			var half_w: float = maxf(0.6, width * (1.0 - t * 0.85))
			var col: Color = dark.lerp(light, t * 0.9)
			var py: int = size - 1 - y
			for dx in range(int(-half_w) - 1, int(half_w) + 2):
				var px: int = int(cx + float(dx))
				if px < 0 or px >= size or py < 0 or py >= size:
					continue
				var edge: float = 1.0 - absf(float(dx)) / (half_w + 0.5)
				if edge <= 0.0:
					continue
				var a: float = clampf(edge * 1.25, 0.0, 1.0)
				var prev: Color = img.get_pixel(px, py)
				var out := Color(
					lerpf(prev.r, col.r, a),
					lerpf(prev.g, col.g, a),
					lerpf(prev.b, col.b, a),
					clampf(prev.a + a, 0.0, 1.0)
				)
				img.set_pixel(px, py, out)
	img.generate_mipmaps()
	return img


## A pine / cypress silhouette with alpha, drawn as layered triangles.
func make_pine_card(size: int = 256) -> Image:
	var img := Image.create_empty(size, size, true, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var trunk_w: int = maxi(2, int(float(size) * 0.035))
	var trunk_h: float = float(size) * 0.22
	var trunk_col := Color(0.16, 0.12, 0.09)
	for y in int(trunk_h):
		var py: int = size - 1 - y
		for dx in range(-trunk_w, trunk_w + 1):
			var px: int = size / 2 + dx
			if px >= 0 and px < size:
				img.set_pixel(px, py, trunk_col)

	var layers: int = 4
	var canopy_bottom: float = trunk_h
	var canopy_top: float = float(size) * 0.99
	for l in layers:
		var t0: float = float(l) / float(layers)
		var y_bottom: float = lerpf(canopy_bottom, canopy_top, t0)
		var y_top: float = lerpf(y_bottom, canopy_top, 0.72)
		var max_half: float = lerpf(float(size) * 0.32, float(size) * 0.1, t0)
		var col_a: Color = Color(0.07, 0.13, 0.1).lerp(Color(0.16, 0.26, 0.16), t0)
		var col_b: Color = Color(0.18, 0.3, 0.2).lerp(Color(0.34, 0.44, 0.26), t0)
		var y_start: int = int(y_bottom)
		var y_end: int = int(y_top)
		for y in range(y_start, y_end):
			var f: float = float(y - y_start) / maxf(float(y_end - y_start), 1.0)
			var half: float = max_half * (1.0 - f)
			var col: Color = col_a.lerp(col_b, f * 0.8)
			# Ragged edge for a hand-painted silhouette
			var wobble: float = _nf.noise_2d(float(y) * 0.25, float(l) * 7.3, 3) * 3.0
			half += wobble
			var py: int = size - 1 - y
			for dx in range(-int(half), int(half) + 1):
				var px: int = size / 2 + dx
				if px < 0 or px >= size or py < 0 or py >= size:
					continue
				var a: float = clampf(1.0 - absf(float(dx)) / (half + 1.0), 0.0, 1.0)
				a = sqrt(a)
				var prev: Color = img.get_pixel(px, py)
				img.set_pixel(px, py, Color(
					lerpf(prev.r, col.r, a),
					lerpf(prev.g, col.g, a),
					lerpf(prev.b, col.b, a),
					clampf(prev.a + a, 0.0, 1.0)
				))
	img.generate_mipmaps()
	return img
