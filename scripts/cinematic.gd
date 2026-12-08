extends Camera3D
## Cinematic - an automatic fly-through camera.
##
## The camera glides along a closed, seam-free path around the island: it banks
## over the coast, climbs the ridge line, skims the lake and rises past the
## summit, then loops back without a visible cut. Sun position and fog are
## animated along with it, so one loop carries you from dawn to golden hour and
## into a cold blue dusk.
##
## Everything is a pure function of `_t`, so the motion is smooth, deterministic
## and perfectly loopable - nothing is tweened, nothing drifts over time.
##
## Attached at runtime by `main.gd`; press C to enter / leave the fly-through.

## Seconds for one full loop.
var duration: float = 96.0
## Vertical margin kept above the terrain, in metres.
var clearance: float = 26.0
## How far the camera looks ahead along its own path.
var look_ahead: float = 0.045
## Multiplier on the drift of the sun across the loop.
var day_span: float = 12.0
## Start hour of the animated day.
var start_hour: float = 6.4

var world: Node3D

var _t: float = 0.0
var _active: bool = false

const TAU_F := TAU


func _ready() -> void:
	name = "CinematicCamera"
	process_priority = 100
	set_process(false)


func begin() -> void:
	if world == null:
		push_warning("Cinematic needs a world to fly over.")
		return
	_active = true
	_t = 0.0
	current = true
	set_process(true)


func end() -> void:
	_active = false
	set_process(false)


func is_active() -> bool:
	return _active


func _process(delta: float) -> void:
	if not _active or world == null:
		return
	_t = fposmod(_t + delta, duration)
	var k: float = _t / duration

	global_position = _path_point(k)
	_aim(k)

	# Animated sun: the world slides from dawn through noon into dusk.
	if world.has_method("set_time_of_day"):
		world.set_time_of_day(start_hour + k * day_span)

	if world.has_method("set_weather"):
		# Calm water at the start, mist gathering towards the end of the loop.
		var w: int = 0
		if k > 0.62 and k < 0.80:
			w = 1
		elif k >= 0.80:
			w = 0
		if world.params != null and world.params.weather != w:
			world.set_weather(w)


## The camera path. A closed loop built from sums of sines, so it returns to
## its exact starting point after one `duration` with continuous velocity.
func _path_point(k: float) -> Vector3:
	var a: float = k * TAU_F
	# Radius breathes between 0.30 and 0.62 of the map half-size.
	var half: float = 700.0
	if world.has_method("world_bounds"):
		half = float(world.world_bounds())
	var radius: float = half * (0.46 + 0.16 * sin(a) + 0.05 * sin(a * 3.0 + 0.7))
	var x: float = cos(a) * radius
	var z: float = sin(a) * radius

	# Altitude: ride the terrain with a slow climb-and-dive on top of it.
	var ground: float = 0.0
	if world.has_method("height_at"):
		ground = world.height_at(x, z)
	var lift: float = clearance + 150.0 * (0.5 + 0.5 * sin(a * 2.0 - 1.1))
	var y: float = maxf(ground, 0.0) + lift
	return Vector3(x, y, z)


## Look target: a point ahead on the path, pulled towards the island centre so
## the camera always frames the mountains instead of staring at empty sky.
func _aim(k: float) -> void:
	var ahead: Vector3 = _path_point(fposmod(k + look_ahead, 1.0))
	var centre := Vector3(0.0, 120.0, 0.0)
	if world != null and world.has_method("params") and world.params != null:
		centre.y = world.params.sea_level + world.params.peak_height * 0.30
	var target: Vector3 = ahead.lerp(centre, 0.35)
	look_at(target, Vector3.UP)

	# A touch of bank and breathing FOV: the two small things that make a
	# fly-through feel filmed rather than driven.
	var a: float = k * TAU_F
	rotate_object_local(Vector3.FORWARD, 0.035 * sin(a * 2.0 + 0.4))
	fov = 62.0 + 6.0 * sin(a * 2.0)
