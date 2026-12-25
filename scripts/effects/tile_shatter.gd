class_name TileShatter
extends MultiMeshInstance2D

## One instanced fracture mesh per batch, not one particle system per square.
const SHADER := preload("res://scripts/effects/tile_shatter.gdshader")
const LIFETIME := 0.64
static var _fracture: ArrayMesh

var _surface := ShaderMaterial.new()
var _elapsed := 0.0
var _last_delay := 0.0


func _init(count: int) -> void:
	if not _fracture:
		_fracture = _make_fracture()
	_surface.shader = SHADER
	_surface.set_shader_parameter("glow", AppTheme.uses_glow())
	_surface.set_shader_parameter("lifetime", LIFETIME)
	# Vary consecutive rows without consuming the game's random sequence.
	_surface.set_shader_parameter("variation", float(get_instance_id() % 97))
	material = _surface
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_custom_data = true
	multimesh.mesh = _fracture
	multimesh.instance_count = count


func set_tile(index: int, rect: Rect2, tint: Color, delay: float) -> void:
	var placement := Transform2D(Vector2.RIGHT * rect.size.x, Vector2.DOWN * rect.size.y, rect.get_center())
	multimesh.set_instance_transform_2d(index, placement)
	multimesh.set_instance_custom_data(index, Color(tint, delay))
	_last_delay = maxf(_last_delay, delay)


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= _last_delay + LIFETIME:
		queue_free()
		return
	_surface.set_shader_parameter("elapsed", _elapsed)


static func _make_fracture() -> ArrayMesh:
	# Ten interlocking faces split the square along two off-center impact points.
	var points := PackedVector2Array([
		Vector2(-0.46, -0.46), Vector2(0.08, -0.46), Vector2(0.46, -0.46),
		Vector2(0.46, -0.18), Vector2(0.46, 0.46), Vector2(-0.09, 0.46),
		Vector2(-0.46, 0.46), Vector2(-0.46, 0.23), Vector2(-0.19, -0.11), Vector2(0.14, 0.08),
	])
	var faces := [0, 1, 8, 1, 9, 8, 1, 2, 9, 2, 3, 9, 3, 4, 9,
			4, 5, 9, 5, 8, 9, 5, 6, 8, 6, 7, 8, 7, 0, 8]
	var vertices := PackedVector2Array()
	var pivots := PackedVector2Array()
	for i in range(0, faces.size(), 3):
		var pivot := (points[faces[i]] + points[faces[i + 1]] + points[faces[i + 2]]) / 3.0
		for j in 3:
			vertices.append(points[faces[i + j]])
			pivots.append(pivot)
	# Fine splinters originate at the impact, identified by their zero pivot.
	for i in 6:
		vertices.append(Vector2(-0.05, -0.022))
		vertices.append(Vector2(0.10, 0.0))
		vertices.append(Vector2(-0.05, 0.022))
	pivots.resize(vertices.size())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = pivots
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
