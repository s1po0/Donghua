extends Node3D
## Main - wires the world generator, the player and the HUD together.

const WorldParams := preload("res://scripts/world_params.gd")

@onready var world: Node3D = $World
@onready var player: CharacterBody3D = $Player
@onready var hud: CanvasLayer = $HUD


func _ready() -> void:
	var params: RefCounted = WorldParams.new()
	world.params = params
	world.progress_handler = _on_progress
	world.world_ready.connect(_on_world_ready)

	player.world = world
	hud.world = world
	hud.player = player

	_on_progress("Preparing", 0.02)


func _on_progress(step: String, fraction: float) -> void:
	hud.show_progress(step, fraction)


func _on_world_ready() -> void:
	hud.hide_loading()
	hud.refresh_stats()
	# Drop the player on the highest comfortable point near the centre.
	var best := Vector2.ZERO
	var best_h := -1.0e20
	for i in 64:
		var a: float = TAU * float(i) / 64.0
		var r: float = 90.0 + float(i % 7) * 22.0
		var x: float = cos(a) * r
		var z: float = sin(a) * r
		var h: float = world.height_at(x, z)
		if h > best_h and h < world.params.sea_level + world.params.peak_height * 0.5:
			best_h = h
			best = Vector2(x, z)
	player.spawn_at(best.x, best.y)
	player.input_enabled = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			player.spawn_at(player.global_position.x, player.global_position.z)
		elif event.keycode == KEY_F1:
			hud.refresh_stats()
			hud.toggle_panel()
