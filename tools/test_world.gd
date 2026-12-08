extends SceneTree
## Headless test suite. Run with:
##
##   godot --headless --path . --script tools/test_world.gd
##
## It validates the pure-GDScript parts of the project (noise, control-map
## packing, world params) and, when Terrain3D is loaded, that the extension can
## actually generate a small world. Exit code 0 = all passed.

const NoiseField := preload("res://scripts/noise_field.gd")
const WorldParams := preload("res://scripts/world_params.gd")
const WorldGenerator := preload("res://scripts/world_generator.gd")

var root: Node3D

var _failures: int = 0
var _checks: int = 0


func _init() -> void:
	root = Node3D.new()
	get_root().add_child(root)
	_test_noise_determinism()
	_test_noise_ranges()
	_test_control_packing()
	_test_params()
	_test_proc_textures()
	await _test_world_generation()
	print("\n%d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(label: String, condition: bool, detail: String = "") -> void:
	_checks += 1
	if condition:
		print("  ok   ", label)
	else:
		_failures += 1
		print("  FAIL ", label, ("  -> " + detail) if detail != "" else "")


func _test_noise_determinism() -> void:
	print("[noise]")
	var a: RefCounted = NoiseField.new(42)
	var b: RefCounted = NoiseField.new(42)
	var same: bool = true
	for i in 200:
		var x: float = float(i) * 0.37
		if not is_equal_approx(a.noise_2d(x, x * 0.5, 3), b.noise_2d(x, x * 0.5, 3)):
			same = false
			break
	_check("same seed -> same samples", same)

	var c: RefCounted = NoiseField.new(43)
	_check("different seed -> different samples",
		not is_equal_approx(a.fbm(1.5, 2.5, 4), c.fbm(1.5, 2.5, 4)))


func _test_noise_ranges() -> void:
	print("[ranges]")
	var nf: RefCounted = NoiseField.new(7)
	var min_n := 1.0e9
	var max_n := -1.0e9
	var sum := 0.0
	var count := 0
	var min_r := 1.0e9
	var max_r := -1.0e9
	for y in 60:
		for x in 60:
			var v: float = nf.noise_2d(float(x) * 0.31, float(y) * 0.29, 1)
			min_n = minf(min_n, v)
			max_n = maxf(max_n, v)
			sum += v
			count += 1
			var r: float = nf.ridged(float(x) * 0.21, float(y) * 0.19, 4, 5)
			min_r = minf(min_r, r)
			max_r = maxf(max_r, r)
	_check("noise_2d inside [-1.2, 1.2]", min_n >= -1.2 and max_n <= 1.2,
		"[%f, %f]" % [min_n, max_n])
	_check("noise_2d roughly centred", absf(sum / float(count)) < 0.12,
		"mean %f" % (sum / float(count)))
	_check("ridged inside [0, 1]", min_r >= 0.0 and max_r <= 1.0,
		"[%f, %f]" % [min_r, max_r])


func _test_control_packing() -> void:
	print("[control map]")
	var wg: Node3D = WorldGenerator.new()
	root.add_child(wg)
	# base 3, overlay 1, blend 200, rot 9, scale 5
	var packed: float = wg._pack_control(3, 1, 200, 9, 5)
	var bytes := PackedByteArray()
	bytes.resize(4)
	bytes.encode_float(0, packed)
	var bits: int = bytes.decode_u32(0)
	_check("base id round-trips", (bits >> 27) & 0x1F == 3, str((bits >> 27) & 0x1F))
	_check("overlay id round-trips", (bits >> 22) & 0x1F == 1, str((bits >> 22) & 0x1F))
	_check("blend round-trips", (bits >> 14) & 0xFF == 200, str((bits >> 14) & 0xFF))
	_check("uv rotation round-trips", (bits >> 10) & 0xF == 9, str((bits >> 10) & 0xF))
	_check("uv scale round-trips", (bits >> 7) & 0x7 == 5, str((bits >> 7) & 0x7))
	_check("navigation bit set", (bits >> 1) & 1 == 1)
	_check("autoshader bit clear", bits & 1 == 0)
	wg.queue_free()


func _test_params() -> void:
	print("[params]")
	var p: RefCounted = WorldParams.new()
	_check("default world size in range", p.world_size >= 1 and p.world_size <= 4)
	_check("peak above sea level", p.peak_height > 0.0 and p.sea_level <= 0.0)
	_check("tree count positive", p.tree_count > 0)


func _test_proc_textures() -> void:
	print("[procedural textures]")
	var gen: RefCounted = preload("res://scripts/proc_textures.gd").new(11)
	var made: Dictionary = gen.make_ground("grass", 64)
	var albedo: Image = made["albedo"]
	var normal: Image = made["normal"]
	_check("albedo size", albedo.get_width() == 64 and albedo.get_height() == 64)
	_check("albedo has variation", albedo.get_pixel(3, 5) != albedo.get_pixel(40, 50))
	var n: Color = normal.get_pixel(32, 32)
	_check("normal is unit-ish",
		absf(Vector3(n.r * 2.0 - 1.0, n.g * 2.0 - 1.0, n.b * 2.0 - 1.0).length() - 1.0) < 0.08)
	var grass: Image = gen.make_grass_card(64)
	_check("grass card uses alpha", grass.get_pixel(0, 0).a < 0.5)
	var pine: Image = gen.make_pine_card(64)
	_check("pine card opaque at base", pine.get_pixel(32, 62).a > 0.5)


## The fly-through must be a closed, seam-free loop that never dips into the
## ground: sample it densely and assert continuity + clearance.
func _test_cinematic_path(world: Node3D) -> void:
	print("[cinematic]")
	var cam: Camera3D = load("res://scripts/cinematic.gd").new()
	cam.world = world
	root.add_child(cam)
	cam.begin()
	var prev: Vector3 = cam._path_point(0.0)
	var start: Vector3 = prev
	var max_jump: float = 0.0
	var min_clearance: float = 1.0e20
	var steps: int = 200
	for i in range(1, steps + 1):
		var k: float = float(i) / float(steps)
		var p: Vector3 = cam._path_point(fposmod(k, 1.0))
		max_jump = maxf(max_jump, p.distance_to(prev))
		min_clearance = minf(min_clearance, p.y - world.height_at(p.x, p.z))
		prev = p
	_check("path is closed", prev.distance_to(start) < 1.0,
		"gap %.3f m" % prev.distance_to(start))
	_check("path is continuous", max_jump < 120.0, "max step %.1f m" % max_jump)
	_check("camera clears the terrain", min_clearance > 0.0,
		"min clearance %.1f m" % min_clearance)
	cam.end()
	cam.queue_free()


func _test_world_generation() -> void:
	print("[world generation]")
	var has_t3d: bool = ClassDB.class_exists("Terrain3D") and ClassDB.can_instantiate("Terrain3D")
	print("  backend: ", "Terrain3D" if has_t3d else "built-in fallback")

	var world: Node3D = WorldGenerator.new()
	var p: RefCounted = WorldParams.new()
	p.world_size = 1
	p.tree_count = 50
	p.grass_density = 0
	world.params = p
	root.add_child(world)
	var start := Time.get_ticks_msec()
	await world.world_ready
	var elapsed := Time.get_ticks_msec() - start
	print("  generated a 1024 m world in %d ms" % elapsed)
	_check("terrain node created", world.terrain != null)
	_check("backend matches availability", world.using_terrain3d == has_t3d)
	_check("height arrays captured", not world._heights.is_empty())
	var h: float = world.height_at(0.0, 0.0)
	_check("height at centre is finite", is_finite(h))
	_check("height range is sane",
		world.stats["height_max"] <= p.peak_height + 1.0 and
		world.stats["height_min"] >= p.sea_level - 27.0,
		"%f .. %f" % [world.stats["height_min"], world.stats["height_max"]])
	_check("sea floor exists", world.stats["height_min"] < p.sea_level)
	_check("peak above snow line",
		world.stats["height_max"] > p.sea_level + p.peak_height * 0.62)
	# height_at() must agree with the stored map within a couple of metres
	var hx: float = 120.0
	var hz: float = -80.0
	var half: float = float(world._world_pixels) * 0.5
	var px: int = int(hx + half)
	var pz: int = int(hz + half)
	var direct: float = world._heights[pz * world._world_pixels + px]
	_check("height_at matches the height map", absf(world.height_at(hx, hz) - direct) < 2.0,
		"%.2f vs %.2f" % [world.height_at(hx, hz), direct])
	_check("foliage was placed or skipped", world.stats["grass_count"] >= 0)
	_test_cinematic_path(world)
	world.queue_free()
	await process_frame
