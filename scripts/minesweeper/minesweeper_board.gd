class_name MinesweeperBoard
extends GlassBoard

signal cell_tapped(index: int, flag_action: bool)

const DARK_NUMBERS := {
	1: Color("78d8ff"),
	2: Color("72f5a8"),
	3: Color("ff9999"),
	4: Color("cdb4ff"),
	5: Color("ffd166"),
	6: Color("6ff7ef"),
	7: Color("ffa6ec"),
	8: Color("f6f9ff"),
}

const LIGHT_NUMBERS := {
	1: Color("0a48a8"),
	2: Color("0b6333"),
	3: Color("a81422"),
	4: Color("4c1d95"),
	5: Color("7d3c00"),
	6: Color("005a63"),
	7: Color("7d1558"),
	8: Color("1a2230"),
}

const WIN_ACCENT := Color("ffb852")

var logic: MinesweeperLogic
var _bold := MenuStyle.bold()
var _highlight := -1
var _hint_target := -1
var _hint_clues := PackedInt32Array()
var _pulse := 0.0
var _tween: Tween


func setup(model: MinesweeperLogic) -> void:
	logic = model
	_hint_target = -1
	_hint_clues = PackedInt32Array()
	if logic != null:
		_setup_tiles(logic.puzzle.size, logic.puzzle.size, Color("14243e"))
	else:
		_tray.hide()
	refresh()


func set_hint_highlight(target_index: int, clues: PackedInt32Array) -> void:
	_hint_target = target_index
	_hint_clues = clues.duplicate()
	queue_redraw()


func clear_hint_highlight() -> void:
	if _hint_target >= 0 or not _hint_clues.is_empty():
		_hint_target = -1
		_hint_clues = PackedInt32Array()
		queue_redraw()


func refresh(index := -1, animate := true) -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_highlight = index
	_pulse = 0.0
	if index >= 0 and animate and is_inside_tree():
		_tween = create_tween()
		_tween.tween_method(func(v: float) -> void:
			_pulse = v
			queue_redraw()
		, 1.0, 0.0, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	queue_redraw()


func cell_rect(index: int) -> Rect2:
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	return Rect2(grid.position + Vector2(index % n, index / n) * side, Vector2.ONE * side)


func _gui_input(event: InputEvent) -> void:
	if logic == null or logic.is_game_over() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var flag_action := false
	if event is InputEventScreenTouch:
		if not event.pressed or event.index != 0:
			return
	elif event is InputEventMouseButton:
		if not event.pressed or not (event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
			return
		flag_action = event.button_index == MOUSE_BUTTON_RIGHT
	else:
		return
	var grid := grid_rect()
	if not grid.has_point(event.position):
		return
	var n := logic.puzzle.size
	var local: Vector2 = (event.position - grid.position) * n / grid.size.x
	var x := clampi(int(local.x), 0, n - 1)
	var y := clampi(int(local.y), 0, n - 1)
	var index := y * n + x
	cell_tapped.emit(index, flag_action)
	accept_event()


func _is_dark_surface() -> bool:
	if AppTheme.palette.is_custom():
		return AppTheme.is_dark
	return AppTheme.is_dark or AppTheme.is_neon


func _revealed_fill() -> Color:
	if AppTheme.palette.is_custom():
		var bg := AppTheme.get_color("background").clamp()
		var cell_bg := AppTheme.get_color("cell_background").clamp()
		if AppTheme.is_dark:
			return bg.lerp(cell_bg, 0.35).darkened(0.28)
		return bg.lerp(Color.WHITE, 0.55)
	if _is_dark_surface():
		return Color("0a1122")
	return Color("f4f7fc")


func _hidden_fill() -> Color:
	if AppTheme.palette.is_custom():
		var bg := AppTheme.get_color("background").clamp()
		var ink := MenuStyle.on_accent(bg)
		return bg.lerp(ink, 0.24 if AppTheme.is_dark else 0.16)
	if _is_dark_surface():
		return Color("26395f")
	return Color("c6d5e6")


func _ensure_contrast(color: Color, surface: Color, min_ratio := 5.5) -> Color:
	var tint := 0.7 if AppTheme.uses_glow() else 1.0
	var c := color.clamp()
	var s := surface.clamp()
	var s_eff := Color(s.r * tint, s.g * tint, s.b * tint)
	if ThemePalette.contrast_ratio(Color(c.r * tint, c.g * tint, c.b * tint), s_eff) >= min_ratio:
		return c
	var target := Color.WHITE if ThemePalette.is_dark_color(s) else Color.BLACK
	for step in range(1, 13):
		var blended := c.lerp(target, float(step) / 12.0)
		var b_eff := Color(blended.r * tint, blended.g * tint, blended.b * tint)
		if ThemePalette.contrast_ratio(b_eff, s_eff) >= min_ratio:
			return blended
	return target


func _number_color(num: int, surface: Color) -> Color:
	var dark := _is_dark_surface()
	if AppTheme.palette.is_custom():
		var base: Color
		if num <= 2:
			base = AppTheme.custom_color("text_primary", DARK_NUMBERS[num] if dark else LIGHT_NUMBERS[num])
		elif num <= 4:
			base = AppTheme.custom_color("text_secondary", DARK_NUMBERS[num] if dark else LIGHT_NUMBERS[num])
		else:
			base = AppTheme.custom_color("text_error", DARK_NUMBERS[num] if dark else LIGHT_NUMBERS[num])
		return _ensure_contrast(base, surface, 5.8)
	var fallback: Color = DARK_NUMBERS.get(num, Color.WHITE) if dark else LIGHT_NUMBERS.get(num, Color.BLACK)
	return _ensure_contrast(fallback, surface, 5.5)


func _draw() -> void:
	if logic == null:
		return
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	if side < 1.0:
		return

	var dark := _is_dark_surface()
	var rev_fill := _revealed_fill()
	var hid_fill := _hidden_fill()
	var seam := Color(1, 1, 1, 0.14) if dark else Color(0.08, 0.14, 0.24, 0.18)
	var pad := maxf(1.2, side * 0.045)
	var error_col := _ensure_contrast(AppTheme.custom_color("text_error", Color("ff5c72") if dark else Color("c4162d")), rev_fill, 4.8)
	var sec_col := _ensure_contrast(AppTheme.custom_color("text_secondary", Color("6bf5e2") if dark else Color("0d6e66")), hid_fill, 4.8)
	var flag_col := _ensure_contrast(AppTheme.custom_color("text_secondary", Color("ff9e44") if dark else Color("c74200")), hid_fill, 4.8)

	for i in logic.cells.size():
		var pos := grid.position + Vector2(i % n, i / n) * side
		var rect := Rect2(pos, Vector2.ONE * side)
		var inner := rect.grow(-pad)
		var center := rect.get_center()
		var st := logic.cells[i]
		var is_mine := logic.puzzle.mines[i] != 0

		if st == MinesweeperLogic.REVEALED or (logic.is_failed and is_mine and st != MinesweeperLogic.FLAGGED):
			var fill := rev_fill
			if i == logic.exploded_index:
				fill = error_col.lerp(rev_fill, 0.35)
			draw_rect(inner, fill, true)
			draw_rect(inner, seam, false, maxf(1.0, side * 0.025))
			if is_mine:
				_draw_mine(center, side, i == logic.exploded_index, fill, error_col)
			else:
				var num := logic.puzzle.counts[i]
				if num > 0:
					_draw_number(i, rect, num, fill, error_col)
		else:
			# Raised hidden tile with tactile bevel (clear difference from recessed revealed tiles in monochrome).
			draw_rect(inner, hid_fill, true)
			var hi := Color(1, 1, 1, 0.24 if dark else 0.65)
			var lo := Color(0, 0, 0, 0.42 if dark else 0.24)
			var bw := maxf(1.5, side * 0.055)
			draw_line(inner.position, Vector2(inner.end.x, inner.position.y), hi, bw)
			draw_line(inner.position, Vector2(inner.position.x, inner.end.y), hi, bw)
			draw_line(Vector2(inner.position.x, inner.end.y), inner.end, lo, bw)
			draw_line(Vector2(inner.end.x, inner.position.y), inner.end, lo, bw)

			if st == MinesweeperLogic.FLAGGED:
				_draw_flag(center, side, flag_col, hid_fill)
				if logic.is_failed and not is_mine:
					_draw_wrong_flag_slash(center, side, error_col, hid_fill)
			elif logic.revealed_count == 0 and i == logic.puzzle.start_index:
				_draw_safe_marker(inner, center, side, sec_col, hid_fill)

		# Hint clue framing (source clues that justified the logical hint).
		if _hint_clues.has(i):
			var clue_surface := rev_fill if st == MinesweeperLogic.REVEALED else hid_fill
			var hc := _ensure_contrast(AppTheme.custom_color("text_secondary", Color("6bf5e2") if dark else Color("00665e")), clue_surface, 4.8)
			_draw_corner_brackets(inner.grow(-side * 0.04), hc, maxf(2.0, side * 0.065), side * 0.24)

		# Active hint target ring (non-color double frame).
		if i == _hint_target:
			var target_surface := rev_fill if st == MinesweeperLogic.REVEALED else hid_fill
			var ht := _ensure_contrast(AppTheme.custom_color("text_secondary", Color("6bf5e2") if dark else Color("00665e")), target_surface, 4.8)
			draw_rect(inner.grow(-1.0), ht, false, maxf(2.2, side * 0.075))
			draw_rect(inner.grow(-side * 0.12), Color(ht, 0.7), false, maxf(1.2, side * 0.035))

		# Recent move pulse ring.
		if i == _highlight and _pulse > 0.0:
			var pcol := Color.WHITE if dark else Color("0e1e36")
			draw_rect(inner.grow(-2.0), Color(pcol, _pulse * 0.85), false, maxf(2.0, side * 0.06))


func _draw_number(index: int, rect: Rect2, num: int, surface: Color, error_col: Color) -> void:
	var side := rect.size.x
	var color := _number_color(num, surface)
	var font_size := maxi(10, roundi(side * 0.56))
	var ascent := _bold.get_ascent(font_size)
	var descent := _bold.get_descent(font_size)
	var text_pos := rect.position + Vector2(0.0, side * 0.5 + (ascent - descent) * 0.48)
	draw_string(_bold, text_pos, str(num), HORIZONTAL_ALIGNMENT_CENTER, side, font_size, color)

	if logic.conflicts[index] != 0:
		var bw := maxf(2.0, side * 0.065)
		draw_rect(rect.grow(-side * 0.07), error_col, false, bw)
		var badge_size := maxi(8, roundi(side * 0.28))
		draw_string(_bold, rect.position + Vector2(side * 0.70, side * 0.34), "!",
				HORIZONTAL_ALIGNMENT_LEFT, -1, badge_size, error_col)
	elif logic.is_clue_satisfied(index):
		# Non-color underline tick marks clues whose mines are all flagged.
		var y := rect.position.y + side * 0.84
		draw_line(Vector2(rect.position.x + side * 0.30, y), Vector2(rect.position.x + side * 0.70, y),
				Color(color, 0.78), maxf(1.5, side * 0.055), true)
	elif num >= 4:
		# High-threat corner pip adds a subtle non-color shape cue.
		var pip := rect.position + Vector2(side * 0.80, side * 0.22)
		draw_circle(pip, maxf(1.8, side * 0.06), Color(color, 0.85))


func _draw_flag(center: Vector2, side: float, flag_col: Color, surface: Color) -> void:
	var pole_col := _ensure_contrast(Color.WHITE if ThemePalette.is_dark_color(surface) else Color("162235"), surface, 6.0)
	var pole_x := center.x - side * 0.12
	var top := Vector2(pole_x, center.y - side * 0.30)
	var bottom := Vector2(pole_x, center.y + side * 0.28)
	var pw := maxf(2.0, side * 0.065)
	# Base pedestal
	draw_line(Vector2(center.x - side * 0.24, bottom.y), Vector2(center.x + side * 0.18, bottom.y), pole_col, pw * 1.15, true)
	# Pole
	draw_line(top, bottom, pole_col, pw, true)
	# Pennant triangle with crisp outline for monochrome legibility
	var pennant := PackedVector2Array([
		top + Vector2(pw * 0.3, 0.0),
		Vector2(center.x + side * 0.28, center.y - side * 0.13),
		Vector2(pole_x + pw * 0.3, center.y + side * 0.04),
	])
	draw_colored_polygon(pennant, flag_col)
	draw_polyline(PackedVector2Array([pennant[0], pennant[1], pennant[2], pennant[0]]), pole_col, maxf(1.1, side * 0.032), true)


func _draw_wrong_flag_slash(center: Vector2, side: float, error_col: Color, surface: Color) -> void:
	var d := Vector2.ONE * side * 0.28
	var outline := MenuStyle.on_accent(error_col) if ThemePalette.contrast_ratio(error_col, surface) < 4.5 else surface
	var w := maxf(2.0, side * 0.075)
	for pair in [[center - d, center + d], [center + Vector2(-d.x, d.y), center + Vector2(d.x, -d.y)]]:
		draw_line(pair[0], pair[1], outline, w * 1.7, true)
		draw_line(pair[0], pair[1], error_col, w, true)


func _draw_mine(center: Vector2, side: float, exploded: bool, surface: Color, error_col: Color) -> void:
	var body := _ensure_contrast(Color("f5f8ff") if ThemePalette.is_dark_color(surface) else Color("171f2e"), surface, 6.5)
	var core_r := side * 0.22
	var spike_len := side * 0.34
	var sw := maxf(1.8, side * 0.065)
	if exploded:
		draw_circle(center, side * 0.39, Color(error_col, 0.38))
		draw_circle(center, side * 0.39, body, false, maxf(1.6, side * 0.05), true)
	for k in 8:
		var ang := k * PI * 0.25
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(center + dir * core_r * 0.5, center + dir * spike_len, body, sw, true)
	draw_circle(center, core_r, body)
	draw_circle(center + Vector2(-core_r * 0.32, -core_r * 0.32), core_r * 0.28, surface)


func _draw_safe_marker(inner: Rect2, center: Vector2, side: float, color: Color, surface: Color) -> void:
	if AppTheme.uses_glow():
		draw_circle(center, side * 0.30, Color(color, 0.20))
	_draw_corner_brackets(inner.grow(-side * 0.09), color, maxf(1.8, side * 0.055), side * 0.22)
	var outer := side * 0.26
	var mid := side * 0.095
	var pts := PackedVector2Array()
	for k in 8:
		var ang := -PI * 0.5 + k * PI * 0.25
		var r := outer if k % 2 == 0 else mid
		pts.append(center + Vector2(cos(ang), sin(ang)) * r)
	var outline := MenuStyle.on_accent(color) if ThemePalette.is_dark_color(surface) else Color("0d2233")
	draw_colored_polygon(pts, color)
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, Color(outline, 0.6), maxf(1.0, side * 0.025), true)


func _draw_corner_brackets(rect: Rect2, color: Color, width: float, leg: float) -> void:
	var tl := rect.position
	var tr := Vector2(rect.end.x, rect.position.y)
	var bl := Vector2(rect.position.x, rect.end.y)
	var br := rect.end
	draw_polyline(PackedVector2Array([tl + Vector2(0, leg), tl, tl + Vector2(leg, 0)]), color, width, true)
	draw_polyline(PackedVector2Array([tr + Vector2(-leg, 0), tr, tr + Vector2(0, leg)]), color, width, true)
	draw_polyline(PackedVector2Array([bl + Vector2(0, -leg), bl, bl + Vector2(leg, 0)]), color, width, true)
	draw_polyline(PackedVector2Array([br + Vector2(-leg, 0), br, br + Vector2(0, -leg)]), color, width, true)
