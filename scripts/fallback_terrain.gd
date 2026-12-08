extends Node3D
## FallbackTerrain - a pure-GDScript terrain used when the Terrain3D
## GDExtension is not installed.
##
## It builds the same island from the same height field as the Terrain3D path,
## but as chunked ArrayMesh surfaces with a custom shader that blends five
## ground textures from per-vertex weights (the same grass / rock / sand /
## snow / moss set). Collision uses one HeightMapShape3D per chunk.
##
## This means the project runs with a stock Godot 4.5 download and no addon at
## all. Terrain3D remains the recommended path (much faster, more features).

## World size in metres (map_size * 1 m spacing).
var world_pixels: int = 3072
## Vertices are placed every `sample_step` metres (2 keeps it fast).
var sample_step: int = 2
## How many chunks per axis.
var chunks: int = 4

var heights: PackedFloat32Array          # map_size * map_size, metres
var base_ids: PackedByteArray            # per pixel: base texture id
var overlay_ids: PackedByteArray
var blends: PackedByteArray              # 0..255

var albedo_textures: Array = []          # five Image objects


func build(p_heights: PackedFloat32Array, p_map_size: int, p_base: PackedByteArray,
		p_overlay: PackedByteArray, p_blend: PackedByteArray, p_textures: Array) -> void:
	heights = p_heights
	world_pixels = p_map_size
	base_ids = p_base
	overlay_ids = p_overlay
	blends = p_blend
	albedo_textures = p_textures
	_build_chunks()


func _build_chunks() -> void:
	var half: float = float(world_pixels) * 0.5
	var chunk_pixels: int = world_pixels / chunks
	var verts_per_side: int = chunk_pixels / sample_step + 1
	var material := _make_material()

	for cz in chunks:
		for cx in chunks:
			var origin_x: int = cx * chunk_pixels
			var origin_z: int = cz * chunk_pixels
			var mesh_instance := MeshInstance3D.new()
			mesh_instance.name = "Chunk_%d_%d" % [cx, cz]
			mesh_instance.mesh = _build_chunk_mesh(origin_x, origin_z, verts_per_side)
			mesh_instance.material_override = material
			mesh_instance.position = Vector3(
				float(origin_x) - half,
				0.0,
				float(origin_z) - half)
			mesh_instance.extra_cull_margin = 8.0
			add_child(mesh_instance)

			# Collision: one height map per chunk (1 unit per cell).
			var body := StaticBody3D.new()
			body.name = "Collision_%d_%d" % [cx, cz]
			body.collision_layer = 1
			body.collision_mask = 0
			var shape := CollisionShape3D.new()
			var hm := HeightMapShape3D.new()
			hm.map_width = verts_per_side
			hm.map_depth = verts_per_side
			var data := PackedFloat32Array()
			data.resize(verts_per_side * verts_per_side)
			for z in verts_per_side:
				for x in verts_per_side:
					var px: int = mini(origin_x + x * sample_step, world_pixels - 1)
					var pz: int = mini(origin_z + z * sample_step, world_pixels - 1)
					data[z * verts_per_side + x] = heights[pz * world_pixels + px]
			hm.map_data = data
			shape.shape = hm
			# HeightMapShape3D cells are 1 unit apart; we sample every
			# `sample_step` metres, so scale the shape to match.
			shape.scale = Vector3(float(sample_step), 1.0, float(sample_step))
			body.add_child(shape)
			body.position = mesh_instance.position
			add_child(body)


func _build_chunk_mesh(origin_x: int, origin_z: int, side: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	var spacing: float = float(sample_step)
	verts.resize(side * side)
	normals.resize(side * side)
	uvs.resize(side * side)
	colors.resize(side * side)

	var wp: int = world_pixels
	for z in side:
		var pz: int = mini(origin_z + z * sample_step, wp - 1)
		for x in side:
			var px: int = mini(origin_x + x * sample_step, wp - 1)
			var idx: int = z * side + x
			var h: float = heights[pz * wp + px]
			verts[idx] = Vector3(float(x) * spacing, h, float(z) * spacing)
			uvs[idx] = Vector2(float(px), float(pz)) * 0.25

			# Normal from neighbouring heights.
			var x0: int = maxi(px - sample_step, 0)
			var x1: int = mini(px + sample_step, wp - 1)
			var z0: int = maxi(pz - sample_step, 0)
			var z1: int = mini(pz + sample_step, wp - 1)
			var dx: float = heights[pz * wp + x1] - heights[pz * wp + x0]
			var dz: float = heights[z1 * wp + px] - heights[z0 * wp + px]
			normals[idx] = Vector3(-dx, 2.0 * spacing, -dz).normalized()

			var b: int = base_ids[pz * wp + px]
			var o: int = overlay_ids[pz * wp + px]
			var bl: float = float(blends[pz * wp + px]) / 255.0
			colors[idx] = Color(float(b) / 8.0, float(o) / 8.0, bl, 1.0)

	for z in side - 1:
		for x in side - 1:
			var i0: int = z * side + x
			var i1: int = i0 + 1
			var i2: int = i0 + side
			var i3: int = i2 + 1
			indices.append_array([i0, i2, i1, i1, i2, i3])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = TERRAIN_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	for i in albedo_textures.size():
		mat.set_shader_parameter("tex%d" % i, ImageTexture.create_from_image(albedo_textures[i]))
	return mat


const TERRAIN_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D tex0 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex1 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex2 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex3 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex4 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float uv_scale = 0.06;

// COLOR.r = base id / 8, COLOR.g = overlay id / 8, COLOR.b = blend 0..1
vec3 sample_id(int id, vec2 uv) {
	if (id == 0) { return texture(tex0, uv).rgb; }
	if (id == 1) { return texture(tex1, uv).rgb; }
	if (id == 2) { return texture(tex2, uv).rgb; }
	if (id == 3) { return texture(tex3, uv).rgb; }
	return texture(tex4, uv).rgb;
}

void fragment() {
	int base_id = int(round(COLOR.r * 8.0));
	int overlay_id = int(round(COLOR.g * 8.0));
	float blend = COLOR.b;

	vec2 uv = UV * uv_scale * 8.0;
	vec3 a = sample_id(base_id, uv);
	vec3 b = sample_id(overlay_id, uv * 1.37);
	ALBEDO = mix(a, b, blend);
	ROUGHNESS = mix(0.92, 0.8, blend);
	SPECULAR = 0.2;
}
"""
