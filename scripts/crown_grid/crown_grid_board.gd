class_name CrownGridBoard
extends GlassBoard

## Crown Grid board UI — draws grid, regions, crowns, excluded marks, and
## handles tap and drag input.

signal cell_tapped(cell: Vector2i)
signal crown_requested(cell: Vector2i)
signal cells_dragged(cells: Array[Vector2i])

# Board data (set via setup())
var grid_size: int = 6
var region_map: PackedInt32Array = PackedInt32Array()
var cell_states: PackedByteArray = PackedByteArray()
var rule_set := CrownGridLogic.RULE_CLASSIC
var auto_mark := false
var counts := PackedInt32Array()
var blocked := PackedByteArray()
var hint_cells: Array[Vector2i] = []
var violation_cells: Dictionary = {}  # Vector2i -> bool
var inspected_region := -1:
	set(value):
		inspected_region = value
		_surface.set_shader_parameter("inspected", value)
		queue_redraw()

# Drag state
var swipe_enabled := true:
	set(value):
		if value != swipe_enabled:
			_cancel_drag()
		swipe_enabled = value
var _drag_pointer := -1
var _drag_cells: Array[Vector2i] = []
var _last_drag_cell: Vector2i = Vector2i(-1, -1)
var _motion := BoardMotion.new(self)
var _mark_delays := PackedFloat32Array()

const CROWN := preload("res://assets/icons/royal_crown.svg")
const REGION_PALETTE: Array[Color] = [
	Color("b49aff"), Color("ffcd58"), Color("52e1d8"),
	Color("ff839e"), Color("b4e959"), Color("72afff"),
	Color("ff9951"), Color("e78bef"), Color("77e59b"), Color("ffbba3"),
]


func _init() -> void:
	super(preload("res://scripts/crown_grid/royal_glass.gdshader"))
	_surface.set_shader_parameter("tints", PackedColorArray(REGION_PALETTE))


func _ready() -> void:
	super()
	add_to_group("debug_grid_source")
	hidden.connect(_cancel_drag)


func _notification(what: int) -> void:
	if _lost_input_focus(what) or what == NOTIFICATION_EXIT_TREE:
		_cancel_drag()


func setup(p_size: int, p_regions: PackedInt32Array,
		p_rule_set := CrownGridLogic.RULE_CLASSIC, p_auto_mark := false) -> void:
	_motion.clear()
	_cancel_drag()
	_tray.hide()
	inspected_region = -1
	if p_size < 1 or p_size > REGION_PALETTE.size() or p_regions.size() != p_size * p_size:
		push_error("Crown Grid: invalid region map dimensions")
		return
	grid_size = p_size
	rule_set = p_rule_set
	auto_mark = p_auto_mark
	region_map = p_regions.duplicate()
	cell_states = PackedByteArray()
	cell_states.resize(p_size * p_size)
	cell_states.fill(0)
	_mark_delays.resize(cell_states.size())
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
	ids.resize(100)
	_surface.set_shader_parameter("side", grid_size)
	_surface.set_shader_parameter("regions", ids)
	_surface.set_shader_parameter("bounds", bounds)
	_layout_glass()
	_tray.show()
	refresh_counts()


func set_cells(states: PackedByteArray, animate := true) -> void:
	_cancel_drag()
	var previous := cell_states
	var old_blocked := blocked
	cell_states = states.duplicate()
	refresh_counts()
	if not animate:
		_motion.clear()
		return
	var placed := -1
	for i in states.size():
		if states[i] == previous[i]:
			continue
		_motion.stop(i)
		_mark_delays[i] = -1.0
		if states[i] == CrownGridLogic.CELL_CROWN:
			placed = i
			_motion.play(0.14, i)
	if placed >= 0 and auto_mark:
		_mark_delays.fill(-1.0)
		var origin := Vector2(placed % grid_size, placed / grid_size)
		for i in states.size():
			var added := previous[i] == CrownGridLogic.CELL_EMPTY and states[i] == CrownGridLogic.CELL_EXCLUDED
			if rule_set == CrownGridLogic.RULE_DOUBLE:
				added = states[i] == CrownGridLogic.CELL_EMPTY and blocked[i] and not old_blocked[i]
			if added:
				var distance := origin.distance_to(Vector2(i % grid_size, i / grid_size))
				_mark_delays[i] = minf(0.65, distance * 0.65 / grid_size)
		_motion.play(0.20, -1)


func _mark_scale(index: int) -> float:
	var t := _motion.progress(-1)
	if t >= 1.0 or _mark_delays[index] < 0.0:
		return 1.0
	return lerpf(0.45, 1.0, BoardMotion.settle(clampf((t - _mark_delays[index]) / 0.35, 0.0, 1.0)))


func refresh_counts() -> void:
	hint_cells.clear()
	counts = CrownGridSolver.group_counts(grid_size, region_map, cell_states)
	if rule_set == CrownGridLogic.RULE_DOUBLE:
		blocked = CrownGridSolver.blocked_cells(grid_size, region_map, cell_states, counts, 2)
		violation_cells.clear()
		for i in cell_states.size():
			if cell_states[i] == CrownGridLogic.CELL_CROWN and blocked[i]:
				violation_cells[Vector2i(i % grid_size, i / grid_size)] = true
	queue_redraw()


func set_violations(viols: Array[Vector2i]) -> void:
	violation_cells.clear()
	for v in viols:
		violation_cells[v] = true
	queue_redraw()


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func grid_rect() -> Rect2:
	var grid := super.grid_rect()
	if rule_set == CrownGridLogic.RULE_DOUBLE:
		# Reserve the top and left gutters in the same rect used for hit testing.
		var gutter := grid.size.x * 0.8 / (grid_size + 0.8)
		grid.position += Vector2.ONE * gutter
		grid.size -= Vector2.ONE * gutter
	return grid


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
	if rule_set == CrownGridLogic.RULE_DOUBLE:
		_draw_counts(cs)
	var previewing := swipe_enabled and not _drag_cells.is_empty()
	var target := CrownGridLogic.CELL_EXCLUDED
	# Keep a pressed X visible until the gesture is a swipe rather than a crown tap.
	if previewing and _drag_cells.size() > 1:
		var start := _drag_cells[0]
		target = CrownGridLogic.swipe_target(cell_states[start.y * grid_size + start.x])
	for i in cell_states.size():
		var cell := Vector2i(i % grid_size, i / grid_size)
		var state := cell_states[i]
		if hint_cells.has(cell):
			var hint_rect := get_cell_screen_rect(cell.x, cell.y).grow(-cs * 0.1)
			var hint := AppTheme.custom_color("text_secondary", Color.WHITE)
			var outline := MenuStyle.on_accent(hint) if AppTheme.palette.is_custom() else Color("1a1837")
			draw_rect(hint_rect, outline, false, cs * 0.13)
			draw_rect(hint_rect, hint, false, cs * 0.07)
		if previewing and state != target and state != CrownGridLogic.CELL_CROWN and _drag_cells.has(cell):
			_draw_swipe_preview(get_cell_center(cell.x, cell.y), cs, target)
			continue
		if state == CrownGridLogic.CELL_EMPTY:
			if rule_set == CrownGridLogic.RULE_DOUBLE and auto_mark and blocked[i]:
				_draw_mark(get_cell_center(cell.x, cell.y), cs * 0.8 * _mark_scale(i), Color("1a183779"))
			continue
		var rect := get_cell_screen_rect(cell.x, cell.y)
		var dim := inspected_region >= 0 and region_map[i] != inspected_region
		if state == CrownGridLogic.CELL_EXCLUDED:
			_draw_mark(rect.get_center(), cs * _mark_scale(i), Color("1a1837"), not dim)
		else:
			var t := _motion.progress(i)
			var crown := rect
			if t < 1.0:
				var lift := 1.0 - BoardMotion.settle(t)
				draw_set_transform(rect.get_center() + Vector2.DOWN * cs * 0.25, 0, Vector2(1, 0.24))
				draw_circle(Vector2.ZERO, cs * (0.28 + lift * 0.10), Color("160d35", 0.36 * (1.0 - t)), true, -1, true)
				draw_set_transform(Vector2.ZERO)
				crown = rect.grow(-cs * lift * 0.07)
				crown.position.y -= cs * lift * 0.22
			draw_texture_rect(CROWN, crown, false, Color.WHITE * 0.25 if dim else Color.WHITE)
			if not dim and violation_cells.has(cell):
				_draw_conflict(rect)
	if previewing and _drag_cells.size() == 1:
		_draw_swipe_cues(_drag_cells[0], cs)


func _draw_counts(side: float) -> void:
	var font := MenuStyle.bold()
	var font_size := maxi(1, roundi(side * 0.39))
	for i in grid_size * 2:
		var center := get_cell_center(0, i) + Vector2.LEFT * side if i < grid_size \
				else get_cell_center(i - grid_size, 0) + Vector2.UP * side
		var count := counts[i]
		var fill := AppTheme.custom_color("button_bg", Color("191630"))
		if count > 2:
			fill = AppTheme.custom_color("text_error", Color("a80029"))
		draw_circle(center, side * 0.28, fill, true, -1, true)
		if count == 2:
			draw_polyline([center + Vector2(-0.15, 0) * side, center + Vector2(-0.04, 0.12) * side,
					center + Vector2(0.15, -0.12) * side], AppTheme.custom_color("text_primary", Color("77e59b")), side * 0.07, true)
		else:
			var baseline := (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
			draw_string(font, center + Vector2(-0.5 * side, baseline), str(count),
					HORIZONTAL_ALIGNMENT_CENTER, side, font_size, MenuStyle.on_accent(fill))


func _draw_swipe_preview(center: Vector2, side: float, target: int) -> void:
	var radius := side * 0.31
	var adding := target == CrownGridLogic.CELL_EXCLUDED
	var ink := Color("1a1837")
	if adding:
		draw_circle(center, radius, Color(ink, 0.86), true, -1, true)
		_draw_mark(center, side, Color.WHITE)
	else:
		draw_circle(center, radius, Color(ink, 0.65), false, side * 0.09, true)
	draw_circle(center, radius, Color.WHITE, false, side * 0.04, true)


func _draw_swipe_cues(cell: Vector2i, side: float) -> void:
	var center := get_cell_center(cell.x, cell.y)
	for direction: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if not Rect2i(0, 0, grid_size, grid_size).has_point(cell + direction):
			continue
		var axis := Vector2(direction) * side
		var tip := center + axis * 0.71
		var base := tip - axis * 0.10
		var wing := axis.orthogonal() * 0.11
		var arrow := PackedVector2Array([base - wing, tip, base + wing])
		draw_polyline(arrow, Color("1a1837"), side * 0.105, true)
		draw_polyline(arrow, Color.WHITE, side * 0.05, true)


func _draw_conflict(rect: Rect2) -> void:
	var side := rect.size.x
	var ring := MenuStyle.panel(Color.TRANSPARENT, roundi(side * 0.14), AppTheme.custom_color("text_error", Color("ff3552")))
	ring.set_border_width_all(maxi(2, roundi(side * 0.065)))
	draw_style_box(ring, rect.grow(-side * 0.04))
	var badge := rect.get_center() + Vector2(0.29, 0.29) * side
	var fill := AppTheme.custom_color("text_error", Color("a80029"))
	var ink := MenuStyle.on_accent(fill)
	draw_circle(badge, side * 0.18, ink, true, -1, true)
	draw_circle(badge, side * 0.15, fill, true, -1, true)
	draw_line(badge - Vector2.DOWN * side * 0.09, badge + Vector2.DOWN * side * 0.025,
			ink, side * 0.05, true)
	draw_circle(badge + Vector2.DOWN * side * 0.08, side * 0.028, ink, true, -1, true)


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
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var pointer := -1
	var pressed := false
	var released := false
	var canceled := false
	var pos := Vector2.ZERO

	if event is InputEventScreenTouch:
		pointer = event.index
		pressed = event.pressed
		released = not pressed
		canceled = event.canceled
		pos = event.position
	elif event is InputEventScreenDrag:
		pointer = event.index
		pos = event.position
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and rule_set == CrownGridLogic.RULE_DOUBLE:
			if event.pressed and not event.canceled and _drag_cells.is_empty() and swipe_enabled \
					and _tray.visible and grid_rect().has_point(event.position):
				crown_requested.emit(_pos_to_cell(event.position))
				accept_event()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		pressed = event.pressed
		released = not pressed
		canceled = event.canceled
		pos = event.position
	elif event is InputEventMouseMotion:
		pos = event.position
	else:
		return

	if not _drag_cells.is_empty() and pointer != _drag_pointer:
		return
	if canceled:
		_cancel_drag()
	elif pressed:
		if not _tray.visible or not grid_rect().has_point(pos):
			return
		_drag_pointer = pointer
		_last_drag_cell = _pos_to_cell(pos)
		_drag_cells = [_last_drag_cell]
		DragEffect.suppress()
		queue_redraw()
	elif not _drag_cells.is_empty():
		_extend_drag(_pos_to_cell(pos))
		if released:
			var path := _drag_cells
			_cancel_drag()
			if path.size() == 1:
				cell_tapped.emit(path[0])
			elif swipe_enabled:
				cells_dragged.emit(path)
	else:
		return
	accept_event()


func _extend_drag(cell: Vector2i) -> void:
	if cell == _last_drag_cell:
		return
	# Fast swipes can cross several cells between pointer events, even on release.
	for crossed in Geometry2D.bresenham_line(_last_drag_cell, cell):
		if not _drag_cells.has(crossed):
			_drag_cells.append(crossed)
	_last_drag_cell = cell
	queue_redraw()


func _cancel_drag() -> void:
	if _drag_cells.is_empty():
		return
	_drag_cells = []
	DragEffect.unsuppress()
	queue_redraw()
