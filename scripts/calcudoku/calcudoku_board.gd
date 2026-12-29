class_name CalcudokuBoard
extends GlassBoard

## Frosted stained-glass interactive board for Calcudoku with graph-colored
## cage panes, bold beveled walls, recessed operation badges, satisfied-cage
## sheen, pencil-mark mini-grids, tactile 1..N + Erase keypad, and keyboard support.

signal digit_entered(index: int, digit: int)
signal notes_toggled
signal undo_requested
signal redo_requested
signal selection_changed(index: int)

const GLASS_SHADER := preload("res://scripts/calcudoku/calcudoku_glass.gdshader")
const ERASE_ICON := preload("res://assets/icons/sudoku_erase.svg")
const PencilFold := preload("res://scripts/ui/pencil_fold.gd")

const LIGHT_CAGE_TINTS: Array[Color] = [
	Color("eaf2ff"),
	Color("f2ecff"),
	Color("e6f8f1"),
	Color("fff3e4"),
]
const DARK_CAGE_TINTS: Array[Color] = [
	Color("16243f"),
	Color("241b3d"),
	Color("122a33"),
	Color("2c2130"),
]
const NEON_CAGE_TINTS: Array[Color] = [
	Color("101f40"),
	Color("201640"),
	Color("0e2835"),
	Color("291b33"),
]

var logic: CalcudokuLogic
var selected: int = -1
var notes_mode: bool = false

var _highlight: int = -1
var _pulse: float = 0.0
var _tween: Tween
var _bold: FontVariation = MenuStyle.bold()
var _resolved_cage_colors: PackedInt32Array = PackedInt32Array()
var _fold := PencilFold.new(self)
var _values := PackedInt32Array()
var _notes := PackedInt32Array()


func _init() -> void:
	super(GLASS_SHADER)
	set_process(false)


func _ready() -> void:
	super._ready()
	if _surface.shader != GLASS_SHADER:
		_surface.shader = GLASS_SHADER
	if not PlatformSettings.settings_changed.is_connected(_on_settings_changed):
		PlatformSettings.settings_changed.connect(_on_settings_changed)
	_sync_glass_uniforms()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		_stop_pulse()


func _on_settings_changed() -> void:
	if PlatformSettings.reduce_motion:
		_stop_pulse()
	_sync_glass_uniforms()
	queue_redraw()


func _stop_pulse() -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_pulse = 0.0


func _apply_glass_theme() -> void:
	super._apply_glass_theme()
	var dark := _is_dark_surface()
	var neon := AppTheme.is_neon
	var rim := _border_color()
	var frame_rim := Color(rim.r * 0.68, rim.g * 0.68, rim.b * 0.68) if AppTheme.uses_glow() else rim
	var tray_bg := AppTheme.get_color("background").clamp() if neon else (Color("0b0f22") if dark else Color("d6e0f0"))
	var frame := MenuStyle.panel(tray_bg, 14, Color(frame_rim, 0.85 if dark else 0.72))
	frame.set_expand_margin_all(5)
	frame.set_border_width_all(2 if dark else 1)
	frame.shadow_color = Color(frame_rim, 0.14) if AppTheme.uses_glow() else (Color("05081766") if dark else Color("1420382e"))
	frame.shadow_size = 10 if dark else 10
	frame.shadow_offset = Vector2.ZERO if AppTheme.uses_glow() else Vector2(0, 4)
	_tray.add_theme_stylebox_override("panel", frame)
	_sync_glass_uniforms()
	queue_redraw()


func setup(model: CalcudokuLogic) -> void:
	_fold.clear()
	logic = model
	_highlight = -1
	_stop_pulse()
	_tray.visible = logic != null
	if logic != null:
		_values = logic.values.duplicate()
		_notes = logic.notes.duplicate()
		_resolved_cage_colors = _resolve_cage_colors(logic)
		_setup_tiles(1, 1, Color("14243d"))
		if mouse_filter != MOUSE_FILTER_IGNORE:
			focus_mode = FOCUS_ALL
			selected = 0
		else:
			focus_mode = FOCUS_NONE
			selected = -1
	else:
		_resolved_cage_colors = PackedInt32Array()
		selected = -1
	_sync_glass_uniforms()
	_layout_glass()
	queue_redraw()
	if focus_mode == FOCUS_ALL and is_visible_in_tree():
		grab_focus()


func set_notes_mode(enabled: bool) -> void:
	if notes_mode != enabled:
		notes_mode = enabled
		queue_redraw()


func refresh(highlight_index := -1) -> void:
	_stop_pulse()
	if logic:
		for i in logic.values.size():
			if _values[i] != logic.values[i] or _notes[i] != logic.notes[i]:
				_fold.change(i, _values[i], _notes[i], logic.values[i], logic.notes[i])
				_values[i] = logic.values[i]
				_notes[i] = logic.notes[i]
	_highlight = highlight_index
	if highlight_index >= 0 and mouse_filter != MOUSE_FILTER_IGNORE and logic != null \
			and highlight_index < logic.total_cells():
		selected = highlight_index
	var can_animate := highlight_index >= 0 \
			and is_inside_tree() \
			and mouse_filter != MOUSE_FILTER_IGNORE \
			and not PlatformSettings.reduce_motion
	if can_animate:
		_pulse = 1.0
		_tween = create_tween()
		_tween.tween_method(_set_pulse, 1.0, 0.0, 0.42)
		_tween.finished.connect(func() -> void: _tween = null)
	else:
		_pulse = 0.0
	_sync_glass_uniforms()
	queue_redraw()


func _set_pulse(value: float) -> void:
	_pulse = value
	queue_redraw()


static func _resolve_cage_colors(model: CalcudokuLogic) -> PackedInt32Array:
	var count := model.cages.size()
	if count == 0:
		return PackedInt32Array()
	var n := model.grid_size
	var adj: Array[Array] = []
	adj.resize(count)
	for i in count:
		adj[i] = []
	var seen_edges := {}
	for r in n:
		for c in n:
			var idx := r * n + c
			var ci := model.cell_to_cage[idx]
			if c + 1 < n:
				var cj := model.cell_to_cage[idx + 1]
				if ci != cj:
					var key := mini(ci, cj) * count + maxi(ci, cj)
					if not seen_edges.has(key):
						seen_edges[key] = true
						adj[ci].append(cj)
						adj[cj].append(ci)
			if r + 1 < n:
				var ck := model.cell_to_cage[idx + n]
				if ci != ck:
					var key2 := mini(ci, ck) * count + maxi(ci, ck)
					if not seen_edges.has(key2):
						seen_edges[key2] = true
						adj[ci].append(ck)
						adj[ck].append(ci)

	var colors := model.cage_color_indices.duplicate()
	if colors.size() == count:
		var valid := true
		for ci in count:
			for nb: int in adj[ci]:
				if colors[ci] == colors[nb]:
					valid = false
					break
			if not valid:
				break
		if valid:
			return colors

	# Planar cage graph: backtracking 4-coloring guarantees no adjacent cages share a hue.
	var solved := PackedInt32Array()
	solved.resize(count)
	solved.fill(-1)
	var order: Array[int] = []
	for i in count:
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return adj[a].size() > adj[b].size())
	var usage := [0, 0, 0, 0]
	_backtrack_cage_colors(0, order, adj, solved, usage)
	for i in count:
		if solved[i] < 0:
			solved[i] = i % 4
	return solved


static func _backtrack_cage_colors(
	pos: int,
	order: Array[int],
	adj: Array[Array],
	solved: PackedInt32Array,
	usage: Array
) -> bool:
	if pos >= order.size():
		return true
	var ci := order[pos]
	var candidates: Array[int] = [0, 1, 2, 3]
	candidates.sort_custom(func(a: int, b: int) -> bool: return int(usage[a]) < int(usage[b]))
	for col in candidates:
		var conflict := false
		for nb: int in adj[ci]:
			if solved[nb] == col:
				conflict = true
				break
		if conflict:
			continue
		solved[ci] = col
		usage[col] = int(usage[col]) + 1
		if _backtrack_cage_colors(pos + 1, order, adj, solved, usage):
			return true
		solved[ci] = -1
		usage[col] = int(usage[col]) - 1
	return false


func _sync_glass_uniforms() -> void:
	if _surface == null or _surface.shader != GLASS_SHADER:
		return
	var dark := _is_dark_surface()
	_surface.set_shader_parameter("neon", AppTheme.is_neon)
	_surface.set_shader_parameter("dark_mode", dark)
	_surface.set_shader_parameter("uses_glow", AppTheme.uses_glow())
	_surface.set_shader_parameter("custom_palette", _is_custom())
	_surface.set_shader_parameter("paper", AppTheme.get_color("cell_background").clamp())
	_surface.set_shader_parameter("primary", AppTheme.get_color("text_primary").clamp())
	_surface.set_shader_parameter("secondary", AppTheme.get_color("text_secondary").clamp())
	_surface.set_shader_parameter("cage_tints", [
		_cage_fill(0),
		_cage_fill(1),
		_cage_fill(2),
		_cage_fill(3),
	])
	_surface.set_shader_parameter("satisfied_tint", _satisfied_accent_color())
	_surface.set_shader_parameter("error_tint", _error_wash_color())
	_surface.set_shader_parameter("wall_color", _lead_channel_color())
	_sync_cage_arrays()


func _sync_cage_arrays() -> void:
	if _surface == null or _surface.shader != GLASS_SHADER or logic == null:
		return
	var n := logic.grid_size
	var ids := PackedInt32Array()
	var cols := PackedInt32Array()
	var states := PackedInt32Array()
	ids.resize(49)
	cols.resize(49)
	states.resize(49)
	ids.fill(-1)
	cols.fill(0)
	states.fill(0)
	var total := mini(n * n, 49)
	for i in total:
		var ci := logic.cell_to_cage[i]
		ids[i] = ci
		if ci >= 0 and ci < _resolved_cage_colors.size():
			cols[i] = _resolved_cage_colors[ci]
		elif ci >= 0 and ci < logic.cage_color_indices.size():
			cols[i] = logic.cage_color_indices[ci]
		if ci >= 0 and ci < logic.cage_state.size():
			states[i] = logic.cage_state[ci]
	_surface.set_shader_parameter("side", n)
	_surface.set_shader_parameter("cage_ids", ids)
	_surface.set_shader_parameter("cage_colors", cols)
	_surface.set_shader_parameter("cage_states", states)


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
			base = base.darkened(0.20)
			match idx:
				0: return base
				1: return base.lerp(p, 0.09)
				2: return base.lerp(s, 0.09)
				_: return base.lerp(p.lerp(s, 0.5), 0.06).lerp(Color.WHITE, 0.04)
		else:
			match idx:
				0: return base
				1: return base.lerp(p, 0.065)
				2: return base.lerp(s, 0.065)
				_: return base.lerp(Color("0e172a"), 0.045)
	if AppTheme.palette.get_mode() == "neon":
		return NEON_CAGE_TINTS[idx]
	return DARK_CAGE_TINTS[idx] if _is_dark_surface() else LIGHT_CAGE_TINTS[idx]


func _satisfied_accent_color() -> Color:
	var fallback := Color("62e8c4") if _is_dark_surface() else Color("0d7f62")
	return AppTheme.custom_color("text_secondary", fallback).clamp()


func _error_wash_color() -> Color:
	var fallback := Color("ff4d6d") if _is_dark_surface() else Color("d92643")
	return AppTheme.custom_color("text_error", fallback).clamp()


func _lead_channel_color() -> Color:
	if _is_dark_surface():
		return Color("070c1a") if not _is_custom() else AppTheme.get_color("background").clamp().darkened(0.35)
	return Color("8fa2c2") if not _is_custom() else AppTheme.get_color("text_primary").clamp().lerp(Color("b8c6dc"), 0.58)


func _border_color() -> Color:
	var sample_bg := _cage_fill(0)
	if _is_custom():
		return _ensure_contrast(AppTheme.custom_color("text_primary", Color("8cf2ff")), sample_bg, 4.5)
	if AppTheme.palette.get_mode() == "neon":
		return Color("8eeef8")
	return Color("cddcf5") if _is_dark_surface() else Color("1c2642")


func _inner_grid_color() -> Color:
	return Color(1.0, 1.0, 1.0, 0.19) if _is_dark_surface() else Color(0.1, 0.15, 0.28, 0.20)


func _error_color(bg: Color) -> Color:
	var fallback := Color("ff93a4") if _is_dark_surface() else Color("b5122b")
	var raw := AppTheme.custom_color("text_error", fallback)
	return _ensure_contrast(raw, bg, 4.8)


func _clue_color(state: int, bg: Color) -> Color:
	if state == CalcudokuLogic.CAGE_ERROR:
		return _error_color(bg)
	if state == CalcudokuLogic.CAGE_SATISFIED:
		var sat_fallback := Color("79f7d6") if _is_dark_surface() else Color("08664e")
		return _ensure_contrast(AppTheme.custom_color("text_secondary", sat_fallback), bg, 5.0)
	var base_fallback: Color
	if AppTheme.palette.get_mode() == "neon":
		base_fallback = Color("fff0b8")
	elif _is_dark_surface():
		base_fallback = Color("f0f5ff")
	else:
		base_fallback = Color("141e38")
	return _ensure_contrast(AppTheme.custom_color("text_primary", base_fallback), bg, 5.4)


func _op_glyph_color(state: int, bg: Color) -> Color:
	if state == CalcudokuLogic.CAGE_ERROR:
		return _error_color(bg)
	if state == CalcudokuLogic.CAGE_SATISFIED:
		return _clue_color(state, bg)
	var fallback: Color
	if AppTheme.palette.get_mode() == "neon":
		fallback = Color("86f3e0")
	elif _is_dark_surface():
		fallback = Color("99d6ff")
	else:
		fallback = Color("1e4d9b")
	return _ensure_contrast(AppTheme.custom_color("text_secondary", fallback), bg, 5.2)


func _digit_color(is_dup: bool, is_cage_err: bool, bg: Color) -> Color:
	if is_dup or is_cage_err:
		return _error_color(bg)
	var fallback := Color("ffffff") if _is_dark_surface() else Color("0f2252")
	var raw := AppTheme.custom_color("text_secondary", fallback) if _is_custom() else fallback
	return _ensure_contrast(raw, bg, 5.5)


func _note_color(bg: Color) -> Color:
	var fallback := Color("cdddf8") if _is_dark_surface() else Color("2b3c5e")
	var raw := AppTheme.custom_color("text_primary", fallback) if _is_custom() else fallback
	return _ensure_contrast(raw, bg, 4.8)


func _selection_color(bg: Color) -> Color:
	var fallback := Color("7ff5dc") if _is_dark_surface() else Color("1753b8")
	var raw := AppTheme.custom_color("text_secondary", fallback) if _is_custom() else fallback
	return _ensure_contrast(raw, bg, 4.5)


func _cage_color_index(ci: int) -> int:
	if ci >= 0 and ci < _resolved_cage_colors.size():
		return _resolved_cage_colors[ci]
	if logic != null and ci >= 0 and ci < logic.cage_color_indices.size():
		return logic.cage_color_indices[ci]
	return posmod(ci, 4)


func _effective_cell_bg(i: int, sel_row: int, sel_col: int, sel_val: int, interactive: bool) -> Color:
	var n := logic.grid_size
	var r := i / n
	var c := i % n
	var ci := logic.cell_to_cage[i]
	var dark := _is_dark_surface()
	var fill := _cage_fill(_cage_color_index(ci))
	var state := logic.cage_state[ci]
	if state == CalcudokuLogic.CAGE_SATISFIED:
		fill = fill.lerp(_satisfied_accent_color(), 0.12 if dark else 0.11)
	elif state == CalcudokuLogic.CAGE_ERROR:
		fill = fill.lerp(_error_wash_color(), 0.16 if dark else 0.12)
	if interactive and not logic.is_completed and selected >= 0:
		if i == selected:
			fill = fill.lerp(_selection_color(fill), 0.20 if dark else 0.15)
		elif sel_val > 0 and logic.values[i] == sel_val:
			fill = fill.lerp(_selection_color(fill), 0.13 if dark else 0.10)
		elif r == sel_row or c == sel_col:
			fill = fill.lerp(Color.WHITE if dark else Color("1a2d54"), 0.055 if dark else 0.045)
	if logic.cell_duplicate[i]:
		fill = fill.lerp(_error_wash_color(), 0.18 if dark else 0.13)
	return fill


# ---------------------------------------------------------------------------
# Layout helpers (shared by rendering & visual tests)
# ---------------------------------------------------------------------------

func _clue_badge_layout(origin: Vector2, side: float, cage_w: float, target: int, op: String, state: int) -> Dictionary:
	var pad_x := maxf(3.4, cage_w * 0.88)
	var pad_y := maxf(2.6, cage_w * 0.72)
	var target_str := str(target)
	var op_glyph := ""
	match op:
		CalcudokuLogic.OP_ADD: op_glyph = "+"
		CalcudokuLogic.OP_SUB: op_glyph = "−"
		CalcudokuLogic.OP_MUL: op_glyph = "×"
		CalcudokuLogic.OP_DIV: op_glyph = "÷"
	var has_status := state == CalcudokuLogic.CAGE_SATISFIED or state == CalcudokuLogic.CAGE_ERROR
	var max_w := maxf(16.0, side - pad_x * 2.0)
	var px := clampi(roundi(side * 0.215), 9, 17)
	var h_pad := clampf(side * 0.065, 3.0, 5.5)
	var op_gap := 1.0 if not op_glyph.is_empty() else 0.0

	var target_w := 0.0
	var op_w := 0.0
	var status_w := 0.0
	var pill_w := 0.0
	while px >= 8:
		target_w = _bold.get_string_size(target_str, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		op_w = _bold.get_string_size(op_glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x if not op_glyph.is_empty() else 0.0
		status_w = (float(px) * 0.68 + 2.5) if has_status else 0.0
		pill_w = target_w + op_gap + op_w + status_w + h_pad * 2.0
		if pill_w <= max_w or px == 8:
			break
		px -= 1

	var show_status := has_status
	if pill_w > max_w and show_status:
		show_status = false
		status_w = 0.0
		pill_w = minf(max_w, target_w + op_gap + op_w + h_pad * 2.0)
	else:
		pill_w = minf(max_w, pill_w)

	var text_h := _bold.get_ascent(px) + _bold.get_descent(px)
	var pill_h := clampf(text_h + 3.0, 12.0, side * 0.295)
	var rect := Rect2(origin.x + pad_x, origin.y + pad_y, pill_w, pill_h)
	return {
		"rect": rect,
		"px": px,
		"h_pad": h_pad,
		"target_str": target_str,
		"target_w": target_w,
		"op_glyph": op_glyph,
		"op_gap": op_gap,
		"op_w": op_w,
		"show_status": show_status,
		"bottom_rel": (rect.end.y - origin.y),
	}


func _notes_area_rect(cell_rect: Rect2, has_clue: bool, clue_bottom_rel: float = 0.0) -> Rect2:
	var side := cell_rect.size.x
	var top_pad := maxf(side * 0.355, clue_bottom_rel + 1.5) if has_clue else side * 0.13
	var pad_x := side * 0.075
	var bottom_pad := maxf(2.5, side * 0.055)
	return Rect2(
		cell_rect.position.x + pad_x,
		cell_rect.position.y + top_pad,
		maxf(4.0, side - pad_x * 2.0),
		maxf(4.0, side - top_pad - bottom_pad)
	)


# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

func _draw() -> void:
	if logic == null:
		return
	var grid := grid_rect()
	if grid.size.x < 10.0:
		return
	_sync_cage_arrays()
	var n := logic.grid_size
	var side := grid.size.x / float(n)
	var interactive := mouse_filter != MOUSE_FILTER_IGNORE
	var sel_row := selected / n if selected >= 0 else -1
	var sel_col := selected % n if selected >= 0 else -1
	var sel_val := logic.values[selected] if (interactive and selected >= 0 and selected < logic.total_cells()) else 0
	var dark := _is_dark_surface()

	# 1. Translucent interactive overlays (selection, peers, matching digits, duplicate error)
	#    over the frosted stained-glass shader substrate.
	var cell_bgs: Array[Color] = []
	cell_bgs.resize(n * n)
	var err_wash := _error_wash_color()
	for i in n * n:
		var r := i / n
		var c := i % n
		var rect := Rect2(grid.position + Vector2(c, r) * side, Vector2.ONE * side)
		var base_fill := _cage_fill(_cage_color_index(logic.cell_to_cage[i]))
		cell_bgs[i] = _effective_cell_bg(i, sel_row, sel_col, sel_val, interactive)
		if interactive and not logic.is_completed and selected >= 0:
			if i == selected:
				var sel_tint := _selection_color(base_fill)
				draw_rect(rect.grow(-1.5), Color(sel_tint, 0.20 if dark else 0.14), true)
			elif sel_val > 0 and logic.values[i] == sel_val:
				var match_tint := _selection_color(base_fill)
				draw_rect(rect.grow(-1.5), Color(match_tint, 0.13 if dark else 0.10), true)
			elif r == sel_row or c == sel_col:
				var peer_alpha := 0.030 if AppTheme.uses_glow() else (0.055 if dark else 0.042)
				draw_rect(rect.grow(-1.0), Color(Color.WHITE if dark else Color("1a2d54"), peer_alpha), true)
		if logic.cell_duplicate[i]:
			draw_rect(rect.grow(-1.5), Color(err_wash, 0.18 if dark else 0.13), true)

	# 2. Inner cell dividers inside each cage (crisp complement to shader seams).
	var inner_col := _inner_grid_color()
	for r in n:
		for c in n:
			var idx := r * n + c
			var ci := logic.cell_to_cage[idx]
			var x := grid.position.x + c * side
			var y := grid.position.y + r * side
			if c + 1 < n and logic.cell_to_cage[idx + 1] == ci:
				draw_line(Vector2(x + side, y + 3.0), Vector2(x + side, y + side - 3.0), inner_col, 1.1)
			if r + 1 < n and logic.cell_to_cage[idx + n] == ci:
				draw_line(Vector2(x + 3.0, y + side), Vector2(x + side - 3.0, y + side), inner_col, 1.1)

	# 3. Bold beveled cage walls + calm satisfied inner rim + high-contrast error rim.
	var cage_w := clampf(side * 0.064, 2.8, 4.6)
	var half_w := cage_w * 0.5
	var border_col := _border_color()
	var groove_col := Color("05091494") if dark else Color("0d162c38")
	var bevel_hi := Color(1.0, 1.0, 1.0, 0.24 if dark else 0.48)
	var sat_col := _satisfied_accent_color()

	for r in n:
		for c in n:
			var idx := r * n + c
			var ci := logic.cell_to_cage[idx]
			var x0 := grid.position.x + c * side
			var y0 := grid.position.y + r * side
			var x1 := x0 + side
			var y1 := y0 + side
			var state := logic.cage_state[ci]

			# Calm satisfied-cage inner accent rim or high-contrast error framing.
			if state == CalcudokuLogic.CAGE_SATISFIED:
				var rim_col := Color(_ensure_contrast(sat_col, cell_bgs[idx], 4.5), 0.56 if AppTheme.uses_glow() else (0.72 if dark else 0.68))
				var inset := cage_w * 0.72
				var sw := clampf(side * 0.025, 1.3, 2.0)
				var gleam := _finish_wave(float(ci) / maxi(1, logic.cage_state.size() - 1))
				if gleam > 0.0:
					sw += side * 0.047 * gleam
					rim_col = rim_col.lerp(Color.WHITE if dark else Color("09544c"), gleam)
				if r == 0 or logic.cell_to_cage[idx - n] != ci:
					draw_line(Vector2(x0 + inset, y0 + inset), Vector2(x1 - inset, y0 + inset), rim_col, sw)
				if r == n - 1 or logic.cell_to_cage[idx + n] != ci:
					draw_line(Vector2(x0 + inset, y1 - inset), Vector2(x1 - inset, y1 - inset), rim_col, sw)
				if c == 0 or logic.cell_to_cage[idx - 1] != ci:
					draw_line(Vector2(x0 + inset, y0 + inset), Vector2(x0 + inset, y1 - inset), rim_col, sw)
				if c == n - 1 or logic.cell_to_cage[idx + 1] != ci:
					draw_line(Vector2(x1 - inset, y0 + inset), Vector2(x1 - inset, y1 - inset), rim_col, sw)
			elif state == CalcudokuLogic.CAGE_ERROR:
				var err_col := _error_color(cell_bgs[idx])
				var inset := cage_w * 0.82
				var ew := clampf(side * 0.046, 2.0, 3.2)
				var halo := Color("0a1022") if dark else Color.WHITE
				if r == 0 or logic.cell_to_cage[idx - n] != ci:
					draw_line(Vector2(x0 + inset, y0 + inset), Vector2(x1 - inset, y0 + inset), halo, ew + 1.4)
					draw_line(Vector2(x0 + inset, y0 + inset), Vector2(x1 - inset, y0 + inset), err_col, ew)
				if r == n - 1 or logic.cell_to_cage[idx + n] != ci:
					draw_line(Vector2(x0 + inset, y1 - inset), Vector2(x1 - inset, y1 - inset), halo, ew + 1.4)
					draw_line(Vector2(x0 + inset, y1 - inset), Vector2(x1 - inset, y1 - inset), err_col, ew)
				if c == 0 or logic.cell_to_cage[idx - 1] != ci:
					draw_line(Vector2(x0 + inset, y0 + inset), Vector2(x0 + inset, y1 - inset), halo, ew + 1.4)
					draw_line(Vector2(x0 + inset, y0 + inset), Vector2(x0 + inset, y1 - inset), err_col, ew)
				if c == n - 1 or logic.cell_to_cage[idx + 1] != ci:
					draw_line(Vector2(x1 - inset, y0 + inset), Vector2(x1 - inset, y1 - inset), halo, ew + 1.4)
					draw_line(Vector2(x1 - inset, y0 + inset), Vector2(x1 - inset, y1 - inset), err_col, ew)

	# Pass 3b: Draw beveled cage walls over seam edges so every wall stays crisp in monochrome.
	for r in n:
		for c in n:
			var idx := r * n + c
			var ci := logic.cell_to_cage[idx]
			var x0 := grid.position.x + c * side
			var y0 := grid.position.y + r * side
			var x1 := x0 + side
			var y1 := y0 + side
			if c + 1 < n and logic.cell_to_cage[idx + 1] != ci:
				var a := Vector2(x1, y0 - half_w)
				var b := Vector2(x1, y1 + half_w)
				draw_line(a, b, groove_col, cage_w + 1.8)
				draw_line(a, b, border_col, cage_w)
				draw_line(a + Vector2(-0.75, 0.5), b + Vector2(-0.75, -0.5), bevel_hi, 0.85)
			if r + 1 < n and logic.cell_to_cage[idx + n] != ci:
				var a := Vector2(x0 - half_w, y1)
				var b := Vector2(x1 + half_w, y1)
				draw_line(a, b, groove_col, cage_w + 1.8)
				draw_line(a, b, border_col, cage_w)
				draw_line(a + Vector2(0.5, -0.75), b + Vector2(-0.5, -0.75), bevel_hi, 0.85)

	# Outer beveled perimeter frame of the full stained-glass grid.
	draw_rect(grid, groove_col, false, cage_w + 2.2)
	draw_rect(grid, border_col, false, cage_w + 0.6)

	# 4. Crisp selected-cell halo + bounded hint/placement pulse.
	if interactive and not logic.is_completed and selected >= 0 and selected < n * n:
		var sr := selected / n
		var sc := selected % n
		var srect := Rect2(grid.position + Vector2(sc, sr) * side, Vector2.ONE * side)
		var sel_color := _selection_color(cell_bgs[selected])
		var frame_inset := cage_w * 0.56
		var inner_rect := srect.grow(-frame_inset)
		var contrast_halo := Color("070c1a") if dark else Color.WHITE
		var rad := clampi(roundi(side * 0.08), 3, 7)
		var back_box := StyleBoxFlat.new()
		back_box.draw_center = false
		back_box.set_corner_radius_all(rad)
		back_box.set_border_width_all(4)
		back_box.border_color = Color(contrast_halo, 0.88)
		draw_style_box(back_box, inner_rect)

		var fore_box := StyleBoxFlat.new()
		fore_box.draw_center = false
		fore_box.set_corner_radius_all(rad)
		fore_box.set_border_width_all(2)
		fore_box.border_color = sel_color
		draw_style_box(fore_box, inner_rect.grow(-1.0))

	if _highlight >= 0 and _highlight < n * n and _pulse > 0.01:
		var hr := _highlight / n
		var hc := _highlight % n
		var hrect := Rect2(grid.position + Vector2(hc, hr) * side, Vector2.ONE * side)
		var pulse_col := _selection_color(cell_bgs[_highlight])
		var expand := (1.0 - _pulse) * 2.5
		var p_box := StyleBoxFlat.new()
		p_box.draw_center = false
		p_box.set_corner_radius_all(clampi(roundi(side * 0.09), 3, 8))
		p_box.set_border_width_all(3)
		p_box.border_color = Color(pulse_col, _pulse * 0.9)
		draw_style_box(p_box, hrect.grow(-cage_w * 0.65 + expand))

	# 5. Recessed operation badges (+ − × ÷) in each cage's top-left corner.
	var clue_cells := {}
	var clue_bottoms := {}
	for ci in logic.cages.size():
		var cage: Dictionary = logic.cages[ci]
		var top_idx: int = int(cage["cells"][0])
		clue_cells[top_idx] = true
		var r := top_idx / n
		var c := top_idx % n
		var origin := grid.position + Vector2(c, r) * side
		var state := logic.cage_state[ci]
		var layout := _clue_badge_layout(origin, side, cage_w, int(cage["target"]), str(cage["op"]), state)
		clue_bottoms[top_idx] = float(layout["bottom_rel"])
		_draw_clue_badge(layout, state, cell_bgs[top_idx], border_col, dark)

	# 6. Placed digits & pencil marks mini-grids.
	var digit_px := clampi(roundi(side * 0.44), 13, 40)
	for i in n * n:
		var r := i / n
		var c := i % n
		var rect := Rect2(grid.position + Vector2(c, r) * side, Vector2.ONE * side)
		var val := logic.values[i]
		var pose: PencilFold.Pose = _fold.poses.get(i)
		var center := rect.position + Vector2(0.5, 0.60 if clue_cells.has(i) else 0.52) * side
		if pose or logic.notes[i] != 0:
			center = _draw_notes(rect, pose.mask if pose else logic.notes[i], cell_bgs[i], clue_cells.has(i),
					float(clue_bottoms.get(i, 0.0)), center, pose)
		if val > 0 or pose:
			var ci := logic.cell_to_cage[i]
			var is_dup := logic.cell_duplicate[i]
			var is_cage_err := logic.cage_state[ci] == CalcudokuLogic.CAGE_ERROR
			var col := _digit_color(is_dup, is_cage_err, cell_bgs[i])
			var pixels := digit_px
			if pose:
				pixels = roundi(digit_px * pose.digit_scale())
				col.a *= pose.digit_alpha()
			var baseline := center.y + (_bold.get_ascent(pixels) - _bold.get_descent(pixels)) * 0.5
			draw_string(_bold, Vector2(center.x - side * 0.5, baseline), str(pose.digit if pose else val),
					HORIZONTAL_ALIGNMENT_CENTER, side, pixels, col)
			if is_dup:
				var badge_r := clampf(side * 0.105, 5.0, 8.5)
				# Place duplicate badge at bottom-right on clue cells so it never collides with the recessed pill.
				var badge_c := rect.position + (
					Vector2(side - badge_r - 3.5, side - badge_r - 3.5)
					if clue_cells.has(i)
					else Vector2(side - badge_r - 3.5, badge_r + 3.5)
				)
				var err_bg := _error_color(cell_bgs[i])
				var err_fg := Color("0a1022") if not ThemePalette.is_dark_color(err_bg) else Color.WHITE
				var ring_col := Color("070c1a") if dark else Color.WHITE
				draw_circle(badge_c, badge_r + 1.2, ring_col, true, -1.0, true)
				draw_circle(badge_c, badge_r, err_bg, true, -1.0, true)
				var bang_px := clampi(roundi(badge_r * 1.45), 9, 15)
				var bang_y := badge_c.y + (_bold.get_ascent(bang_px) - _bold.get_descent(bang_px)) * 0.5
				draw_string(_bold, Vector2(badge_c.x - badge_r, bang_y), "!",
						HORIZONTAL_ALIGNMENT_CENTER, badge_r * 2.0, bang_px, err_fg)

	# 7. Clean tactile bottom keypad (1..N + Erase).
	if interactive:
		_draw_keypad()


func _draw_clue_badge(layout: Dictionary, state: int, cell_bg: Color, border_col: Color, dark: bool) -> void:
	var pill: Rect2 = layout["rect"]
	var px: int = int(layout["px"])
	var h_pad: float = float(layout["h_pad"])
	var target_str: String = str(layout["target_str"])
	var target_w: float = float(layout["target_w"])
	var op_glyph: String = str(layout["op_glyph"])
	var op_gap: float = float(layout["op_gap"])
	var op_w: float = float(layout["op_w"])
	var show_status: bool = bool(layout["show_status"])

	var pill_bg: Color
	if dark:
		pill_bg = cell_bg.darkened(0.36)
	else:
		pill_bg = cell_bg.darkened(0.085)

	var pill_border: Color
	if state == CalcudokuLogic.CAGE_ERROR:
		pill_border = Color(_error_color(pill_bg), 0.92)
	elif state == CalcudokuLogic.CAGE_SATISFIED:
		pill_border = Color(_clue_color(state, pill_bg), 0.85)
	else:
		pill_border = Color(border_col, 0.42 if dark else 0.36)

	var rad := clampi(roundi(pill.size.y * 0.34), 4, 7)
	var box := MenuStyle.panel(pill_bg, rad, pill_border)
	box.set_border_width_all(1)
	if state != CalcudokuLogic.CAGE_INCOMPLETE:
		box.border_width_left = 2
	draw_style_box(box, pill)

	# Subtle recessed top shadow + lower glass catch-lip inside the pill.
	var inset := maxf(2.5, float(rad) * 0.45)
	if pill.size.x > inset * 2.0 + 2.0:
		draw_line(
			Vector2(pill.position.x + inset, pill.position.y + 1.2),
			Vector2(pill.end.x - inset, pill.position.y + 1.2),
			Color(0.0, 0.0, 0.0, 0.28 if dark else 0.12),
			1.0
		)
		draw_line(
			Vector2(pill.position.x + inset, pill.end.y - 1.1),
			Vector2(pill.end.x - inset, pill.end.y - 1.1),
			Color(1.0, 1.0, 1.0, 0.14 if dark else 0.62),
			1.0
		)

	var text_col := _clue_color(state, pill_bg)
	var op_col := _op_glyph_color(state, pill_bg)
	var cy := pill.position.y + pill.size.y * 0.52
	var baseline := cy + (_bold.get_ascent(px) - _bold.get_descent(px)) * 0.5
	var cursor_x := pill.position.x + h_pad
	draw_string(_bold, Vector2(cursor_x, baseline), target_str, HORIZONTAL_ALIGNMENT_LEFT, -1, px, text_col)
	cursor_x += target_w
	if not op_glyph.is_empty():
		cursor_x += op_gap
		draw_string(_bold, Vector2(cursor_x, baseline), op_glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, px, op_col)
		cursor_x += op_w

	if show_status:
		var icon_x := cursor_x + 2.5
		var icon_y := pill.position.y + pill.size.y * 0.54
		if state == CalcudokuLogic.CAGE_SATISFIED:
			var u := float(px) * 0.26
			draw_polyline(PackedVector2Array([
				Vector2(icon_x, icon_y),
				Vector2(icon_x + u * 0.85, icon_y + u * 0.85),
				Vector2(icon_x + u * 2.05, icon_y - u * 0.90),
			]), text_col, maxf(1.5, float(px) * 0.14), true)
		elif state == CalcudokuLogic.CAGE_ERROR:
			draw_string(_bold, Vector2(icon_x, baseline), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, px, text_col)


func _draw_notes(rect: Rect2, mask: int, bg: Color, has_clue: bool, clue_bottom_rel: float,
		destination: Vector2, pose: PencilFold.Pose) -> Vector2:
	var digit_center := destination
	var n := logic.grid_size
	var cols := 2 if n <= 4 else 3
	var rows := 2 if n <= 6 else 3
	var area := _notes_area_rect(rect, has_clue, clue_bottom_rel)
	var cell_w := area.size.x / float(cols)
	var cell_h := area.size.y / float(rows)
	var px := clampi(roundi(minf(cell_w * 0.84, cell_h * 0.86)), 8, 16)
	var col := _note_color(bg)
	if pose:
		col.a *= pose.note_alpha()
	for d in range(1, n + 1):
		if (mask & (1 << (d - 1))) == 0:
			continue
		var slot := d - 1
		var sc := slot % cols
		var sr := slot / cols
		var x := area.position.x + sc * cell_w
		var cy := area.position.y + (sr + 0.5) * cell_h
		if pose:
			var center := pose.note_position(Vector2(x + cell_w * 0.5, cy), destination)
			if d == pose.digit:
				digit_center = center
				continue
			x = center.x - cell_w * 0.5
			cy = center.y
		var baseline := cy + (_bold.get_ascent(px) - _bold.get_descent(px)) * 0.5
		draw_string(_bold, Vector2(x, baseline), str(d),
				HORIZONTAL_ALIGNMENT_CENTER, cell_w, px, col)
	return digit_center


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
		base_fill = Color("162244")
	elif dark:
		base_fill = Color("202a42")
	else:
		base_fill = Color("edf3fc")

	var default_border: Color
	if custom:
		default_border = _ensure_contrast(AppTheme.get_color("text_primary"), base_fill, 3.0)
	elif dark:
		default_border = Color("76d7e6")
	else:
		default_border = Color("3a4d73")

	var notes_border := _selection_color(base_fill)
	var px := clampi(roundi(minf(h * 0.45, key_w * 0.52)), 15, 26)
	var rad := clampi(roundi(h * 0.22), 8, 13)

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
			fill = fill.lerp(Color.BLACK if dark else Color("d0dbec"), 0.26)

		# Tactile contact drop shadow under each frosted glass keycap.
		var shadow := MenuStyle.panel(Color("03071258") if dark else Color("14203824"), rad)
		draw_style_box(shadow, Rect2(krect.position + Vector2(0.0, 2.5), krect.size))

		var key_body := Rect2(krect.position, Vector2(krect.size.x, krect.size.y - 1.0))
		var box := MenuStyle.panel(fill, rad, Color(border, 0.88 if (notes_mode and is_digit) or active_match else 0.56))
		box.set_border_width_all(2 if (notes_mode and is_digit) or active_match else 1)
		box.border_width_bottom = 3
		draw_style_box(box, key_body)

		# Directional upper glass catch-light strip along the inner top face.
		var hi_inset := maxf(5.0, float(rad) * 0.65)
		if key_body.size.x > hi_inset * 2.0 + 2.0:
			draw_line(
				Vector2(key_body.position.x + hi_inset, key_body.position.y + 2.0),
				Vector2(key_body.end.x - hi_inset, key_body.position.y + 2.0),
				Color(1.0, 1.0, 1.0, 0.20 if dark else 0.72),
				1.2
			)

		if is_digit:
			var label_fg := _ensure_contrast(
				notes_border if (notes_mode or active_match) else (Color("f4f8ff") if dark else Color("122042")),
				fill,
				5.0
			)
			if done:
				label_fg = _ensure_contrast(label_fg.lerp(fill, 0.30), fill, 4.6)
			var cy := key_body.position.y + key_body.size.y * 0.50
			var baseline := cy + (_bold.get_ascent(px) - _bold.get_descent(px)) * 0.5
			draw_string(_bold, Vector2(key_body.position.x, baseline), str(digit),
					HORIZONTAL_ALIGNMENT_CENTER, key_w, px, label_fg)
			if notes_mode:
				draw_circle(key_body.position + Vector2(key_w - 7.5, 7.5), 2.8, label_fg, true, -1.0, true)
			elif done:
				var uy := key_body.end.y - 6.5
				draw_line(Vector2(key_body.position.x + key_w * 0.3, uy),
						Vector2(key_body.end.x - key_w * 0.3, uy), label_fg, 2.0)
		else:
			var icon_tint := _ensure_contrast(Color("f4f8ff") if dark else Color("122042"), fill, 5.0)
			var icon_side := minf(key_w, key_body.size.y) * 0.46
			var icon_rect := Rect2(key_body.get_center() - Vector2.ONE * (icon_side * 0.5), Vector2.ONE * icon_side)
			draw_texture_rect(ERASE_ICON, icon_rect, false, icon_tint)
