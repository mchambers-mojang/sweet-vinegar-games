class_name NumberPathBoard
extends Control

## Number Path grid UI.
## Draws the grid, checkpoints, barriers, current path, and handles drag input.
## Emits signals for cell transitions; all rule validation stays in NumberPathLogic.

signal path_cell_entered(cell: Vector2i)
signal path_drag_released()
signal path_drag_started(cell: Vector2i)

var grid_width: int = 5
var grid_height: int = 5
var checkpoints: Array[Dictionary] = []   # [{x, y, n}]
var barriers: Array[Dictionary] = []      # [{r, c, dir}]

## The current path cells (display only — set from outside via set_path).
var _path: Array[Vector2i] = []

## Drag state
var _dragging: bool = false
var _last_drag_cell: Vector2i = Vector2i(-1, -1)

# Highlights
var _contradiction_cells: Array[Vector2i] = []
var _hint_cell: Vector2i = Vector2i(-1, -1)

# Drawing constants
const LINE_WIDTH := 1.0
const BORDER_WIDTH := 2.5
const BARRIER_WIDTH := 4.0
const PATH_WIDTH_RATIO := 0.34
const CHECKPOINT_RADIUS_RATIO := 0.34
const CHECKPOINT_RADIUS_LARGE_RATIO := 0.40

# User-configurable Number Path visual rules (registered with GameRulesRegistry)
const GAME_ID := "number_path"
const RULE_CHECKPOINT_STYLE := "checkpoint_style"
const RULE_NUMBER_SIZE := "number_size"
const CHECKPOINT_STYLES := ["auto", "high_contrast", "dark_core", "solid_fill"]
const NUMBER_SIZES := ["normal", "large"]
const DEFAULT_RULES := {
	RULE_CHECKPOINT_STYLE: "auto",
	RULE_NUMBER_SIZE: "normal",
}

## Optional per-instance overrides (used by tests and visual verification).
var _checkpoint_style_override: String = ""
var _number_size_override: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	GameRulesRegistry.register_rules(GAME_ID, DEFAULT_RULES)
	if not AppTheme.theme_changed.is_connected(_on_visual_setting_changed):
		AppTheme.theme_changed.connect(_on_visual_setting_changed)
	if not GameRulesRegistry.rule_changed.is_connected(_on_rule_changed):
		GameRulesRegistry.rule_changed.connect(_on_rule_changed)


func _exit_tree() -> void:
	if AppTheme.theme_changed.is_connected(_on_visual_setting_changed):
		AppTheme.theme_changed.disconnect(_on_visual_setting_changed)
	if GameRulesRegistry.rule_changed.is_connected(_on_rule_changed):
		GameRulesRegistry.rule_changed.disconnect(_on_rule_changed)


func _on_visual_setting_changed(_is_dark: bool) -> void:
	queue_redraw()


func _on_rule_changed(game_id: String, _key: String) -> void:
	if game_id == GAME_ID:
		queue_redraw()


func set_checkpoint_style(style: String) -> void:
	_checkpoint_style_override = style
	queue_redraw()


func set_number_size(number_size: String) -> void:
	_number_size_override = number_size
	queue_redraw()


func get_active_checkpoint_style() -> String:
	if not _checkpoint_style_override.is_empty():
		return _checkpoint_style_override
	return str(GameRulesRegistry.get_rule(GAME_ID, RULE_CHECKPOINT_STYLE, "auto"))


func get_active_number_size() -> String:
	if not _number_size_override.is_empty():
		return _number_size_override
	return str(GameRulesRegistry.get_rule(GAME_ID, RULE_NUMBER_SIZE, "normal"))


static func get_checkpoint_radius_ratio(number_size: String) -> float:
	return CHECKPOINT_RADIUS_LARGE_RATIO if number_size == "large" else CHECKPOINT_RADIUS_RATIO


func get_checkpoint_radius() -> float:
	return _get_cell_size() * get_checkpoint_radius_ratio(get_active_number_size())


func setup(w: int, h: int, cps: Array[Dictionary], bs: Array[Dictionary]) -> void:
	grid_width = w
	grid_height = h
	checkpoints = cps
	barriers = bs
	_path = []
	_contradiction_cells = []
	_hint_cell = Vector2i(-1, -1)
	queue_redraw()


func set_path(path: Array[Vector2i]) -> void:
	_path = path.duplicate()
	queue_redraw()


func extend_path(cell: Vector2i) -> void:
	_path.append(cell)
	queue_redraw()


func truncate_path(length: int) -> void:
	while _path.size() > length:
		_path.pop_back()
	queue_redraw()


func flash_contradiction(cells: Array[Vector2i]) -> void:
	_contradiction_cells = cells.duplicate()
	_hint_cell = Vector2i(-1, -1)
	queue_redraw()
	# Auto-clear after 1.5 s
	var t := create_tween()
	t.tween_interval(1.5)
	t.tween_callback(func() -> void:
		_contradiction_cells = []
		queue_redraw()
	)


func flash_hint(cell: Vector2i) -> void:
	_hint_cell = cell
	queue_redraw()
	var t := create_tween()
	t.tween_interval(0.8)
	t.tween_callback(func() -> void:
		_hint_cell = Vector2i(-1, -1)
		queue_redraw()
	)


func flash_all(_color: Color, _duration: float) -> void:
	var original_modulate := modulate
	modulate = Color(1.2, 1.1, 0.8)
	var t := create_tween()
	t.tween_interval(_duration)
	t.tween_callback(func() -> void: modulate = original_modulate)


# --- Input ---

func _gui_input(event: InputEvent) -> void:
	var is_touch := DisplayServer.is_touchscreen_available()

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_start_drag(st.position)
		else:
			_end_drag()
		accept_event()
		return

	if event is InputEventScreenDrag:
		if _dragging:
			_update_drag(event.position)
			accept_event()
		return

	if event is InputEventMouseButton and not is_touch:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_start_drag(mb.position)
			else:
				_end_drag()
			accept_event()
		return

	if event is InputEventMouseMotion and not is_touch:
		if _dragging:
			_update_drag(event.position)
			accept_event()
		return


func _start_drag(screen_pos: Vector2) -> void:
	var cell := _pos_to_cell(screen_pos)
	_dragging = true
	_last_drag_cell = cell
	DragEffect.suppress()
	path_drag_started.emit(cell)


func _update_drag(screen_pos: Vector2) -> void:
	var cell := _pos_to_cell(screen_pos)
	if cell == _last_drag_cell:
		return
	# Interpolate: if pointer skipped cells, walk each step
	var cells := _interpolate_cells(_last_drag_cell, cell)
	for c in cells:
		path_cell_entered.emit(c)
	_last_drag_cell = cell


func _end_drag() -> void:
	_dragging = false
	DragEffect.unsuppress()
	path_drag_released.emit()


## Walk from 'from' to 'to' one step at a time along a single axis.
## Handles sparse pointer events (touch interpolation) for orthogonal moves only.
## Returns an empty array if the transition is diagonal (both axes differ),
## because a diagonal swipe cannot be decomposed into a valid orthogonal sequence.
func _interpolate_cells(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var dx := to.x - from.x
	var dy := to.y - from.y
	# Reject diagonal transitions outright — the caller should ignore this frame.
	if dx != 0 and dy != 0:
		return result
	var cur := from
	while cur != to:
		var cdx := to.x - cur.x
		var cdy := to.y - cur.y
		if abs(cdx) >= abs(cdy):
			cur.x += signi(cdx)
		else:
			cur.y += signi(cdy)
		result.append(cur)
	return result


# --- Coordinate helpers ---

func _get_cell_size() -> float:
	var available_w := size.x - BORDER_WIDTH * 2
	var available_h := size.y - BORDER_WIDTH * 2
	return minf(available_w / grid_width, available_h / grid_height)


func _get_grid_origin() -> Vector2:
	var cell_size := _get_cell_size()
	var grid_w := cell_size * grid_width
	var grid_h := cell_size * grid_height
	return Vector2((size.x - grid_w) / 2.0, (size.y - grid_h) / 2.0)


func _pos_to_cell(pos: Vector2) -> Vector2i:
	var origin := _get_grid_origin()
	var cell_size := _get_cell_size()
	var col := int((pos.x - origin.x) / cell_size)
	var row := int((pos.y - origin.y) / cell_size)
	col = clampi(col, 0, grid_width - 1)
	row = clampi(row, 0, grid_height - 1)
	return Vector2i(col, row)


func get_cell_center(col: int, row: int) -> Vector2:
	var cell_size := _get_cell_size()
	var origin := _get_grid_origin()
	return origin + Vector2((col + 0.5) * cell_size, (row + 0.5) * cell_size)


func screen_to_grid(local_pos: Vector2) -> Vector2i:
	return _pos_to_cell(local_pos)


# --- Drawing ---

func _draw() -> void:
	var cell_size := _get_cell_size()
	var origin := _get_grid_origin()
	var tm := AppTheme
	var bg_color := tm.get_color("cell_background")
	var line_color := tm.get_color("text_given")
	var neon_mode := tm.is_neon
	var is_dark := tm.is_dark
	var grid_rect := Rect2(origin, Vector2(cell_size * grid_width, cell_size * grid_height))
	var palette_colors := {
		"cell_background": bg_color,
		"text_primary": tm.get_color("text_primary"),
		"text_secondary": tm.get_color("text_secondary"),
		"text_error": tm.get_color("text_error"),
	}

	# Background
	draw_rect(grid_rect, bg_color)

	# Visited cell tint
	var visited_color := line_color
	visited_color.a = 0.12
	if neon_mode:
		var accent_sdr := _sdr_hue(palette_colors["text_primary"], Color(0.0, 0.85, 0.85))
		visited_color = Color(accent_sdr.r * 0.8, accent_sdr.g * 0.8, accent_sdr.b * 0.8, 0.12)
	for cell in _path:
		var cell_rect := Rect2(
			origin + Vector2(cell.x * cell_size, cell.y * cell_size),
			Vector2(cell_size, cell_size)
		)
		draw_rect(cell_rect, visited_color)

	# Contradiction highlight
	for cell in _contradiction_cells:
		var cell_rect := Rect2(
			origin + Vector2(cell.x * cell_size, cell.y * cell_size),
			Vector2(cell_size, cell_size)
		)
		draw_rect(cell_rect, Color(1.0, 0.3, 0.3, 0.4))

	# Hint highlight
	if _hint_cell != Vector2i(-1, -1):
		var cell_rect := Rect2(
			origin + Vector2(_hint_cell.x * cell_size, _hint_cell.y * cell_size),
			Vector2(cell_size, cell_size)
		)
		var hint_color := Color(0.2, 0.9, 0.4, 0.45) if not neon_mode else Color(0.0, 1.5, 0.7, 0.45)
		draw_rect(cell_rect, hint_color)

	# Grid lines
	var grid_line_color := line_color.darkened(0.5)
	if neon_mode:
		grid_line_color = tm.get_color("grid_line_thin")
	for c in range(grid_width + 1):
		var x := origin.x + c * cell_size
		draw_line(Vector2(x, origin.y), Vector2(x, origin.y + grid_height * cell_size), grid_line_color, LINE_WIDTH)
	for r in range(grid_height + 1):
		var y := origin.y + r * cell_size
		draw_line(Vector2(origin.x, y), Vector2(origin.x + grid_width * cell_size, y), grid_line_color, LINE_WIDTH)

	# Barriers
	_draw_barriers(origin, cell_size, neon_mode, palette_colors)

	# Path line (segments and joints)
	_draw_path(origin, cell_size, neon_mode, palette_colors)

	# Checkpoints
	_draw_checkpoints(origin, cell_size, neon_mode, is_dark, palette_colors)

	# Path head indicator (drawn after checkpoints so head-on-checkpoint stays unmistakable)
	_draw_path_head(origin, cell_size, neon_mode, is_dark)

	# Border
	var border_col := line_color
	if neon_mode:
		border_col = tm.get_color("grid_line_thick")
	draw_rect(grid_rect, border_col, false, BORDER_WIDTH)
	if neon_mode:
		var accent_sdr := _sdr_hue(border_col, Color(0.0, 0.9, 0.9))
		var outline_glow := Color(accent_sdr.r * 0.6, accent_sdr.g * 0.6, accent_sdr.b * 0.6, 0.25)
		draw_rect(Rect2(origin - Vector2(3, 3), Vector2(cell_size * grid_width + 6, cell_size * grid_height + 6)), outline_glow, false, 5.0)


func _draw_path(origin: Vector2, cell_size: float, neon_mode: bool, palette_colors: Dictionary) -> void:
	if _path.size() < 2:
		return
	var path_color := Color(0.18, 0.48, 0.92, 0.92)
	if neon_mode:
		var accent_sdr := _sdr_hue(palette_colors["text_primary"], Color(0.0, 0.95, 1.0))
		# Keep neon path luminous without excessive bloom flooding adjacent checkpoint digits
		path_color = Color(accent_sdr.r * 1.15, accent_sdr.g * 1.15, accent_sdr.b * 1.15, 0.95)
	var pw := cell_size * PATH_WIDTH_RATIO

	for i in range(_path.size() - 1):
		var a: Vector2i = _path[i]
		var b: Vector2i = _path[i + 1]
		var ca := origin + Vector2((a.x + 0.5) * cell_size, (a.y + 0.5) * cell_size)
		var cb := origin + Vector2((b.x + 0.5) * cell_size, (b.y + 0.5) * cell_size)
		if neon_mode:
			var glow_col := Color(path_color.r * 0.35, path_color.g * 0.35, path_color.b * 0.35, 0.28)
			draw_line(ca, cb, glow_col, pw * 1.9, true)
		draw_line(ca, cb, path_color, pw, true)

	# Smooth rounded joints at path vertices
	for i in range(_path.size()):
		var pt: Vector2i = _path[i]
		var c := origin + Vector2((pt.x + 0.5) * cell_size, (pt.y + 0.5) * cell_size)
		draw_circle(c, pw * 0.5, path_color, true, -1.0, true)


func _draw_path_head(origin: Vector2, cell_size: float, neon_mode: bool, is_dark: bool) -> void:
	if _path.is_empty():
		return
	var head: Vector2i = _path[_path.size() - 1]
	var center := origin + Vector2((head.x + 0.5) * cell_size, (head.y + 0.5) * cell_size)
	var head_color := Color(1.0, 0.82, 0.12, 1.0)
	if neon_mode:
		head_color = Color(1.35, 1.05, 0.1, 1.0)
	var separator_col := Color(0.02, 0.03, 0.06, 0.9) if (neon_mode or is_dark) else Color(0.1, 0.1, 0.1, 0.85)

	var on_checkpoint := false
	for cp in checkpoints:
		if int(cp.get("x", -1)) == head.x and int(cp.get("y", -1)) == head.y:
			on_checkpoint = true
			break

	if on_checkpoint:
		# Outer segmented halo ring outside the checkpoint badge so active endpoint is
		# unmistakably indicated without obscuring the checkpoint number.
		var badge_r := cell_size * get_checkpoint_radius_ratio(get_active_number_size())
		var halo_r := badge_r + maxf(cell_size * 0.075, 3.2)
		var seg_count := 8
		var seg_arc := TAU / float(seg_count)
		for s in range(seg_count):
			var a0 := float(s) * seg_arc + 0.08
			var a1 := a0 + seg_arc * 0.58
			draw_arc(center, halo_r, a0, a1, 12, separator_col, 4.2, true)
			draw_arc(center, halo_r, a0, a1, 12, head_color, 2.4, true)
	else:
		var pw := cell_size * PATH_WIDTH_RATIO
		var head_r := pw * 0.65
		draw_circle(center, head_r, head_color, true, -1.0, true)
		draw_arc(center, head_r, 0, TAU, 24, separator_col, 2.0, true)
		draw_circle(center, head_r * 0.35, separator_col, true, -1.0, true)


func _draw_checkpoints(
		origin: Vector2,
		cell_size: float,
		neon_mode: bool,
		is_dark: bool,
		palette_colors: Dictionary) -> void:
	var font := ThemeDB.fallback_font
	var style := get_active_checkpoint_style()
	var number_size := get_active_number_size()
	var radius := cell_size * get_checkpoint_radius_ratio(number_size)

	for cp in checkpoints:
		var cx := int(cp.get("x", 0))
		var cy := int(cp.get("y", 0))
		var cn := int(cp.get("n", 0))
		var center := origin + Vector2((cx + 0.5) * cell_size, (cy + 0.5) * cell_size)

		var visited := false
		for cell in _path:
			if cell.x == cx and cell.y == cy:
				visited = true
				break

		var colors := resolve_checkpoint_colors(visited, neon_mode, is_dark, style, palette_colors)
		var fill_color: Color = colors["fill"]
		var ring_color: Color = colors["ring"]
		var ring_glow: Color = colors["ring_glow"]
		var text_color: Color = colors["text"]
		var text_outline: Color = colors["text_outline"]
		var double_ring: bool = bool(colors["double_ring"])
		var ring_width: float = float(colors["ring_width"])
		var inner_ring_color: Color = colors["inner_ring"]
		var outer_separator: Color = colors["outer_separator"]

		# Subtle outer glow halo for neon ring styles
		if ring_glow.a > 0.01:
			draw_arc(center, radius + 1.5, 0, TAU, 36, ring_glow, ring_width + 3.0, true)

		# Dark separator halo around badge so bright path segments behind visited checkpoints
		# never muddy the badge perimeter
		if outer_separator.a > 0.01:
			draw_circle(center, radius + 1.5, outer_separator, true, -1.0, true)

		# Opaque badge interior (never HDR — guarantees crisp, washout-free numbers)
		draw_circle(center, radius, fill_color, true, -1.0, true)

		# Primary perimeter ring
		draw_arc(center, radius, 0, TAU, 36, ring_color, ring_width, true)

		# Secondary inner ring on visited checkpoints (non-color state cue for monochrome)
		if double_ring:
			var inner_r := maxf(radius - ring_width - 0.8, radius * 0.78)
			draw_arc(center, inner_r, 0, TAU, 32, inner_ring_color, 1.2, true)

		# Number label — auto-scaled for multi-digit numbers and baseline-centered
		var text := str(cn)
		var font_size := compute_checkpoint_font_size(font, text, cell_size, radius, number_size)
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var ascent := font.get_ascent(font_size)
		# Digits sit above the baseline with no descenders; cap height is ~0.72 * ascent.
		var text_pos := Vector2(
			center.x - text_size.x * 0.5,
			center.y + ascent * 0.36
		)
		if text_outline.a > 0.01:
			draw_string_outline(font, text_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 2, text_outline)
		draw_string(font, text_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)


func _draw_barriers(origin: Vector2, cell_size: float, neon_mode: bool, palette_colors: Dictionary) -> void:
	var barrier_color := Color(0.85, 0.16, 0.16, 1.0)
	if neon_mode:
		var err_sdr := _sdr_hue(palette_colors["text_error"], Color(1.0, 0.12, 0.16))
		barrier_color = Color(err_sdr.r * 1.9, err_sdr.g * 1.9, err_sdr.b * 1.9, 1.0)
	var bw := BARRIER_WIDTH

	for barrier in barriers:
		var r := int(barrier.get("r", 0))
		var c := int(barrier.get("c", 0))
		var dir := int(barrier.get("dir", 0))

		if dir == NumberPathLogic.DIR_RIGHT:
			# Barrier on the right edge of cell (c, r)
			var x := origin.x + (c + 1) * cell_size
			var y0 := origin.y + r * cell_size + 2.0
			var y1 := origin.y + (r + 1) * cell_size - 2.0
			draw_line(Vector2(x, y0), Vector2(x, y1), barrier_color, bw)
		elif dir == NumberPathLogic.DIR_DOWN:
			# Barrier on the bottom edge of cell (c, r)
			var y := origin.y + (r + 1) * cell_size
			var x0 := origin.x + c * cell_size + 2.0
			var x1 := origin.x + (c + 1) * cell_size - 2.0
			draw_line(Vector2(x0, y), Vector2(x1, y), barrier_color, bw)


# --- Contrast-safe checkpoint styling helpers (pure / unit-testable) ---

static func compute_checkpoint_font_size(
		font: Font,
		text: String,
		cell_size: float,
		radius: float,
		number_size: String = "normal") -> int:
	var base_ratio := 0.54 if number_size == "large" else 0.46
	var font_size := maxi(10, int(round(cell_size * base_ratio)))
	var max_width := radius * 1.44
	var text_w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if text_w > max_width and text_w > 0.0:
		font_size = maxi(9, int(floor(float(font_size) * (max_width / text_w))))
	return font_size


static func resolve_checkpoint_colors(
		visited: bool,
		is_neon: bool,
		is_dark: bool,
		style: String = "auto",
		palette_colors: Dictionary = {}) -> Dictionary:
	var bg: Color = palette_colors.get("cell_background", Color(0.06, 0.06, 0.14))
	var accent_raw: Color = palette_colors.get("text_primary", Color(0.0, 2.0, 1.6))
	var accent_sdr := _sdr_hue(accent_raw, Color(0.0, 0.92, 0.95))
	var dark_core := Color(
		clampf(bg.r * 0.45, 0.02, 0.05),
		clampf(bg.g * 0.45, 0.02, 0.06),
		clampf(bg.b * 0.60, 0.04, 0.10),
		1.0
	)
	var crisp_white := Color(0.96, 0.99, 1.0, 1.0)
	var crisp_black := Color(0.02, 0.04, 0.05, 1.0)
	var dark_outline := Color(0.01, 0.02, 0.04, 0.95)
	var no_glow := Color(0.0, 0.0, 0.0, 0.0)

	match style:
		"high_contrast":
			if not visited:
				return {
					"fill": Color(0.02, 0.02, 0.03, 1.0),
					"ring": Color(0.96, 0.96, 0.98, 1.0),
					"ring_glow": no_glow,
					"inner_ring": no_glow,
					"outer_separator": Color(0.0, 0.0, 0.0, 0.95),
					"text": Color(0.98, 0.98, 1.0, 1.0),
					"text_outline": Color(0.0, 0.0, 0.0, 0.95),
					"double_ring": false,
					"ring_width": 2.4,
				}
			if is_neon:
				# Keep dark interior in neon so additive path bloom never washes out strokes;
				# crisp white double ring distinguishes visited from unvisited unambiguously.
				return {
					"fill": Color(0.02, 0.02, 0.03, 1.0),
					"ring": Color(0.76, 0.78, 0.78, 1.0),
					"ring_glow": no_glow,
					"inner_ring": Color(0.70, 0.72, 0.74, 0.95),
					"outer_separator": Color(0.0, 0.0, 0.0, 1.0),
					"text": Color(0.98, 0.99, 1.0, 1.0),
					"text_outline": Color(0.0, 0.0, 0.0, 0.95),
					"double_ring": true,
					"ring_width": 2.4,
				}
			return {
				"fill": Color(0.97, 0.98, 0.98, 1.0),
				"ring": Color(0.02, 0.02, 0.03, 1.0),
				"ring_glow": no_glow,
				"inner_ring": Color(0.02, 0.02, 0.03, 0.85),
				"outer_separator": Color(0.02, 0.02, 0.03, 0.9),
				"text": Color(0.02, 0.02, 0.03, 1.0),
				"text_outline": Color(0.97, 0.98, 0.98, 0.8),
				"double_ring": true,
				"ring_width": 2.8,
			}

		"dark_core":
			var ring_col := Color(0.22, 0.82, 0.48, 1.0) if visited else (
				Color(accent_sdr.r * 1.25, accent_sdr.g * 1.25, accent_sdr.b * 1.25, 1.0)
				if is_neon else Color(0.18, 0.56, 0.95, 1.0)
			)
			if visited and is_neon:
				ring_col = Color(0.15, 1.25, 0.60, 1.0)
			return {
				"fill": Color(0.03, 0.08, 0.06, 1.0) if visited else dark_core,
				"ring": ring_col,
				"ring_glow": Color(ring_col.r * 0.45, ring_col.g * 0.45, ring_col.b * 0.45, 0.3) if is_neon else no_glow,
				"inner_ring": Color(0.22, 0.74, 0.44, 0.90) if visited else no_glow,
				"outer_separator": Color(0.02, 0.02, 0.05, 0.98),
				"text": crisp_white,
				"text_outline": dark_outline,
				"double_ring": visited,
				"ring_width": 2.4,
			}

		"solid_fill":
			if not visited:
				var fill_u := Color(0.07, 0.22, 0.54, 1.0)
				if is_neon:
					fill_u = Color(
						clampf(accent_sdr.r * 0.20, 0.03, 0.20),
						clampf(accent_sdr.g * 0.22, 0.05, 0.24),
						clampf(accent_sdr.b * 0.30, 0.08, 0.32),
						1.0
					)
				var txt_u := pick_contrast_text_color(fill_u)
				return {
					"fill": fill_u,
					"ring": Color(accent_sdr.r * 1.15, accent_sdr.g * 1.15, accent_sdr.b * 1.15, 1.0) if is_neon else Color(0.05, 0.15, 0.38, 1.0),
					"ring_glow": Color(accent_sdr.r * 0.4, accent_sdr.g * 0.4, accent_sdr.b * 0.4, 0.28) if is_neon else no_glow,
					"inner_ring": no_glow,
					"outer_separator": Color(0.02, 0.03, 0.07, 0.95) if (is_neon or is_dark) else no_glow,
					"text": txt_u,
					"text_outline": dark_outline if _relative_luminance(txt_u) > 0.5 else Color(fill_u.r, fill_u.g, fill_u.b, 0.7),
					"double_ring": false,
					"ring_width": 2.2,
				}
			# In neon mode, keep visited fill deep emerald so crisp white text maintains high
			# post-bloom contrast even directly on top of a glowing neon path.
			var fill_v := Color(0.02, 0.14, 0.07, 1.0) if is_neon else (
				Color(0.24, 0.80, 0.46, 1.0) if is_dark else Color(0.04, 0.37, 0.16, 1.0)
			)
			var txt_v := pick_contrast_text_color(fill_v)
			return {
				"fill": fill_v,
				"ring": Color(0.15, 1.25, 0.60, 1.0) if is_neon else (Color(0.05, 0.22, 0.10, 1.0) if is_dark else Color(0.02, 0.22, 0.08, 1.0)),
				"ring_glow": Color(0.10, 0.65, 0.32, 0.30) if is_neon else no_glow,
				"inner_ring": Color(0.22, 0.74, 0.44, 0.90) if is_neon else (Color(0.05, 0.22, 0.10, 0.85) if is_dark else Color(0.88, 0.98, 0.90, 0.90)),
				"outer_separator": Color(0.02, 0.04, 0.04, 0.98) if (is_neon or is_dark) else Color(1.0, 1.0, 1.0, 0.85),
				"text": txt_v,
				"text_outline": dark_outline if _relative_luminance(txt_v) > 0.5 else Color(fill_v.r, fill_v.g, fill_v.b, 0.7),
				"double_ring": true,
				"ring_width": 2.4,
			}

	# Default: "auto" — theme-native styling with high contrast and monochrome differentiation
	if is_neon:
		if not visited:
			var neon_ring := Color(accent_sdr.r * 1.20, accent_sdr.g * 1.20, accent_sdr.b * 1.20, 1.0)
			return {
				"fill": dark_core,
				"ring": neon_ring,
				"ring_glow": Color(accent_sdr.r * 0.45, accent_sdr.g * 0.45, accent_sdr.b * 0.45, 0.30),
				"inner_ring": no_glow,
				"outer_separator": Color(0.02, 0.02, 0.06, 0.95),
				"text": crisp_white,
				"text_outline": dark_outline,
				"double_ring": false,
				"ring_width": 2.2,
			}
		# Visited in Neon/Custom: opaque deep-emerald core with crisp white digits and a bold
		# glowing emerald double ring + dark separator moat. Keeping the core dark makes the
		# number physically immune to additive glow bloom from the neon path running underneath,
		# while the thick double ring + emerald glow cleanly differentiates visited checkpoints
		# in both color and monochrome.
		return {
			"fill": Color(0.02, 0.08, 0.05, 1.0),
			"ring": Color(0.16, 1.18, 0.56, 1.0),
			"ring_glow": Color(0.10, 0.58, 0.30, 0.28),
			"inner_ring": Color(0.22, 0.74, 0.44, 0.92),
			"outer_separator": Color(0.01, 0.03, 0.04, 1.0),
			"text": Color(0.95, 1.0, 0.97, 1.0),
			"text_outline": dark_outline,
			"double_ring": true,
			"ring_width": 2.4,
		}

	if is_dark:
		if not visited:
			return {
				"fill": Color(0.09, 0.14, 0.24, 1.0),
				"ring": Color(0.38, 0.74, 1.0, 1.0),
				"ring_glow": no_glow,
				"inner_ring": no_glow,
				"outer_separator": Color(0.05, 0.06, 0.10, 0.9),
				"text": crisp_white,
				"text_outline": dark_outline,
				"double_ring": false,
				"ring_width": 2.4,
			}
		return {
			"fill": Color(0.28, 0.82, 0.48, 1.0),
			"ring": Color(0.05, 0.22, 0.10, 1.0),
			"ring_glow": no_glow,
			"inner_ring": Color(0.05, 0.22, 0.10, 0.85),
			"outer_separator": Color(0.05, 0.08, 0.08, 0.9),
			"text": crisp_black,
			"text_outline": Color(0.32, 0.84, 0.52, 0.7),
			"double_ring": true,
			"ring_width": 2.4,
		}

	# Light theme
	if not visited:
		return {
			"fill": Color(0.99, 0.99, 1.0, 1.0),
			"ring": Color(0.10, 0.36, 0.80, 1.0),
			"ring_glow": no_glow,
			"inner_ring": no_glow,
			"outer_separator": Color(1.0, 1.0, 1.0, 0.85),
			"text": Color(0.05, 0.10, 0.24, 1.0),
			"text_outline": Color(1.0, 1.0, 1.0, 0.8),
			"double_ring": false,
			"ring_width": 2.5,
		}
	return {
		"fill": Color(0.04, 0.37, 0.16, 1.0),
		"ring": Color(0.02, 0.22, 0.08, 1.0),
		"ring_glow": no_glow,
		"inner_ring": Color(0.88, 0.98, 0.90, 0.90),
		"outer_separator": Color(1.0, 1.0, 1.0, 0.85),
		"text": Color(1.0, 1.0, 1.0, 1.0),
		"text_outline": Color(0.02, 0.16, 0.06, 0.85),
		"double_ring": true,
		"ring_width": 2.4,
	}


static func pick_contrast_text_color(fill: Color) -> Color:
	var dark_ink := Color(0.02, 0.04, 0.05, 1.0)
	var light_ink := Color(0.97, 0.99, 1.0, 1.0)
	return dark_ink if _contrast_ratio(fill, dark_ink) >= _contrast_ratio(fill, light_ink) else light_ink


static func _sdr_hue(c: Color, fallback: Color) -> Color:
	var peak := maxf(c.r, maxf(c.g, c.b))
	if peak <= 0.001:
		return fallback
	if peak <= 1.0:
		return Color(c.r, c.g, c.b, 1.0)
	return Color(c.r / peak, c.g / peak, c.b / peak, 1.0)


static func _srgb_to_linear(channel: float) -> float:
	var c := clampf(channel, 0.0, 1.0)
	if c <= 0.04045:
		return c / 12.92
	return pow((c + 0.055) / 1.055, 2.4)


static func _relative_luminance(c: Color) -> float:
	return 0.2126 * _srgb_to_linear(c.r) + 0.7152 * _srgb_to_linear(c.g) + 0.0722 * _srgb_to_linear(c.b)


static func _contrast_ratio(c1: Color, c2: Color) -> float:
	var l1 := _relative_luminance(c1)
	var l2 := _relative_luminance(c2)
	return (maxf(l1, l2) + 0.05) / (minf(l1, l2) + 0.05)
