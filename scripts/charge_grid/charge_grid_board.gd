class_name ChargeGridBoard
extends GlassBoard

signal move_requested(source: int, target: int)
signal move_rejected
signal selection_changed

const MINT := Color("78f4d6")
const GOLD := Color("ffda83")
const INK := Color("10203a")
const ICE := Color("f4fbff")

var logic: ChargeGridLogic
var selected := -1
var target := -1
var showing_hint := false
var notice := ""
var _pressed := -1
var _last_cell := -1
var _dragged := false
var _bold := MenuStyle.bold()
var _arrival := -1
var _pulse := 0.0
var _tween: Tween


static func battery_color(first: bool) -> Color:
	return AppTheme.custom_color("text_primary", MINT) if first else AppTheme.custom_color("text_secondary", GOLD)


func setup(model: ChargeGridLogic) -> void:
	logic = model
	_setup_tiles(logic.width, logic.height, Color("14243e"))
	refresh()


func refresh(arrived := -1) -> void:
	clear_selection()
	if _tween:
		_tween.kill()
	_arrival = arrived
	_pulse = 0.0
	if arrived >= 0 and is_inside_tree():
		_tween = create_tween()
		_tween.tween_method(func(amount: float) -> void:
			_pulse = amount
			queue_redraw()
		, 1.0, 0.0, 0.23).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func clear_selection() -> void:
	_stop_tracking()
	_select(-1)


func show_hint() -> void:
	if logic.route.is_empty():
		return
	_stop_tracking()
	var step := logic.route[0]
	_select(step.x, step.y, true)


func _select(source: int, destination := -1, hint := false, message := "") -> void:
	selected = source
	target = destination
	showing_hint = hint
	notice = message
	queue_redraw()
	selection_changed.emit()


func cell_rect(cell: int) -> Rect2:
	var grid := grid_rect()
	var side := grid.size.x / logic.width
	return Rect2(grid.position + Vector2(cell % logic.width, cell / logic.width) * side, Vector2.ONE * side)


func _cell_at(pos: Vector2) -> int:
	var grid := grid_rect()
	if not grid.has_point(pos):
		return -1
	var local := (pos - grid.position) * logic.width / grid.size.x
	return int(local.y) * logic.width + int(local.x)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _pressed >= 0:
		clear_selection()
	elif what == NOTIFICATION_EXIT_TREE:
		_stop_tracking()


func _stop_tracking() -> void:
	if _pressed >= 0:
		_pressed = -1
		DragEffect.unsuppress()


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or logic.dead_end or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event.index != 0:
			return
	elif event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	elif not event is InputEventMouseMotion:
		return
	var cell := _cell_at(event.position)
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if event.canceled:
			clear_selection()
		elif event.pressed and _pressed < 0 and cell >= 0:
			_pressed = cell
			_last_cell = cell
			_dragged = false
			DragEffect.suppress()
		elif not event.pressed and _pressed >= 0:
			_finish(cell)
	elif _pressed >= 0 and cell != _last_cell:
		_last_cell = cell
		_dragged = true
		if logic.values[_pressed] > 0:
			_preview(_pressed, cell)
	else:
		return
	accept_event()


func _finish(cell: int) -> void:
	var source := _pressed
	_stop_tracking()
	if cell < 0 or (_dragged and cell == source):
		clear_selection()
	elif cell != source:
		if logic.values[source] > 0:
			_send(source, cell)
		else:
			clear_selection()
	elif showing_hint or selected == -1:
		_start_at(cell)
	elif selected == cell:
		clear_selection()
	elif logic.beside(selected, cell) or logic.values[cell] <= 0:
		_send(selected, cell)
	else:
		_start_at(cell)


func _start_at(cell: int) -> void:
	if logic.values[cell] > 0:
		_select(cell)
	elif logic.initial[cell] < 0:
		_select(-1, -1, false, "Battery %s needs %d more. Start on a number." % [
				"A" if cell == 0 else "B", -logic.values[cell]])
		move_rejected.emit()
	else:
		_select(-1, -1, false, "Start on a number. Dark squares cannot carry charge.")
		move_rejected.emit()


func _send(source: int, destination: int) -> void:
	if logic.can_move(source, destination):
		move_requested.emit(source, destination)
	else:
		_preview(source, destination)
		move_rejected.emit()


func _preview(source: int, destination: int) -> void:
	if logic.can_move(source, destination):
		_select(source, destination)
	elif logic.beside(source, destination) and logic.initial[destination] < 0:
		_select(source, -1, false, "Battery %s can only take %d more." % [
				"A" if destination == 0 else "B", -logic.values[destination]])
	else:
		_select(source, -1, false, "Follow one wire to a neighbor. You cannot jump a gap.")


func move_text() -> String:
	var direction := "right" if target > selected else "left"
	if absi(target - selected) == logic.width:
		direction = "down" if target > selected else "up"
	var amount := logic.values[selected]
	var other := logic.values[target]
	if other > 0:
		return "Move %d %s onto %d to make %d." % [amount, direction, other, amount + other]
	return "Send %d %s into battery %s. %d left to fill." % [
			amount, direction, "A" if target == 0 else "B", -other - amount]


func _draw() -> void:
	if not logic or grid_rect().size.x < 5:
		return
	var side := cell_rect(0).size.x
	for cell in logic.values.size():
		if logic.values[cell] == 0:
			continue
		for other: int in [cell + 1, cell + logic.width]:
			if logic.beside(cell, other) and logic.values[other] != 0:
				var start := cell_rect(cell).get_center()
				var end := cell_rect(other).get_center()
				draw_line(start, end, INK, side * 0.105, true)
				draw_line(start, end, Color("7b9fb7"), side * 0.058, true)
	for cell in logic.values.size():
		var inset := 0.102 - (_pulse * 0.063 if cell == _arrival else 0.0)
		_draw_node(cell, cell_rect(cell).grow(-side * inset))
	if target >= 0:
		_draw_arrow(cell_rect(selected).get_center(), cell_rect(target).get_center(), side)


func _draw_node(cell: int, rect: Rect2) -> void:
	var side := rect.size.x
	var center := rect.get_center()
	var radius := roundi(side * 0.22)
	var value := logic.values[cell]
	var port := logic.initial[cell] < 0
	if value == 0 and not port:
		if logic.initial[cell] != 0:
			draw_style_box(MenuStyle.panel(Color("0c192c"), radius, Color("385472")), rect)
		draw_circle(center, side * 0.05, Color("54718c"), true, -1, true)
		return
	var accent := AppTheme.get_color("timer_text").clamp() if AppTheme.is_neon else MINT
	var fill := Color("294668")
	var rim := Color("86acc9")
	var ink := ICE
	if port:
		var tone := battery_color(cell == 0)
		fill = tone if value else AppTheme.custom_color("button_bg", INK)
		rim = ICE if value else tone
		ink = INK if value else tone
		if value and AppTheme.palette.is_custom():
			ink = MenuStyle.on_accent(fill)
	elif cell == selected:
		fill = AppTheme.custom_color("button_bg", INK).lerp(accent, 0.23)
		rim = accent
		if AppTheme.palette.is_custom():
			ink = MenuStyle.on_accent(fill)
	var box := MenuStyle.panel(fill, radius, rim)
	box.shadow_color = Color("040a1dbb")
	box.shadow_offset = Vector2.DOWN * side * 0.055
	box.shadow_size = roundi(side * 0.055)
	draw_style_box(box, rect)
	draw_line(rect.position + Vector2(0.22, 0.05) * side, rect.position + Vector2(0.78, 0.05) * side,
			Color(ICE, 0.24), side * 0.03, true)
	if cell == selected or cell == target or (not showing_hint and logic.can_move(selected, cell)):
		var active := cell == selected or cell == target
		var outline := MenuStyle.panel(Color.TRANSPARENT, radius + 3, accent if cell == selected else ICE)
		outline.set_border_width_all(maxi(1, roundi(side * (0.052 if active else 0.022))))
		draw_style_box(outline, rect.grow(side * 0.075))
	var caption := str(value)
	var font_size := maxi(1, roundi(side * (0.39 if port else 0.48)))
	if port:
		caption = "A" if cell == 0 else "B"
		if mouse_filter == MOUSE_FILTER_IGNORE:
			# The replay viewer has no progress strip.
			var goal := -logic.initial[cell]
			draw_string(_bold, rect.position + Vector2.DOWN * side * 0.85, "%d/%d" % [goal + value, goal],
					HORIZONTAL_ALIGNMENT_CENTER, side, maxi(1, roundi(side * 0.21)), ink)
			center.y -= side * 0.13
		_draw_symbol(center - Vector2.RIGHT * side * 0.17, side, ink, value == 0)
		center.x += side * 0.15
	else:
		draw_circle(rect.position + Vector2(0.85, 0.15) * side, side * 0.028, rim, true, -1, true)
	center.y += (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5
	draw_string(_bold, center - Vector2.RIGHT * side * 0.5, caption, HORIZONTAL_ALIGNMENT_CENTER, side, font_size, ink)


func _draw_symbol(center: Vector2, side: float, ink: Color, full: bool) -> void:
	if full:
		draw_polyline([center + Vector2(-0.13, 0) * side, center + Vector2(-0.04, 0.1) * side,
				center + Vector2(0.12, -0.11) * side], ink, side * 0.055, true)
	else:
		draw_set_transform(center, 0.0, Vector2.ONE * side)
		draw_colored_polygon([Vector2(0.055, -0.22), Vector2(-0.15, 0.035), Vector2(-0.035, 0.035),
				Vector2(-0.06, 0.22), Vector2(0.14, -0.045), Vector2(0.025, -0.045)], ink)
		draw_set_transform(Vector2.ZERO)


func _draw_arrow(start: Vector2, end: Vector2, side: float) -> void:
	var center := (start + end) * 0.5
	var axis := (end - start).normalized() * side * 0.08
	draw_circle(center, side * 0.137, INK, true, -1, true)
	draw_circle(center, side * 0.121, ICE, true, -1, true)
	draw_line(center - axis, center + axis * 0.7, INK, side * 0.028, true)
	var wing := axis.orthogonal() * 0.75
	draw_polyline([center + wing, center + axis * 0.75, center - wing], INK, side * 0.028, true)
