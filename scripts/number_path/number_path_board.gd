class_name NumberPathBoard
extends GlassBoard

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
const PATH_WIDTH_RATIO := 0.30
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
	super()
	GameRulesRegistry.register_rules(GAME_ID, DEFAULT_RULES)
	if not GameRulesRegistry.rule_changed.is_connected(_on_rule_changed):
		GameRulesRegistry.rule_changed.connect(_on_rule_changed)


func _exit_tree() -> void:
	if GameRulesRegistry.rule_changed.is_connected(_on_rule_changed):
		GameRulesRegistry.rule_changed.disconnect(_on_rule_changed)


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
	_setup_tiles(w, h, Color("133b59"))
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
	if not grid_rect().has_point(screen_pos):
		return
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
	if not _dragging:
		return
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
	return grid_rect().size.x / grid_width


func _get_grid_origin() -> Vector2:
	return grid_rect().position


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
	var side := _get_cell_size()
	if side < 1.0 or not _tray.visible:
		return
	var origin := _get_grid_origin()
	var neon := AppTheme.is_neon
	var dark := AppTheme.is_dark
	var palette := {
		"cell_background": AppTheme.get_color("cell_background"),
		"text_primary": AppTheme.get_color("text_primary"),
	}
	if AppTheme.palette.is_custom():
		palette["text_secondary"] = AppTheme.get_color("text_secondary")
	var dot := AppTheme.custom_color("text_primary", Color("92e3ff8c"))
	var trail := AppTheme.custom_color("text_secondary", Color("21e6d436"))
	for y in grid_height:
		for x in grid_width:
			var center := origin + Vector2(x + 0.5, y + 0.5) * side
			draw_circle(center, side * 0.042, dot, true, -1, true)
	for cell in _path:
		draw_rect(Rect2(origin + Vector2(cell) * side, Vector2.ONE * side).grow(-1), trail)
	for cell in _contradiction_cells:
		var rect := Rect2(origin + Vector2(cell) * side, Vector2.ONE * side)
		var warning := AppTheme.custom_color("text_error", Color("ff334ba6"))
		draw_rect(rect, warning)
		_draw_mark(rect.get_center(), side, MenuStyle.on_accent(warning), true)
	if _hint_cell != Vector2i(-1, -1):
		var rect := Rect2(origin + Vector2(_hint_cell) * side, Vector2.ONE * side)
		var hint := AppTheme.custom_color("text_secondary", Color("43ff7599"))
		draw_rect(rect, hint)
		draw_rect(rect.grow(-side * 0.06), MenuStyle.on_accent(hint), false, side * 0.055)
	_draw_barriers(origin, side)
	_draw_path(origin, side)
	_draw_checkpoints(origin, side, neon, dark, palette)
	_draw_path_head(origin, side, neon, dark)


func _draw_path(origin: Vector2, side: float) -> void:
	if _path.size() < 2:
		return
	var points := PackedVector2Array()
	for i in _path.size():
		var center := origin + (Vector2(_path[i]) + Vector2.ONE * 0.5) * side
		if i == 0 or i == _path.size() - 1:
			points.append(center)
			continue
		var incoming := _path[i] - _path[i - 1]
		var outgoing := _path[i + 1] - _path[i]
		if incoming == outgoing:
			continue
		# Round off turns inside their own cell, without cutting across another tile.
		var start := center - Vector2(incoming) * side * 0.26
		var end := center + Vector2(outgoing) * side * 0.26
		for j in 7:
			var t := j / 6.0
			points.append(start.lerp(center, t).lerp(center.lerp(end, t), t))
	var width := side * PATH_WIDTH_RATIO
	if AppTheme.palette.is_custom():
		var tint := AppTheme.get_color("text_secondary").clamp()
		draw_polyline(points, Color(tint, 0.32), width * 1.7, true)
		draw_polyline(points, tint.darkened(0.32), width, true)
		draw_polyline(points, tint, width * 0.75, true)
		draw_polyline(points, tint.lightened(0.46), width * 0.28, true)
		return
	draw_polyline(points, Color("0ad6cb50"), width * 1.7, true)
	draw_polyline(points, Color("16babb"), width, true)
	draw_polyline(points, Color("81ffed"), width * 0.75, true)
	draw_polyline(points, Color("cefff5"), width * 0.28, true)


func _draw_barriers(origin: Vector2, side: float) -> void:
	var width := maxf(3.5, side * 0.09)
	var bar := AppTheme.custom_color("text_error", Color("ff6360"))
	var tip := bar.lightened(0.32) if AppTheme.palette.is_custom() else Color("ffb085")
	for barrier in barriers:
		var normal := Vector2.RIGHT if barrier.dir == NumberPathLogic.DIR_RIGHT else Vector2.DOWN
		var center := origin + (Vector2(barrier.c, barrier.r) + (Vector2.ONE + normal) * 0.5) * side
		var half := normal.orthogonal() * side * 0.41
		draw_line(center - half, center + half, Color("250f26"), width * 1.65, true)
		draw_line(center - half, center + half, bar, width, true)
		for cap: Vector2 in [center - half, center + half]:
			draw_circle(cap, width * 0.61, tip, true, -1, true)


func _draw_path_head(origin: Vector2, cell_size: float, neon_mode: bool, is_dark: bool) -> void:
	if _path.is_empty():
		return
	var head: Vector2i = _path[_path.size() - 1]
	var center := origin + Vector2((head.x + 0.5) * cell_size, (head.y + 0.5) * cell_size)
	var head_color := Color(1.0, 0.82, 0.12, 1.0)
	if neon_mode:
		head_color = AppTheme.custom_color("text_primary", Color(1.35, 1.05, 0.1, 1.0))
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

	# A custom trail and its visited checkpoints share a hue. Keep the double
	# ring and dark core even when both palette colors are identical.
	if visited and is_neon and style != "high_contrast" and palette_colors.has("text_secondary"):
		var trail := _sdr_hue(palette_colors.text_secondary, crisp_white)
		return {
			"fill": trail.darkened(0.85 if style == "solid_fill" else 0.92),
			"ring": trail,
			"ring_glow": Color(trail.darkened(0.55), 0.28) if style != "dark_core" else no_glow,
			"inner_ring": Color(trail.lightened(0.18), 0.92),
			"outer_separator": dark_outline,
			"text": crisp_white,
			"text_outline": dark_outline,
			"double_ring": true,
			"ring_width": 2.4,
		}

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
