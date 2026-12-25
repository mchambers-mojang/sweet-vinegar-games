class_name IslandsBoard
extends GlassBoard

signal stroke_finished(recorded: Array[Dictionary])
signal land_toggled(index: int)

const TOOL_SEA := 0
const TOOL_LAND := 1

var logic: IslandsLogic
var active_tool: int = TOOL_SEA

var _bold := MenuStyle.bold()
var _hint_cell: int = -1
var _pulse: float = 0.0
var _tween: Tween

# Pointer drag state
var _drag_active: bool = false
var _drag_pointer: int = -1
var _drag_target: int = IslandsLogic.EMPTY
var _last_drag_cell := Vector2i(-1, -1)
var _drag_seen: Dictionary = {}
var _drag_recorded: Array[Dictionary] = []


func _init() -> void:
	super(preload("res://shaders/tile_grid.gdshader"))


func _ready() -> void:
	super._ready()
	hidden.connect(_abort_drag)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_EXIT_TREE:
		_abort_drag()


func setup(model: IslandsLogic) -> void:
	_abort_drag()
	if _tween:
		_tween.kill()
		_tween = null
	logic = model
	_hint_cell = -1
	_pulse = 0.0
	if logic != null:
		var n := logic.puzzle.size
		_setup_tiles(n, n, Color("19415e"))
	else:
		_tray.hide()
	queue_redraw()


func refresh(highlight_index: int = -1) -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_hint_cell = highlight_index
	_pulse = 0.0
	if highlight_index >= 0 and is_inside_tree():
		_tween = create_tween()
		_tween.tween_method(_set_pulse, 1.0, 0.0, 0.65)
	queue_redraw()


func _set_pulse(val: float) -> void:
	_pulse = val
	queue_redraw()


func cell_rect(col: int, row: int) -> Rect2:
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	return Rect2(grid.position + Vector2(col * side, row * side), Vector2(side, side))


func _pos_to_cell(pos: Vector2) -> Vector2i:
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	var col := clampi(int((pos.x - grid.position.x) / side), 0, n - 1)
	var row := clampi(int((pos.y - grid.position.y) / side), 0, n - 1)
	return Vector2i(col, row)


func _gui_input(event: InputEvent) -> void:
	if logic == null or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return

	var pointer := -1
	var pressed := false
	var released := false
	var canceled := false
	var pos := Vector2.ZERO

	if event is InputEventScreenTouch:
		if event.index != 0:
			return
		pointer = event.index
		pressed = event.pressed
		released = not pressed
		canceled = event.canceled
		pos = event.position
	elif event is InputEventScreenDrag:
		if event.index != 0:
			return
		pointer = event.index
		pos = event.position
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed and not event.canceled and not _drag_active \
					and grid_rect().has_point(event.position):
				var cell := _pos_to_cell(event.position)
				var idx := cell.y * logic.puzzle.size + cell.x
				if logic.can_edit(idx):
					land_toggled.emit(idx)
					accept_event()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		pressed = event.pressed
		released = not pressed
		canceled = event.canceled
		pos = event.position
	elif event is InputEventMouseMotion:
		pos = event.position
	else:
		return

	if _drag_active and pointer != _drag_pointer:
		return

	if canceled:
		_abort_drag()
		accept_event()
		return

	if pressed:
		if not grid_rect().has_point(pos):
			return
		var cell := _pos_to_cell(pos)
		var idx := cell.y * logic.puzzle.size + cell.x
		if not logic.can_edit(idx):
			return
		var desired_mode := IslandsLogic.LAND if active_tool == TOOL_LAND else IslandsLogic.SEA
		_drag_target = IslandsLogic.EMPTY if logic.cells[idx] == desired_mode else desired_mode
		_drag_active = true
		_drag_pointer = pointer
		_last_drag_cell = cell
		_drag_seen.clear()
		_drag_recorded.clear()
		DragEffect.suppress()
		_paint_drag_cell(cell)
		accept_event()
	elif _drag_active:
		if grid_rect().has_point(pos):
			var cell := _pos_to_cell(pos)
			if cell != _last_drag_cell:
				for step in Geometry2D.bresenham_line(_last_drag_cell, cell):
					_paint_drag_cell(step)
				_last_drag_cell = cell
		if released:
			var recorded := _drag_recorded.duplicate(true)
			_drag_active = false
			_drag_pointer = -1
			_drag_seen.clear()
			_drag_recorded.clear()
			DragEffect.unsuppress()
			queue_redraw()
			if not recorded.is_empty():
				stroke_finished.emit(recorded)
		accept_event()


func _paint_drag_cell(cell: Vector2i) -> void:
	var n := logic.puzzle.size
	var idx := cell.y * n + cell.x
	if _drag_seen.has(idx) or not logic.can_edit(idx):
		return
	_drag_seen[idx] = true
	var from_val := logic.cells[idx]
	if from_val == _drag_target:
		return
	logic.set_cell_direct(idx, _drag_target)
	_drag_recorded.append({"index": idx, "from": from_val, "to": _drag_target})
	queue_redraw()


func _abort_drag() -> void:
	if not _drag_active:
		return
	if logic != null:
		for i in range(_drag_recorded.size() - 1, -1, -1):
			var entry: Dictionary = _drag_recorded[i]
			logic.set_cell_direct(int(entry["index"]), int(entry["from"]))
	_drag_active = false
	_drag_pointer = -1
	_drag_seen.clear()
	_drag_recorded.clear()
	DragEffect.unsuppress()
	queue_redraw()


func _ensure_contrast_ink(preferred: Color, bg: Color, min_ratio: float = 5.5) -> Color:
	if ThemePalette.contrast_ratio(preferred, bg) >= min_ratio:
		return preferred
	var white_c := ThemePalette.contrast_ratio(Color.WHITE, bg)
	var black_c := ThemePalette.contrast_ratio(Color.BLACK, bg)
	return Color.WHITE if white_c >= black_c else Color.BLACK


func _palette_colors() -> Dictionary:
	var custom := AppTheme.palette.is_custom()
	var err := AppTheme.custom_color("text_error", Color("e63956"))
	if custom:
		var paper := AppTheme.get_color("cell_background").clamp()
		var bg := AppTheme.get_color("background").clamp()
		var primary := AppTheme.get_color("text_primary").clamp()
		var secondary := AppTheme.get_color("text_secondary").clamp()
		var dark_paper := ThemePalette.is_dark_color(paper)
		var land_fill := paper
		# Give fixed clue tiles distinct separation from editable blank land tiles.
		var clue_bg := paper.lightened(0.18) if dark_paper else paper.darkened(0.16)
		if ThemePalette.contrast_ratio(clue_bg, land_fill) < 1.8:
			clue_bg = Color("273348") if dark_paper else Color("d6dde6")
		var clue_ink := _ensure_contrast_ink(primary, clue_bg, 6.0)
		var sea_fill: Color
		if dark_paper:
			sea_fill = primary.lerp(Color.WHITE, 0.12)
			if ThemePalette.contrast_ratio(sea_fill, land_fill) < 4.5:
				sea_fill = Color("d8ecff")
		else:
			sea_fill = primary.darkened(0.32) if not ThemePalette.is_dark_color(primary) else primary
			if ThemePalette.contrast_ratio(sea_fill, land_fill) < 4.5:
				sea_fill = Color("13304d")
		var wave_ink := MenuStyle.on_accent(sea_fill)
		var ok_ink := _ensure_contrast_ink(secondary, clue_bg, 6.0)
		var dot_ink := _ensure_contrast_ink(primary, land_fill, 4.5)
		var grid_line := Color(dot_ink, 0.30)
		return {
			"land": land_fill,
			"clue_bg": clue_bg,
			"clue_ink": clue_ink,
			"sea": sea_fill,
			"wave": Color(wave_ink, 0.85),
			"ok": ok_ink,
			"ok_border": secondary,
			"dot": dot_ink,
			"err": err,
			"grid": grid_line,
			"hint": secondary,
		}
	if AppTheme.is_neon:
		# Avoid large bright-white surfaces under WorldEnvironment additive bloom:
		# crisp dark clue medallions with luminous numbers keep >= 8:1 contrast and zero washout.
		return {
			"land": Color("47687d"),
			"clue_bg": Color("0d1f33"),
			"clue_ink": Color("f5fbff"),
			"sea": Color("081628"),
			"wave": Color("5ee8f5"),
			"ok": Color("7effc6"),
			"ok_border": Color("4ff0b0"),
			"dot": Color("eef9ff"),
			"err": Color("ff4763"),
			"grid": Color("6b92ab"),
			"hint": Color("49f0c8"),
		}
	if AppTheme.is_dark:
		return {
			"land": Color("dfd8c7"),
			"clue_bg": Color("1a3247"),
			"clue_ink": Color("f7fbff"),
			"sea": Color("0d2238"),
			"wave": Color("75d2ed"),
			"ok": Color("7ef2be"),
			"ok_border": Color("48d99b"),
			"dot": Color("123147"),
			"err": Color("ff4d6a"),
			"grid": Color("5c6a7a"),
			"hint": Color("2ad1b8"),
		}
	return {
		"land": Color("f4efe3"),
		"clue_bg": Color("1d3b54"),
		"clue_ink": Color("ffffff"),
		"sea": Color("102d47"),
		"wave": Color("82dcf0"),
		"ok": Color("9affcc"),
		"ok_border": Color("138055"),
		"dot": Color("153e59"),
		"err": Color("d42042"),
		"grid": Color("9aa6b2"),
		"hint": Color("0b8a76"),
	}


func _draw() -> void:
	if logic == null:
		return
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	if side < 1.0:
		return

	var pal := _palette_colors()
	var pad := maxf(1.2, side * 0.032)
	var radius := maxi(3, roundi(side * 0.14))
	var font_size := maxi(10, roundi(side * 0.50))
	var baseline := (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5

	for i in logic.cells.size():
		var col := i % n
		var row := i / n
		var full := Rect2(grid.position + Vector2(col * side, row * side), Vector2(side, side))
		var tile := full.grow(-pad)
		var center := tile.get_center()
		var clue := logic.puzzle.clues[i]
		var state := logic.cells[i]

		if state == IslandsLogic.SEA:
			var sea_box := MenuStyle.panel(pal["sea"], radius, Color(pal["wave"], 0.42))
			draw_style_box(sea_box, tile)
			_draw_wave(center, side, pal["wave"])
			if logic.pool_conflicts[i] != 0:
				_draw_pool_warning(tile, side, pal["err"])
			elif logic.sea_disconnect_conflicts[i] != 0:
				_draw_disconnect_warning(tile, side, pal["err"])
		else:
			var fill: Color = pal["clue_bg"] if clue > 0 else pal["land"]
			var border: Color = pal["grid"]
			var bw := 1
			if clue > 0 and logic.clue_conflicts[i] != 0:
				border = pal["err"]
				bw = maxi(2, roundi(side * 0.065))
			elif clue > 0 and logic.satisfied_clues[i] != 0:
				border = pal["ok_border"]
				bw = maxi(2, roundi(side * 0.060))
			elif clue > 0:
				border = Color(pal["clue_ink"], 0.45)
				bw = maxi(2, roundi(side * 0.045))
			var land_box := MenuStyle.panel(fill, radius, border)
			land_box.set_border_width_all(bw)
			draw_style_box(land_box, tile)

			if clue > 0:
				var text_col: Color = pal["clue_ink"]
				if logic.satisfied_clues[i] != 0:
					text_col = pal["ok"]
				draw_string(
					_bold,
					Vector2(tile.position.x, center.y + baseline - side * 0.02),
					str(clue),
					HORIZONTAL_ALIGNMENT_CENTER,
					tile.size.x,
					font_size,
					text_col
				)
				if logic.clue_conflicts[i] != 0:
					_draw_error_badge(tile, side, pal["err"])
				elif logic.satisfied_clues[i] != 0:
					_draw_check_badge(tile, side, pal["ok"])
			elif state == IslandsLogic.LAND:
				_draw_land_dot(center, side, pal["dot"])

		if i == _hint_cell and _pulse > 0.0:
			var h_col := Color(pal["hint"], _pulse)
			var outline := Color(MenuStyle.on_accent(pal["hint"]), _pulse * 0.9)
			var h_rect := tile.grow(-side * 0.04)
			draw_rect(h_rect, outline, false, maxf(3.5, side * 0.095))
			draw_rect(h_rect, h_col, false, maxf(2.0, side * 0.055))


func _draw_wave(center: Vector2, side: float, color: Color) -> void:
	var w := side * 0.24
	var amp := side * 0.055
	var stroke := maxf(1.4, side * 0.045)
	for row_off: float in [-side * 0.085, side * 0.095]:
		var pts := PackedVector2Array([
			center + Vector2(-w, row_off),
			center + Vector2(-w * 0.5, row_off - amp),
			center + Vector2(0.0, row_off),
			center + Vector2(w * 0.5, row_off + amp),
			center + Vector2(w, row_off),
		])
		draw_polyline(pts, color, stroke, true)


func _draw_land_dot(center: Vector2, side: float, color: Color) -> void:
	draw_circle(center, side * 0.105, color, true, -1.0, true)
	draw_circle(center, side * 0.21, Color(color, 0.55), false, maxf(1.4, side * 0.04), true)


func _draw_check_badge(tile: Rect2, side: float, color: Color) -> void:
	var p := tile.end - Vector2(side * 0.20, side * 0.18)
	var pts := PackedVector2Array([
		p + Vector2(-side * 0.085, -side * 0.01),
		p + Vector2(-side * 0.02, side * 0.065),
		p + Vector2(side * 0.095, -side * 0.08),
	])
	draw_polyline(pts, color, maxf(1.8, side * 0.055), true)


func _draw_error_badge(tile: Rect2, side: float, err: Color) -> void:
	var badge := Vector2(tile.end.x - side * 0.19, tile.position.y + side * 0.19)
	var ink := MenuStyle.on_accent(err)
	draw_circle(badge, side * 0.145, ink, true, -1.0, true)
	draw_circle(badge, side * 0.125, err, true, -1.0, true)
	draw_line(badge + Vector2(0, -side * 0.068), badge + Vector2(0, side * 0.018),
			ink, maxf(1.5, side * 0.042), true)
	draw_circle(badge + Vector2(0, side * 0.062), maxf(1.2, side * 0.024), ink, true, -1.0, true)


func _draw_pool_warning(tile: Rect2, side: float, err: Color) -> void:
	var inset := tile.grow(-side * 0.05)
	var outline := MenuStyle.on_accent(err)
	var stroke := maxf(1.8, side * 0.052)
	# Hatched diagonal warning stripes + high-contrast ring (non-color cue).
	var a1 := inset.position + Vector2(inset.size.x * 0.18, inset.size.y * 0.82)
	var b1 := inset.position + Vector2(inset.size.x * 0.82, inset.size.y * 0.18)
	var a2 := inset.position + Vector2(inset.size.x * 0.18, inset.size.y * 0.45)
	var b2 := inset.position + Vector2(inset.size.x * 0.45, inset.size.y * 0.18)
	var a3 := inset.position + Vector2(inset.size.x * 0.55, inset.size.y * 0.82)
	var b3 := inset.position + Vector2(inset.size.x * 0.82, inset.size.y * 0.55)
	for seg: Array in [[a1, b1], [a2, b2], [a3, b3]]:
		draw_line(seg[0], seg[1], outline, stroke * 1.7, true)
		draw_line(seg[0], seg[1], err, stroke * 0.9, true)
	draw_rect(inset, outline, false, stroke * 1.6)
	draw_rect(inset, err, false, stroke)


func _draw_disconnect_warning(tile: Rect2, side: float, err: Color) -> void:
	var inset := tile.grow(-side * 0.05)
	var outline := MenuStyle.on_accent(err)
	var stroke := maxf(1.8, side * 0.055)
	draw_rect(inset, outline, false, stroke * 1.6)
	draw_rect(inset, err, false, stroke)
	_draw_error_badge(tile, side, err)
