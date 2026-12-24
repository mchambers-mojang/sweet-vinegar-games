class_name DominoWeaveBoard
extends GlassBoard

signal placement_requested(slot: int, pair: Vector2i)
signal selection_changed

const Logic := preload("res://scripts/domino_weave/domino_weave_logic.gd")
const Clue := DominoWeaveSolver.Clue
const WIDTH := DominoWeaveSolver.WIDTH
const INK := Color("14203b")
const IVORY := Color("ddfbf5")
const GOLD := Color("ffda83")
const MINT := Color("78f4d6")
const ERROR := Color("ff8290")
const COLORS := [Color("79dfff"), Color("ffaf81"), Color("b9a1ff"), Color("72e5bf"),
		Color("f895cc"), Color("f6d577"), Color("92adff")]

var logic: DominoWeaveLogic
var selected := -1
var reversed := false
var anchor := -1
var hint_cell := -1
var _end := -1
var _press := Vector2.ZERO
var _tracking := false
var _dragged := false
var _repeat := false
var _bold := MenuStyle.bold()
var _colors: Array[Color] = []


func setup(model: DominoWeaveLogic) -> void:
	logic = model
	_setup_tiles(WIDTH, 4, Color("192346"))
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
	_tracking = false
	selected = slot
	hint_cell = marked_cell
	anchor = -1
	_end = -1
	reversed = false
	queue_redraw()
	selection_changed.emit()


func grid_rect() -> Rect2:
	var height := minf(size.y, size.x * 1.15)
	var margin := minf(5, height * 0.014)
	var width := maxf(0, minf(size.x - margin * 2, height * 0.87))
	return Rect2((size.x - width) * 0.5, (size.y - height) * 0.5 + margin, width, width * 0.8)


func cell_rect(index: int) -> Rect2:
	var grid := grid_rect()
	var side := grid.size.x / WIDTH
	return Rect2(grid.position + Vector2(index % WIDTH, index / WIDTH) * side, Vector2.ONE * side)


func tray_rect(slot: int) -> Rect2:
	var columns := (logic.pieces.size() + 1) / 2
	var total_height := minf(size.y, size.x * 1.15)
	var width := minf(size.x / columns, total_height * 0.27)
	var row := slot / columns
	var count := mini(columns, logic.pieces.size() - row * columns)
	var x := (size.x - width * count) * 0.5 + (slot % columns) * width
	var height := total_height * 0.13
	return Rect2(x, (size.y + total_height) * 0.5 - (2 - row) * height, width, height)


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


func flip() -> void:
	if selected < 0 or logic.is_completed:
		return
	var pair := logic.placements[selected]
	if pair != Logic.IN_TRAY and anchor == -1:
		placement_requested.emit(selected, Vector2i(pair.y, pair.x))
	else:
		reversed = not reversed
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
	else:
		return
	accept_event()


func _begin(pos: Vector2) -> void:
	hint_cell = -1
	_press = pos
	_dragged = false
	var slot := _tile_at(pos)
	var cell := _cell_at(pos)
	# A moved tile may reuse one of its own squares as its second half.
	var pressed_tile := slot >= 0 and not (slot == selected and logic.fits(slot, Vector2i(anchor, cell)))
	_repeat = pressed_tile and slot == selected
	_tracking = pressed_tile or selected >= 0
	if pressed_tile:
		if not _repeat:
			reversed = false
		selected = slot
		anchor = -1
		_end = -1
	elif selected >= 0:
		if cell < 0:
			select_tile()
			return
		if logic.fits(selected, Vector2i(anchor, cell)):
			_end = cell
		else:
			anchor = cell
	selection_changed.emit()
	queue_redraw()


func _track(pos: Vector2) -> void:
	if not _dragged:
		if pos.distance_to(_press) < 8.0:
			return
		_dragged = true
		if anchor < 0:
			anchor = _cell_at(_press)
	var cell := _cell_at(pos)
	if cell == _end and cell >= 0:
		return
	if not logic.available(cell, selected):
		anchor = -1
		_end = -1
	else:
		# A long drag traces the last two adjacent squares, in pip order.
		var previous := _end if _end >= 0 else anchor
		if logic.fits(selected, Vector2i(previous, cell)):
			anchor = previous
			_end = cell
		else:
			anchor = cell
			_end = -1
	queue_redraw()


func _finish(pos: Vector2) -> void:
	_track(pos)
	_tracking = false
	if _dragged and pos.y >= tray_rect(0).position.y and Rect2(Vector2.ZERO, size).has_point(pos) \
			and logic.placements[selected] != Logic.IN_TRAY:
		placement_requested.emit(selected, Logic.IN_TRAY)
	elif _end >= 0:
		var pair := _ordered(Vector2i(anchor, _end))
		anchor = -1
		_end = -1
		placement_requested.emit(selected, pair)
	elif not _dragged and _repeat:
		flip()
	selection_changed.emit()
	queue_redraw()


func _draw() -> void:
	if not logic or grid_rect().size.x < 5:
		return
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
		dock = dock.grow(-dock.size.y * 0.09)
		if pair == Logic.IN_TRAY:
			_draw_tile(dock, _ordered(tile) if active else tile, false, active)
		else:
			draw_style_box(MenuStyle.panel(Color(MenuStyle.ink(), 0.04), int(dock.size.y * 0.2),
					Color(MenuStyle.ink(), 0.17)), dock)
			if not active or anchor == -1 or not logic.can_start(selected, anchor):
				_draw_placed(pair, tile, active)
	if anchor >= 0:
		var tile := _ordered(logic.pieces[selected])
		if _end >= 0:
			_draw_placed(Vector2i(anchor, _end), tile, true)
		elif logic.can_start(selected, anchor):
			var face := _face_rect(anchor)
			draw_style_box(MenuStyle.panel(GOLD, int(face.size.y * 0.2)), face)
			_draw_pips(face.get_center(), face.size.y, tile.x)
			for cell in logic.region.size():
				if logic.fits(selected, Vector2i(anchor, cell)):
					var target := _face_rect(cell)
					draw_style_box(MenuStyle.panel(Color(GOLD, 0.25), int(target.size.y * 0.2), GOLD), target)
		else:
			draw_rect(_face_rect(anchor), ERROR, false, cell_rect(anchor).size.x * 0.04)
	for i in logic.clues.size():
		if logic.clues[i].kind != "free":
			_draw_badge(i)
	if hint_cell >= 0:
		var rect := cell_rect(hint_cell)
		draw_rect(rect.grow(-1), GOLD, false, rect.size.x * 0.055)


func _draw_region(index: int) -> void:
	var tint := _colors[index]
	var fill := Color("11172d").lerp(tint, 0.23)
	var rim := tint if logic.states[index] != Clue.CONFLICT else ERROR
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
		var center := _face_rect(cell).get_center()
		draw_arc(center, side * 0.07, 0, TAU, 20, Color(tint, 0.46), side * 0.022, true)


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
	var font_size := maxi(1, roundi(side * 0.218))
	var tint := _colors[index]
	if logic.states[index] == Clue.CONFLICT:
		tint = ERROR
		text += "!"
	elif logic.states[index] == Clue.MATCHED:
		tint = MINT
		text += "✓"
	var width := _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var tag := Rect2(rect.position + Vector2(0.065, 0.055) * side,
			Vector2(maxf(width + side * 0.14, side * 0.34), side * 0.27))
	draw_style_box(MenuStyle.panel(tint, int(side * 0.09)), tag)
	var baseline := tag.get_center().y + (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5
	draw_string(_bold, Vector2(tag.position.x, baseline), text, HORIZONTAL_ALIGNMENT_CENTER,
			tag.size.x, font_size, INK)


func _face_rect(cell: int) -> Rect2:
	var rect := cell_rect(cell)
	var side := rect.size.x
	return Rect2(rect.position + Vector2(0.115, 0.31) * side, Vector2(0.77, 0.59) * side)


func _draw_placed(pair: Vector2i, tile: Vector2i, active: bool) -> void:
	var a := _face_rect(pair.x)
	var b := _face_rect(pair.y)
	if pair.x > pair.y:
		tile = Vector2i(tile.y, tile.x)
	_draw_tile(a.merge(b), tile, pair.x % WIDTH == pair.y % WIDTH, active, a.size.y)


func _draw_tile(rect: Rect2, tile: Vector2i, vertical: bool, active: bool, face_size := 0.0) -> void:
	var side := face_size if face_size > 0 else minf(rect.size.x * 0.5, rect.size.y)
	var fill := GOLD if active else IVORY
	var box := MenuStyle.panel(fill, roundi(side * 0.21), Color.WHITE)
	box.border_color = fill.lerp(Color("ab5a0a") if active else Color("278f85"), 0.55)
	box.border_width_bottom = maxi(1, roundi(side * 0.07))
	box.shadow_color = Color(GOLD, 0.5) if active else Color("080e2299")
	box.shadow_offset = Vector2(0, side * 0.05)
	box.shadow_size = roundi(side * (0.24 if active else 0.08))
	draw_style_box(box, rect)
	draw_line(rect.position + Vector2(side * 0.2, side * 0.055),
			rect.position + Vector2(rect.size.x - side * 0.2, side * 0.055), Color.WHITE, side * 0.045, true)
	var center := rect.get_center()
	var axis := Vector2.DOWN if vertical else Vector2.RIGHT
	var length := rect.size.y if vertical else rect.size.x
	var distance := length * 0.25 if face_size == 0 else cell_rect(0).size.x * 0.5
	var bar := axis.orthogonal() * side * 0.31
	draw_line(center - bar, center + bar, Color(INK, 0.42), maxf(1, side * 0.037), true)
	_draw_pips(center - axis * distance, side, tile.x)
	_draw_pips(center + axis * distance, side, tile.y)


func _draw_pips(center: Vector2, side: float, value: int) -> void:
	var pattern: int = [0, 16, 257, 273, 325, 341, 365][value]
	for i in 9:
		if pattern & (1 << i):
			var pos := center + Vector2(i % 3 - 1, i / 3 - 1) * side * 0.25
			draw_circle(pos, side * 0.09, INK, true, -1, true)
