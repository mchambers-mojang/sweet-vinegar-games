class_name SkyscrapersBoard
extends DeductionBoard

signal note_requested(index: int, mask: int)
signal sightline_changed

const INK := Color("101734")
const GOLD := Color("ffcf80")
const ERROR := Color("ff899f")
const PALETTE: Array[Color] = [
	Color.WHITE, Color("91e2fb"), Color("69ebc4"), Color("f8d585"),
	Color("ff9b9c"), Color("c6a2ff"), Color("b8f285"),
]
const DIRECTIONS := [Vector2.DOWN, Vector2.LEFT, Vector2.UP, Vector2.RIGHT]
const SIDE_KEYS := [KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_LEFT]

var notes_mode := false
var sightline_text := ""
var _view_clue := -1
var _sweep := BoardMotion.new(self)
var _view_key := KEY_NONE
var _view_touch := false
var _view_states: Array[SkyscrapersLogic.Visibility] = []
var _city: SkyscrapersLogic
var _selected := -1
var _bold := MenuStyle.bold()
var _last_values: Array[int] = []
var _rise_progress: Dictionary = {}
var _rise_tweens: Dictionary = {}


func _ready() -> void:
	super._ready()
	hidden.connect(_clear_sightline)
	focus_exited.connect(_clear_sightline)


func _notification(what: int) -> void:
	if _lost_input_focus(what):
		_clear_sightline()
	if what == NOTIFICATION_EXIT_TREE:
		_clear_rise_tweens()


func set_notes_mode(enabled: bool) -> void:
	if notes_mode == enabled:
		return
	notes_mode = enabled
	queue_redraw()


func setup(model: DeductionPuzzle) -> void:
	_clear_rise_tweens()
	_city = model as SkyscrapersLogic
	_selected = -1
	_tray.visible = _city != null
	if _city:
		_setup_tiles(1, 1, Color("302040"))
		_last_values = _city.values.duplicate()
		if mouse_filter != MOUSE_FILTER_IGNORE:
			_selected = _city.values.find(0)
	else:
		_last_values.clear()
	super.setup(model)
	if focus_mode == FOCUS_ALL and is_visible_in_tree():
		grab_focus()


func refresh(highlight_index := -1, hint_reason := "") -> void:
	_clear_sightline()
	if _city:
		_sync_rise_animations()
		if highlight_index >= 0 and highlight_index < _city.values.size():
			_selected = highlight_index
	var reason := hint_reason
	if _city and highlight_index >= 0 and highlight_index < _city.values.size() and reason.is_empty():
		reason = "Hint: height %d goes in the outlined square." % _city.values[highlight_index]
	super.refresh(highlight_index, reason)


func _clear_rise_tweens() -> void:
	for tween: Tween in _rise_tweens.values():
		if is_instance_valid(tween):
			tween.kill()
	_rise_tweens.clear()
	_rise_progress.clear()


func _stop_rise_tween(index: int) -> void:
	if _rise_tweens.has(index):
		var tween: Tween = _rise_tweens[index]
		if is_instance_valid(tween):
			tween.kill()
		_rise_tweens.erase(index)
	_rise_progress.erase(index)


func _sync_rise_animations() -> void:
	if not _city:
		_clear_rise_tweens()
		_last_values.clear()
		return
	if _last_values.size() != _city.values.size():
		_clear_rise_tweens()
		_last_values = _city.values.duplicate()
		return
	var animate := mouse_filter != MOUSE_FILTER_IGNORE and is_inside_tree() \
			and not PlatformSettings.reduce_motion
	for i in _city.values.size():
		var now_val := _city.values[i]
		if now_val == _last_values[i]:
			continue
		_stop_rise_tween(i)
		if now_val > 0 and animate:
			_rise_progress[i] = 0.22
			var tween := create_tween()
			tween.set_trans(Tween.TRANS_CUBIC)
			tween.set_ease(Tween.EASE_OUT)
			tween.tween_method(_set_rise_progress.bind(i), 0.22, 1.0, 0.18)
			tween.tween_callback(_finish_rise_tween.bind(i))
			_rise_tweens[i] = tween
	_last_values = _city.values.duplicate()


func _set_rise_progress(value: float, index: int) -> void:
	_rise_progress[index] = value
	queue_redraw()


func _finish_rise_tween(index: int) -> void:
	_rise_tweens.erase(index)
	_rise_progress.erase(index)
	queue_redraw()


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
		if not event.pressed and _view_key != KEY_NONE and event.keycode in [_view_key, KEY_SHIFT]:
			_clear_sightline()
			accept_event()
			return
		if not has_focus() or not event.pressed or event.echo or event.alt_pressed \
				or event.ctrl_pressed or event.meta_pressed:
			return
		if event.shift_pressed and event.keycode in SIDE_KEYS:
			if _selected >= 0:
				var side := SIDE_KEYS.find(event.keycode)
				var line := _selected % _city.n if side % 2 == 0 else _selected / _city.n
				_show_sightline(side * _city.n + line, event.keycode)
		elif event.keycode in SIDE_KEYS:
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
		if event.index != 0:
			return
	elif event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	else:
		return
	var touch := event is InputEventScreenTouch
	if not event.pressed or event.canceled:
		if _view_clue >= 0 and _view_key == KEY_NONE and _view_touch == touch:
			_clear_sightline()
			accept_event()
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
		var clue := _clue_at(event.position)
		if clue < 0:
			return
		_show_sightline(clue, KEY_NONE, touch)
	grab_focus()
	accept_event()


func _show_sightline(index: int, key := KEY_NONE, touch := false) -> void:
	if not _city.clues[index]:
		return
	_view_clue = index
	_view_key = key
	_view_touch = touch
	_view_states = _city.sightline(index)
	_sweep.play(0.30)
	var seen := PackedStringArray()
	var blocked := PackedStringArray()
	for i in _city.n:
		var height := _city.values[_city.lines[index][i]]
		if _view_states[i] == SkyscrapersLogic.Visibility.VISIBLE:
			seen.append(str(height))
		elif _view_states[i] == SkyscrapersLogic.Visibility.BLOCKED:
			blocked.append(str(height))
	var side := index / _city.n
	sightline_text = "%s %d from the %s%s\n+ Visible: %s    - Blocked: %s" % [
		"Column" if side % 2 == 0 else "Row", index % _city.n + 1,
		["top", "right", "bottom", "left"][side],
		" (confirmed only)" if SkyscrapersLogic.Visibility.UNKNOWN in _view_states else "",
		", ".join(seen) if not seen.is_empty() else "none",
		", ".join(blocked) if not blocked.is_empty() else "none"]
	queue_redraw()
	sightline_changed.emit()


func _clear_sightline() -> void:
	if _view_clue < 0:
		return
	_view_clue = -1
	_sweep.clear()
	_view_key = KEY_NONE
	_view_states.clear()
	sightline_text = ""
	queue_redraw()
	sightline_changed.emit()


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
	if _view_clue >= 0:
		_draw_sightline(city, side)
	if mouse_filter != MOUSE_FILTER_IGNORE:
		_draw_keys()


func _clue_unit() -> float:
	return grid_rect().size.x * (0.05 if _city.n <= 5 else 0.044)


func _clue_center(index: int, city: Rect2, side: float) -> Vector2:
	var first: int = _city.lines[index][0]
	var direction: Vector2 = DIRECTIONS[index / _city.n]
	var center := city.position + Vector2(first % _city.n + 0.5, first / _city.n + 0.5) * side
	return center - direction * (side * 0.5 + _clue_unit() * 1.05)


func _clue_at(point: Vector2) -> int:
	var city := _city_rect()
	var side := city.size.x / _city.n
	var radius := minf(side * 0.5, _clue_unit() * 1.15)
	for i in _city.clues.size():
		if _city.clues[i]:
			var delta := (_clue_center(i, city, side) - point).abs()
			if maxf(delta.x, delta.y) < radius:
				return i
	return -1


func _draw_sightline(city: Rect2, side: float) -> void:
	var direction: Vector2 = DIRECTIONS[_view_clue / _city.n]
	var start := _clue_center(_view_clue, city, side)
	var first := start + direction * (side * 0.5 + _clue_unit() * 1.05)
	var last := first + direction * (city.size.x - side)
	var lane := Rect2(first, Vector2.ZERO).expand(last).grow(side * 0.5)
	var accent := AppTheme.custom_color("text_secondary", Color("6af4d5"))
	var border := MenuStyle.panel(Color.TRANSPARENT, roundi(side * 0.12), accent)
	border.set_border_width_all(maxi(2, roundi(side * 0.05)))
	draw_style_box(border, lane)
	var t := _sweep.progress()
	if t < 1.0:
		var beam := start.lerp(last + direction * side * 0.5, t)
		var wing := direction.orthogonal() * side * 0.43
		draw_line(beam - wing, beam + wing, Color(accent, 0.42), side * 0.085, true)
		draw_line(beam - wing, beam + wing, accent, side * 0.025, true)
	var unit := _clue_unit()
	# Bracket the clue outside the existing check or conflict circle.
	var offset := direction.orthogonal() * unit
	var half_bar := direction * unit * 0.48
	for end in [start - offset, start + offset]:
		draw_line(end - half_bar, end + half_bar, accent, maxf(2.0, unit * 0.13), true)
	for i in _city.n:
		if _view_states[i] == SkyscrapersLogic.Visibility.UNKNOWN:
			continue
		var visible_tower := _view_states[i] == SkyscrapersLogic.Visibility.VISIBLE
		var center := first + direction * side * i + Vector2(0.31, 0.31) * side
		var fill := Color.WHITE if visible_tower else INK
		var ink := INK if visible_tower else Color.WHITE
		var radius := side * 0.155
		var width := maxf(1.6, side * 0.043)
		draw_circle(center, radius, fill, true, -1, true)
		draw_circle(center, radius, ink, false, maxf(1.0, width * 0.65), true)
		var bar := Vector2.RIGHT * radius * 0.60
		draw_line(center - bar, center + bar, ink, width, true)
		if visible_tower:
			draw_line(center - bar.orthogonal(), center + bar.orthogonal(), ink, width, true)


func _draw_clue(index: int, city: Rect2, side: float) -> void:
	var center := _clue_center(index, city, side)
	var direction: Vector2 = DIRECTIONS[index / _city.n]
	var unit := _clue_unit()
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


func _is_light_tray() -> bool:
	return AppTheme.palette.is_custom() and not AppTheme.is_dark


func _cell_base_colors() -> Dictionary:
	if _is_light_tray():
		var paper := AppTheme.get_color("cell_background").clamp()
		return {
			"fill": paper.darkened(0.08),
			"rim": paper.darkened(0.32),
			"dot": paper.darkened(0.46),
			"shadow": Color(0.06, 0.10, 0.22, 0.28),
			"inset": Color(0.08, 0.12, 0.24, 0.09),
		}
	var base_fill := Color("161b39")
	if AppTheme.palette.is_custom():
		base_fill = AppTheme.get_color("cell_background").clamp().lerp(Color("161b39"), 0.35)
	return {
		"fill": base_fill,
		"rim": Color("ffffff30"),
		"dot": Color("777da2"),
		"shadow": Color(0.02, 0.02, 0.08, 0.56),
		"inset": Color("ffffff12"),
	}


func _best_ink(surface: Color) -> Color:
	return Color.WHITE if ThemePalette.contrast_ratio(Color.WHITE, surface) \
			>= ThemePalette.contrast_ratio(INK, surface) else INK


func _ensure_readable_surface(surface: Color, min_ratio := 5.8) -> Dictionary:
	var col := surface.clamp()
	var ink := _best_ink(col)
	if ThemePalette.contrast_ratio(ink, col) >= min_ratio:
		return {"fill": col, "ink": ink}
	var target := Color.BLACK if ink == Color.WHITE else Color.WHITE
	for step in range(1, 10):
		var candidate := col.lerp(target, step * 0.075)
		if ThemePalette.contrast_ratio(ink, candidate) >= min_ratio:
			return {"fill": candidate, "ink": ink}
	return {"fill": col.lerp(target, 0.72), "ink": ink}


func _tower_geometry(rect: Rect2, height: int, n: int, progress := 1.0) -> Dictionary:
	var side := rect.size.x
	var plot := rect.grow(-side * 0.03)
	var safe := rect.grow(-side * 0.075)
	var denom := float(maxi(1, n - 1))
	var norm := clampf(float(height - 1) / denom, 0.0, 1.0)
	var p := clampf(progress, 0.0, 1.0)

	var tower_w := side * 0.62
	var tower_x := rect.position.x + side * 0.145
	var base_bottom := rect.position.y + side * 0.895
	var roof_h := side * 0.43

	var max_facade_h := side * lerpf(0.085, 0.37, norm)
	var facade_h := max_facade_h * p
	var roof_top := maxf(safe.position.y, base_bottom - facade_h - roof_h)
	facade_h = maxf(0.0, base_bottom - roof_h - roof_top)

	var roof_rect := Rect2(Vector2(tower_x, roof_top), Vector2(tower_w, roof_h))
	var facade_rect := Rect2(Vector2(tower_x, roof_rect.end.y), Vector2(tower_w, facade_h))

	var shadow_dx := side * lerpf(0.035, 0.135, norm) * p
	var shadow_dy := side * lerpf(0.012, 0.025, norm) * p
	var shadow_right := minf(safe.end.x, roof_rect.end.x + shadow_dx)
	var shadow_bottom := minf(safe.end.y, base_bottom + shadow_dy)
	var shadow_top := clampf(roof_top + side * lerpf(0.24, 0.08, norm), safe.position.y, base_bottom - side * 0.12)
	var shadow_top_right_y := minf(shadow_bottom - side * 0.02, shadow_top + shadow_dy * 1.4)
	var shadow_left_bottom_x := minf(shadow_right, tower_x + shadow_dx * 0.45)

	var shadow_poly := PackedVector2Array([
		Vector2(tower_x, shadow_top),
		Vector2(roof_rect.end.x, shadow_top),
		Vector2(shadow_right, shadow_top_right_y),
		Vector2(shadow_right, shadow_bottom),
		Vector2(shadow_left_bottom_x, shadow_bottom),
		Vector2(tower_x, base_bottom),
	])

	return {
		"plot": plot,
		"safe": safe,
		"norm": norm,
		"lift": facade_h,
		"roof_rect": roof_rect,
		"facade_rect": facade_rect,
		"east_width": tower_w * 0.21,
		"shadow_offset": Vector2(shadow_dx, shadow_dy),
		"shadow_poly": shadow_poly,
		"window_bands": maxi(1, height),
	}


func _draw_cell(index: int, rect: Rect2) -> void:
	var side := rect.size.x
	var center := rect.get_center()
	var active := index == _selected and mouse_filter != MOUSE_FILTER_IGNORE and not _city.is_completed
	var hinted := index == highlight
	var repeated := _city.is_repeated(index)
	var locked := _city.initial[index] != 0
	var base_colors := _cell_base_colors()
	var rim: Color = base_colors.rim
	var fill: Color = base_colors.fill
	var error_color := AppTheme.custom_color("text_error", ERROR)
	if active:
		rim = AppTheme.get_color("button_text").clamp() if AppTheme.is_neon else Color("fff1c7")
		fill = fill.lerp(rim, 0.18 if _is_light_tray() else 0.24)
	if hinted:
		rim = AppTheme.get_color("timer_text").clamp() if AppTheme.is_neon else GOLD
		fill = fill.lerp(rim, 0.22 if _is_light_tray() else 0.30)
	if repeated:
		rim = error_color
		fill = fill.lerp(error_color, 0.16 if _is_light_tray() else 0.22)

	var plot := rect.grow(-side * 0.03)
	var box := MenuStyle.panel(fill, roundi(side * 0.13), rim)
	if active or repeated or hinted:
		box.set_border_width_all(maxi(2, roundi(side * 0.048)))
	draw_style_box(box, plot)

	if hinted:
		var inner_hint := MenuStyle.panel(
				Color.TRANSPARENT,
				maxi(2, roundi(side * 0.085)),
				Color(rim.clamp(), 0.78))
		inner_hint.set_border_width_all(maxi(1, roundi(side * 0.022)))
		draw_style_box(inner_hint, plot.grow(-side * 0.075))

	var height := _city.values[index]
	if height == 0:
		var pad_inset := rect.grow(-side * 0.14)
		draw_rect(pad_inset, base_colors.inset, false, maxf(1.0, side * 0.018))
		var mask := _city.notes[index] if index < _city.notes.size() else 0
		if mask == 0:
			var dot_color: Color = (rim if _is_light_tray() else GOLD) if active else base_colors.dot
			draw_circle(center, side * 0.044, dot_color, true, -1, true)
		else:
			_draw_notes(rect, mask, fill)
		return

	var progress := float(_rise_progress.get(index, 1.0))
	var exposure := _finish_wave(float(height - 1) / maxi(1, _city.n - 1))
	if _view_clue >= 0 and _finish_motion.progress() >= 1.0:
		var offset := _city.lines[_view_clue].find(index)
		if offset >= 0 and _view_states[offset] != SkyscrapersLogic.Visibility.UNKNOWN:
			var light := smoothstep(0.0, 1.0, _sweep.progress() * _city.n - offset)
			exposure = light if _view_states[offset] == SkyscrapersLogic.Visibility.VISIBLE else -light
	_draw_tower(rect, height, repeated, locked, error_color, base_colors.shadow, progress, exposure)

	if locked:
		_draw_lock_medallion(rect.position + Vector2(0.165, 0.165) * side, side)
	if repeated:
		_draw_conflict_badge(rect.position + Vector2(0.845, 0.155) * side, side, error_color)


func _draw_tower(
		rect: Rect2,
		height: int,
		repeated: bool,
		locked: bool,
		error_color: Color,
		shadow_color: Color,
		progress: float,
		exposure: float) -> void:
	var side := rect.size.x
	var geom := _tower_geometry(rect, height, _city.n, progress)
	var norm: float = geom.norm
	var roof_rect: Rect2 = geom.roof_rect
	var facade_rect: Rect2 = geom.facade_rect
	var east_w: float = geom.east_width
	var shadow_poly: PackedVector2Array = geom.shadow_poly

	# 1. Ground cast shadow (length & width scale with height, strictly inside cell).
	if progress > 0.05:
		draw_colored_polygon(shadow_poly, shadow_color)
		var ao_rect := Rect2(
				facade_rect.position.x - side * 0.01,
				facade_rect.end.y - side * 0.008,
				facade_rect.size.x + side * 0.02,
				maxf(1.2, side * 0.026))
		draw_rect(ao_rect, Color(shadow_color.r, shadow_color.g, shadow_color.b, minf(0.75, shadow_color.a * 1.25)))

	# 2. Architectural tower surface tones (height-graded brightness + WCAG-safe rooftop).
	var raw_tone := error_color if repeated else PALETTE[height]
	var roof_tint := raw_tone.clamp()
	if not repeated:
		roof_tint = roof_tint.darkened(lerpf(0.06, 0.0, norm)).lightened(lerpf(0.0, 0.10, norm))
		if exposure > 0:
			roof_tint = roof_tint.lerp(Color("ffedb0"), exposure * 0.55)
		elif exposure < 0:
			roof_tint = roof_tint.lerp(Color("182239"), -exposure * 0.78)
	# Reserve extra SDR headroom when ACES tonemapping + 0.7 content_tint are active under uses_glow().
	var min_roof_contrast := 8.2 if AppTheme.uses_glow() else 5.8
	var readable := _ensure_readable_surface(roof_tint, min_roof_contrast)
	var roof_fill: Color = readable.fill
	var digit_ink: Color = readable.ink

	var wall_anchor := Color("2b0816") if repeated else Color("141936")
	var wall_color := raw_tone.clamp().lerp(wall_anchor, lerpf(0.58, 0.48, norm))
	wall_color = wall_color.darkened(maxf(0.0, -exposure) * 0.55)
	var east_color := wall_color.darkened(0.32)
	var outline_alpha := 0.88 if _is_light_tray() else 0.78
	var outline_color := Color(wall_color.darkened(0.56), outline_alpha)

	# 3. Extruded south facade + shaded east return + lit floor window bands.
	if facade_rect.size.y > 0.5:
		draw_rect(facade_rect, wall_color)
		var east_rect := Rect2(
				facade_rect.end.x - east_w,
				facade_rect.position.y,
				east_w,
				facade_rect.size.y)
		draw_rect(east_rect, east_color)

		var plinth_h := minf(facade_rect.size.y * 0.35, maxf(1.2, side * 0.026))
		draw_rect(
				Rect2(facade_rect.position.x, facade_rect.end.y - plinth_h, facade_rect.size.x, plinth_h),
				wall_color.darkened(0.30))

		_draw_window_bands(facade_rect, east_w, int(geom.window_bands), side, norm, roof_fill, repeated)

		# Cornice overhang shadow under the rooftop lip and vertical corner lines.
		var overhang_h := minf(facade_rect.size.y * 0.32, maxf(1.2, side * 0.024))
		draw_rect(
				Rect2(facade_rect.position.x, facade_rect.position.y, facade_rect.size.x, overhang_h),
				Color(outline_color, 0.62))
		draw_line(
				Vector2(facade_rect.position.x + 0.75, facade_rect.position.y),
				Vector2(facade_rect.position.x + 0.75, facade_rect.end.y),
				Color(roof_fill.lightened(0.26), 0.55),
				maxf(1.0, side * 0.018))
		draw_line(
				Vector2(east_rect.position.x, facade_rect.position.y),
				Vector2(east_rect.position.x, facade_rect.end.y),
				Color(outline_color, 0.52),
				maxf(1.0, side * 0.016))
		draw_rect(facade_rect, outline_color, false, maxf(1.0, side * 0.022))

	# 4. Lifted rooftop cap (parapet + uniform high-contrast deck + crisp centered numeral).
	var roof_radius := maxi(2, roundi(side * 0.065))
	var parapet_color := roof_fill.lightened(0.20)
	var roof_box := MenuStyle.panel(parapet_color, roof_radius, outline_color)
	roof_box.set_border_width_all(2 if (_is_light_tray() and side >= 48.0) else 1)
	draw_style_box(roof_box, roof_rect)

	var parapet_inset := maxf(1.3, side * 0.032)
	var deck_rect := roof_rect.grow(-parapet_inset)
	var deck_border := Color(digit_ink, 0.24) if locked else Color.TRANSPARENT
	draw_style_box(MenuStyle.panel(roof_fill, maxi(1, roof_radius - 1), deck_border), deck_rect)

	# Sunlit top cornice highlight (extra crown gleam on tallest height-N towers).
	var top_gleam := Color(Color.WHITE, 0.88 if height == _city.n else 0.55)
	if AppTheme.uses_glow() and height == _city.n and not repeated:
		top_gleam = Color(1.16, 1.14, 1.06, 0.92)
	draw_line(
			Vector2(roof_rect.position.x + roof_radius * 0.7, roof_rect.position.y + 1.0),
			Vector2(roof_rect.end.x - roof_radius * 0.7, roof_rect.position.y + 1.0),
			top_gleam,
			maxf(1.0, side * (0.026 if height == _city.n else 0.018)))

	_label(deck_rect.get_center(), height, side * 0.35, digit_ink)


func _draw_window_bands(
		facade_rect: Rect2,
		east_w: float,
		bands: int,
		side: float,
		norm: float,
		roof_fill: Color,
		repeated: bool) -> void:
	var top_margin := maxf(1.1, facade_rect.size.y * 0.11)
	var bot_margin := maxf(1.1, facade_rect.size.y * 0.12)
	var usable_h := facade_rect.size.y - top_margin - bot_margin
	if usable_h < 1.2 or bands <= 0:
		return

	var base_win := Color("ffdbe2") if repeated else roof_fill.lerp(Color("fff8df"), 0.54)
	var glow_mul := 1.0
	if AppTheme.uses_glow() and not repeated and norm >= 0.45:
		glow_mul = lerpf(1.0, 1.16, (norm - 0.45) / 0.55)

	var pitch := usable_h / float(bands)
	var band_h := clampf(pitch * 0.50, 1.0, maxf(1.5, side * 0.044))
	var south_w := facade_rect.size.x - east_w
	var pad_x := maxf(1.5, south_w * 0.10)
	var avail_w := south_w - pad_x * 2.0
	var bays := 3 if side >= 36.0 else 2
	var mullion := maxf(1.0, avail_w * 0.075)
	var bay_w := maxf(1.0, (avail_w - mullion * float(bays - 1)) / float(bays))

	var east_x := facade_rect.end.x - east_w
	var east_pad := maxf(1.0, east_w * 0.22)
	var east_win_w := maxf(1.0, east_w - east_pad * 2.0)

	for b in bands:
		var floor_t := float(b) / float(maxi(1, bands))
		var alpha := lerpf(0.95, 0.72, floor_t)
		var win_color := Color(
				base_win.r * glow_mul,
				base_win.g * glow_mul,
				base_win.b * glow_mul,
				alpha)
		var east_win_color := Color(base_win.r, base_win.g, base_win.b, alpha * 0.46)
		var by := facade_rect.position.y + top_margin + (float(b) + 0.5) * pitch - band_h * 0.5
		for bay in bays:
			var bx := facade_rect.position.x + pad_x + float(bay) * (bay_w + mullion)
			draw_rect(Rect2(bx, by, bay_w, band_h), win_color)
		draw_rect(Rect2(east_x + east_pad, by, east_win_w, band_h), east_win_color)


func _draw_lock_medallion(center: Vector2, side: float) -> void:
	var r := maxf(3.2, side * 0.088)
	draw_circle(center, r, INK, true, -1, true)
	draw_circle(center, r, Color(Color.WHITE, 0.88), false, maxf(1.0, side * 0.018), true)
	var shackle_r := r * 0.34
	var stroke := maxf(1.0, r * 0.21)
	draw_arc(center + Vector2(0.0, -r * 0.06), shackle_r, PI, TAU, 10, Color.WHITE, stroke, true)
	draw_rect(Rect2(center + Vector2(-r * 0.46, -r * 0.06), Vector2(r * 0.92, r * 0.56)), Color.WHITE)


func _draw_conflict_badge(center: Vector2, side: float, error_color: Color) -> void:
	var r := maxf(3.8, side * 0.112)
	var min_badge_contrast := 7.6 if AppTheme.uses_glow() else 5.2
	var readable := _ensure_readable_surface(error_color, min_badge_contrast)
	var disc_color: Color = readable.fill
	var glyph_ink: Color = readable.ink
	var halo_color := INK if glyph_ink == INK else Color.WHITE
	draw_circle(center, r + maxf(1.0, side * 0.018), halo_color, true, -1, true)
	draw_circle(center, r, disc_color, true, -1, true)
	_label(center, "!", side * 0.20, glyph_ink)


func _draw_notes(rect: Rect2, mask: int, fill: Color) -> void:
	var cols := 2 if _city.n <= 4 else 3
	var rows := 2
	var inner := rect.grow(-rect.size.x * 0.11)
	var cell_w := inner.size.x / cols
	var cell_h := inner.size.y / rows
	var note_color := AppTheme.custom_color("text_secondary", Color("dce8ff"))
	if ThemePalette.contrast_ratio(note_color, fill) < 4.5:
		note_color = _best_ink(fill)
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
	var light_tray := _is_light_tray()
	for i in _city.n + 1:
		var key := Rect2(keys.position + Vector2.RIGHT * width * i, Vector2(width, h))
		var inset_key := key.grow(-h * 0.05)
		var center := inset_key.get_center()
		var noted := notes_mode and i < _city.n and _selected >= 0 \
				and _city.values[_selected] == 0 and _city.has_note(_selected, i + 1)
		var fill := Color("2a2844")
		var border := Color("10173475") if light_tray else Color("ffffff46")
		if notes_mode:
			border = note_accent if noted else Color(note_accent, 0.55)
			if noted:
				fill = fill.lerp(note_accent, 0.24)
		var box := MenuStyle.panel(fill, roundi(h * 0.2), border)
		if noted or light_tray:
			box.set_border_width_all(2 if noted else 1)
		draw_style_box(box, inset_key)
		if i < _city.n:
			var digit_color := PALETTE[i + 1]
			if notes_mode:
				digit_color = note_accent if noted else Color("dce8ff")
			if ThemePalette.contrast_ratio(digit_color, fill) < 4.5:
				digit_color = _best_ink(fill)
			if not notes_mode:
				var bar_ratio := float(i + 1) / float(_city.n)
				var max_bar_w := inset_key.size.x * 0.68
				var bar_w := maxf(inset_key.size.x * 0.20, max_bar_w * bar_ratio)
				var bar_h := maxf(2.0, h * 0.085)
				var bar_rect := Rect2(
						center.x - bar_w * 0.5,
						inset_key.end.y - bar_h - maxf(2.0, h * 0.075),
						bar_w,
						bar_h)
				draw_style_box(MenuStyle.panel(PALETTE[i + 1], roundi(bar_h * 0.5)), bar_rect)
				_label(center - Vector2(0.0, h * 0.045), i + 1, h * 0.50, digit_color)
			else:
				_label(center, i + 1, h * 0.44, digit_color)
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
