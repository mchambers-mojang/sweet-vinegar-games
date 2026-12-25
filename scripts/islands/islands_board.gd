class_name IslandsBoard
extends GlassBoard

signal stroke_finished(recorded: Array[Dictionary])
signal land_toggled(index: int)

const WATER_SHADER := preload("res://scripts/islands/islands_water.gdshader")
const TOOL_SEA := 0
const TOOL_LAND := 1
const MAX_CELLS := 81

var logic: IslandsLogic
var active_tool: int = TOOL_SEA

var _bold := MenuStyle.bold()
var _hint_cell: int = -1
var _pulse: float = 0.0
var _tween: Tween
var _sea_levels := PackedFloat32Array()
var _sea_mask := PackedInt32Array()
var _pool_flags := PackedInt32Array()
var _cell_tweens: Array[Tween] = []

# Pointer drag state
var _drag_active: bool = false
var _drag_pointer: int = -1
var _drag_target: int = IslandsLogic.EMPTY
var _last_drag_cell := Vector2i(-1, -1)
var _drag_seen: Dictionary = {}
var _drag_recorded: Array[Dictionary] = []


func _init() -> void:
	super(WATER_SHADER)
	_sea_levels.resize(MAX_CELLS)
	_sea_mask.resize(MAX_CELLS)
	_pool_flags.resize(MAX_CELLS)
	_cell_tweens.resize(MAX_CELLS)


func _ready() -> void:
	super._ready()
	hidden.connect(_abort_drag)
	PlatformSettings.settings_changed.connect(_sync_shader_settings)
	_sync_shader_settings()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_EXIT_TREE:
		_abort_drag()


func _apply_glass_theme() -> void:
	super._apply_glass_theme()
	_sync_shader_settings()


func _sync_shader_settings() -> void:
	_surface.set_shader_parameter("dark_mode", AppTheme.is_dark)
	_surface.set_shader_parameter("bubbles", PlatformSettings.particle_effects_enabled)
	_surface.set_shader_parameter("animate_water", not PlatformSettings.reduce_motion)
	_surface.set_shader_parameter(
		"error_color",
		AppTheme.custom_color("text_error", Color("e63956")).clamp()
	)
	queue_redraw()


func setup(model: IslandsLogic) -> void:
	_abort_drag()
	_kill_all_tweens()
	logic = model
	_hint_cell = -1
	_pulse = 0.0
	if logic != null:
		var n := logic.puzzle.size
		_surface.set_shader_parameter("side", n)
		_setup_tiles(n, n, Color("19415e"))
		_sync_water_state(false)
	else:
		_tray.hide()
	queue_redraw()


func refresh(highlight_index: int = -1, animate_water: bool = true) -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_hint_cell = highlight_index
	_pulse = 0.0
	if highlight_index >= 0 and is_inside_tree():
		_tween = create_tween()
		_tween.tween_method(_set_pulse, 1.0, 0.0, 0.65)
	_sync_water_state(animate_water)
	queue_redraw()


func _kill_all_tweens() -> void:
	if _tween:
		_tween.kill()
		_tween = null
	for i in _cell_tweens.size():
		if _cell_tweens[i]:
			_cell_tweens[i].kill()
			_cell_tweens[i] = null


func _sync_water_state(animate: bool) -> void:
	if logic == null:
		return
	var count := mini(logic.cells.size(), MAX_CELLS)
	var allow_tween := animate and is_inside_tree() and not PlatformSettings.reduce_motion
	for i in MAX_CELLS:
		if i >= count:
			_sea_mask[i] = 0
			_pool_flags[i] = 0
			_sea_levels[i] = 0.0
			continue
		var is_sea := 1 if logic.cells[i] == IslandsLogic.SEA else 0
		var target := float(is_sea)
		_sea_mask[i] = is_sea
		_pool_flags[i] = 1 if logic.pool_conflicts[i] != 0 else 0
		if absf(_sea_levels[i] - target) > 0.001:
			if _cell_tweens[i]:
				_cell_tweens[i].kill()
				_cell_tweens[i] = null
			if allow_tween:
				var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
				tw.tween_method(_set_cell_sea_level.bind(i), _sea_levels[i], target, 0.22)
				_cell_tweens[i] = tw
			else:
				_sea_levels[i] = target
	_surface.set_shader_parameter("sea_mask", _sea_mask)
	_surface.set_shader_parameter("pool_flags", _pool_flags)
	_surface.set_shader_parameter("sea_levels", _sea_levels)


func _set_cell_sea_level(val: float, idx: int) -> void:
	_sea_levels[idx] = val
	_surface.set_shader_parameter("sea_levels", _sea_levels)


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
	if logic == null or (logic.is_completed and not _drag_active) \
			or mouse_filter == MOUSE_FILTER_IGNORE \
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
					and not logic.is_completed and grid_rect().has_point(event.position):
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
		if logic.is_completed or not grid_rect().has_point(pos):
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
					if not _drag_active:
						break
				_last_drag_cell = cell
		if released and _drag_active:
			_finish_drag()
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
	_sync_water_state(true)
	queue_redraw()
	if logic.is_completed:
		_finish_drag()


func _finish_drag() -> void:
	var recorded := _drag_recorded.duplicate(true)
	_drag_active = false
	_drag_pointer = -1
	_drag_seen.clear()
	_drag_recorded.clear()
	DragEffect.unsuppress()
	_sync_water_state(true)
	queue_redraw()
	if not recorded.is_empty():
		stroke_finished.emit(recorded)


func _abort_drag() -> void:
	if not _drag_active:
		return
	if logic != null:
		for i in range(_drag_recorded.size() - 1, -1, -1):
			var entry: Dictionary = _drag_recorded[i]
			logic.set_cell_direct(int(entry["index"]), int(entry["from"]))
		_sync_water_state(false)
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
		var primary := AppTheme.get_color("text_primary").clamp()
		var secondary := AppTheme.get_color("text_secondary").clamp()
		var dark_paper := ThemePalette.is_dark_color(paper)
		var clue_bg := paper.darkened(0.68) if not dark_paper else paper.lightened(0.16)
		if ThemePalette.contrast_ratio(clue_bg, paper) < 2.2:
			clue_bg = Color("0c2238") if not dark_paper else Color("1c354c")
		var clue_ink := _ensure_contrast_ink(Color("f7fbff"), clue_bg, 6.5)
		var ok_ink := _ensure_contrast_ink(secondary, clue_bg, 6.0)
		var dot_core := Color("fff9e8")
		var dot_ring := Color("0d273b")
		return {
			"clue_bg": clue_bg,
			"clue_ink": clue_ink,
			"clue_rim": Color(primary, 0.85),
			"ok": ok_ink,
			"ok_border": secondary,
			"dot_core": dot_core,
			"dot_ring": dot_ring,
			"err": err,
			"hint": secondary,
		}
	if AppTheme.is_neon:
		# Luminous nocturnal stone medallions with crisp contrast and zero bloom washout.
		return {
			"clue_bg": Color("0a1d31"),
			"clue_ink": Color("eef9ff"),
			"clue_rim": Color("6ce3ea"),
			"ok": Color("7effc6"),
			"ok_border": Color("4ff0b0"),
			"dot_core": Color("dff8ff"),
			"dot_ring": Color("0a2338"),
			"err": Color("ff4763"),
			"hint": Color("49f0c8"),
		}
	if AppTheme.is_dark:
		return {
			"clue_bg": Color("0d2438"),
			"clue_ink": Color("f7fbff"),
			"clue_rim": Color("e9d8a6"),
			"ok": Color("7ef2be"),
			"ok_border": Color("48d99b"),
			"dot_core": Color("fff6dc"),
			"dot_ring": Color("0d293e"),
			"err": Color("ff4d6a"),
			"hint": Color("2ad1b8"),
		}
	return {
		"clue_bg": Color("102c44"),
		"clue_ink": Color("ffffff"),
		"clue_rim": Color("fff2c6"),
		"ok": Color("9affcc"),
		"ok_border": Color("18b878"),
		"dot_core": Color("fffdf2"),
		"dot_ring": Color("0d2d45"),
		"err": Color("d42042"),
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
	var font_size := maxi(10, roundi(side * 0.46))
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
			if logic.pool_conflicts[i] != 0:
				_draw_pool_warning(tile, side, pal["err"])
			elif logic.sea_disconnect_conflicts[i] != 0:
				_draw_disconnect_warning(tile, side, pal["err"])
		elif clue > 0:
			_draw_clue_medallion(tile, center, side, clue, i, pal, font_size, baseline)
		elif state == IslandsLogic.LAND:
			_draw_land_beacon(center, side, pal["dot_core"], pal["dot_ring"])

		if i == _hint_cell and _pulse > 0.0:
			var h_col := Color(pal["hint"], _pulse)
			var outline := Color(MenuStyle.on_accent(pal["hint"]), _pulse * 0.9)
			var h_rect := tile.grow(-side * 0.04)
			draw_rect(h_rect, outline, false, maxf(3.5, side * 0.095))
			draw_rect(h_rect, h_col, false, maxf(2.0, side * 0.055))


func _draw_clue_medallion(
		tile: Rect2,
		center: Vector2,
		side: float,
		clue: int,
		index: int,
		pal: Dictionary,
		font_size: int,
		baseline: float) -> void:
	var radius := side * 0.365
	var rim_width := maxf(2.0, side * 0.055)
	var rim_col: Color = pal["clue_rim"]
	var text_col: Color = pal["clue_ink"]
	var satisfied := logic.satisfied_clues[index] != 0
	var conflicted := logic.clue_conflicts[index] != 0
	if conflicted:
		rim_col = pal["err"]
		rim_width = maxf(2.4, side * 0.072)
	elif satisfied:
		rim_col = pal["ok_border"]
		text_col = pal["ok"]
		rim_width = maxf(2.4, side * 0.068)

	# Grounding drop shadow on the island terrain.
	draw_circle(center + Vector2(0.0, side * 0.038), radius * 1.04, Color(0.02, 0.06, 0.12, 0.42), true, -1.0, true)
	# Sculpted high-contrast compass medallion disc.
	draw_circle(center, radius, pal["clue_bg"], true, -1.0, true)
	# Subtle inner bevel arc for dimensional polish.
	draw_arc(center, radius - rim_width * 0.65, -PI * 0.85, -PI * 0.15, 18, Color(1, 1, 1, 0.22), maxf(1.0, side * 0.024), true)
	draw_arc(center, radius, 0.0, TAU, 32, rim_col, rim_width, true)

	draw_string(
		_bold,
		Vector2(tile.position.x, center.y + baseline - side * 0.015),
		str(clue),
		HORIZONTAL_ALIGNMENT_CENTER,
		tile.size.x,
		font_size,
		text_col
	)
	if conflicted:
		_draw_error_badge(tile, side, pal["err"])
	elif satisfied:
		_draw_check_badge(tile, side, pal["ok"], pal["clue_bg"])


func _draw_land_beacon(center: Vector2, side: float, core: Color, ring: Color) -> void:
	# Tactile coastal survey marker legible over golden beach, emerald foliage, and monochrome.
	draw_circle(center + Vector2(0.0, side * 0.024), side * 0.175, Color(0.02, 0.07, 0.12, 0.30), true, -1.0, true)
	draw_circle(center, side * 0.165, ring, true, -1.0, true)
	draw_circle(center, side * 0.115, core, true, -1.0, true)
	draw_circle(center, side * 0.048, ring, true, -1.0, true)


func _draw_check_badge(tile: Rect2, side: float, color: Color, bg: Color) -> void:
	var center := tile.get_center()
	var badge := center + Vector2(side * 0.275, side * 0.275)
	draw_circle(badge, side * 0.13, bg, true, -1.0, true)
	draw_arc(badge, side * 0.13, 0.0, TAU, 20, color, maxf(1.2, side * 0.032), true)
	var pts := PackedVector2Array([
		badge + Vector2(-side * 0.064, -side * 0.004),
		badge + Vector2(-side * 0.014, side * 0.048),
		badge + Vector2(side * 0.070, -side * 0.058),
	])
	draw_polyline(pts, color, maxf(1.6, side * 0.046), true)


func _draw_error_badge(tile: Rect2, side: float, err: Color) -> void:
	var badge := Vector2(tile.end.x - side * 0.19, tile.position.y + side * 0.19)
	var ink := MenuStyle.on_accent(err)
	draw_circle(badge, side * 0.145, ink, true, -1.0, true)
	draw_circle(badge, side * 0.125, err, true, -1.0, true)
	draw_line(badge + Vector2(0, -side * 0.068), badge + Vector2(0, side * 0.018),
			ink, maxf(1.5, side * 0.042), true)
	draw_circle(badge + Vector2(0, side * 0.062), maxf(1.2, side * 0.024), ink, true, -1.0, true)


func _draw_pool_warning(tile: Rect2, side: float, err: Color) -> void:
	var inset := tile.grow(-side * 0.06)
	var outline := MenuStyle.on_accent(err)
	var stroke := maxf(1.6, side * 0.045)
	var radius := maxi(4, roundi(side * 0.16))
	# Hatched diagonal warning stripes + high-contrast rounded frame (non-color cue).
	var a1 := inset.position + Vector2(inset.size.x * 0.22, inset.size.y * 0.78)
	var b1 := inset.position + Vector2(inset.size.x * 0.78, inset.size.y * 0.22)
	var a2 := inset.position + Vector2(inset.size.x * 0.20, inset.size.y * 0.44)
	var b2 := inset.position + Vector2(inset.size.x * 0.44, inset.size.y * 0.20)
	var a3 := inset.position + Vector2(inset.size.x * 0.56, inset.size.y * 0.80)
	var b3 := inset.position + Vector2(inset.size.x * 0.80, inset.size.y * 0.56)
	for seg: Array in [[a1, b1], [a2, b2], [a3, b3]]:
		draw_line(seg[0], seg[1], outline, stroke * 1.65, true)
		draw_line(seg[0], seg[1], err, stroke * 0.9, true)
	var frame_outer := MenuStyle.panel(Color.TRANSPARENT, radius, outline)
	frame_outer.set_border_width_all(maxi(2, roundi(stroke * 1.5)))
	draw_style_box(frame_outer, inset)
	var frame_inner := MenuStyle.panel(Color.TRANSPARENT, radius, err)
	frame_inner.set_border_width_all(maxi(2, roundi(stroke * 0.95)))
	draw_style_box(frame_inner, inset)


func _draw_disconnect_warning(tile: Rect2, side: float, err: Color) -> void:
	var inset := tile.grow(-side * 0.05)
	var outline := MenuStyle.on_accent(err)
	var stroke := maxf(1.8, side * 0.055)
	draw_rect(inset, outline, false, stroke * 1.6)
	draw_rect(inset, err, false, stroke)
	_draw_error_badge(tile, side, err)
