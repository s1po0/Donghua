extends CanvasLayer
## HUD - a small in-game interface, used as a live preview of the world.
##
## Press ESC to release the mouse, then use the panel:
##   * time of day slider / weather buttons / regenerate
## The whole UI is built in code and styled to feel like ink on silk.

const FONT_REGULAR := preload("res://assets/fonts/NotoNaskhArabic-Regular.ttf")
const FONT_BOLD := preload("res://assets/fonts/NotoNaskhArabic-Bold.ttf")

const INK := Color(0.92, 0.89, 0.84)
const INK_DIM := Color(0.72, 0.71, 0.68)
const GOLD := Color(0.83, 0.72, 0.45)
const PANEL_BG := Color(0.05, 0.06, 0.08, 0.78)

var world: Node3D
var player: Node3D

var _loading: Control
var _loading_bar: ProgressBar
var _loading_label: Label
var _panel: PanelContainer
var _stats_label: Label
var _time_slider: HSlider
var _time_value: Label
## Small caption shown at the bottom of the screen (used by the fly-through).
var _hint: Label
var _hint_tween: Tween


func _ready() -> void:
	layer = 10
	_build_loading()
	_build_panel()
	_build_hint()
	_panel.hide()


func _build_loading() -> void:
	_loading = ColorRect.new()
	(_loading as ColorRect).color = Color(0.03, 0.04, 0.06, 1.0)
	_loading.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_loading)

	var center := VBoxContainer.new()
	center.set_anchors_preset(Control.PRESET_CENTER)
	center.position = Vector2(-260, -90)
	center.custom_minimum_size = Vector2(520, 180)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", 18)
	_loading.add_child(center)

	var title := Label.new()
	title.text = "东华秘境"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", FONT_BOLD)
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", INK)
	center.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "دۆنخوا  ·  لووتکەی مەرەکەب  —  Ink Peaks"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_override("font", FONT_REGULAR)
	subtitle.add_theme_font_size_override("font_size", 22)
	subtitle.add_theme_color_override("font_color", GOLD)
	center.add_child(subtitle)

	_loading_bar = ProgressBar.new()
	_loading_bar.custom_minimum_size = Vector2(360, 6)
	_loading_bar.show_percentage = false
	_loading_bar.max_value = 1.0
	_loading_bar.value = 0.0
	center.add_child(_loading_bar)

	_loading_label = Label.new()
	_loading_label.text = "…"
	_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_label.add_theme_font_override("font", FONT_REGULAR)
	_loading_label.add_theme_font_size_override("font_size", 16)
	_loading_label.add_theme_color_override("font_color", INK_DIM)
	center.add_child(_loading_label)


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel.position = Vector2(-360, 24)
	_panel.custom_minimum_size = Vector2(336, 0)

	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.border_color = Color(GOLD, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(18)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_panel.add_child(vbox)

	vbox.add_child(_make_label("بەڕێوەبردن  ·  Controls", 20, GOLD))
	_stats_label = _make_label("", 14, INK)
	vbox.add_child(_stats_label)

	vbox.add_child(HSeparator.new())
	vbox.add_child(_make_label("کات  ·  Time of day", 16, INK))
	_time_slider = HSlider.new()
	_time_slider.min_value = 0.0
	_time_slider.max_value = 24.0
	_time_slider.step = 0.1
	_time_slider.value = 8.5
	_time_slider.custom_minimum_size = Vector2(0, 24)
	_time_slider.value_changed.connect(_on_time_changed)
	vbox.add_child(_time_slider)
	_time_value = _make_label("08:30", 14, INK_DIM)
	vbox.add_child(_time_value)

	vbox.add_child(_make_label("کەشوهەوا  ·  Weather", 16, INK))
	var weather_row := HBoxContainer.new()
	weather_row.add_theme_constant_override("separation", 6)
	vbox.add_child(weather_row)
	var weather_names := ["ڕووناک\nClear", "تەم\nMist", "باران\nRain", "ڕەشەبا\nStorm"]
	for i in weather_names.size():
		var b = Button.new()
		b.text = weather_names[i]
		b.add_theme_font_override("font", FONT_REGULAR)
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(_on_weather.bind(i))
		weather_row.add_child(b)

	vbox.add_child(HSeparator.new())
	vbox.add_child(_make_label("WASD ڕۆیشتن · Shift خێرا · Space بازدان · F فڕین · V کامێرا · R گەڕانەوە", 13, INK_DIM))

	vbox.add_child(HSeparator.new())
	vbox.add_child(_make_label("ئەپیزۆد ١  ·  Episode 1", 16, INK))
	var shots_row := HBoxContainer.new()
	shots_row.add_theme_constant_override("separation", 5)
	vbox.add_child(shots_row)
	for i in 6:
		var sb = Button.new()
		sb.text = str(i + 1)
		sb.custom_minimum_size = Vector2(40, 0)
		sb.add_theme_font_override("font", FONT_REGULAR)
		sb.add_theme_font_size_override("font_size", 14)
		sb.pressed.connect(_on_story_shot.bind(i))
		shots_row.add_child(sb)

	var play_row := HBoxContainer.new()
	play_row.add_theme_constant_override("separation", 6)
	vbox.add_child(play_row)
	var play_btn := Button.new()
	play_btn.text = "▶ ئەپیزۆد  ·  Play"
	play_btn.add_theme_font_override("font", FONT_REGULAR)
	play_btn.add_theme_font_size_override("font_size", 14)
	play_btn.pressed.connect(_on_story_play)
	play_row.add_child(play_btn)

	var cine := Button.new()
	cine.text = "کامێرای ئازاد  ·  Fly (C)"
	cine.add_theme_font_override("font", FONT_REGULAR)
	cine.add_theme_font_size_override("font_size", 14)
	cine.pressed.connect(_on_cinematic)
	play_row.add_child(cine)
	vbox.add_child(_make_label("چاککردنەوە  ·  Regenerate", 16, INK))
	var regen := Button.new()
	regen.text = "دروستکردنەوەی جیهان  ·  New world"
	regen.add_theme_font_override("font", FONT_REGULAR)
	regen.add_theme_font_size_override("font_size", 14)
	regen.pressed.connect(_on_regenerate)
	vbox.add_child(regen)


func _make_label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_override("font", FONT_REGULAR)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


# ---------------------------------------------------------------------------
# Public API used by Main
# ---------------------------------------------------------------------------

func _build_hint() -> void:
	_hint = Label.new()
	_hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_top = -74
	_hint.offset_bottom = -34
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.add_theme_font_override("font", FONT_REGULAR)
	_hint.add_theme_font_size_override("font_size", 17)
	_hint.add_theme_color_override("font_color", GOLD)
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_hint.add_theme_constant_override("outline_size", 5)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.modulate.a = 0.0
	add_child(_hint)


## Shows a centred caption that fades out on its own (empty text = hide).
func show_hint(text: String) -> void:
	if _hint == null:
		return
	if _hint_tween != null and _hint_tween.is_valid():
		_hint_tween.kill()
	_hint.text = text
	_hint_tween = create_tween()
	if text == "":
		_hint_tween.tween_property(_hint, "modulate:a", 0.0, 0.5)
	else:
		_hint.modulate.a = 1.0
		_hint_tween.tween_interval(4.0)
		_hint_tween.tween_property(_hint, "modulate:a", 0.0, 1.2)


func _on_story_play() -> void:
	var main := get_parent()
	if main != null and main.has_method("set_story"):
		toggle_panel()
		main.set_story(true)


func _on_story_shot(index: int) -> void:
	var main := get_parent()
	if main != null and main.has_method("set_story"):
		toggle_panel()
		main.set_story(true)
		if main.story != null:
			main.story.goto_shot(index)


func _on_cinematic() -> void:
	var main := get_parent()
	if main != null and main.has_method("set_cinematic"):
		toggle_panel()
		main.set_cinematic(true)


func show_progress(step: String, fraction: float) -> void:
	if _loading_bar:
		_loading_bar.value = fraction
	if _loading_label:
		_loading_label.text = step


func hide_loading() -> void:
	if _loading == null:
		return
	var tw = create_tween()
	tw.tween_property(_loading, "modulate:a", 0.0, 0.9)
	tw.tween_callback(_finish_loading)
	if _time_slider and world != null:
		_time_slider.set_value_no_signal(world.params.time_of_day)


## Called when the loading fade ends: hand control back to the player.
func _finish_loading() -> void:
	if _loading:
		_loading.hide()
	if player != null:
		player.input_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if world != null and _time_slider:
		_time_slider.set_value_no_signal(world.params.time_of_day)
	refresh_stats()


func refresh_stats() -> void:
	if world == null or _stats_label == null:
		return
	var s: Dictionary = world.stats
	_stats_label.text = "گەڵا: %d   ·   دار: %d\nبەرزی: %d م  –  %d م\nدروستکردن: %.2f چرکە" % [
		s.get("grass_count", 0),
		s.get("tree_count", 0),
		int(s.get("height_min", 0)),
		int(s.get("height_max", 0)),
		float(s.get("generation_ms", 0)) / 1000.0,
	]


func toggle_panel() -> void:
	_panel.visible = not _panel.visible
	if player != null and not _cinematic_running():
		player.input_enabled = not _panel.visible
	if _panel.visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if _time_slider and world != null:
			_time_slider.set_value_no_signal(world.params.time_of_day)
		refresh_stats()
	elif not _cinematic_running():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## True while the automatic camera owns the view - then the HUD must not grab
## the mouse back or re-enable player input.
func _cinematic_running() -> bool:
	var main := get_parent()
	return main != null and main.has_method("is_cinematic") and main.is_cinematic()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		toggle_panel()
		get_viewport().set_input_as_handled()


## Enter / I toggles the panel too, so it is discoverable without Esc.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_I:
		toggle_panel()
		get_viewport().set_input_as_handled()


func _on_time_changed(value: float) -> void:
	if world != null:
		world.set_time_of_day(value)
	var h: int = int(value)
	var m: int = int((value - float(h)) * 60.0)
	_time_value.text = "%02d:%02d" % [h, m]


func _on_weather(mode: int) -> void:
	if world != null:
		world.set_weather(mode)


func _on_regenerate() -> void:
	if world == null or player == null:
		return
	_panel.hide()
	_loading.modulate.a = 1.0
	_loading.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	world.params.seed = randi()
	player.input_enabled = false
	# regenerate() emits world_ready; Main then spawns the player and hides the
	# loading screen for us.
	world.regenerate()
