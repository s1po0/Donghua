extends RefCounted
## Small helpers to detect Terrain3D and show a friendly error when the
## GDExtension binary for the current platform is missing.


static func is_available() -> bool:
	return ClassDB.class_exists("Terrain3D") and ClassDB.can_instantiate("Terrain3D")


static func show_missing_message(parent: Node) -> void:
	var msg := """Terrain3D extension not loaded.

The addon is in res://addons/terrain_3d but its native library
(bin/libterrain.*) is missing for this platform.

Fix it in one of these ways:
  1. Open the project in the Godot editor with the Terrain3D
     plugin enabled (AssetLib > Terrain3D > Download).
  2. Copy the bin/ folder from the Terrain3D release zip into
     res://addons/terrain_3d/bin/

See README.md for details.
"""
	push_error(msg)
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
