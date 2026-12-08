extends RefCounted
## Small helpers to detect Terrain3D and show a friendly error when the
## GDExtension binary for the current platform is missing.


static func is_available() -> bool:
	return ClassDB.class_exists("Terrain3D") and ClassDB.can_instantiate("Terrain3D")


## Shown as a small toast when the Terrain3D binaries are missing; the game
## keeps running on the built-in GDScript terrain.
static func show_missing_message(parent: Node) -> void:
	var msg := """Terrain3D addon not loaded - using the built-in terrain.

For far better performance and features, add the native library:
  1. Download Terrain3D_v1.1.0-stable.zip from github.com/TokisanGames/Terrain3D
  2. Copy its addons/terrain_3d/bin/ folder into res://addons/terrain_3d/bin/
  3. Restart the project (see README.md).
"""
	push_warning(msg)
	var layer := CanvasLayer.new()
	parent.add_child(layer)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_top", 48)
	panel.add_child(margin)
	var label := Label.new()
	label.text = msg
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color(1, 0.85, 0.7))
	label.add_theme_font_size_override("font_size", 22)
	margin.add_child(label)
	layer.add_child(panel)
