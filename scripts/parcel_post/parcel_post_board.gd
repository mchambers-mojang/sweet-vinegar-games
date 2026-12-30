class_name ParcelPostBoard
extends GlassBoard

signal drive_requested(index: int)
signal backtrack_requested

const GOLD := Color("ffda8a")
const INK := Color("08172b")
const COLORS := [Color("68f4e5"), Color("ffbc6b"), Color("f2a9ff"), Color("b2ccff"),
		Color("b8f983"), Color("ffb5be")]
const BADGE_OFFSET := Vector2(0.28, -0.28)
const LETTER_OFFSET := Vector2(0, 0.10)

var logic: ParcelPostLogic
var hint := -1
var blocked := -1
var _font := MenuStyle.bold()
var _drag_start := 0
var _last := -1
var _bag_label: Label
var _motion := BoardMotion.new(self)
var _van_at := -1
var _van_from := Vector2.ZERO
var _via := Vector2.ZERO


func bind_bag(label: Label) -> void:
	_bag_label = label
	label.custom_minimum_size = Vector2(88, 24)
	label.draw.connect(_draw_bag)


func setup(model: ParcelPostLogic) -> void:
	_motion.clear()
	logic = model
	_van_at = logic.at if logic else -1
	hint = -1
	blocked = -1
	_drag_start = 0
	focus_mode = FOCUS_ALL if logic and mouse_filter != MOUSE_FILTER_IGNORE else FOCUS_NONE
	if logic:
		_setup_tiles(1, 1, Color("0d4e60"))
	else:
		_tray.hide()
	refresh()


func refresh() -> void:
	if logic and logic.at != _van_at:
		if _van_at in logic.neighbors[logic.at]:
			# Retain at most the previous street, even if several turns arrived
			# in one frame. Starting off that segment would cut through a block.
			var corner := _position_of(_van_at)
			_van_from = _van_position().clamp(_via.min(corner), _via.max(corner))
			_via = corner
			_motion.play(0.075 if _motion.progress() < 1.0 else 0.11)
		else:
			_motion.clear()
		_van_at = logic.at
	if logic and mouse_filter != MOUSE_FILTER_IGNORE:
		var contents := _bag_description()
		if _bag_label:
			_bag_label.accessibility_name = contents
			_bag_label.queue_redraw()
		var n := logic.size
		var exits := PackedStringArray()
		for i: int in logic.neighbors[logic.at]:
			if logic.obstacle(i).is_empty():
				exits.append(direction(i) + " to " + _stop_name(i))
		accessibility_name = "Van at row %d, column %d. %s. %s" % [
				logic.at / n + 1, logic.at % n + 1, contents, ", ".join(exits)]
	queue_redraw()


func _position_of(i: int) -> Vector2:
	return Vector2(i % logic.size, i / logic.size)


func _van_position() -> Vector2:
	var destination := _position_of(_van_at)
	var t := _motion.progress()
	if t >= 1.0:
		return destination
	if _van_from.distance_squared_to(destination) < 1.0:
		# Undo or drag reversal: turn back without visiting the old target.
		return _van_from.lerp(destination, BoardMotion.ease_out(t))
	var lead := _van_from.distance_to(_via)
	var distance := (1.0 + lead) * BoardMotion.ease_out(t)
	if distance < lead:
		return _van_from.move_toward(_via, distance)
	return _via.lerp(destination, distance - lead)


func _stop_name(i: int) -> String:
	var item := logic.stops[i]
	if item == "." or logic.served(i):
		return "junction"
	return ("box " if item in ParcelPostLogic.LETTERS else "house ") + item.to_upper()


func _bag_description() -> String:
	if logic.bag.is_empty():
		return "Bag empty"
	return "Carrying %s" % " and ".join(logic.bag.split(""))


func _draw_bag() -> void:
	if not logic:
		return
	var label := _bag_label
	var mid := floorf(label.size.y * 0.5)
	var tint := label.get_theme_color("font_color")
	for i in 2:
		var slot := Rect2(label.size.x - 50 + i * 27, mid - 11, 23, 22)
		if i >= logic.bag.length():
			label.draw_style_box(MenuStyle.panel(Color(tint, 0.06), 6, Color(tint, 0.5)), slot)
			label.draw_line(slot.get_center() - Vector2(4, 0), slot.get_center() + Vector2(4, 0), tint, 2)
		else:
			var letter := logic.bag[i]
			var fill: Color = COLORS[ParcelPostLogic.LETTERS.find(letter)]
			label.draw_style_box(MenuStyle.panel(fill, 6, fill.lightened(0.55)), slot)
			label.draw_string(_font, slot.position + Vector2(0, 16), letter, HORIZONTAL_ALIGNMENT_CENTER, 23, 15, INK)


func direction(i: int) -> String:
	var d := i - logic.at
	if absi(d) == 1:
		return "right" if d > 0 else "left"
	return "down" if d > 0 else "up"


func cell_rect(i: int) -> Rect2:
	var grid := grid_rect()
	var side := grid.size.x / (logic.size + 0.18)
	var pos := _position_of(i) + Vector2.ONE * 0.09
	return Rect2(grid.position + pos * side, Vector2.ONE * side)


func drive_key(code: Key) -> bool:
	if not logic or logic.is_completed:
		return false
	var n := logic.size
	var i := logic.at
	match code:
		KEY_LEFT: i -= 1 if i % n > 0 else 0
		KEY_RIGHT: i += 1 if i % n < n - 1 else 0
		KEY_UP: i -= n
		KEY_DOWN: i += n
		_: return false
	if i != logic.at and i >= 0 and i < n * n:
		drive_requested.emit(i)
	return true


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventKey:
		if event.pressed and not event.echo and not event.ctrl_pressed and not event.alt_pressed \
				and not event.meta_pressed and not event.shift_pressed and drive_key(event.keycode):
			accept_event()
		return
	if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT) \
			or (event is InputEventScreenTouch and event.index == 0):
		_drag_start = 0
		if event.pressed and not event.canceled:
			var i := _hit(event.position)
			if i == logic.at:
				_drag_start = logic.path.size()
				_last = i
			elif i >= 0:
				drive_requested.emit(i)
		accept_event()
	elif _drag_start > 0 and ((event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT) \
			or (event is InputEventScreenDrag and event.index == 0)):
		var i := _hit(event.position)
		if i < 0 or i == _last or i == logic.at:
			return
		var rect := cell_rect(i)
		if rect.get_center().distance_to(event.position) > rect.size.x * 0.43:
			return
		_last = i
		if logic.path.size() > _drag_start and logic.path[-2] == i:
			backtrack_requested.emit()
		elif i in logic.neighbors[logic.at]:
			drive_requested.emit(i)
		accept_event()


func _notification(what: int) -> void:
	if _lost_input_focus(what) or what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_EXIT_TREE:
		_drag_start = 0


func _hit(point: Vector2) -> int:
	var rect := cell_rect(0)
	if rect.size.x <= 0.0:
		return -1
	var tile := ((point - rect.position) / rect.size.x).floor()
	if tile.x < 0 or tile.y < 0 or tile.x >= logic.size or tile.y >= logic.size:
		return -1
	var i := int(tile.y) * logic.size + int(tile.x)
	return -1 if logic.neighbors[i].is_empty() else i


func _draw() -> void:
	if not logic or grid_rect().size.x < 10:
		return
	var grid := grid_rect()
	var side := cell_rect(0).size.x
	var map := Color("17444c")
	if AppTheme.palette.is_custom():
		map = AppTheme.get_color("background").lerp(map, 0.28)
	draw_style_box(MenuStyle.panel(Color(map, 0.42), 12), grid)
	for i in logic.size * logic.size:
		var center := cell_rect(i).get_center()
		if logic.neighbors[i].is_empty():
			_draw_block(center, side, true)
		if i / logic.size < logic.size - 1 and i % logic.size < logic.size - 1:
			_draw_block(center + Vector2.ONE * side * 0.5, side, (i + i % logic.size) % 3 == 0)
	draw_set_transform(Vector2.ZERO)
	for road: Array in logic.roads:
		_draw_street(int(road[0]), int(road[1]), side)
	if _finish_motion.progress() < 1.0:
		var route := PackedVector2Array()
		for stop in logic.path:
			route.append(cell_rect(stop).get_center())
		var head := _finish_motion.progress() * 1.16
		BoardMotion.trace_line(self, route, head - 0.16, head, GOLD, side * 0.09)
	for j in range(1, logic.path.size()):
		var a := cell_rect(logic.path[j - 1]).get_center()
		var b := cell_rect(logic.path[j]).get_center()
		var middle := (a + b) * 0.5
		var d := (b - a) * 0.079
		var head := PackedVector2Array([middle - d * 0.6 + d.orthogonal(), middle + d * 0.6,
				middle - d * 0.6 - d.orthogonal()])
		draw_polyline(head, INK, side * 0.076, true)
		draw_polyline(head, Color("fff2bf"), side * 0.045, true)
	for i in logic.size * logic.size:
		if i != logic.at and not logic.neighbors[i].is_empty():
			_draw_stop(i, cell_rect(i).get_center(), side)
	_draw_stop(logic.at, cell_rect(logic.at).get_center(), side)


# The illustrated map uses a 100-unit block; keep text in actual viewport
# pixels so small letters remain sharp on the densest streets.
func _draw_block(center: Vector2, side: float, park: bool) -> void:
	draw_set_transform(center, 0, Vector2.ONE * side / 100.0)
	_panel(-29, -26, 58, 58, 12, Color("07172d70"))
	_panel(-29, -29, 58, 58, 12, Color("78d4d31f") if park else Color("568bad24"))
	if park:
		for p: Vector2 in [Vector2(-11, 4), Vector2(11, -10), Vector2(13, 14)]:
			draw_circle(p + Vector2(2, 4), 11, Color("102c38a0"), true, -1, true)
			draw_circle(p, 10, Color("256654"), true, -1, true)
			draw_circle(p - Vector2(1, 2), 9, Color("429472"), true, -1, true)
			draw_arc(p, 8, PI * 1.08, PI * 1.55, 8, Color("90d493"), 2, true)
	else:
		_panel(-20, -18, 40, 22, 4, Color("172c45"))
		_panel(-20, -22, 40, 18, 4, Color("536e83"))
		draw_line(Vector2(-16, -20), Vector2(16, -20), Color("95bbcd"), 2)
		for x in [-14, -6, 2, 10]:
			draw_line(Vector2(x, 0), Vector2(x + 4, 0), Color("ffc982"), 2)
		_panel(-20, 9, 17, 14, 3, Color("334760"))
		_panel(3, 9, 17, 14, 3, Color("334760"))
		_panel(-20, 7, 17, 11, 3, Color("50647e"))
		_panel(3, 7, 17, 11, 3, Color("597784"))


func _draw_street(a: int, b: int, side: float) -> void:
	var start := cell_rect(a).get_center()
	var end := cell_rect(b).get_center()
	var drop := Vector2.DOWN * side * 0.035
	draw_line(start + drop, end + drop, Color(INK, 0.54), side * 0.32, true)
	draw_line(start, end, INK, side * 0.3, true)
	draw_line(start, end, Color("7293a6"), side * 0.25, true)
	draw_line(start, end, Color("16283b"), side * 0.2, true)
	if logic.spent(a, b):
		if AppTheme.uses_glow():
			draw_line(start, end, Color(GOLD, 0.2), side * 0.16, true)
		draw_line(start, end, Color("e39b4e"), side * 0.066, true)
		draw_line(start, end, GOLD, side * 0.027, true)
	else:
		for j in range(1, 11):
			draw_circle(start.lerp(end, j / 11.0), side * 0.022, Color("e6f5ff"), true, -1, true)


func _draw_stop(i: int, center: Vector2, side: float) -> void:
	var item := logic.stops[i]
	var letter := item.to_upper()
	var color: Color = COLORS[ParcelPostLogic.LETTERS.find(letter)] if item != "." else GOLD
	var plate := AppTheme.get_color("background") if AppTheme.palette.is_custom() else INK
	var cue := AppTheme.custom_color("text_secondary", GOLD)
	if i == logic.at and _motion.progress() < 1.0:
		draw_circle(center, side * 0.18, plate, true, -1, true)
		draw_arc(center, side * 0.15, 0, TAU, 24, cue, side * 0.04, true)
		center += (_van_position() - _position_of(i)) * side
	draw_set_transform(center, 0, Vector2.ONE * side / 100.0)
	if i == logic.at:
		draw_circle(Vector2.ZERO, 39, INK, true, -1, true)
		_ring(37, Color("fff1b8"), 4)
		_draw_van()
	elif item == ".":
		draw_circle(Vector2.ZERO, 16, INK, true, -1, true)
		_ring(14, Color("a7c1d4"), 3)
		draw_circle(Vector2.ZERO, 5, Color("a7c1d4"), true, -1, true)
	elif logic.served(i):
		draw_circle(Vector2.ZERO, 19, INK, true, -1, true)
		_ring(17, color, 3)
		draw_polyline([Vector2(-9, 0), Vector2(-2, 7), Vector2(10, -7)], color, 4, true)
	elif item == letter:
		_draw_box(color, plate)
	else:
		_draw_house(color, plate)
	if i == hint:
		for radius in [42, 48]:
			_ring(radius, plate, 6)
			_ring(radius, cue, 3.5)
	elif i == blocked:
		var error := AppTheme.custom_color("text_error", Color("ff8c95"))
		_ring(42, plate, 7)
		_ring(42, error, 4)
	elif not logic.is_completed and logic.obstacle(i).is_empty():
		var radius := 41 if item != "." and not logic.served(i) else 26
		_ring(radius, plate, 5)
		_ring(radius, Color(cue, 0.78), 2.5)
	draw_set_transform(Vector2.ZERO)
	if has_focus() and i == logic.at:
		_draw_tile_ring(cell_rect(i).grow(-side * 0.025), side, cue, plate)
	if item != "." and i == logic.at:
		var badge := center + BADGE_OFFSET * side
		draw_circle(badge, side * 0.19, INK, true, -1, true)
		draw_circle(badge, side * 0.17, color, true, -1, true)
		draw_circle(badge, side * 0.14, INK, true, -1, true)
		_letter(badge, side * 0.24, letter, Color.WHITE)
	elif item != "." and not logic.served(i):
		var ink := MenuStyle.on_accent(color) if item == letter else color
		_letter(center + LETTER_OFFSET * side, side * 0.34, letter, AppTheme.custom_color("text_primary", ink))
	if i == blocked:
		var badge := center + Vector2(0.31, -0.31) * side
		draw_circle(badge, side * 0.145, plate, true, -1, true)
		_letter(badge, side * 0.23, "!", AppTheme.custom_color("text_error", Color("ff8c95")))


func _letter(pos: Vector2, height: float, text: String, ink: Color) -> void:
	var pixels := maxi(1, roundi(height))
	var baseline := (_font.get_ascent(pixels) - _font.get_descent(pixels)) * 0.5
	draw_string(_font, pos + Vector2(-height, baseline), text, HORIZONTAL_ALIGNMENT_CENTER, height * 2, pixels, ink)


func _panel(x: float, y: float, w: float, h: float, radius: int, fill: Color) -> void:
	draw_style_box(MenuStyle.panel(fill, radius), Rect2(x, y, w, h))


func _ring(radius: float, ink: Color, width: float) -> void:
	draw_arc(Vector2.ZERO, radius, 0, TAU, 56, ink, width, true)


func _draw_box(color: Color, plate: Color) -> void:
	draw_colored_polygon([Vector2(-32, -20), Vector2(0, -34), Vector2(32, -20),
			Vector2(32, 24), Vector2(0, 35), Vector2(-32, 24)], INK)
	draw_colored_polygon([Vector2(-29, -18), Vector2(0, -30), Vector2(29, -18),
			Vector2(29, 21), Vector2(0, 31), Vector2(-29, 21)], color)
	draw_colored_polygon([Vector2(-29, -18), Vector2(0, -30), Vector2(29, -18), Vector2(0, -8)],
			color.lightened(0.4))
	draw_polyline([Vector2(-29, -18), Vector2(0, -8), Vector2(29, -18)], INK, 3, true)
	draw_colored_polygon([Vector2(-17, -23), Vector2(-7, -27), Vector2(20, -15), Vector2(10, -11)],
			Color(INK, 0.55))
	draw_line(Vector2(24, -12), Vector2(24, 21), Color(INK, 0.27), 5)
	if AppTheme.palette.is_custom():
		_panel(-19, -8, 38, 34, 5, plate)


func _draw_house(color: Color, plate: Color) -> void:
	_panel(-29, -11, 58, 45, 5, INK)
	_panel(-27, -11, 54, 43, 4, color)
	_panel(-23, -10, 46, 38, 3, plate)
	_panel(14, -29, 10, 18, 2, INK)
	_panel(16, -27, 6, 15, 1, color)
	var roof := PackedVector2Array([Vector2(-34, -10), Vector2(0, -36), Vector2(34, -10),
			Vector2(30, -5), Vector2(-30, -5), Vector2(-34, -10)])
	draw_colored_polygon(roof, color)
	draw_polyline(roof, INK, 3, true)
	draw_polyline([Vector2(-27, -11), Vector2(0, -31), Vector2(27, -11)], Color.WHITE, 1.5, true)
	draw_circle(Vector2(0, -17), 6, INK, true, -1, true)
	draw_circle(Vector2(0, -17), 3.5, GOLD, true, -1, true)


func _draw_van() -> void:
	_panel(-30, -12, 60, 30, 5, Color("ad502d"))
	draw_colored_polygon([Vector2(5, -9), Vector2(18, -9), Vector2(29, 5), Vector2(5, 5)], Color("ff9d43"))
	draw_colored_polygon([Vector2(9, -6), Vector2(17, -6), Vector2(24, 3), Vector2(9, 3)], Color("91eff8"))
	_panel(-30, -19, 37, 33, 5, Color("ffbb5c"))
	_panel(-28, -17, 33, 6, 3, Color("ffdb91"))
	_panel(-23, -9, 23, 16, 2, Color("fff6db"))
	draw_polyline([Vector2(-22, -8), Vector2(-12, 0), Vector2(-1, -8)], Color("bd542b"), 2, true)
	_panel(22, 7, 8, 6, 2, Color("fff2a3"))
	_panel(-31, 7, 4, 6, 1, Color("ef5349"))
	for x in [-17, 17]:
		draw_circle(Vector2(x, 16), 8, INK, true, -1, true)
		draw_circle(Vector2(x, 16), 4, Color("adc9da"), true, -1, true)
