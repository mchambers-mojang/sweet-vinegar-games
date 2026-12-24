class_name CalcudokuBoard
extends GlassBoard

## Neon Glass interactive board for Calcudoku with bold cage boundaries,
## alternating 4-colored cage tints, top-left arithmetic clue labels,
## pencil-mark mini-grids, built-in 1..N + Erase keypad, and keyboard support.

signal digit_entered(index: int, digit: int)
signal notes_toggled
signal undo_requested
signal redo_requested
signal selection_changed(index: int)

const ERASE_ICON := preload("res://assets/icons/sudoku_erase.svg")
const ACCENT := Color("73f0d1")

const LIGHT_CAGE_TINTS: Array[Color] = [
	Color("eef5ff"),
	Color("f3effe"),
	Color("ebfaf3"),
	Color("fff6e8"),
]
const DARK_CAGE_TINTS: Array[Color] = [
	Color("141e36"),
	Color("1e1836"),
	Color("12252e"),
	Color("251b2e"),
]
const NEON_CAGE_TINTS: Array[Color] = [
	Color("0f1936"),
	Color("1b1438"),
	Color("0e2330"),
	Color("221633"),
]

var logic: CalcudokuLogic
var selected: int = -1
var notes_mode: bool = false

var _highlight: int = -1
var _pulse: float = 0.0
var _tween: Tween
var _bold: FontVariation = MenuStyle.bold()


func setup(model: CalcudokuLogic) -> void:
	logic = model
	_highlight = -1
	_pulse = 0.0
	if _tween:
		_tween.kill()
		_tween = null
	_tray.visible = logic != null
	if logic != null:
		_setup_tiles(1, 1, Color("14243d"))
		if mouse_filter != MOUSE_FILTER_IGNORE:
			focus_mode = FOCUS_ALL
			selected = 0
		else:
			focus_mode = FOCUS_NONE
			selected = -1
	else:
		selected = -1
	_layout_glass()
	queue_redraw()
	if focus_mode == FOCUS_ALL and is_visible_in_tree():
		grab_focus()


func set_notes_mode(enabled: bool) -> void:
	if notes_mode != enabled:
		notes_mode = enabled
		queue_redraw()


func refresh(highlight_index := -1) -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_highlight = highlight_index
	if highlight_index >= 0 and mouse_filter != MOUSE_FILTER_IGNORE and logic != null \
			and highlight_index < logic.total_cells():
		selected = highlight_index
	if highlight_index >= 0 and is_inside_tree():
		_pulse = 1.0
		_tween = create_tween()
		_tween.tween_method(_set_pulse, 1.0, 0.0, 0.45)
	else:
		_pulse = 0.0
	queue_redraw()


func _set_pulse(value: float) -> void:
	_pulse = value
	queue_redraw()


func grid_rect() -> Rect2:
	if mouse_filter == MOUSE_FILTER_IGNORE:
		return super.grid_rect()
	var key_h := _keypad_height()
	var gap := _keypad_gap()
	var avail_w := maxf(0.0, size.x - 8.0)
	var avail_h := maxf(0.0, size.y - key_h - gap - 8.0)
	var side := minf(avail_w, avail_h)
	var total_h := side + gap + key_h
	var top := maxf(4.0, (size.y - total_h) * 0.5)
	return Rect2((size.x - side) * 0.5, top, side, side)


func _keypad_height() -> float:
	return clampf(size.y * 0.135, 44.0, 60.0)


func _keypad_gap() -> float:
	return clampf(size.y * 0.025, 8.0, 14.0)


func _keys_rect() -> Rect2:
	var grid := grid_rect()
	var key_h := _keypad_height()
	var gap := _keypad_gap()
	var key_w := minf(size.x - 4.0, maxf(grid.size.x, 320.0))
	var top := grid.end.y + gap
	if top + key_h > size.y - 2.0:
		top = maxf(grid.end.y + 4.0, size.y - key_h - 2.0)
	return Rect2((size.x - key_w) * 0.5, top, key_w, key_h)


func _gui_input(event: InputEvent) -> void:
	if logic == null or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or not is_visible_in_tree() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return

	if event is InputEventKey:
		if not has_focus() or not event.pressed or event.echo or event.alt_pressed:
			return
		var mod_cmd: bool = event.ctrl_pressed or event.meta_pressed
		if mod_cmd:
			if event.keycode == KEY_Z:
				if event.shift_pressed:
					redo_requested.emit()
				else:
					undo_requested.emit()
				accept_event()
			elif event.keycode == KEY_Y:
				redo_requested.emit()
				accept_event()
			return
		var n := logic.grid_size
		match event.keycode:
			KEY_LEFT:
				_move_selection(0, -1)
			KEY_RIGHT:
				_move_selection(0, 1)
			KEY_UP:
				_move_selection(-1, 0)
			KEY_DOWN:
				_move_selection(1, 0)
			KEY_BACKSPACE, KEY_DELETE, KEY_0, KEY_KP_0:
				_emit_digit(0)
			KEY_N:
				notes_toggled.emit()
			KEY_U:
				undo_requested.emit()
			_:
				if event.keycode >= KEY_1 and event.keycode <= KEY_0 + n:
					_emit_digit(event.keycode - KEY_0)
				elif event.keycode >= KEY_KP_1 and event.keycode <= KEY_KP_0 + n:
					_emit_digit(event.keycode - KEY_KP_0)
				else:
					return
		accept_event()
		return

	var is_right_click := false
	if event is InputEventScreenTouch:
		if not event.pressed or event.index != 0:
			return
	elif event is InputEventMouseButton:
		if not event.pressed or not (event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
			return
		is_right_click = event.button_index == MOUSE_BUTTON_RIGHT
	else:
		return

	var grid := grid_rect()
	var keys := _keys_rect()
	if grid.has_point(event.position) and grid.size.x > 0.0:
		var n := logic.grid_size
		var rel: Vector2 = (event.position - grid.position) * float(n) / grid.size.x
		var col := clampi(int(rel.x), 0, n - 1)
		var row := clampi(int(rel.y), 0, n - 1)
		var idx := row * n + col
		selected = idx
		_highlight = -1
		selection_changed.emit(idx)
		if is_right_click:
			_emit_digit(0)
		else:
			queue_redraw()
		grab_focus()
		accept_event()
	elif not is_right_click and keys.has_point(event.position) and keys.size.x > 0.0:
		var n := logic.grid_size
		var key_count := n + 1
		var slot := clampi(int((event.position.x - keys.position.x) * float(key_count) / keys.size.x), 0, key_count - 1)
		var digit := slot + 1 if slot < n else 0
		_emit_digit(digit)
		grab_focus()
		accept_event()


func _move_selection(dr: int, dc: int) -> void:
	var n := logic.grid_size
	if selected < 0 or selected >= n * n:
		selected = 0
	else:
		var r := posmod(selected / n + dr, n)
		var c := posmod(selected % n + dc, n)
		selected = r * n + c
	_highlight = -1
	selection_changed.emit(selected)
	queue_redraw()


func _emit_digit(digit: int) -> void:
	if selected < 0 or selected >= logic.total_cells():
		selected = 0
	digit_entered.emit(selected, digit)


# ---------------------------------------------------------------------------
# Theme-aware accessible color helpers (guaranteed >= 4.5:1 contrast)
# ---------------------------------------------------------------------------

static func _ensure_contrast(fg: Color, bg: Color, min_ratio := 4.5) -> Color:
	var c := fg.clamp()
	var b := bg.clamp()
	var tint := MenuStyle.content_tint()
	var eff_ratio := maxf(min_ratio, 6.2) if AppTheme.uses_glow() else min_ratio
	if ThemePalette.contrast_ratio(c * tint, b * tint) >= eff_ratio:
		return c
	var target := Color.WHITE if ThemePalette.is_dark_color(b) else Color("0d1326")
	for step in range(1, 21):
		var mixed := c.lerp(target, step * 0.05)
		if ThemePalette.contrast_ratio(mixed * tint, b * tint) >= eff_ratio:
			return mixed
	return target


func _is_dark_surface() -> bool:
	return AppTheme.is_dark


func _is_custom() -> bool:
	return AppTheme.palette.is_custom()


func _cage_fill(color_idx: int) -> Color:
	var idx := posmod(color_idx, 4)
	if _is_custom():
		var base := AppTheme.get_color("cell_background").clamp()
		var p := AppTheme.get_color("text_primary").clamp()
		var s := AppTheme.get_color("text_secondary").clamp()
		var dark := _is_dark_surface()
		if dark:
			base = base.darkened(0.18)
			match idx:
				0: return base
				1: return base.lerp(p, 0.08)
				2: return base.lerp(s, 0.08)
				_: return base.lerp(Color.WHITE, 0.05)
		else:
			match idx:
				0: return base
				1: return base.lerp(p, 0.06)
				2: return base.lerp(s, 0.06)
				_: return base.lerp(Color("0e172a"), 0.04)
	if AppTheme.palette.get_mode() == "neon":
		return NEON_CAGE_TINTS[idx]
	return DARK_CAGE_TINTS[idx] if _is_dark_surface() else LIGHT_CAGE_TINTS[idx]


func _border_color() -> Color:
	var sample_bg := _cage_fill(0)
	if _is_custom():
		return _ensure_contrast(AppTheme.custom_color("text_primary", Color("8cf2ff")), sample_bg, 4.5)
	if AppTheme.palette.get_mode() == "neon":
		return Color("95f4ff")
	return Color("d0ddf5") if _is_dark_surface() else Color("1c243d")


func _inner_grid_color() -> Color:
	return Color(1.0, 1.0, 1.0, 0.22) if _is_dark_surface() else Color(0.1, 0.14, 0.24, 0.22)


func _error_color(bg: Color) -> Color:
	var fallback := Color("ff93a4") if _is_dark_surface() else Color("b5122b")
	var raw := AppTheme.custom_color("text_error", fallback)
	return _ensure_contrast(raw, bg, 4.8)


func _clue_color(state: int, bg: Color) -> Color:
	if state == CalcudokuLogic.CAGE_ERROR:
		return _error_color(bg)
	if state == CalcudokuLogic.CAGE_SATISFIED:
		var sat_fallback := Color("79f7d6") if _is_dark_surface() else Color("096b52")
		return _ensure_contrast(AppTheme.custom_color("text_secondary", sat_fallback), bg, 4.8)
	var base_fallback: Color
	if AppTheme.palette.get_mode() == "neon":
		base_fallback = Color("fff0b3")
	elif _is_dark_surface():
		base_fallback = Color("f0f5ff")
	else:
		base_fallback = Color("16203b")
	return _ensure_contrast(AppTheme.custom_color("text_primary", base_fallback), bg, 5.2)


func _digit_color(is_dup: bool, is_cage_err: bool, bg: Color) -> Color:
	if is_dup or is_cage_err:
		return _error_color(bg)
	var fallback := Color("ffffff") if _is_dark_surface() else Color("0f2252")
	var raw := AppTheme.custom_color("text_secondary", fallback) if _is_custom() else fallback
	return _ensure_contrast(raw, bg, 5.5)


func _note_color(bg: Color) -> Color:
	var fallback := Color("c8d8f5") if _is_dark_surface() else Color("334466")
	var raw := AppTheme.custom_color("text_primary", fallback) if _is_custom() else fallback
	return _ensure_contrast(raw, bg, 4.8)


func _selection_color(bg: Color) -> Color:
	var fallback := Color("7ff5dc") if _is_dark_surface() else Color("1753b8")
	var raw := AppTheme.custom_color("text_secondary", fallback) if _is_custom() else fallback
	return _ensure_contrast(raw, bg, 4.5)


# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

func _draw() -> void:
	if logic == null:
		return
	var grid := grid_rect()
	if grid.size.x < 10.0:
		return
	var n := logic.grid_size
	var side := grid.size.x / float(n)
	var interactive := mouse_filter != MOUSE_FILTER_IGNORE
	var sel_row := selected / n if selected >= 0 else -1
	var sel_col := selected % n if selected >= 0 else -1
	var sel_val := logic.values[selected] if (interactive and selected >= 0 and selected < logic.total_cells()) else 0
	var dark := _is_dark_surface()

	# 1. Cell fills (4-colored cage tint + peer / same-value / selection / error wash).
	var cell_bgs: Array[Color] = []
	cell_bgs.resize(n * n)
	for i in n * n:
		var r := i / n
		var c := i % n
		var ci := logic.cell_to_cage[i]
		var fill := _cage_fill(logic.cage_color_indices[ci])
		if interactive and not logic.is_completed and selected >= 0:
			if i == selected:
				var sel_tint := _selection_color(fill)
				fill = fill.lerp(sel_tint, 0.22 if dark else 0.16)
			elif sel_val > 0 and logic.values[i] == sel_val:
				var match_tint := _selection_color(fill)
				fill = fill.lerp(match_tint, 0.15 if dark else 0.12)
			elif r == sel_row or c == sel_col:
				fill = fill.lerp(Color.WHITE if dark else Color("1a2d54"), 0.06)
		if logic.cell_duplicate[i] or logic.cage_state[ci] == CalcudokuLogic.CAGE_ERROR:
			var err_tint := Color("ff4764") if dark else Color("d92643")
			if _is_custom():
				err_tint = AppTheme.get_color("text_error").clamp()
			fill = fill.lerp(err_tint, 0.16 if dark else 0.12)
		cell_bgs[i] = fill
		var rect := Rect2(grid.position + Vector2(c, r) * side, Vector2.ONE * side)
		draw_rect(rect, fill, true)

	# 2. Inner cell dividers inside each cage.
	var inner_col := _inner_grid_color()
	for r in n:
		for c in n:
			var idx := r * n + c
			var ci := logic.cell_to_cage[idx]
			var x := grid.position.x + c * side
			var y := grid.position.y + r * side
			if c + 1 < n and logic.cell_to_cage[idx + 1] == ci:
				draw_line(Vector2(x + side, y + 2.0), Vector2(x + side, y + side - 2.0), inner_col, 1.25)
			if r + 1 < n and logic.cell_to_cage[idx + n] == ci:
				draw_line(Vector2(x + 2.0, y + side), Vector2(x + side - 2.0, y + side), inner_col, 1.25)

	# 3. Bold outer cage boundaries + inset error outline for violated cages.
	var cage_w := clampf(side * 0.065, 2.8, 4.8)
	var half_w := cage_w * 0.5
	var border_col := _border_color()

	for r in n:
		for c in n:
			var idx := r * n + c
			var ci := logic.cell_to_cage[idx]
			var x0 := grid.position.x + c * side
			var y0 := grid.position.y + r * side
			var x1 := x0 + side
			var y1 := y0 + side
			# Right boundary if different cage
			if c + 1 < n and logic.cell_to_cage[idx + 1] != ci:
				draw_line(Vector2(x1, y0 - half_w), Vector2(x1, y1 + half_w), border_col, cage_w)
			# Bottom boundary if different cage
			if r + 1 < n and logic.cell_to_cage[idx + n] != ci:
				draw_line(Vector2(x0 - half_w, y1), Vector2(x1 + half_w, y1), border_col, cage_w)

			# Inset error rim along outer edges of a violated cage
			if logic.cage_state[ci] == CalcudokuLogic.CAGE_ERROR:
				var err_col := _error_color(cell_bgs[idx])
				var inset := cage_w * 0.85
				var ew := clampf(side * 0.045, 2.0, 3.2)
				if r == 0 or logic.cell_to_cage[idx - n] != ci:
					draw_line(Vector2(x0 + inset, y0 + inset), Vector2(x1 - inset, y0 + inset), err_col, ew)
				if r == n - 1 or logic.cell_to_cage[idx + n] != ci:
					draw_line(Vector2(x0 + inset, y1 - inset), Vector2(x1 - inset, y1 - inset), err_col, ew)
				if c == 0 or logic.cell_to_cage[idx - 1] != ci:
					draw_line(Vector2(x0 + inset, y0 + inset), Vector2(x0 + inset, y1 - inset), err_col, ew)
				if c == n - 1 or logic.cell_to_cage[idx + 1] != ci:
					draw_line(Vector2(x1 - inset, y0 + inset), Vector2(x1 - inset, y1 - inset), err_col, ew)

	# Outer perimeter frame of the full grid
	draw_rect(grid, border_col, false, cage_w + 0.6)

	# 4. Selection highlight frame + pulse ring.
	if interactive and not logic.is_completed and selected >= 0 and selected < n * n:
		var sr := selected / n
		var sc := selected % n
		var srect := Rect2(grid.position + Vector2(sc, sr) * side, Vector2.ONE * side)
		var sel_color := _selection_color(cell_bgs[selected])
		var frame_inset := cage_w * 0.65
		var contrast_halo := Color("0a1022") if dark else Color.WHITE
		draw_rect(srect.grow(-frame_inset), contrast_halo, false, 4.2)
		draw_rect(srect.grow(-frame_inset), sel_color, false, 2.4)

	if _highlight >= 0 and _highlight < n * n and _pulse > 0.01:
		var hr := _highlight / n
		var hc := _highlight % n
		var hrect := Rect2(grid.position + Vector2(hc, hr) * side, Vector2.ONE * side)
		var pulse_col := _selection_color(cell_bgs[_highlight])
		draw_rect(hrect.grow(-cage_w * 0.8), Color(pulse_col, _pulse), false, 3.0)

	# 5. Top-left arithmetic clue labels (one per cage, at its top-left cell).
	var clue_cells := {}
	var clue_px := clampi(roundi(side * 0.235), 10, 20)
	for ci in logic.cages.size():
		var cage: Dictionary = logic.cages[ci]
		var top_idx: int = int(cage["cells"][0])
		clue_cells[top_idx] = true
		var r := top_idx / n
		var c := top_idx % n
		var origin := grid.position + Vector2(c, r) * side
		var state := logic.cage_state[ci]
		var col := _clue_color(state, cell_bgs[top_idx])
		var text := CalcudokuLogic.format_clue(int(cage["target"]), str(cage["op"]))
		var pad_x := maxf(4.0, cage_w * 0.95)
		var pad_y := maxf(3.0, cage_w * 0.7)
		var baseline := origin.y + pad_y + _bold.get_ascent(clue_px)
		draw_string(_bold, Vector2(origin.x + pad_x, baseline), text,
				HORIZONTAL_ALIGNMENT_LEFT, side - pad_x * 2.0, clue_px, col)

		var text_w := _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, clue_px).x
		var icon_x := origin.x + pad_x + text_w + maxf(3.0, side * 0.04)
		var icon_y := origin.y + pad_y + _bold.get_ascent(clue_px) * 0.55
		if state == CalcudokuLogic.CAGE_SATISFIED and icon_x + clue_px * 0.55 < origin.x + side - 3.0:
			var u := clue_px * 0.34
			draw_polyline(PackedVector2Array([
				Vector2(icon_x, icon_y),
				Vector2(icon_x + u * 0.85, icon_y + u * 0.85),
				Vector2(icon_x + u * 2.1, icon_y - u * 0.95),
			]), col, maxf(1.6, clue_px * 0.14), true)
		elif state == CalcudokuLogic.CAGE_ERROR and icon_x + clue_px * 0.45 < origin.x + side - 3.0:
			draw_string(_bold, Vector2(icon_x, baseline), "!",
					HORIZONTAL_ALIGNMENT_LEFT, -1, clue_px, col)

	# 6. Placed digits & pencil marks mini-grids.
	var digit_px := clampi(roundi(side * 0.46), 14, 42)
	for i in n * n:
		var r := i / n
		var c := i % n
		var rect := Rect2(grid.position + Vector2(c, r) * side, Vector2.ONE * side)
		var val := logic.values[i]
		if val > 0:
			var ci := logic.cell_to_cage[i]
			var is_dup := logic.cell_duplicate[i]
			var is_cage_err := logic.cage_state[ci] == CalcudokuLogic.CAGE_ERROR
			var col := _digit_color(is_dup, is_cage_err, cell_bgs[i])
			var y_center := rect.position.y + side * (0.60 if clue_cells.has(i) else 0.52)
			var baseline := y_center + (_bold.get_ascent(digit_px) - _bold.get_descent(digit_px)) * 0.5
			draw_string(_bold, Vector2(rect.position.x, baseline), str(val),
					HORIZONTAL_ALIGNMENT_CENTER, side, digit_px, col)
			if is_dup:
				var badge_r := maxf(5.5, side * 0.11)
				var badge_c := rect.position + Vector2(side - badge_r - 3.5, badge_r + 3.5)
				var err_bg := _error_color(cell_bgs[i])
				var err_fg := Color("0a1022") if not ThemePalette.is_dark_color(err_bg) else Color.WHITE
				draw_circle(badge_c, badge_r, err_bg, true, -1.0, true)
				var bang_px := clampi(roundi(badge_r * 1.45), 9, 16)
				var bang_y := badge_c.y + (_bold.get_ascent(bang_px) - _bold.get_descent(bang_px)) * 0.5
				draw_string(_bold, Vector2(badge_c.x - badge_r, bang_y), "!",
						HORIZONTAL_ALIGNMENT_CENTER, badge_r * 2.0, bang_px, err_fg)
		elif logic.notes[i] != 0:
			_draw_notes(rect, logic.notes[i], cell_bgs[i], clue_cells.has(i))

	# 7. Built-in 1..N + Erase keypad.
	if interactive:
		_draw_keypad()


func _draw_notes(rect: Rect2, mask: int, bg: Color, has_clue: bool) -> void:
	var n := logic.grid_size
	var cols := 2 if n <= 4 else 3
	var rows := 2 if n <= 6 else 3
	var side := rect.size.x
	var top_pad := side * (0.31 if has_clue else 0.13)
	var pad_x := side * 0.08
	var bottom_pad := side * 0.06
	var area := Rect2(
		rect.position.x + pad_x,
		rect.position.y + top_pad,
		maxf(4.0, side - pad_x * 2.0),
		maxf(4.0, side - top_pad - bottom_pad)
	)
	var cell_w := area.size.x / float(cols)
	var cell_h := area.size.y / float(rows)
	var px := clampi(roundi(minf(cell_w * 0.85, cell_h * 0.88)), 8, 16)
	var col := _note_color(bg)
	for d in range(1, n + 1):
		if (mask & (1 << (d - 1))) == 0:
			continue
		var slot := d - 1
		var sc := slot % cols
		var sr := slot / cols
		var x := area.position.x + sc * cell_w
		var cy := area.position.y + (sr + 0.5) * cell_h
		var baseline := cy + (_bold.get_ascent(px) - _bold.get_descent(px)) * 0.5
		draw_string(_bold, Vector2(x, baseline), str(d),
				HORIZONTAL_ALIGNMENT_CENTER, cell_w, px, col)


func _draw_keypad() -> void:
	var keys := _keys_rect()
	if keys.size.x < 20.0 or keys.size.y < 20.0:
		return
	var n := logic.grid_size
	var count := n + 1
	var gap := 5.0
	var key_w := (keys.size.x - gap * float(count - 1)) / float(count)
	var h := keys.size.y
	var dark := _is_dark_surface()
	var custom := _is_custom()

	var base_fill: Color
	if custom:
		base_fill = AppTheme.get_color("button_bg").clamp()
	elif AppTheme.palette.get_mode() == "neon":
		base_fill = Color("182242")
	elif dark:
		base_fill = Color("232b42")
	else:
		base_fill = Color("eef3fb")

	var default_border: Color
	if custom:
		default_border = _ensure_contrast(AppTheme.get_color("text_primary"), base_fill, 3.0)
	elif dark:
		default_border = Color("76d7e6")
	else:
		default_border = Color("3a4d73")

	var notes_border := _selection_color(base_fill)
	var px := clampi(roundi(minf(h * 0.46, key_w * 0.52)), 15, 26)

	for i in count:
		var krect := Rect2(keys.position.x + float(i) * (key_w + gap), keys.position.y, key_w, h)
		var is_digit := i < n
		var digit := i + 1
		var done := is_digit and logic.is_digit_complete(digit)
		var active_match := is_digit and selected >= 0 and selected < logic.total_cells() \
				and logic.values[selected] == digit
		var fill := base_fill
		var border := notes_border if (notes_mode and is_digit) else default_border
		if active_match:
			fill = fill.lerp(notes_border, 0.24 if dark else 0.16)
		elif done:
			fill = fill.lerp(Color.BLACK if dark else Color("d6dfee"), 0.25)

		var box := MenuStyle.panel(fill, clampi(roundi(h * 0.22), 8, 14), Color(border, 0.85 if notes_mode and is_digit else 0.55))
		box.set_border_width_all(2 if (notes_mode and is_digit) or active_match else 1)
		draw_style_box(box, krect)

		if is_digit:
			var label_fg := _ensure_contrast(
				notes_border if (notes_mode or active_match) else (Color("f4f8ff") if dark else Color("122042")),
				fill,
				4.8
			)
			if done:
				label_fg = _ensure_contrast(label_fg.lerp(fill, 0.35), fill, 4.5)
			var cy := krect.position.y + h * 0.52
			var baseline := cy + (_bold.get_ascent(px) - _bold.get_descent(px)) * 0.5
			draw_string(_bold, Vector2(krect.position.x, baseline), str(digit),
					HORIZONTAL_ALIGNMENT_CENTER, key_w, px, label_fg)
			if notes_mode:
				# Non-color Notes-mode cue: crisp corner dot on digit keys.
				draw_circle(krect.position + Vector2(key_w - 7.0, 7.0), 2.8, label_fg, true, -1.0, true)
			elif done:
				# Subtle completed-digit underline cue.
				var uy := krect.end.y - 6.0
				draw_line(Vector2(krect.position.x + key_w * 0.3, uy),
						Vector2(krect.end.x - key_w * 0.3, uy), label_fg, 2.0)
		else:
			var icon_tint := _ensure_contrast(Color("f4f8ff") if dark else Color("122042"), fill, 4.8)
			var icon_side := minf(key_w, h) * 0.48
			var icon_rect := Rect2(krect.get_center() - Vector2.ONE * (icon_side * 0.5), Vector2.ONE * icon_side)
			draw_texture_rect(ERASE_ICON, icon_rect, false, icon_tint)
