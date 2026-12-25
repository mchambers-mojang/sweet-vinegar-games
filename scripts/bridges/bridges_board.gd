class_name BridgesBoard
extends DeductionBoard

const INK := Color("101734")
const MINT := Color("6af4d5")
const GOLD := Color("ffcf80")
const MISS := Vector2i(-1, -1)

var logic: BridgesLogic
var _bold := MenuStyle.bold()
var _selected := -1
var _pressed := MISS
var _hover := MISS
var _pointer := Vector2.ZERO


func _ready() -> void:
	super._ready()
	mouse_exited.connect(_set_hover.bind(MISS))


func setup(model: DeductionPuzzle) -> void:
	logic = model as BridgesLogic
	if logic:
		_setup_tiles(1, 1, Color("105471"))
	else:
		_tray.hide()
	super.setup(model)


func refresh(highlight_index := -1, hint_reason := "") -> void:
	_stop_tracking()
	_hover = MISS
	_selected = -1
	var reason := hint_reason
	if logic and highlight_index >= 0 and highlight_index < logic.values.size() and reason.is_empty():
		var count := logic.values[highlight_index]
		reason = ["Hint: leave this route empty.", "Hint: one bridge here.", "Hint: two bridges here."][count]
	super.refresh(highlight_index, reason)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_EXIT_TREE:
		_stop_tracking()


func _stop_tracking() -> void:
	if _pressed.x >= 0:
		DragEffect.unsuppress()
	_pressed = MISS
	queue_redraw()


func _set_hover(hit: Vector2i) -> void:
	if _hover != hit:
		_hover = hit
		queue_redraw()


func _center(island: int, grid: Rect2) -> Vector2:
	var gap := grid.size.x / (logic.side + 0.8)
	return grid.position + (Vector2(logic.points[island]) + Vector2.ONE * 0.9) * gap


# An island hit has x set, a route hit has y set. At an intersection,
# prefer a built bridge so it can always be removed.
func _hit(pos: Vector2) -> Vector2i:
	var grid := grid_rect()
	if not grid.has_point(pos):
		return MISS
	var gap := grid.size.x / (logic.side + 0.8)
	for i in logic.points.size():
		if pos.distance_to(_center(i, grid)) < gap * 0.52:
			return Vector2i(i, -1)
	var best := -1
	var distance := gap * 0.42
	for i in logic.routes.size():
		var pair := logic.routes[i]
		var a := _center(pair.x, grid)
		var b := _center(pair.y, grid)
		var d := pos.distance_to(Geometry2D.get_closest_point_to_segment(pos, a, b))
		if d < distance or (is_equal_approx(d, distance) and logic.values[i] > 0):
			best = i
			distance = d
	return Vector2i(-1, best)


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventKey:
		_selected = -1
		handle_link_key(event, _cycle)
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event.index != 0:
			return
	elif event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	elif not event is InputEventMouseMotion:
		return
	var hit := _hit(event.position)
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if event.canceled:
			_stop_tracking()
		elif event.pressed:
			_pressed = hit
			_pointer = event.position
			if _pressed.x >= 0:
				DragEffect.suppress()
			queue_redraw()
		else:
			var start := _pressed
			_stop_tracking()
			if start.x >= 0 and hit.x >= 0:
				if start.x != hit.x:
					_selected = start.x
				_island(hit.x)
			elif hit.y >= 0 and start == hit:
				_cycle(hit.y)
	elif _pressed.x >= 0:
		_pointer = event.position
		queue_redraw()
	elif event is InputEventMouseMotion:
		_set_hover(hit)
	accept_event()


func _island(index: int) -> void:
	highlight = -1
	if _selected == index:
		_selected = -1
		set_notice("")
	elif _selected < 0:
		_selected = index
		set_notice("Choose a neighbor. This island has %d of %d bridges." % [
				logic.count_at(index), logic.needs[index]])
	else:
		var pair := Vector2i(mini(_selected, index), maxi(_selected, index))
		var route := logic.routes.find(pair)
		if route < 0:
			set_notice("Choose the next island in the same row or column.")
		else:
			_cycle(route)


func _cycle(index: int) -> void:
	var count := logic.values[index]
	if logic.can_set(index, count + 1):
		move_requested.emit(index, count + 1)
	elif count > 0:
		move_requested.emit(index, 0)
	elif logic.blocked(index):
		set_notice("Bridges can’t cross. Remove the other route first.", "text_error")
	else:
		set_notice("An island is full. Tap an existing bridge to change it.", "text_error")


func _draw() -> void:
	if not logic:
		return
	var grid := grid_rect()
	var unit := grid.size.x / 480.0
	if unit < 0.05:
		return
	var gap := grid.size.x / (logic.side + 0.8)
	var radius := gap * (0.4 if logic.side <= 7 else 0.44)
	var route_unit := minf(unit, gap / 56.0)
	var accent := AppTheme.custom_color("text_secondary", GOLD)
	_draw_waves(grid, unit)
	for i in logic.routes.size():
		if logic.values[i] == 0:
			_draw_route(i, grid, route_unit)
	for i in logic.routes.size():
		if logic.values[i] > 0:
			_draw_route(i, grid, route_unit)
	if has_focus(true) and not logic.is_completed:
		var pair := logic.routes[keyboard_link]
		draw_dashed_line(_center(pair.x, grid), _center(pair.y, grid), accent, 5 * route_unit, 10 * route_unit)
	if _pressed.x >= 0:
		var start := _center(_pressed.x, grid)
		var end := _pointer.clamp(grid.position, grid.end)
		if start.distance_to(end) > radius:
			draw_dashed_line(start, end, accent, 5 * route_unit, 9 * route_unit)
	for i in logic.points.size():
		_draw_island(i, _center(i, grid), radius)


func _draw_waves(grid: Rect2, unit: float) -> void:
	for i in 58:
		var start := grid.position + Vector2(32 + (i * 137) % 396, 26 + (i * 61) % 428) * unit
		var wave := PackedVector2Array([start, start + Vector2(5, -2) * unit,
				start + Vector2(15, 2) * unit, start + Vector2(20, 0) * unit])
		draw_polyline(wave, Color("79dadd33"), (1.0 + i % 2) * unit, true)


func _draw_route(index: int, grid: Rect2, unit: float) -> void:
	var pair := logic.routes[index]
	var a := _center(pair.x, grid)
	var b := _center(pair.y, grid)
	var count := logic.values[index]
	var hinted := index == highlight
	var lit := pair.x == _selected or pair.y == _selected or index == _hover.y
	var accent := AppTheme.custom_color("text_secondary", GOLD)
	if count == 0:
		var guide := AppTheme.custom_color("text_primary", MINT if lit else Color("83d7df99"))
		draw_dashed_line(a, b, accent if hinted else guide, (5 if hinted or lit else 3) * unit, 6 * unit)
		if hinted:
			var center := (a + b) * 0.5
			draw_circle(center, 13 * unit, INK, true, -1, true)
			_draw_mark(center, 44 * unit, accent)
		return
	var normal := a.direction_to(b).orthogonal() * unit
	var deck := Color.WHITE if lit else Color("a0fff1")
	for k in count:
		var offset := normal * (k - (count - 1) * 0.5) * 15
		var start := a + offset
		var end := b + offset
		draw_line(start, end, INK, 13 * unit, true)
		draw_line(start, end, accent if hinted else deck, 9 * unit, true)
		draw_dashed_line(start, end, Color("1b4d6370"), 7 * unit, 4 * unit)


func _draw_island(index: int, center: Vector2, radius: float) -> void:
	var full := logic.count_at(index) == logic.needs[index]
	var selected := index == _selected or index == _pressed.x
	var hinted := highlight >= 0 and logic.incident[index].has(highlight)
	var accent := AppTheme.custom_color("text_secondary", GOLD)
	var face := MINT if full else Color("e0f7f5")
	if index == _hover.x:
		face = Color.WHITE
	var shadow := center + Vector2.DOWN * radius * 0.14
	draw_circle(shadow, radius * 1.22, Color("02132a66"), true, -1, true)
	draw_circle(shadow, radius * 1.22, Color("a4f3fe48"), false, radius * 0.06, true)
	draw_circle(shadow, radius * 1.06, Color("247e89"), true, -1, true)
	draw_circle(center, radius * 1.06, MINT if full else Color("87d7e4"), true, -1, true)
	draw_circle(center, radius * 0.97, GOLD if selected else face, true, -1, true)
	if selected or hinted:
		draw_circle(center, radius * 1.24, accent, false, radius * 0.11, true)
	var font_size := maxi(1, roundi(radius * 1.12))
	var baseline := (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5
	draw_string(_bold, center + Vector2(-radius, baseline), str(logic.needs[index]),
			HORIZONTAL_ALIGNMENT_CENTER, radius * 2, font_size, INK)
	if full:
		var badge := center + Vector2(0.74, 0.76) * radius
		draw_circle(badge, radius * 0.38, INK, true, -1, true)
		var check := PackedVector2Array([badge - Vector2(0.18, 0) * radius,
				badge + Vector2(-0.04, 0.13) * radius, badge + Vector2(0.18, -0.13) * radius])
		draw_polyline(check, MINT, radius * 0.1, true)
