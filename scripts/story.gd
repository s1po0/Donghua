extends Node3D
## Story - episode 1 of "Born Within the Tempest", played by the camera.
##
## This is the director. It owns a list of shots built from the uploaded
## episode script, switches the set between locations, moves the camera through
## keyframes with smooth easing, and lights the effects (fire, the pillar of
## light, the shockwave) at the right moment.
##
## Timeline (12 min at normal speed; `time_scale` compresses it):
##
##   00:00 - 01:30  the rift opens, Sipan's soul is pulled in
##   01:30 - 03:30  rebirth: palace, pillar of light, the baby
##   03:30 - 05:30  age 5: the vault of spirit stones, secret cultivation
##   05:30 - 07:30  the Wang clan's estate, the plot
##   07:30 - 10:00  the raid: assassins over the roofs, fire, mother wounded
##   10:00 - 12:00  awakening: gold eyes, shockwave, father descends, freeze
##
## The episode is played by one camera, so it needs no player character: it is
## a film, not a game. Press C at any time to walk the island yourself.

const Stage := preload("res://scripts/stage.gd")

signal shot_changed(index: int, title: String)
signal finished()

## Global time multiplier. 8.0 turns the 12-minute episode into 90 seconds.
var time_scale: float = 8.0
## Start the episode automatically when the world is ready.
var autoplay: bool = false
## Loop back to the first shot at the end instead of stopping.
var looping: bool = true

var world: Node3D
var hud: Node = null

var _stage: Node3D
var _cam: Camera3D
var _t: float = 0.0
var _shot: int = -1
var _playing: bool = false
var _shake: float = 0.0

## Every shot: title, stage location, duration (seconds of episode time),
## camera start / end (position + look target) and an optional setup hook.
var _shots: Array = []


func _ready() -> void:
	name = "Story"
	set_process(false)


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func build() -> void:
	_stage = Stage.new()
	_stage.name = "Stage"
	_stage.world = world
	add_child(_stage)
	_stage.build()

	_cam = Camera3D.new()
	_cam.name = "StoryCamera"
	_cam.fov = 55.0
	_cam.near = 0.08
	_cam.far = 9000.0
	add_child(_cam)

	_build_shots()


func _p(offset: Vector3, site: String = "palace") -> Vector3:
	var base: Vector3 = _stage.palace_pos
	match site:
		"estate": base = _stage.estate_pos
		"vault": base = _stage.vault_pos
		"rift": base = _stage.rift_pos
		"sky": base = _stage.palace_pos
	return base + offset


func _build_shots() -> void:
	_shots = [
		# --- 1. Transmigration -------------------------------------------
		{
			"title": "01 · لە جیهانێکی ترەوە  —  Transmigration",
			"site": "rift",
			"time": 90.0,
			"from": [_p(Vector3(210.0, -110.0, 300.0), "rift"), _p(Vector3(0.0, 60.0, 0.0), "rift")],
			"to": [_p(Vector3(60.0, -40.0, 120.0), "rift"), _p(Vector3(0.0, 90.0, 0.0), "rift")],
			"enter": "_shot_rift_enter",
		},
		# --- 2. Rebirth in the Lin Clan palace ---------------------------
		{
			"title": "02 · لەدایکبوون لە کۆشکی لین  —  Rebirth",
			"site": "palace",
			"time": 120.0,
			"from": [_p(Vector3(150.0, 120.0, 190.0)), _p(Vector3(0.0, 30.0, 0.0))],
			"to": [_p(Vector3(40.0, 26.0, 74.0)), _p(Vector3(0.0, 22.0, 6.0))],
			"enter": "_shot_palace_enter",
		},
		# --- 3. Clan wealth and hidden secrets ---------------------------
		{
			"title": "03 · سامانی کلان و نهێنی  —  The vault",
			"site": "vault",
			"time": 120.0,
			"from": [_p(Vector3(-7.4, 7.4, 7.6), "vault"), _p(Vector3(0.0, 2.4, 0.0), "vault")],
			"to": [_p(Vector3(-6.2, 5.4, 6.6), "vault"), _p(Vector3(0.6, 3.4, 0.0), "vault")],
			"enter": "_shot_vault_enter",
		},
		# --- 4. The enemies' plot ----------------------------------------
		{
			"title": "04 · پیلانی دوژمنان  —  The plot",
			"site": "estate",
			"time": 120.0,
			"from": [_p(Vector3(-58.0, 34.0, -62.0), "estate"), _p(Vector3(0.0, 8.0, 0.0), "estate")],
			"to": [_p(Vector3(-30.0, 16.0, -34.0), "estate"), _p(Vector3(0.0, 10.0, 0.0), "estate")],
			"enter": "_shot_plot_enter",
		},
		# --- 5. Night of the raid ----------------------------------------
		{
			"title": "05 · شەوی هێرش و ئاگر  —  The raid",
			"site": "estate",
			"time": 150.0,
			"from": [_p(Vector3(-96.0, 62.0, -110.0), "estate"), _p(Vector3(0.0, 14.0, 0.0), "estate")],
			"to": [_p(Vector3(70.0, 46.0, 96.0)), _p(Vector3(0.0, 18.0, 10.0))],
			"enter": "_shot_raid_enter",
		},
		# --- 6. Awakening and cliffhanger --------------------------------
		{
			"title": "06 · هەڵچوونی هێز  —  Awakening",
			"site": "palace",
			"time": 120.0,
			"from": [_p(Vector3(26.0, 12.0, 46.0)), _p(Vector3(0.0, 4.0, 22.0))],
			"to": [_p(Vector3(6.0, 6.0, 34.0)), _p(Vector3(0.0, 4.2, 22.0))],
			"enter": "_shot_awaken_enter",
		},
	]


# ---------------------------------------------------------------------------
# Playback
# ---------------------------------------------------------------------------

func play(from_shot: int = 0) -> void:
	if _shots.is_empty():
		build()
	_playing = true
	_t = 0.0
	_goto(maxi(from_shot, 0))
	set_process(true)
	_cam.current = true


func stop() -> void:
	_playing = false
	set_process(false)


## Jump straight to one shot (also used by the HUD buttons 1-6).
func goto_shot(index: int) -> void:
	_goto(clampi(index, 0, _shots.size() - 1))


func shot_count() -> int:
	return _shots.size()


func is_playing() -> bool:
	return _playing


func _goto(index: int) -> void:
	_shot = index
	_t = 0.0
	var s: Dictionary = _shots[_shot]
	_stage.show_only(String(s["site"]))
	var hook: String = String(s.get("enter", ""))
	if hook != "":
		call(hook)
	_apply_camera(0.0)
	shot_changed.emit(_shot, String(s["title"]))
	if hud != null and hud.has_method("show_hint"):
		hud.show_hint(String(s["title"]))


func _process(delta: float) -> void:
	if not _playing or _shot < 0:
		return
	var s: Dictionary = _shots[_shot]
	var dur: float = float(s["time"])
	_t += delta * time_scale

	var k: float = clampf(_t / dur, 0.0, 1.0)
	_apply_camera(k)
	_stage.tick(delta)

	# Camera shake decays every frame.
	if _shake > 0.0:
		_shake = maxf(_shake - delta * 2.4, 0.0)
		_cam.h_offset = randf_range(-_shake, _shake)
		_cam.v_offset = randf_range(-_shake, _shake)

	if _t >= dur:
		if _shot + 1 < _shots.size():
			_goto(_shot + 1)
		elif looping:
			_goto(0)
		else:
			_playing = false
			set_process(false)
			finished.emit()


func _apply_camera(k: float) -> void:
	var s: Dictionary = _shots[_shot]
	var e: float = _ease(k)
	var a: Array = s["from"]
	var b: Array = s["to"]
	var pos: Vector3 = (a[0] as Vector3).lerp(b[0] as Vector3, e)
	var look: Vector3 = (a[1] as Vector3).lerp(b[1] as Vector3, e)
	_cam.global_position = pos
	# Guard against look_at() with a zero vector on degenerate frames.
	if pos.distance_to(look) > 0.01:
		_cam.look_at(look, Vector3.UP)
	# A slow push-in: the FOV tightens slightly across every shot.
	_cam.fov = lerpf(58.0, 46.0, e)


## Ease in and out, so no shot starts or ends with a jerk.
func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


# ---------------------------------------------------------------------------
# Shot setups
# ---------------------------------------------------------------------------

func _shot_rift_enter() -> void:
	_set_world_time(23.5)
	_set_weather(3)
	_stage.set_fires(false)
	_stage.set_pillar(false)
	_stage.set_assassins_visible(false)
	_stage.sipan_child.visible = false
	_stage.sipan_awakened.visible = false
	_stage.mother.visible = false
	_stage.father.visible = false
	shake(0.35)


func _shot_palace_enter() -> void:
	_set_world_time(7.2)
	_set_weather(1)
	_stage.set_fires(false)
	_stage.set_pillar(true, 1.0)
	_stage.set_assassins_visible(false)
	_stage.birth_light.light_energy = 6.0
	_stage.birth_light.position = _stage.palace_pos + Vector3(0.0, 18.0, -6.0)
	_stage.sipan_child.visible = true
	_stage.sipan_child.scale = Vector3.ONE * 0.45
	_stage.sipan_awakened.visible = false
	_stage.mother.visible = true
	_stage.mother.position = _stage.palace_pos + Vector3(4.6, 2.4, 30.0)
	_stage.father.visible = false
	shake(0.0)
	# Fade the pillar down as the shot runs, so it reads as a burst.
	var tw := create_tween()
	tw.tween_property(_stage.birth_light, "light_energy", 0.4, 9.0)


func _shot_vault_enter() -> void:
	_set_world_time(1.5)
	_set_weather(0)
	_stage.set_fires(false)
	_stage.set_pillar(false)
	_stage.set_assassins_visible(false)
	shake(0.0)


func _shot_plot_enter() -> void:
	_set_world_time(22.0)
	_set_weather(2)
	_stage.set_fires(false)
	_stage.set_pillar(false)
	_stage.set_assassins_visible(true)
	_stage.sipan_child.visible = false
	_stage.sipan_awakened.visible = false
	_stage.mother.visible = false
	_stage.father.visible = false
	shake(0.0)


func _shot_raid_enter() -> void:
	_set_world_time(0.8)
	_set_weather(3)
	_stage.set_fires(true)
	_stage.set_pillar(false)
	_stage.set_assassins_visible(true)
	_stage.sipan_child.visible = true
	_stage.sipan_child.visible = false
	_stage.mother.visible = true
	_stage.mother.position = _stage.palace_pos + Vector3(4.6, 2.4, 30.0)
	_stage.sipan_awakened.visible = false
	shake(0.6)


func _shot_awaken_enter() -> void:
	_set_world_time(1.2)
	_set_weather(3)
	_stage.set_fires(true)
	_stage.set_pillar(false)
	_stage.set_assassins_visible(true)
	_stage.sipan_child.visible = false
	_stage.sipan_awakened.visible = true
	_stage.sipan_awakened.scale = Vector3.ONE
	_stage.mother.visible = true
	_stage.father.visible = true
	_stage.shockwave.visible = false
	_stage.shockwave.scale = Vector3.ONE * 0.1
	# The outburst lands a beat into the shot.
	var tw := create_tween()
	tw.tween_interval(1.2)
	tw.tween_callback(func() -> void:
		_stage.shockwave.visible = true
		shake(1.1))
	shake(0.0)


func _set_world_time(hour: float) -> void:
	if world != null and world.has_method("set_time_of_day"):
		world.set_time_of_day(hour)


func _set_weather(mode: int) -> void:
	if world != null and world.has_method("set_weather"):
		world.set_weather(mode)
