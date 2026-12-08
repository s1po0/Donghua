extends Node3D
## Stage - the physical set for episode 1.
##
## Lays the whole episode's scenery into the procedural island: the Lin clan's
## palace on the summit, the spirit-stone vault underneath it, the Wang clan's
## dark estate across the valley, the golden rift in the storm above, plus the
## characters, fire and the awakening shockwave.
##
## Everything is built once and then shown / hidden by scripts/story.gd, so the
## episode can jump between locations without a loading pause.

const Props := preload("res://scripts/props.gd")

var world: Node3D

# Location roots - each scene shows one group.
var rift_site: Node3D
var palace_site: Node3D
var vault_site: Node3D
var estate_site: Node3D

# Characters
var sipan_child: Node3D
var sipan_awakened: Node3D
var mother: Node3D
var father: Node3D
var assassins: Array[Node3D] = []

# Effects
var pillar: Node3D
var birth_light: OmniLight3D
var shockwave: MeshInstance3D
var fires: Array[Node3D] = []

var palace_pos := Vector3.ZERO
var estate_pos := Vector3(420.0, 0.0, 380.0)
var vault_pos := Vector3(0.0, -1200.0, 0.0)
var rift_pos := Vector3(0.0, 640.0, -520.0)

var _t: float = 0.0


func build() -> void:
	_place_sites()
	_build_rift()
	_build_palace()
	_build_vault()
	_build_estate()
	_build_characters()
	hide_all()


## Palace on the flattest high point near the centre; the rest follows it.
func _place_sites() -> void:
	if world != null and world.has_method("height_at"):
		var best := Vector2.ZERO
		var best_h := -1.0e20
		for i in 96:
			var a: float = TAU * float(i) / 96.0
			var r: float = 60.0 + float(i % 9) * 34.0
			var x: float = cos(a) * r
			var z: float = sin(a) * r
			var h: float = world.height_at(x, z)
			# A summit plateau, not the very tip: room for a palace.
			var want: float = world.params.sea_level + world.params.peak_height * 0.55
			if absf(h - want) < absf(best_h - want):
				best_h = h
				best = Vector2(x, z)
		palace_pos = Vector3(best.x, best_h - 2.0, best.y)
		estate_pos = palace_pos + Vector3(560.0, 0.0, 420.0)
		estate_pos.y = world.height_at(estate_pos.x, estate_pos.z) - 1.0
		rift_pos = palace_pos + Vector3(0.0, 700.0, -560.0)


# ---------------------------------------------------------------------------
# Locations
# ---------------------------------------------------------------------------

func _build_rift() -> void:
	rift_site = Node3D.new()
	rift_site.name = "RiftSite"
	add_child(rift_site)
	var rift: Node3D = Props.build_rift(96.0)
	rift.position = rift_pos
	rift_site.add_child(rift)
	rift_site.set_meta("rift", rift)

	# Storm clouds around the tear, made of big soft sprites.
	var clouds := GPUParticles3D.new()
	clouds.amount = 60
	clouds.lifetime = 30.0
	clouds.preprocess = 20.0
	clouds.emitting = true
	clouds.visibility_aabb = AABB(Vector3(-1600, -600, -1600), Vector3(3200, 1600, 3200))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(900.0, 90.0, 900.0)
	pm.direction = Vector3(1.0, 0.1, 0.4)
	pm.spread = 40.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 16.0
	pm.gravity = Vector3(0.0, -0.4, 0.0)
	pm.scale_min = 40.0
	pm.scale_max = 140.0
	pm.color = Color(0.32, 0.34, 0.44, 0.55)
	clouds.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	cmat.vertex_color_use_as_albedo = true
	cmat.albedo_texture = Props.soft_disc(64)
	quad.material = cmat
	clouds.draw_pass_1 = quad
	clouds.position = rift_pos + Vector3(0.0, -120.0, 0.0)
	rift_site.add_child(clouds)


func _build_palace() -> void:
	palace_site = Node3D.new()
	palace_site.name = "PalaceSite"
	add_child(palace_site)

	var palace: Node3D = Props.build_palace(62.0, 3)
	palace.position = palace_pos
	palace_site.add_child(palace)

	# Outer wall + gate towers so the estate reads as a clan compound.
	var wall_mat := Props.mat(Props.STONE, 0.92)
	for i in 4:
		var a: float = TAU * float(i) / 4.0
		var d: float = 96.0
		var p := palace_pos + Vector3(cos(a) * d, 6.0, sin(a) * d)
		var tower: Node3D = Props.build_pavilion(13.0, Props.LACQUER)
		tower.position = p
		tower.rotation.y = a
		palace_site.add_child(tower)
	# Low wall segments between the towers
	for i in 4:
		var a0: float = TAU * float(i) / 4.0
		var a1: float = TAU * float((i + 1) % 4) / 4.0
		var p0 := palace_pos + Vector3(cos(a0) * 96.0, 0.0, sin(a0) * 96.0)
		var p1 := palace_pos + Vector3(cos(a1) * 96.0, 0.0, sin(a1) * 96.0)
		var mid: Vector3 = (p0 + p1) * 0.5
		var span: float = p0.distance_to(p1)
		var seg := Props.box(palace_site, Vector3(span, 9.0, 2.2),
			Vector3(mid.x, palace_pos.y + 4.0, mid.z), wall_mat)
		seg.look_at(Vector3(p1.x, mid.y, p1.z), Vector3.UP)

	# Courtyard light and a few banners
	for i in 6:
		var a: float = TAU * float(i) / 6.0
		var lp := palace_pos + Vector3(cos(a) * 46.0, 3.0, sin(a) * 46.0)
		Props.lantern(palace_site, lp, Color(1.0, 0.72, 0.36), 1.2)

	# The pillar of golden light of the birth scene.
	pillar = _build_pillar()
	pillar.position = palace_pos + Vector3(0.0, 0.0, -6.0)
	palace_site.add_child(pillar)

	birth_light = OmniLight3D.new()
	birth_light.light_color = Color(1.0, 0.86, 0.52)
	birth_light.light_energy = 0.0
	birth_light.omni_range = 160.0
	palace_site.add_child(birth_light)


func _build_pillar() -> Node3D:
	var root := Node3D.new()
	root.name = "PillarOfLight"
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 9.0
	cyl.bottom_radius = 15.0
	cyl.height = 420.0
	cyl.radial_segments = 24
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	beam.mesh = cyl
	beam.position = Vector3(0.0, 200.0, 0.0)
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode blend_add, cull_disabled, unshaded, depth_draw_never, shadows_disabled;

uniform vec3 col : source_color = vec3(1.0, 0.88, 0.58);
uniform float strength = 1.0;

varying float v_h;

void vertex() {
	v_h = UV.y;
}

void fragment() {
	// Bright at the base, feathering out towards the sky, with soft edges.
	float fall = pow(1.0 - v_h, 1.6);
	float edge = pow(clamp(1.0 - abs(dot(NORMAL, VIEW)), 0.0, 1.0), 0.6);
	float band = 0.85 + 0.15 * sin(v_h * 26.0 - TIME * 2.2);
	ALBEDO = col * (1.6 + fall * 2.2) * band;
	ALPHA = clamp(fall * edge * strength, 0.0, 1.0) * 0.85;
}
"""
	var m := ShaderMaterial.new()
	m.shader = shader
	beam.material_override = m
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beam)
	root.set_meta("beam", beam)
	return root


func _build_vault() -> void:
	vault_site = Node3D.new()
	vault_site.name = "VaultSite"
	add_child(vault_site)
	var vault: Node3D = Props.build_vault(18.0)
	vault.position = vault_pos
	vault_site.add_child(vault)


func _build_estate() -> void:
	estate_site = Node3D.new()
	estate_site.name = "EstateSite"
	add_child(estate_site)

	var dark := Color(0.16, 0.10, 0.10)
	for i in 5:
		var a: float = TAU * float(i) / 5.0 + 0.6
		var d: float = 34.0 + float(i % 3) * 22.0
		var p := estate_pos + Vector3(cos(a) * d, 0.0, sin(a) * d)
		var pav: Node3D = Props.build_pavilion(15.0, dark)
		pav.position = p
		pav.rotation.y = a * 1.7
		estate_site.add_child(pav)

	# Gloomy red lanterns
	for i in 8:
		var a2: float = TAU * float(i) / 8.0
		Props.lantern(estate_site, estate_pos + Vector3(cos(a2) * 52.0, 4.0, sin(a2) * 52.0),
			Color(0.9, 0.28, 0.18), 0.9, 0.5)

	# Fire patches, placed but not lit until the raid.
	for i in 7:
		var a3: float = TAU * float(i) / 7.0 + 0.35
		var fp := estate_pos + Vector3(cos(a3) * (40.0 + float(i % 4) * 16.0), 1.0,
			sin(a3) * (40.0 + float(i % 3) * 18.0))
		var fire: Node3D = Props.build_fire(0.8 + float(i % 3) * 0.35)
		fire.position = fp
		fire.visible = false
		estate_site.add_child(fire)
		fires.append(fire)

	# And a few fires on the palace side for the raid itself.
	for i in 4:
		var a4: float = TAU * float(i) / 4.0 + 1.2
		var fp2 := palace_pos + Vector3(cos(a4) * 78.0, 2.0, sin(a4) * 78.0)
		var fire2: Node3D = Props.build_fire(1.0)
		fire2.position = fp2
		fire2.visible = false
		palace_site.add_child(fire2)
		fires.append(fire2)


func _build_characters() -> void:
	# Sipan as a child in the palace courtyard
	sipan_child = Props.build_cultivator(Color(0.20, 0.26, 0.42), Color(0.80, 0.66, 0.34),
		false, true, false)
	sipan_child.position = palace_pos + Vector3(0.0, 2.4, 26.0)
	sipan_child.rotation.y = PI
	palace_site.add_child(sipan_child)

	# Sipan awakened: same figure, gold eyes, larger presence
	sipan_awakened = Props.build_cultivator(Color(0.16, 0.18, 0.34), Color(0.92, 0.76, 0.38),
		true, false, true)
	sipan_awakened.position = palace_pos + Vector3(0.0, 2.4, 22.0)
	sipan_awakened.rotation.y = PI
	sipan_awakened.visible = false
	palace_site.add_child(sipan_awakened)

	# Mother and father
	mother = Props.build_cultivator(Color(0.42, 0.16, 0.26), Color(0.86, 0.72, 0.44),
		false, false, false)
	mother.position = palace_pos + Vector3(4.6, 2.4, 30.0)
	mother.rotation.y = PI * 0.85
	palace_site.add_child(mother)

	father = Props.build_cultivator(Color(0.14, 0.18, 0.30), Color(0.88, 0.72, 0.34),
		false, false, true)
	father.position = palace_pos + Vector3(-60.0, 90.0, -80.0)
	father.rotation.y = PI * 1.2
	father.visible = false
	palace_site.add_child(father)

	# Assassins: ten silhouettes spread around the estate, all hidden at first.
	for i in 10:
		var a: float = TAU * float(i) / 10.0
		var r: float = 26.0 + float(i % 4) * 13.0
		var asn: Node3D = Props.build_assassin(1.0)
		asn.position = estate_pos + Vector3(cos(a) * r, 0.6, sin(a) * r)
		asn.rotation.y = -a
		asn.visible = false
		estate_site.add_child(asn)
		assassins.append(asn)

	for c in [sipan_child, sipan_awakened, mother, father]:
		c.visible = false

	# The shockwave of the finale
	shockwave = Props.build_shockwave()
	shockwave.position = sipan_awakened.position + Vector3(0.0, 1.2, 0.0)
	shockwave.visible = false
	palace_site.add_child(shockwave)


# ---------------------------------------------------------------------------
# Visibility + animation
# ---------------------------------------------------------------------------

func hide_all() -> void:
	rift_site.visible = false
	palace_site.visible = false
	vault_site.visible = false
	estate_site.visible = false


func show_only(which: String) -> void:
	hide_all()
	match which:
		"rift": rift_site.visible = true
		"palace": palace_site.visible = true
		"vault": vault_site.visible = true
		"estate": estate_site.visible = true


func set_fires(on: bool) -> void:
	for f in fires:
		if is_instance_valid(f):
			f.visible = on


func set_assassins_visible(on: bool) -> void:
	for a in assassins:
		if is_instance_valid(a):
			a.visible = on


func set_pillar(on: bool, strength: float = 1.0) -> void:
	if pillar == null:
		return
	pillar.visible = on
	var beam: MeshInstance3D = pillar.get_meta("beam")
	if beam != null and beam.material_override is ShaderMaterial:
		(beam.material_override as ShaderMaterial).set_shader_parameter("strength", strength)


## Advances all the ambient motion: assassins gliding, shockwave expanding,
## characters breathing and swaying.
func tick(delta: float) -> void:
	_t += delta

	# Assassins drift on sine arcs (the "qinggong" glide over the rooftops).
	for i in assassins.size():
		var a: Node3D = assassins[i]
		if not is_instance_valid(a) or not a.visible:
			continue
		var phase: float = _t * 0.55 + float(i) * 1.3
		a.position.y = estate_pos.y + 0.6 + 7.0 + sin(phase) * 5.5
		a.rotation.z = sin(phase * 0.7) * 0.22
		a.rotation.y += delta * 0.35

	# Gentle idle sway on the standing characters.
	for c in [sipan_child, sipan_awakened, mother]:
		if c != null and is_instance_valid(c) and c.visible:
			c.rotation.z = sin(_t * 0.9 + c.position.x) * 0.012

	# Father hovers.
	if father != null and father.visible:
		father.position.y = palace_pos.y + 90.0 + sin(_t * 0.8) * 3.0

	# Shockwave: expands and fades on its own once visible.
	if shockwave != null and shockwave.visible:
		var s: float = minf(shockwave.scale.x + delta * 46.0, 130.0)
		shockwave.scale = Vector3(s, s * 0.35, s)
		var m := shockwave.material_override
		if m is StandardMaterial3D:
			var fade: float = clampf(1.0 - s / 130.0, 0.0, 1.0)
			(m as StandardMaterial3D).emission_energy_multiplier = 9.0 * fade

	# Pillar shimmer.
	if pillar != null and pillar.visible:
		var beam: MeshInstance3D = pillar.get_meta("beam")
		if beam != null:
			beam.rotation.y += delta * 0.25
