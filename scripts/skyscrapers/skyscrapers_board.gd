class_name SkyscrapersBoard
extends DeductionBoard

signal note_requested(index: int, mask: int)

const INK := Color("101734")
const GOLD := Color("ffcf80")
const ERROR := Color("ff899f")
const PALETTE: Array[Color] = [
	Color.WHITE, Color("91e2fb"), Color("69ebc4"), Color("f8d585"),
	Color("ff9b9c"), Color("c6a2ff"), Color("b8f285"),
]
const DIRECTIONS := [Vector2.DOWN, Vector2.LEFT, Vector2.UP, Vector2.RIGHT]

var notes_mode := false
var _city: SkyscrapersLogic
var _selected := -1
var _bold := MenuStyle.bold()


func set_notes_mode(enabled: bool) -> void:
	if notes_mode == enabled:
		return
	notes_mode = enabled
	queue_redraw()


func setup(model: DeductionPuzzle) -> void:
	_city = model as SkyscrapersLogic
	_selected = -1
	_tray.visible = _city != null
	if _city:
		_setup_tiles(1, 1, Color("302040"))
		if mouse_filter != MOUSE_FILTER_IGNORE:
			_selected = _city.values.find(0)
	super.setup(model)
	if focus_mode == FOCUS_ALL and is_visible_in_tree():
		grab_focus()


func refresh(highlight_index := -1, hint_reason := "") -> void:
	if _city and highlight_index >= 0 and highlight_index < _city.values.size():
		_selected = highlight_index
	var reason := hint_reason
	if _city and highlight_index >= 0 and highlight_index < _city.values.size() and reason.is_empty():
		reason = "Hint: height %d goes in the outlined square." % _city.values[highlight_index]
	super.refresh(highlight_index, reason)


func _city_rect() -> Rect2:
	var grid := grid_rect()
	if mouse_filter == MOUSE_FILTER_IGNORE:
		return grid.grow(-grid.size.x * 0.095)
	return Rect2(grid.position + grid.size * Vector2(0.15, 0.085), grid.size * 0.7)


func _keys_rect() -> Rect2:
	var grid := grid_rect()
	return Rect2(grid.position + grid.size * Vector2(0.05, 0.875), grid.size * Vector2(0.9, 0.115))


func _gui_input(event: InputEvent) -> void:
	if not _city or _city.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or not is_visible_in_tree() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventKey:
		if not has_focus() or not event.pressed or event.echo or event.alt_pressed \
				or event.ctrl_pressed or event.meta_pressed:
			return
		if event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			var step := -1 if event.keycode in [KEY_LEFT, KEY_UP] else 1
			if event.keycode in [KEY_UP, KEY_DOWN]:
				step *= _city.n
			if _selected < 0:
				_selected = _city.initial.find(0)
			else:
				_selected = posmod(_selected + step, _city.values.size())
				while _city.initial[_selected] != 0:
					_selected = posmod(_selected + step, _city.values.size())
			refresh()
		elif event.keycode >= KEY_0 and event.keycode <= KEY_0 + _city.n:
			_enter(event.keycode - KEY_0)
		elif event.keycode >= KEY_KP_0 and event.keycode <= KEY_KP_0 + _city.n:
			_enter(event.keycode - KEY_KP_0)
		elif event.keycode in [KEY_BACKSPACE, KEY_DELETE]:
			_enter(0)
		else:
			return
		accept_event()
		return
	if event is InputEventScreenTouch:
		if not event.pressed or event.index != 0:
			return
	elif event is InputEventMouseButton:
		if not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
			return
	else:
		return
	var city := _city_rect()
	var keys := _keys_rect()
	if city.has_point(event.position):
		var pos: Vector2 = (event.position - city.position) * _city.n / city.size.x
		var index := int(pos.y) * _city.n + int(pos.x)
		highlight = -1
		if _city.initial[index] != 0:
			_selected = -1
			set_notice("That tower is locked. Choose another square.", "text_error")
		else:
			_selected = index
			set_notice("")
	elif keys.has_point(event.position):
		var key := int((event.position.x - keys.position.x) * (_city.n + 1) / keys.size.x)
		_enter((key + 1) % (_city.n + 1))
	else:
		return
	grab_focus()
	accept_event()


func _enter(height: int) -> void:
	if _selected < 0:
		set_notice("Choose a square first.")
		return
	if notes_mode:
		if height == 0:
			if _city.can_clear_notes(_selected):
				note_requested.emit(_selected, 0)
			elif _city.can_set(_selected, 0):
				move_requested.emit(_selected, 0)
		elif _city.values[_selected] != 0:
			set_notice("Clear this tower before adding notes.", "text_error")
		elif _city.can_toggle_note(_selected, height):
			note_requested.emit(_selected, _city.notes[_selected] ^ (1 << (height - 1)))
		return
	if height == 0 and _city.values[_selected] == 0 and _city.can_clear_notes(_selected):
		note_requested.emit(_selected, 0)
	elif _city.can_set(_selected, height):
		move_requested.emit(_selected, height)


func _draw() -> void:
	if not _city or grid_rect().size.x < 10.0:
		return
	var city := _city_rect()
	var side := city.size.x / _city.n
	for i in _city.clues.size():
		if _city.clues[i]:
			_draw_clue(i, city, side)
	for i in _city.values.size():
		var origin := city.position + Vector2(i % _city.n, i / _city.n) * side
		_draw_cell(i, Rect2(origin, Vector2.ONE * side))
	if mouse_filter != MOUSE_FILTER_IGNORE:
		_draw_keys()


func _draw_clue(index: int, city: Rect2, side: float) -> void:
	var first: int = _city.lines[index][0]
	var direction: Vector2 = DIRECTIONS[index / _city.n]
	var center := city.position + Vector2(first % _city.n + 0.5, first / _city.n + 0.5) * side
	var unit := grid_rect().size.x * (0.05 if _city.n <= 5 else 0.044)
	center -= direction * (side * 0.5 + unit * 1.05)
	var state := _city.sight(index)
	var color := AppTheme.custom_color("text_primary", GOLD)
	if state == SkyscrapersLogic.Sight.CONFLICT:
		color = AppTheme.custom_color("text_error", ERROR)
		draw_circle(center, unit * 0.59, color, false, unit * 0.09, true)
	elif state == SkyscrapersLogic.Sight.MET:
		color = AppTheme.custom_color("text_secondary", Color("6af4d5"))
		var tick := center + (Vector2.LEFT if direction == Vector2.RIGHT else Vector2.RIGHT) * unit * 0.66
		draw_polyline([tick + Vector2(-0.16, 0) * unit, tick + Vector2(-0.04, 0.13) * unit,
				tick + Vector2(0.19, -0.17) * unit], color, unit * 0.1, true)
	_label(center, _city.clues[index], unit, color)
	var base := center + direction * unit * 0.7
	var wing := direction.orthogonal() * unit * 0.21
	draw_colored_polygon([base - wing, base + wing, base + direction * unit * 0.24], color)


func _draw_cell(index: int, rect: Rect2) -> void:
	var side := rect.size.x
	var center := rect.get_center()
	var active := index == _selected and mouse_filter != MOUSE_FILTER_IGNORE and not _city.is_completed
	var repeated := _city.is_repeated(index)
	var rim := Color("ffffff30")
	var fill := Color("161b39")
	var error_color := AppTheme.custom_color("text_error", ERROR)
	if active:
		rim = AppTheme.get_color("button_text").clamp() if AppTheme.is_neon else Color("fff1c7")
		fill = fill.lerp(rim, 0.24)
	if index == highlight:
		rim = AppTheme.get_color("timer_text").clamp() if AppTheme.is_neon else GOLD
		fill = fill.lerp(rim, 0.32)
	if repeated:
		rim = error_color
	var box := MenuStyle.panel(fill, roundi(side * 0.13), rim)
	if active or repeated or index == highlight:
		box.set_border_width_all(maxi(1, roundi(side * 0.045)))
	draw_style_box(box, rect.grow(-side * 0.03))
	var height := _city.values[index]
	if height == 0:
		var mask := _city.notes[index] if index < _city.notes.size() else 0
		if mask == 0:
			draw_circle(center, side * 0.044, GOLD if active else Color("777da2"), true, -1, true)
		else:
			_draw_notes(rect, mask, fill)
		return
	var h := side * (0.4 + 0.4 * height / _city.n)
	var tower := Rect2(rect.position + Vector2(0.22, 0.89) * side - Vector2.DOWN * h, Vector2(side * 0.56, h))
	var tone := error_color if repeated else PALETTE[height]
	draw_style_box(MenuStyle.panel(tone, roundi(side * 0.065)), tower)
	draw_style_box(MenuStyle.panel(Color("ffffff66"), roundi(side * 0.045)),
			Rect2(tower.position, Vector2(tower.size.x, side * 0.08)))
	var digit_ink := Color.WHITE if ThemePalette.is_dark_color(tone) else INK
	_label(tower.get_center(), height, side * 0.38, digit_ink)
	if _city.initial[index]:
		var lock := rect.position + Vector2(0.16, 0.235) * side
		draw_arc(lock - Vector2.DOWN * side * 0.06, side * 0.054, PI, TAU, 12, Color.WHITE, side * 0.03, true)
		draw_rect(Rect2(lock - Vector2(0.085, 0.065) * side, Vector2(0.17, 0.13) * side), Color.WHITE)
	if repeated:
		var badge := rect.position + Vector2(0.82, 0.18) * side
		draw_circle(badge, side * 0.12, error_color, true, -1, true)
		_label(badge, "!", side * 0.205, Color.WHITE if ThemePalette.is_dark_color(error_color) else INK)


func _draw_notes(rect: Rect2, mask: int, fill: Color) -> void:
	var cols := 2 if _city.n <= 4 else 3
	var rows := 2
	var inner := rect.grow(-rect.size.x * 0.11)
	var cell_w := inner.size.x / cols
	var cell_h := inner.size.y / rows
	var note_color := AppTheme.custom_color("text_secondary", Color("dce8ff"))
	if ThemePalette.contrast_ratio(note_color, fill) < 4.5:
		note_color = Color.WHITE if ThemePalette.is_dark_color(fill) else INK
	var px := maxi(1, roundi(minf(cell_w, cell_h) * 0.82))
	var ascent := (_bold.get_ascent(px) - _bold.get_descent(px)) * 0.5
	for h in range(1, _city.n + 1):
		if (mask & (1 << (h - 1))) == 0:
			continue
		var slot := h - 1
		var gx := slot % cols
		var gy := slot / cols
		var pos := inner.position + Vector2((gx + 0.5) * cell_w, (gy + 0.5) * cell_h)
		draw_string(_bold, Vector2(pos.x - cell_w * 0.5, pos.y + ascent), str(h),
				HORIZONTAL_ALIGNMENT_CENTER, cell_w, px, note_color)


func _draw_keys() -> void:
	var keys := _keys_rect()
	var width := keys.size.x / (_city.n + 1)
	var h := keys.size.y
	var note_accent := AppTheme.custom_color("text_secondary", GOLD)
	for i in _city.n + 1:
		var key := Rect2(keys.position + Vector2.RIGHT * width * i, Vector2(width, h))
		var center := key.get_center()
		var noted := notes_mode and i < _city.n and _selected >= 0 \
				and _city.values[_selected] == 0 and _city.has_note(_selected, i + 1)
		var fill := Color("37324e")
		var border := Color("ffffff42")
		if notes_mode:
			border = note_accent if noted else Color(note_accent, 0.55)
			if noted:
				fill = fill.lerp(note_accent, 0.24)
		var box := MenuStyle.panel(fill, roundi(h * 0.2), border)
		if noted:
			box.set_border_width_all(2)
		draw_style_box(box, key.grow(-h * 0.05))
		if i < _city.n:
			var digit_color := PALETTE[i + 1]
			if notes_mode:
				digit_color = note_accent if noted else Color("dce8ff")
				if ThemePalette.contrast_ratio(digit_color, fill) < 4.5:
					digit_color = Color.WHITE if ThemePalette.is_dark_color(fill) else INK
			_label(center, i + 1, h * (0.44 if notes_mode else 0.52), digit_color)
		else:
			draw_set_transform(center, 0.0, Vector2.ONE * h)
			draw_polyline([Vector2(-0.26, 0.05), Vector2(0.04, -0.25), Vector2(0.26, -0.03),
					Vector2(0.06, 0.17), Vector2(-0.14, 0.17), Vector2(-0.26, 0.05)],
					Color.WHITE, 0.05, true)
			draw_polyline([Vector2(-0.16, -0.05), Vector2(0.06, 0.17), Vector2(0.29, 0.17)],
					Color.WHITE, 0.05, true)
			draw_set_transform(Vector2.ZERO)


func _label(center: Vector2, text: Variant, height: float, color: Color) -> void:
	var px := maxi(1, roundi(height))
	center.y += (_bold.get_ascent(px) - _bold.get_descent(px)) * 0.5
	draw_string(_bold, center - Vector2.RIGHT * px, str(text), HORIZONTAL_ALIGNMENT_CENTER, 2 * px, px, color)
