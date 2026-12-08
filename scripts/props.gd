extends RefCounted
## Props - procedural Xianxia scenery built entirely from primitives.
##
## Everything here is generated in code: palace halls with tiered roofs and
## upturned eaves, red lacquer pillars, lanterns, a spirit-stone vault, the
## golden rift from the opening, a rival clan's dark estate, fire, and a
## stylised cultivator figure. No imported meshes.
##
## Every function returns a Node3D the caller can move, scale or tween.

# ---------------------------------------------------------------------------
# Materials
# ---------------------------------------------------------------------------

static func mat(color: Color, roughness: float = 0.85, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


static func glow(color: Color, energy: float = 2.0, albedo: Color = Color.BLACK) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return m


const STONE := Color(0.42, 0.41, 0.39)
const STONE_DARK := Color(0.24, 0.23, 0.22)
const LACQUER := Color(0.48, 0.09, 0.07)
const ROOF := Color(0.11, 0.12, 0.15)
const GOLD := Color(0.85, 0.68, 0.31)
const WOOD := Color(0.20, 0.14, 0.10)
const JADE := Color(0.30, 0.62, 0.52)


# ---------------------------------------------------------------------------
# Small building blocks
# ---------------------------------------------------------------------------

static func box(parent: Node3D, size: Vector3, pos: Vector3, material: Material,
		rot_y: float = 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation.y = rot_y
	mi.material_override = material
	parent.add_child(mi)
	return mi


static func cylinder(parent: Node3D, radius: float, height: float, pos: Vector3,
		material: Material, sides: int = 12, top_radius: float = -1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = material
	parent.add_child(mi)
	return mi


static func sphere(parent: Node3D, radius: float, pos: Vector3, material: Material,
		segments: int = 12) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = segments
	mesh.rings = segments / 2
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = material
	parent.add_child(mi)
	return mi


## A four-sided pyramid: the body of a Chinese roof.
static func pyramid(parent: Node3D, radius: float, height: float, pos: Vector3,
		material: Material) -> MeshInstance3D:
	var mi := cylinder(parent, radius, height, pos, material, 4, 0.0)
	mi.rotation.y = PI * 0.25
	return mi


## One curved (upturned) eave corner, made of two tilted slabs.
static func eave(parent: Node3D, pos: Vector3, length: float, material: Material,
		angle_deg: float, yaw_deg: float) -> void:
	var arm := box(parent, Vector3(length, 0.34, 1.5), pos, material)
	arm.rotation = Vector3(deg_to_rad(angle_deg), deg_to_rad(yaw_deg), 0.0)
	var tip := box(parent, Vector3(length * 0.45, 0.3, 1.3), Vector3.ZERO, material)
	arm.add_child(tip)
	tip.position = Vector3(length * 0.55, 0.9, 0.0)
	tip.rotation.z = deg_to_rad(angle_deg * 0.8)


## A hanging lantern: warm glass ball plus a real light.
static func lantern(parent: Node3D, pos: Vector3, color: Color = Color(0.98, 0.72, 0.35),
		energy: float = 1.6, radius: float = 0.42) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	sphere(root, radius, Vector3.ZERO, glow(color, 2.4, Color(0.6, 0.25, 0.12)), 10)
	var cord := box(root, Vector3(0.06, 1.2, 0.06), Vector3(0.0, radius + 0.6, 0.0),
		mat(Color(0.15, 0.12, 0.10)))
	cord.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = radius * 12.0
	light.shadow_enabled = false
	root.add_child(light)
	return root


# ---------------------------------------------------------------------------
# Palace
# ---------------------------------------------------------------------------

## A grand hall: stone terrace, red pillars, two tiers of dark roof with
## upturned corners, golden trim and lanterns. Roughly `span` metres wide.
static func build_palace(span: float = 44.0, tiers: int = 2) -> Node3D:
	var root := Node3D.new()
	root.name = "Palace"

	var stone := mat(STONE, 0.92)
	var stone_dark := mat(STONE_DARK, 0.95)
	var lacquer := mat(LACQUER, 0.55, 0.05)
	var roof := mat(ROOF, 0.7)
	var gold := mat(GOLD, 0.32, 0.85)
	var wood := mat(WOOD, 0.85)

	# --- Stone terrace (two steps) ---
	box(root, Vector3(span * 1.45, 2.2, span * 1.15), Vector3(0.0, -1.1, 0.0), stone_dark)
	box(root, Vector3(span * 1.2, 2.0, span * 0.95), Vector3(0.0, 1.0, 0.0), stone)
	# Front stairs
	for i in 5:
		var w: float = span * 0.5
		box(root, Vector3(w, 0.8, 1.6), Vector3(0.0, -0.4 + float(i) * 0.8, span * 0.5 + 3.0 - float(i) * 1.4), stone)

	# --- Hall body ---
	var body_w: float = span * 0.86
	var body_d: float = span * 0.62
	var body_h: float = 9.0
	box(root, Vector3(body_w, body_h, body_d), Vector3(0.0, 2.0 + body_h * 0.5, 0.0), wood)
	# Red lacquer walls, inset slightly so the wood reads as a frame
	box(root, Vector3(body_w - 1.6, body_h - 1.4, body_d + 0.5),
		Vector3(0.0, 2.0 + body_h * 0.5 + 0.3, 0.0), lacquer)

	# --- Pillars along the front ---
	var cols: int = 6
	for i in cols:
		var x: float = lerpf(-body_w * 0.5 + 2.0, body_w * 0.5 - 2.0, float(i) / float(cols - 1))
		cylinder(root, 0.62, body_h + 1.6, Vector3(x, 2.0 + (body_h + 1.6) * 0.5, body_d * 0.5 + 1.4), lacquer, 12)
		# Golden bracket cap
		box(root, Vector3(1.7, 0.45, 1.7), Vector3(x, 2.0 + body_h + 1.7, body_d * 0.5 + 1.4), gold)

	# --- Roofs ---
	var y: float = 2.0 + body_h + 1.4
	var r: float = maxf(body_w, body_d) * 0.80
	for t in tiers:
		var rh: float = 7.5 - float(t) * 1.8
		pyramid(root, r, rh, Vector3(0.0, y + rh * 0.5, 0.0), roof)
		# Golden ridge line on top of each tier
		box(root, Vector3(0.5, 0.4, r * 1.2), Vector3(0.0, y + rh + 0.15, 0.0), gold)
		# Upturned eaves at the four corners
		for c in 4:
			var ang: float = TAU * float(c) / 4.0 + PI * 0.25
			var ex: float = cos(ang) * r * 0.72
			var ez: float = sin(ang) * r * 0.72
			eave(root, Vector3(ex, y + 0.5, ez), r * 0.42, roof,
				-12.0, rad_to_deg(ang))
		y += rh * 0.62
		r *= 0.72

	# --- Lanterns hanging under the first eave ---
	for i in 5:
		var lx: float = lerpf(-body_w * 0.42, body_w * 0.42, float(i) / 4.0)
		lantern(root, Vector3(lx, 2.0 + body_h + 0.2, body_d * 0.5 + 2.6), Color(0.98, 0.70, 0.34), 1.5)

	return root


## A small open pavilion: four pillars, one roof. Used for the rival estate.
static func build_pavilion(span: float = 12.0, body_color: Color = LACQUER) -> Node3D:
	var root := Node3D.new()
	root.name = "Pavilion"
	var stone := mat(STONE_DARK, 0.95)
	var wall := mat(body_color, 0.6)
	var roof := mat(ROOF, 0.72)
	var gold := mat(GOLD, 0.35, 0.8)

	box(root, Vector3(span * 1.25, 1.4, span * 1.25), Vector3(0.0, -0.7, 0.0), stone)
	box(root, Vector3(span * 0.8, 0.9, span * 0.8), Vector3(0.0, 1.15, 0.0), wall)
	for c in 4:
		var ang: float = TAU * float(c) / 4.0 + PI * 0.25
		var px: float = cos(ang) * span * 0.42
		var pz: float = sin(ang) * span * 0.42
		cylinder(root, 0.34, 6.4, Vector3(px, 4.7, pz), wall, 10)
	var rh: float = span * 0.55
	pyramid(root, span * 0.82, rh, Vector3(0.0, 8.0 + rh * 0.5, 0.0), roof)
	box(root, Vector3(0.4, 0.35, span * 0.9), Vector3(0.0, 8.0 + rh + 0.2, 0.0), gold)
	for c in 4:
		var ang2: float = TAU * float(c) / 4.0 + PI * 0.25
		eave(root, Vector3(cos(ang2) * span * 0.55, 8.3, sin(ang2) * span * 0.55),
			span * 0.38, roof, -10.0, rad_to_deg(ang2))
	return root


# ---------------------------------------------------------------------------
# Spirit-stone vault
# ---------------------------------------------------------------------------

## An interior vault: dark stone room, shelves, glowing spirit stones and
## elixir jars. Returns the root; the caller puts a camera inside.
static func build_vault(width: float = 16.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Vault"
	var stone := mat(Color(0.16, 0.16, 0.18), 0.95)
	var shelf := mat(Color(0.22, 0.15, 0.10), 0.9)
	var gold := mat(GOLD, 0.35, 0.8)

	var h: float = 9.0
	var w: float = width
	# Floor, ceiling, four walls (inward facing is not modelled - simple slabs).
	box(root, Vector3(w, 0.6, w), Vector3(0.0, -0.3, 0.0), stone)
	box(root, Vector3(w, 0.6, w), Vector3(0.0, h, 0.0), stone)
	box(root, Vector3(w, h, 0.6), Vector3(0.0, h * 0.5, -w * 0.5), stone)
	box(root, Vector3(w, h, 0.6), Vector3(0.0, h * 0.5, w * 0.5), stone)
	box(root, Vector3(0.6, h, w), Vector3(-w * 0.5, h * 0.5, 0.0), stone)
	box(root, Vector3(0.6, h, w), Vector3(w * 0.5, h * 0.5, 0.0), stone)

	# Shelves along both long walls
	for side in [-1.0, 1.0]:
		var x: float = side * (w * 0.5 - 1.6)
		for level in 4:
			var y: float = 1.6 + float(level) * 1.7
			box(root, Vector3(2.4, 0.24, w * 0.82), Vector3(x, y, 0.0), shelf)
			# Spirit stones: small emissive crystals in rows
			for i in 7:
				var z: float = lerpf(-w * 0.34, w * 0.34, float(i) / 6.0)
				var tint: Color = Color(0.45, 0.85, 1.0) if (i + level) % 3 else Color(0.85, 0.55, 1.0)
				var crystal := sphere(root, 0.26, Vector3(x + side * 0.5, y + 0.5, z),
					glow(tint, 2.6, tint.darkened(0.6)), 8)
				crystal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Gold trim on the shelf edge
			box(root, Vector3(2.5, 0.06, w * 0.82), Vector3(x, y + 0.14, 0.0), gold)

	# Elixir jars on a central table
	box(root, Vector3(4.0, 0.3, 2.0), Vector3(0.0, 1.2, 0.0), shelf)
	for i in 5:
		var jx: float = lerpf(-1.5, 1.5, float(i) / 4.0)
		cylinder(root, 0.3, 0.75, Vector3(jx, 1.75, 0.0),
			glow(Color(0.6, 0.95, 0.7), 1.2, Color(0.25, 0.5, 0.35)), 10)

	# A single cool light so the vault reads
	var light := OmniLight3D.new()
	light.light_color = Color(0.55, 0.75, 1.0)
	light.light_energy = 2.2
	light.omni_range = w * 1.4
	light.position = Vector3(0.0, h - 1.4, 0.0)
	root.add_child(light)
	return root


# ---------------------------------------------------------------------------
# The rift (golden + violet portal of the opening scene)
# ---------------------------------------------------------------------------

static func build_rift(radius: float = 34.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Rift"

	# Torus ring: the tear itself.
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.86
	torus.outer_radius = radius
	torus.rings = 48
	torus.ring_segments = 16
	var ring := MeshInstance3D.new()
	ring.mesh = torus
	ring.material_override = glow(Color(1.0, 0.82, 0.42), 7.0, Color(0.35, 0.22, 0.05))
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)

	# Inner disc: swirling light. A shader so it actually animates.
	var disc := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(radius * 1.66, radius * 1.66)
	disc.mesh = quad
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform vec3 gold_col : source_color = vec3(1.0, 0.84, 0.45);
uniform vec3 violet_col : source_color = vec3(0.55, 0.32, 0.95);
uniform float spin_speed = 0.55;

varying vec2 uv_c;

void vertex() {
	uv_c = UV;
}

void fragment() {
	vec2 p = uv_c * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float swirl = sin(a * 3.0 + r * 9.0 - TIME * spin_speed * 6.0) * 0.5 + 0.5;
	float core = 1.0 - smoothstep(0.0, 1.0, r);
	float ring = smoothstep(0.55, 0.92, r) * (1.0 - smoothstep(0.92, 1.0, r));
	vec3 col = mix(violet_col, gold_col, core * 0.85 + swirl * 0.25);
	float alpha = (core * 0.85 + ring * 0.9) * (0.55 + swirl * 0.55);
	ALBEDO = col * (1.4 + swirl * 0.8);
	ALPHA = clamp(alpha, 0.0, 1.0);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	disc.material_override = mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(disc)

	# Light spill from the portal onto the storm below.
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.80, 0.45)
	light.light_energy = 6.0
	light.omni_range = radius * 9.0
	root.add_child(light)
	return root


# ---------------------------------------------------------------------------
# Fire
# ---------------------------------------------------------------------------

## A soft round sprite used by fire and mist particles.
static func soft_disc(size: int = 64) -> ImageTexture:
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var c: float = float(size) * 0.5
	for y in size:
		for x in size:
			var d: float = Vector2(float(x) - c, float(y) - c).length() / c
			var a: float = clampf(1.0 - d, 0.0, 1.0)
			a = a * a
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)


static func build_fire(intensity: float = 1.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Fire"

	var p := GPUParticles3D.new()
	p.amount = int(90 * intensity) + 20
	p.lifetime = 1.5
	p.preprocess = 1.0
	p.emitting = true
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-30, -4, -30), Vector3(60, 40, 60))

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 3.2 * intensity
	pm.direction = Vector3.UP
	pm.spread = 22.0
	pm.initial_velocity_min = 6.0 * intensity
	pm.initial_velocity_max = 15.0 * intensity
	pm.gravity = Vector3(0.0, 5.0, 0.0)
	pm.scale_min = 2.2
	pm.scale_max = 6.5 * intensity
	pm.scale_curve = _shrink_curve()
	pm.color = Color(1.0, 0.55, 0.16, 1.0)
	pm.color_ramp = _fire_gradient()
	p.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fmat.vertex_color_use_as_albedo = true
	fmat.albedo_texture = soft_disc(64)
	fmat.disable_receive_shadows = true
	quad.material = fmat
	p.draw_pass_1 = quad
	root.add_child(p)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.2)
	light.light_energy = 4.0 * intensity
	light.omni_range = 26.0 * intensity
	light.position = Vector3(0.0, 2.0, 0.0)
	root.add_child(light)
	return root


static func _shrink_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.35))
	c.add_point(Vector2(0.35, 1.0))
	c.add_point(Vector2(1.0, 0.0))
	return c


static func _fire_gradient() -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.92, 0.55, 1.0))
	g.set_color(1, Color(0.45, 0.08, 0.02, 0.0))
	g.add_point(0.45, Color(1.0, 0.45, 0.10, 0.9))
	return g


# ---------------------------------------------------------------------------
# Shockwave ring (Sipan's outburst)
# ---------------------------------------------------------------------------

static func build_shockwave() -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.82
	torus.outer_radius = 1.0
	torus.rings = 64
	torus.ring_segments = 12
	var mi := MeshInstance3D.new()
	mi.name = "Shockwave"
	mi.mesh = torus
	mi.material_override = glow(Color(1.0, 0.85, 0.42), 9.0, Color(0.3, 0.2, 0.05))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3(0.1, 0.1, 0.1)
	return mi


# ---------------------------------------------------------------------------
# Characters
# ---------------------------------------------------------------------------

## A stylised cultivator assembled from primitives. `gold_eyes` adds the
## awakened glowing eyes of the finale; `child` shortens the proportions.
static func build_cultivator(robe: Color, accent: Color, gold_eyes: bool = false,
		child: bool = false, weapon: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = "Cultivator"

	var robe_mat := mat(robe, 0.78)
	var skin := mat(Color(0.86, 0.72, 0.62), 0.72)
	var hair := mat(Color(0.07, 0.06, 0.08), 0.55)
	var trim := mat(accent, 0.35, 0.7)

	var s: float = 0.62 if child else 1.0

	# Robe (long, flared)
	var skirt := cylinder(root, 0.34 * s, 1.25 * s, Vector3(0.0, 0.62 * s, 0.0),
		robe_mat, 14, 0.20 * s)
	# Torso
	box(root, Vector3(0.46 * s, 0.62 * s, 0.28 * s), Vector3(0.0, 1.42 * s, 0.0), robe_mat)
	# Sash
	box(root, Vector3(0.50 * s, 0.10 * s, 0.31 * s), Vector3(0.0, 1.14 * s, 0.0), trim)
	# Shoulders / collar
	box(root, Vector3(0.62 * s, 0.14 * s, 0.30 * s), Vector3(0.0, 1.70 * s, 0.0), trim)

	# Head + hair
	var head := sphere(root, 0.155 * s, Vector3(0.0, 1.90 * s, 0.0), skin, 14)
	head.name = "Head"
	sphere(root, 0.165 * s, Vector3(0.0, 1.95 * s, -0.02 * s), hair, 14)
	# Long hair falling behind
	box(root, Vector3(0.22 * s, 0.62 * s, 0.10 * s), Vector3(0.0, 1.62 * s, -0.13 * s), hair)
	# Topknot
	cylinder(root, 0.055 * s, 0.16 * s, Vector3(0.0, 2.14 * s, 0.0), hair, 8, 0.02)

	# Eyes
	var eye_z: float = 0.132 * s
	var eye_col: Color = Color(1.0, 0.82, 0.28) if gold_eyes else Color(0.10, 0.09, 0.10)
	var eye_energy: float = 8.0 if gold_eyes else 0.0
	for side in [-1.0, 1.0]:
		var eye := sphere(root, 0.030 * s, Vector3(side * 0.058 * s, 1.91 * s, eye_z),
			glow(eye_col, eye_energy, eye_col), 8)
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		eye.name = "Eye%d" % int(side)
	if gold_eyes:
		var halo := OmniLight3D.new()
		halo.light_color = Color(1.0, 0.82, 0.35)
		halo.light_energy = 2.4
		halo.omni_range = 6.0
		halo.position = Vector3(0.0, 1.95 * s, 0.2 * s)
		root.add_child(halo)

	# Arms
	for side2 in [-1.0, 1.0]:
		var arm := cylinder(root, 0.075 * s, 0.78 * s,
			Vector3(side2 * 0.30 * s, 1.42 * s, 0.02 * s), robe_mat, 8)
		arm.rotation.z = side2 * deg_to_rad(6.0)
		arm.name = "Arm%d" % int(side2)

	# Sword at the hip / in hand
	if weapon:
		var blade := box(root, Vector3(0.05 * s, 0.05 * s, 1.15 * s),
			Vector3(0.34 * s, 1.05 * s, -0.35 * s), mat(Color(0.86, 0.90, 0.96), 0.12, 1.0))
		blade.name = "Sword"
		var guard := box(root, Vector3(0.20 * s, 0.05 * s, 0.06 * s),
			Vector3(0.34 * s, 1.05 * s, 0.22 * s), trim)
		guard.name = "SwordGuard"
	return root


## A masked assassin: dark, hooded, two curved blades.
static func build_assassin(scale_mult: float = 1.0) -> Node3D:
	var root := build_cultivator(
		Color(0.07, 0.07, 0.09), Color(0.22, 0.05, 0.06), false, false, true)
	root.name = "Assassin"
	root.scale = Vector3.ONE * scale_mult
	# Hood
	var hood := sphere(root, 0.19, Vector3(0.0, 1.93, -0.03), mat(Color(0.05, 0.05, 0.06), 0.6), 12)
	hood.name = "Hood"
	# Red mask line
	box(root, Vector3(0.20, 0.035, 0.04), Vector3(0.0, 1.87, 0.14), mat(Color(0.55, 0.06, 0.06), 0.4))
	return root


## The instantiate-friendly wrapper so callers can `load(cls).new()`.
static func make_palace(span: float) -> Node3D:
	return build_palace(span)
