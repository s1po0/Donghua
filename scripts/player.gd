extends CharacterBody3D
## Player - a "sword-flying" cultivator.
##
## Two modes:
##  * GROUND - walks on the terrain with gravity and jumping
##  * FLY    - free flight (the archetypal donghua sword flight)
##
## Mouse look lives here so the scene needs no InputMap entries: arrow keys,
## WASD, Shift, Space, Ctrl, F, R and Esc all work out of the box.

enum Mode { GROUND, FLY }

const WALK_SPEED := 14.0
const SPRINT_SPEED := 30.0
const FLY_SPEED := 60.0
const FLY_BOOST := 220.0
const JUMP_VELOCITY := 9.5
const GRAVITY := 26.0
const MOUSE_SENSITIVITY := 0.0022
const EYE_HEIGHT := 1.65

var mode: int = Mode.GROUND
var world: Node3D
## Set to false by the HUD when the pause panel is open.
var input_enabled: bool = true

@onready var camera: Camera3D = $Camera3D
@onready var body: Node3D = $Body

var _yaw: float = 0.0
var _pitch: float = 0.0
var _bob_time: float = 0.0
var _base_fov: float = 75.0


func _ready() -> void:
	camera.position = Vector3(0.0, EYE_HEIGHT, 0.0)
	if body != null:
		body.visible = third_person
		_build_body_mesh()
	camera.fov = _base_fov
	_yaw = rotation.y
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and input_enabled:
		_yaw -= event.relative.x * MOUSE_SENSITIVITY
		_pitch = clampf(_pitch - event.relative.y * MOUSE_SENSITIVITY, -1.52, 1.52)
		rotation.y = _yaw

	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_F:
				if input_enabled:
					toggle_mode()
			KEY_V:
				if input_enabled:
					toggle_view()
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_TAB:
				if input_enabled:
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and input_enabled:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Third person shows the "cultivator" capsule; first person hides it.
var third_person: bool = false


func toggle_view() -> void:
	third_person = not third_person
	if body != null:
		body.visible = third_person
	if third_person:
		camera.position = Vector3(0.0, 2.4, 6.0)
		camera.rotation.x = 0.0
	else:
		camera.position = Vector3(0.0, EYE_HEIGHT, 0.0)


func toggle_mode() -> void:
	mode = Mode.FLY if mode == Mode.GROUND else Mode.GROUND
	velocity = Vector3.ZERO
	if mode == Mode.FLY:
		position.y += 8.0


func _input_enabled_dir() -> Vector3:
	var dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"):
		dir.z -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_action_pressed("ui_down"):
		dir.z += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_action_pressed("ui_left"):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_action_pressed("ui_right"):
		dir.x += 1.0
	return dir


## A simple glowing "cultivator" so third person is not an empty camera.
func _build_body_mesh() -> void:
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.42
	mesh.height = 1.8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.14, 0.2)
	mat.emission_enabled = true
	mat.emission = Color(0.55, 0.75, 0.95)
	mat.emission_energy_multiplier = 0.35
	mat.roughness = 0.4
	mesh.material = mat
	body.mesh = mesh
	var sword := BoxMesh.new()
	sword.size = Vector3(0.09, 0.05, 2.6)
	var sword_mat := StandardMaterial3D.new()
	sword_mat.albedo_color = Color(0.85, 0.88, 0.95)
	sword_mat.metallic = 1.0
	sword_mat.roughness = 0.15
	sword_mat.emission_enabled = true
	sword_mat.emission = Color(0.6, 0.85, 1.0)
	sword_mat.emission_energy_multiplier = 1.2
	sword.material = sword_mat
	var blade := MeshInstance3D.new()
	blade.mesh = sword
	blade.position = Vector3(0.0, -0.55, 0.2)
	body.add_child(blade)


func _physics_process(delta: float) -> void:
	# Camera pitch is applied every frame so the HUD can also move it.
	camera.rotation.x = lerpf(camera.rotation.x, _pitch, clampf(delta * 24.0, 0.0, 1.0))

	if not input_enabled:
		velocity = Vector3.ZERO
		return

	var input := _input_enabled_dir()
	var flat_basis := Basis(Vector3.UP, _yaw)
	var wish: Vector3 = (flat_basis * input)
	if wish.length_squared() > 1.0:
		wish = wish.normalized()

	if mode == Mode.FLY:
		var speed := FLY_BOOST if Input.is_key_pressed(KEY_SHIFT) else FLY_SPEED
		var look_dir: Vector3 = -camera.global_transform.basis.z
		var fly_dir: Vector3 = wish + look_dir * (-input.z) * 0.85
		fly_dir.y += float(Input.is_key_pressed(KEY_SPACE)) - float(Input.is_key_pressed(KEY_CTRL))
		if fly_dir.length_squared() > 1.0:
			fly_dir = fly_dir.normalized()
		velocity = velocity.lerp(fly_dir * speed, clampf(delta * 5.0, 0.0, 1.0))
		position += velocity * delta
		if world != null and world.has_method("height_at"):
			var floor_y: float = world.height_at(position.x, position.z) + 2.0
			if position.y < floor_y:
				position.y = floor_y
				velocity.y = maxf(velocity.y, 0.0)
		camera.fov = lerpf(camera.fov, _base_fov + velocity.length() * 0.1, delta * 3.0)
	else:
		var speed := SPRINT_SPEED if Input.is_key_pressed(KEY_SHIFT) else WALK_SPEED
		velocity.x = lerpf(velocity.x, wish.x * speed, clampf(delta * 9.0, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, wish.z * speed, clampf(delta * 9.0, 0.0, 1.0))

		if not is_on_floor():
			velocity.y -= GRAVITY * delta
		elif Input.is_key_pressed(KEY_SPACE):
			velocity.y = JUMP_VELOCITY
		move_and_slide()

		# Safety net: collision shapes may lag behind a freshly generated world.
		if world != null and world.has_method("height_at"):
			var ground: float = world.height_at(position.x, position.z) + 0.05
			if global_position.y < ground:
				global_position.y = ground
				velocity.y = 0.0

		var moving: bool = wish.length() > 0.1 and is_on_floor()
		if moving:
			_bob_time += delta * (speed * 0.6)
		else:
			_bob_time = lerpf(_bob_time, 0.0, delta * 5.0)
		if not third_person:
			camera.position.y = EYE_HEIGHT + sin(_bob_time) * 0.05
		camera.fov = lerpf(camera.fov, _base_fov + (6.0 if Input.is_key_pressed(KEY_SHIFT) and moving else 0.0), delta * 5.0)


## Teleports the player above a world position (respawn / spawn logic).
func spawn_at(x: float, z: float) -> void:
	var y: float = 80.0
	if world != null and world.has_method("height_at"):
		y = world.height_at(x, z) + 12.0
	global_position = Vector3(x, y, z)
	velocity = Vector3.ZERO
