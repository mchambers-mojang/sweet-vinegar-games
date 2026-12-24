class_name CrownGridBoard
extends GlassBoard

## Crown Grid board UI — draws grid, regions, crowns, excluded marks, and
## handles tap and drag input.

signal cell_tapped(cell: Vector2i)
signal cells_dragged(cells: Array)  # Array[Vector2i] — drag paint path

# Board data (set via setup())
var grid_size: int = 6
var region_map: PackedInt32Array = PackedInt32Array()
var cell_states: PackedByteArray = PackedByteArray()
var violation_cells: Dictionary = {}  # Vector2i -> bool
var inspected_region := -1:
	set(value):
		inspected_region = value
		_surface.set_shader_parameter("inspected", value)
		queue_redraw()

# Drag state
var _dragging: bool = false
var _drag_cells: Array[Vector2i] = []
var _last_drag_cell: Vector2i = Vector2i(-1, -1)

const CROWN := preload("res://assets/icons/royal_crown.svg")
const REGION_PALETTE: Array[Color] = [
	Color("b49aff"), Color("ffcd58"), Color("52e1d8"),
	Color("ff839e"), Color("b4e959"), Color("72afff"),
	Color("ff9951"), Color("e78bef"), Color("77e59b"),
]


func _init() -> void:
	super(preload("res://scripts/crown_grid/royal_glass.gdshader"))
	_surface.set_shader_parameter("tints", PackedColorArray(REGION_PALETTE))


func _ready() -> void:
	super()
	add_to_group("debug_grid_source")


func setup(p_size: int, p_regions: PackedInt32Array) -> void:
	_tray.hide()
	inspected_region = -1
	if p_size < 1 or p_size > REGION_PALETTE.size() or p_regions.size() != p_size * p_size:
		push_error("Crown Grid: invalid region map dimensions")
		return
	grid_size = p_size
	region_map = p_regions.duplicate()
	cell_states = PackedByteArray()
	cell_states.resize(p_size * p_size)
	cell_states.fill(0)
	violation_cells.clear()
	var bounds := PackedVector4Array()
	bounds.resize(REGION_PALETTE.size())
	bounds.fill(Vector4(grid_size, grid_size, 0, 0))
	for i in region_map.size():
		var region := region_map[i]
		if region < 0 or region >= grid_size:
			push_error("Crown Grid: region outside the palette")
			return
		var x := i % grid_size
		var y := i / grid_size
		var box := bounds[region]
		bounds[region] = Vector4(minf(x, box.x), minf(y, box.y), maxf(x + 1, box.z), maxf(y + 1, box.w))
	# The shader has room for the largest board, regardless of the current tier.
	var ids := region_map.duplicate()
	ids.resize(81)
	_surface.set_shader_parameter("side", grid_size)
	_surface.set_shader_parameter("regions", ids)
	_surface.set_shader_parameter("bounds", bounds)
	_tray.show()
	queue_redraw()


func set_cells(states: PackedByteArray) -> void:
	cell_states = states.duplicate()
	queue_redraw()


func set_violations(viols: Array[Vector2i]) -> void:
	violation_cells.clear()
	for v in viols:
		violation_cells[v] = true
	queue_redraw()


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _get_cell_size() -> float:
	return grid_rect().size.x / grid_size


func _get_grid_origin() -> Vector2:
	return grid_rect().position


func get_cell_screen_rect(col: int, row: int) -> Rect2:
	var cs := _get_cell_size()
	var origin := _get_grid_origin()
	return Rect2(origin + Vector2(col * cs, row * cs), Vector2(cs, cs))


func get_cell_center(col: int, row: int) -> Vector2:
	return get_cell_screen_rect(col, row).get_center()


func screen_to_grid(local_pos: Vector2) -> Vector2i:
	return _pos_to_cell(local_pos)


func _pos_to_cell(pos: Vector2) -> Vector2i:
	var origin := _get_grid_origin()
	var cs := _get_cell_size()
	var col := int((pos.x - origin.x) / cs)
	var row := int((pos.y - origin.y) / cs)
	return Vector2i(clampi(col, 0, grid_size - 1), clampi(row, 0, grid_size - 1))


func _draw() -> void:
	if not _tray.visible or _get_cell_size() < 1.0:
		return

	var cs := _get_cell_size()
	for i in cell_states.size():
		if cell_states[i] == CrownGridLogic.CELL_EMPTY:
			continue
		var cell := Vector2i(i % grid_size, i / grid_size)
		var rect := get_cell_screen_rect(cell.x, cell.y)
		var dim := inspected_region >= 0 and region_map[i] != inspected_region
		if cell_states[i] == CrownGridLogic.CELL_EXCLUDED:
			_draw_mark(rect.get_center(), cs, Color("1a1837"), not dim)
		else:
			draw_texture_rect(CROWN, rect, false, Color.WHITE * 0.25 if dim else Color.WHITE)
			if not dim and violation_cells.has(cell):
				_draw_conflict(rect)


func _draw_conflict(rect: Rect2) -> void:
	var side := rect.size.x
	var ring := MenuStyle.panel(Color.TRANSPARENT, roundi(side * 0.14), Color("ff3552"))
	ring.set_border_width_all(maxi(2, roundi(side * 0.065)))
	draw_style_box(ring, rect.grow(-side * 0.04))
	var badge := rect.get_center() + Vector2(0.29, 0.29) * side
	draw_circle(badge, side * 0.18, Color.WHITE, true, -1, true)
	draw_circle(badge, side * 0.15, Color("a80029"), true, -1, true)
	draw_line(badge - Vector2.DOWN * side * 0.09, badge + Vector2.DOWN * side * 0.025,
			Color.WHITE, side * 0.05, true)
	draw_circle(badge + Vector2.DOWN * side * 0.08, side * 0.028, Color.WHITE, true, -1, true)


## Flash all cells for win celebration
func flash_all(color: Color, duration: float) -> void:
	var original_modulate := modulate
	modulate = color
	var t := create_tween()
	t.tween_interval(duration)
	t.tween_callback(func() -> void: modulate = original_modulate)

	if AppTheme.is_neon:
		var cs := _get_cell_size()
		var origin := _get_grid_origin()
		var center := origin + Vector2(cs * grid_size * 0.5, cs * grid_size * 0.5)
		EffectFactory.neon_burst(self, center, Color(1.5, 1.2, 0.0), 16, 1.5)
		AppTheme.screen_shake(8.0, 0.25)


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	var is_touch := DisplayServer.is_touchscreen_available()
	var pressed := false
	var released := false
	var pos := Vector2.ZERO
	var is_motion := false
	var motion_pos := Vector2.ZERO

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		pressed = st.pressed
		released = not st.pressed
		pos = st.position
	elif event is InputEventScreenDrag:
		is_motion = true
		motion_pos = (event as InputEventScreenDrag).position
	elif event is InputEventMouseButton and not is_touch:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			pressed = mb.pressed
			released = not mb.pressed
			pos = mb.position
	elif event is InputEventMouseMotion and not is_touch:
		if _dragging:
			is_motion = true
			motion_pos = (event as InputEventMouseMotion).position

	if is_motion and _dragging:
		var cell := _pos_to_cell(motion_pos)
		if cell != _last_drag_cell:
			_last_drag_cell = cell
			if not _drag_cells.has(cell):
				_drag_cells.append(cell)
			queue_redraw()
		accept_event()
		return

	if pressed:
		if not grid_rect().has_point(pos):
			return
		var cell := _pos_to_cell(pos)
		_dragging = true
		_drag_cells = [cell]
		_last_drag_cell = cell
		DragEffect.suppress()
		accept_event()

	elif released and _dragging:
		_dragging = false
		DragEffect.unsuppress()
		var final_cell := _pos_to_cell(pos)
		if not _drag_cells.has(final_cell):
			_drag_cells.append(final_cell)

		if _drag_cells.size() == 1:
			# Single tap
			cell_tapped.emit(_drag_cells[0])
		else:
			# Drag paint
			cells_dragged.emit(_drag_cells.duplicate())

		_drag_cells.clear()
		queue_redraw()
		accept_event()
