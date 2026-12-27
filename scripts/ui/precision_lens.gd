class_name PrecisionLens
extends RefCounted

## Magnify the already drawn board, never a second rendering of the puzzle model.
const SHADER := preload("res://shaders/precision_lens.gdshader")
const ZOOM := 2.0
const GAP := 38.0

var _window: ColorRect
var _material: ShaderMaterial
var _cell: Rect2


func is_active() -> bool:
	return _window != null and _window.visible


func dismiss() -> void:
	if _window:
		_window.hide()


func show_cell(board: GlassBoard, cell: Rect2) -> void:
	if not PlatformSettings.precision_lens_enabled or not board.is_visible_in_tree():
		return
	if is_active() and _cell == cell:
		return
	_cell = cell
	if not _window:
		_window = ColorRect.new()
		_window.name = "PrecisionLens"
		_window.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_window.z_index = 10
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_window.material = _material
		board.add_child(_window)

	var canvas := board.get_global_transform_with_canvas()
	var viewport := board.get_viewport_rect()
	var insets := SafeAreaManager.get_insets()
	var safe := canvas.affine_inverse() * viewport.grow_individual(
			-insets.left, -insets.top, -insets.right, -insets.bottom)
	var grid := board.grid_rect()
	var extent := Vector2(144, 120).max(cell.size * ZOOM + Vector2.ONE * 20)
	extent = extent.min(safe.size).min(grid.size * ZOOM)
	var pos := Vector2(cell.get_center().x - extent.x * 0.5, cell.position.y - GAP - extent.y)
	if pos.y < safe.position.y:
		pos.y = cell.end.y + GAP
	_window.position = pos.clamp(safe.position, safe.end - extent)
	_window.size = extent
	_window.color = Color("d4f8ff") * MenuStyle.content_tint()

	# At an edge, shift the sampled patch inward and keep the brackets on the touched cell.
	var patch := extent / ZOOM
	var origin := (cell.get_center() - patch * 0.5).clamp(grid.position, grid.end - patch)
	var source := canvas * Rect2(origin, patch)
	_material.set_shader_parameter("source_uv", (source.position - viewport.position) / viewport.size)
	_material.set_shader_parameter("source_size", source.size / viewport.size)
	_material.set_shader_parameter("lens_size", extent)
	_material.set_shader_parameter("focus_center", (cell.get_center() - origin) * ZOOM)
	_material.set_shader_parameter("focus_size", cell.size * ZOOM)
	_window.show()
