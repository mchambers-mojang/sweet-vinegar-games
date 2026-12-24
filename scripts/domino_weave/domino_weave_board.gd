class_name DominoWeaveBoard
extends GlassBoard

signal placement_requested(slot: int, pair: Vector2i)
signal selection_changed

const Logic := preload("res://scripts/domino_weave/domino_weave_logic.gd")
const Clue := DominoWeaveSolver.Clue
const WIDTH := DominoWeaveSolver.WIDTH
const BOARD_RATIO := 1.28
const TRAY_PITCH := 0.5
# Each group of three bits is one row on a horizontal domino.
const PIP_PATTERNS := [0b000_000_000, 0b000_010_000, 0b100_000_001, 0b100_010_001,
		0b101_000_101, 0b101_010_101, 0b111_000_111]
const INK := Color("14203b")
const IVORY := Color("ddfbf5")
const GOLD := Color("ffda83")
const MINT := Color("78f4d6")
const ERROR := Color("ff8290")
const COLORS := [Color("79dfff"), Color("ffaf81"), Color("b9a1ff"), Color("72e5bf"),
		Color("f895cc"), Color("f6d577"), Color("92adff")]

var logic: DominoWeaveLogic
var selected := -1
var vertical := false
var reversed := false
var preview_pair := Logic.IN_TRAY
var blocked_cell := -1
var hint_cell := -1
var _press := Vector2.ZERO
var _pointer := Vector2(-1, -1)
var _grip := Vector2.ZERO
var _swipe_start := -1
var _tracking := false
var _dragged := false
var _repeat := false
var _bold := MenuStyle.bold()
var _colors: Array[Color] = []


func _ready() -> void:
	super._ready()
	mouse_exited.connect(_clear_hover)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _tracking:
		select_tile()
	elif what == NOTIFICATION_EXIT_TREE:
		_stop_tracking()


func setup(model: DominoWeaveLogic) -> void:
	logic = model
	_setup_tiles(WIDTH, DominoWeaveSolver.rows(logic.pieces.size()), Color("192346"))
	# Adjacent regions always differ in color; borders also carry the shape.
	_colors.clear()
	for clue in logic.clues:
		var options := COLORS.duplicate()
		for cell in clue.cells:
			for other in logic.region.size():
				var index := logic.region[other]
				if index >= 0 and index < _colors.size() and DominoWeaveSolver.neighbors(1 << cell) & (1 << other):
					options.erase(_colors[index])
		_colors.append(options[_colors.size() % options.size()] if not options.is_empty() else COLORS[0])
	select_tile()


func select_tile(slot := -1, marked_cell := -1) -> void:
	_stop_tracking()
	selected = slot
	hint_cell = marked_cell
	_set_orientation(logic.placements[slot] if slot >= 0 else Logic.IN_TRAY)
	preview_pair = Logic.IN_TRAY
	blocked_cell = -1
	_pointer = Vector2(-1, -1)
	queue_redraw()
	selection_changed.emit()


func _set_orientation(pair: Vector2i) -> void:
	vertical = absi(pair.x - pair.y) == WIDTH
	reversed = pair.x > pair.y


func grid_rect() -> Rect2:
	if not logic:
		return Rect2()
	var height := minf(size.y, size.x * BOARD_RATIO)
	var margin := minf(5, height * 0.014)
	var top := (size.y - height) * 0.5 + margin
	var available := Vector2(size.x - margin * 2, tray_rect(0).position.y - top - margin * 4) / _dimensions
	var extent := _dimensions * maxf(0, minf(available.x, available.y))
	return Rect2(Vector2((size.x - extent.x) * 0.5, top), extent)


func cell_rect(index: int) -> Rect2:
	var grid := grid_rect()
	var side := grid.size.x / WIDTH
	return Rect2(grid.position + Vector2(index % WIDTH, index / WIDTH) * side, Vector2.ONE * side)


func tray_rect(slot: int) -> Rect2:
	var columns := (logic.pieces.size() + 1) / 2
	var total_height := minf(size.y, size.x * BOARD_RATIO)
	var width := floorf(minf(size.x / columns, total_height * 0.215))
	var row := slot / columns
	var count := mini(columns, logic.pieces.size() - row * columns)
	var x := (size.x - width * count) * 0.5 + (slot % columns) * width
	var height := minf(width, total_height * 0.17)
	return Rect2(x, (size.y + total_height) * 0.5 - (2 - row) * height, width, height)


func _pair_rect(pair: Vector2i) -> Rect2:
	return cell_rect(pair.x).merge(cell_rect(pair.y))


func _cell_at(pos: Vector2) -> int:
	var grid := grid_rect()
	if not grid.has_point(pos):
		return -1
	var local := (pos - grid.position) * WIDTH / grid.size.x
	var cell := int(local.y) * WIDTH + int(local.x)
	return cell if logic.region[cell] >= 0 else -1


func _tile_at(pos: Vector2) -> int:
	var cell := _cell_at(pos)
	if cell >= 0:
		return logic.owner[cell]
	for slot in logic.pieces.size():
		if logic.placements[slot] == Logic.IN_TRAY and tray_rect(slot).has_point(pos):
			return slot
	return -1


func _ordered(pair: Vector2i) -> Vector2i:
	return Vector2i(pair.y, pair.x) if reversed else pair


func _fit_at(cell: int, upright: bool, prefer_before := false) -> Vector2i:
	var step := WIDTH if upright else 1
	var before := Vector2i(cell - step, cell)
	var after := Vector2i(cell, cell + step)
	var preferred := before if prefer_before else after
	if logic.fits(selected, preferred):
		return preferred
	var other := after if prefer_before else before
	return other if logic.fits(selected, other) else Logic.IN_TRAY


func is_dragging_tile() -> bool:
	return _tracking and _dragged and _swipe_start < 0


func can_turn() -> bool:
	if selected < 0 or logic.is_completed or (_tracking and _swipe_start >= 0):
		return false
	return is_dragging_tile() or logic.placements[selected] == Logic.IN_TRAY or _rotated_pair() != Logic.IN_TRAY


func _rotated_pair(pivot := -1) -> Vector2i:
	var pair := logic.placements[selected]
	var first := mini(pair.x, pair.y)
	var last := maxi(pair.x, pair.y)
	if pivot < 0:
		pivot = first
	# Try to keep the touched face fixed, kicking off a wall only when needed.
	var turned := _fit_at(pivot, not vertical, (pivot == last) != vertical)
	if turned == Logic.IN_TRAY:
		turned = _fit_at(last if pivot == first else first, not vertical)
	return Vector2i(turned.y, turned.x) if reversed != vertical else turned


func turn(pivot := -1) -> void:
	if not can_turn():
		return
	if not is_dragging_tile() and logic.placements[selected] != Logic.IN_TRAY:
		placement_requested.emit(selected, _rotated_pair(pivot))
		return
	if vertical:
		reversed = not reversed
	vertical = not vertical
	if is_dragging_tile():
		_grip = Vector2(-_grip.y, _grip.x)
	_preview_at(_pointer)
	selection_changed.emit()
	queue_redraw()


func flip() -> void:
	if selected < 0 or logic.is_completed:
		return
	var pair := logic.placements[selected]
	if pair != Logic.IN_TRAY:
		placement_requested.emit(selected, Vector2i(pair.y, pair.x))
	else:
		reversed = not reversed
		_preview_at(_pointer)
		queue_redraw()
		selection_changed.emit()


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event.index != 0:
			return
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if is_dragging_tile():
				turn()
			elif not _tracking:
				var slot := _tile_at(event.position)
				if slot >= 0 and logic.placements[slot] != Logic.IN_TRAY:
					placement_requested.emit(slot, Logic.IN_TRAY)
			accept_event()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	elif not event is InputEventMouseMotion:
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.canceled:
			select_tile()
		elif event.pressed:
			_begin(event.position)
		elif _tracking:
			_finish(event.position)
	elif _tracking:
		_track(event.position)
	elif event is InputEventMouseMotion and selected >= 0 and logic.placements[selected] == Logic.IN_TRAY:
		_preview_at(event.position)
	else:
		return
	accept_event()


func _clear_hover() -> void:
	if not _tracking and selected >= 0:
		_preview_at(Vector2(-1, -1))


func _begin(pos: Vector2) -> void:
	hint_cell = -1
	var slot := _tile_at(pos)
	var cell := _cell_at(pos)
	_repeat = slot >= 0 and slot == selected
	if slot >= 0 and not _repeat:
		select_tile(slot)
	elif slot < 0 and (selected < 0 or cell < 0):
		select_tile()
		return
	_press = pos
	_dragged = false
	_tracking = true
	DragEffect.suppress()
	_swipe_start = cell if slot < 0 else -1
	if slot >= 0:
		# Keep the pickup point in cell units as a tray tile grows to board size.
		var pair := logic.placements[slot]
		var source := tray_rect(slot) if pair == Logic.IN_TRAY else _pair_rect(pair)
		var pitch := source.size.y * TRAY_PITCH if pair == Logic.IN_TRAY else cell_rect(0).size.x
		var limit := Vector2(0.22, 0.5) if vertical else Vector2(0.5, 0.22)
		_grip = ((pos - source.get_center()) / pitch).clamp(-limit, limit)
	_preview_at(pos)
	selection_changed.emit()


func _track(pos: Vector2) -> void:
	if not _dragged:
		if pos.distance_to(_press) < 8.0:
			return
		_dragged = true
		selection_changed.emit()
	_preview_at(pos)


func _target_pair(pos: Vector2, cell: int) -> Vector2i:
	if cell < 0:
		return Logic.IN_TRAY
	# Only a stroke starting on an empty square specifies both ends.
	if _tracking and _swipe_start >= 0 and _dragged and cell != _swipe_start:
		var stroke := Vector2i(_swipe_start, cell)
		return _ordered(stroke) if logic.fits(selected, stroke) else Logic.IN_TRAY
	if logic.placements[selected] != Logic.IN_TRAY and _swipe_start < 0 and not is_dragging_tile():
		return Logic.IN_TRAY
	var rect := cell_rect(cell)
	var delta := (pos - rect.get_center()) / rect.size
	var offset := delta.y if vertical else delta.x
	var pair := _fit_at(cell, vertical, offset < (-0.01 if is_dragging_tile() else -0.1))
	# A tap can use either neighbor. Never pull a held tile a whole square
	# past an edge or obstruction to make it fit.
	if is_dragging_tile() and pair != Logic.IN_TRAY:
		if (pair.x == cell and offset < -0.12) or (pair.y == cell and offset > 0.12):
			return Logic.IN_TRAY
	return _ordered(pair)


func _preview_at(pos: Vector2) -> void:
	_pointer = pos
	var center := _held_center() if is_dragging_tile() else pos
	var cell := _cell_at(center)
	var pair := _target_pair(center, cell)
	var blocked := -1
	if pair == Logic.IN_TRAY and cell >= 0 and (is_dragging_tile() or logic.owner[cell] != selected):
		blocked = cell
	var changed := (preview_pair == Logic.IN_TRAY) != (pair == Logic.IN_TRAY)
	if preview_pair != pair or blocked_cell != blocked or (is_dragging_tile() and pair == Logic.IN_TRAY):
		queue_redraw()
	preview_pair = pair
	var was_blocked := blocked_cell >= 0
	blocked_cell = blocked
	if was_blocked != (blocked >= 0) or (changed and is_dragging_tile()):
		selection_changed.emit()


func _held_center() -> Vector2:
	return _pointer - _grip * cell_rect(0).size.x


func _stop_tracking() -> void:
	if _tracking:
		_tracking = false
		DragEffect.unsuppress()


func _finish(pos: Vector2) -> void:
	_track(pos)
	_stop_tracking()
	var pair := preview_pair
	preview_pair = Logic.IN_TRAY
	var placed := logic.placements[selected]
	if placed != Logic.IN_TRAY:
		_set_orientation(placed)
	if _dragged and placed != Logic.IN_TRAY and pos.y >= tray_rect(0).position.y \
			and Rect2(Vector2.ZERO, size).has_point(pos):
		placement_requested.emit(selected, Logic.IN_TRAY)
	elif pair != Logic.IN_TRAY:
		placement_requested.emit(selected, pair)
	elif not _dragged and _repeat:
		turn(_cell_at(_press))
	selection_changed.emit()
	queue_redraw()


func _draw() -> void:
	if not logic or grid_rect().size.x < 5:
		return
	var highlight := AppTheme.custom_color("text_secondary", GOLD)
	var void_tile := MenuStyle.panel(Color("0c1023"), roundi(cell_rect(0).size.x * 0.1))
	for cell in logic.region.size():
		if logic.region[cell] == -1:
			draw_style_box(void_tile, cell_rect(cell))
	for i in logic.clues.size():
		_draw_region(i)
	for slot in logic.pieces.size():
		var pair := logic.placements[slot]
		var tile := logic.pieces[slot]
		var active := slot == selected
		var dock := tray_rect(slot)
		var rim := highlight if active and pair == Logic.IN_TRAY else Color(MenuStyle.ink(), 0.15)
		draw_style_box(MenuStyle.panel(Color(MenuStyle.ink(), 0.04), int(dock.size.y * 0.18), rim),
				dock.grow(-dock.size.y * 0.045))
		if active and is_dragging_tile():
			continue
		if pair == Logic.IN_TRAY:
			_draw_tile(dock.get_center(), dock.size.y * TRAY_PITCH, _ordered(tile) if active else tile,
					active and vertical, active)
		elif not active or preview_pair == Logic.IN_TRAY:
			_draw_placed(pair, tile, active)
	var side := cell_rect(0).size.x
	if preview_pair != Logic.IN_TRAY:
		var frame := MenuStyle.panel(Color(highlight, 0.24), int(side * 0.12), highlight)
		frame.set_border_width_all(maxi(2, roundi(side * 0.04)))
		draw_style_box(frame, _pair_rect(preview_pair).grow(-1))
		_draw_placed(preview_pair, logic.pieces[selected], true)
	elif blocked_cell >= 0:
		draw_rect(cell_rect(blocked_cell).grow(-2), AppTheme.custom_color("text_error", ERROR), false, side * 0.05)
	for i in logic.clues.size():
		if logic.clues[i].kind != "free":
			_draw_badge(i)
	if hint_cell >= 0:
		var rect := cell_rect(hint_cell)
		draw_rect(rect.grow(-1), highlight, false, rect.size.x * 0.055)
	if is_dragging_tile() and preview_pair == Logic.IN_TRAY and Rect2(Vector2.ZERO, size).has_point(_pointer):
		var center := _held_center()
		var blocked := grid_rect().has_point(center)
		_draw_tile(center, side, _ordered(logic.pieces[selected]), vertical, not blocked, blocked)


func _draw_region(index: int) -> void:
	var tint := _colors[index]
	var fill := Color("11172d").lerp(tint, 0.23)
	var rim := tint if logic.states[index] != Clue.CONFLICT else AppTheme.custom_color("text_error", ERROR)
	for cell in logic.clues[index].cells:
		var rect := cell_rect(cell)
		var side := rect.size.x
		var box := MenuStyle.panel(fill, 0, rim)
		var gap := side * 0.035
		var corners := [false, false, false, false]
		for i in 4:
			var neighbor: int = cell + [-1, -WIDTH, 1, WIDTH][i]
			if neighbor in logic.clues[index].cells and DominoWeaveSolver.neighbors(1 << cell) & (1 << neighbor):
				box.set_border_width(i, 0)
			else:
				rect = rect.grow_side(i, -gap)
				box.set_border_width(i, maxi(1, roundi(side * 0.026)))
				corners[i] = true
		for i in 4:
			if corners[i] and corners[(i + 1) % 4]:
				box.set_corner_radius(i, int(side * 0.14))
		draw_style_box(box, rect)
		draw_arc(cell_rect(cell).get_center(), side * 0.07, 0, TAU, 20, Color(tint, 0.46), side * 0.022, true)


func _draw_badge(index: int) -> void:
	var clue := logic.clues[index]
	var text := str(clue.target)
	match clue.kind:
		"less": text = "<" + text
		"more": text = ">" + text
		"same": text = "="
		"distinct": text = "≠"
	var rect := cell_rect(clue.cells.min())
	var side := rect.size.x
	var font_size := maxi(1, roundi(side * 0.205))
	var tint := _colors[index]
	if logic.states[index] == Clue.CONFLICT:
		tint = AppTheme.custom_color("text_error", ERROR)
		text += "!"
	elif logic.states[index] == Clue.MATCHED:
		tint = AppTheme.custom_color("text_primary", MINT)
		text += "✓"
	var width := _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var tag := Rect2(rect.position + Vector2(0.055, -0.015) * side,
			Vector2(maxf(width + side * 0.14, side * 0.34), side * 0.24))
	draw_style_box(MenuStyle.panel(tint, int(side * 0.09), INK), tag)
	var baseline := tag.get_center().y + (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5
	var ink := MenuStyle.on_accent(tint) if AppTheme.palette.is_custom() else INK
	draw_string(_bold, Vector2(tag.position.x, baseline), text, HORIZONTAL_ALIGNMENT_CENTER,
			tag.size.x, font_size, ink)


func _draw_placed(pair: Vector2i, tile: Vector2i, active: bool) -> void:
	if pair.x > pair.y:
		tile = Vector2i(tile.y, tile.x)
	_draw_tile(_pair_rect(pair).get_center(), cell_rect(0).size.x, tile,
			absi(pair.x - pair.y) == WIDTH, active)


func _draw_tile(center: Vector2, pitch: float, tile: Vector2i, upright: bool, active: bool, blocked := false) -> void:
	# The same rigid 2:1 body everywhere. The two pip centers are one cell apart.
	var extent := (Vector2(1, 2) if upright else Vector2(2, 1)) * pitch * 0.85
	var rect := Rect2(center - extent * 0.5, extent)
	var side := pitch * 0.69
	var fill := AppTheme.custom_color("text_secondary", GOLD) if active else IVORY
	if blocked:
		fill = AppTheme.custom_color("text_error", Color(ERROR, 0.78))
	var ink := MenuStyle.on_accent(fill) if AppTheme.palette.is_custom() else INK
	var box := MenuStyle.panel(fill, roundi(side * 0.21), Color.WHITE)
	box.border_color = fill.darkened(0.28) if AppTheme.palette.is_custom() else fill.lerp(Color("ab5a0a") if active else Color("278f85"), 0.55)
	box.border_width_bottom = maxi(1, roundi(side * 0.07))
	box.shadow_color = Color(fill, 0.5) if active else Color("080e2299")
	box.shadow_offset = Vector2(0, side * 0.05)
	box.shadow_size = roundi(side * (0.24 if active else 0.08))
	draw_style_box(box, rect)
	draw_line(rect.position + Vector2(side * 0.2, side * 0.055),
			rect.position + Vector2(rect.size.x - side * 0.2, side * 0.055), Color.WHITE, side * 0.045, true)
	var axis := Vector2.DOWN if upright else Vector2.RIGHT
	var bar := axis.orthogonal() * side * 0.31
	draw_line(center - bar, center + bar, Color(ink, 0.42), maxf(1, side * 0.037), true)
	_draw_pips(center - axis * pitch * 0.5, side, tile.x, upright, ink)
	_draw_pips(center + axis * pitch * 0.5, side, tile.y, upright, ink)


func _draw_pips(center: Vector2, side: float, value: int, upright: bool, ink: Color) -> void:
	var pattern: int = PIP_PATTERNS[value]
	for i in 9:
		if pattern & (1 << i):
			var offset := Vector2(i % 3 - 1, i / 3 - 1)
			if upright:
				offset = Vector2(-offset.y, offset.x)
			draw_circle(center + offset * side * 0.25, side * 0.09, ink, true, -1, true)
