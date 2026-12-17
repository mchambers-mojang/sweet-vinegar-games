class_name EclipseGridBoard
extends Control

## Eclipse Grid board UI — draws the grid, cells, and relation clues; handles tap input.
##
## Accessibility: an invisible Button child is maintained for every cell so that
## screen readers can announce the cell state and relation clues.  These buttons
## have MOUSE_FILTER_IGNORE so they never intercept pointer events; focus handling
## and tap routing are done by the board's own _gui_input.

signal cell_tapped(index: int)

var grid_size: int = 0
var givens: Array[int] = []
var cells: Array[int] = []
var h_relations: Dictionary = {}
var v_relations: Dictionary = {}
var error_cells: Array[int] = []

## Sets of broken relation keys (Vector2i positions) for error highlighting.
var _broken_h_rel_keys: Dictionary = {}  ## {Vector2i: true} for broken horizontal relations
var _broken_v_rel_keys: Dictionary = {}  ## {Vector2i: true} for broken vertical relations

## Invisible accessibility buttons — one per cell, rebuilt on setup().
var _cell_buttons: Array[Button] = []

const EMPTY := EclipseGridSolver.EMPTY
const PLUS  := EclipseGridSolver.PLUS
const MINUS := EclipseGridSolver.MINUS
const EQ    := EclipseGridSolver.EQ
const NEQ   := EclipseGridSolver.NEQ

const BORDER_WIDTH := 2.0
const CELL_PAD_FRAC := 0.08   ## Fraction of cell size used as padding around glyph
const GLYPH_ARM_FRAC := 0.265 ## Half-span of +/− arms relative to padded inner cell
const GLYPH_THICK_FRAC := 0.17
const REL_BADGE_RADIUS_FRAC := 0.24
const REL_BADGE_MIN_RADIUS := 6.0
const REL_BADGE_MAX_RADIUS := 18.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	if AppTheme and not AppTheme.theme_changed.is_connected(_on_theme_changed):
		AppTheme.theme_changed.connect(_on_theme_changed)


func _exit_tree() -> void:
	if AppTheme and AppTheme.theme_changed.is_connected(_on_theme_changed):
		AppTheme.theme_changed.disconnect(_on_theme_changed)


func _on_theme_changed(_is_dark: bool) -> void:
	queue_redraw()


func setup(sz: int, gv: Array[int], cr: Array[int], hr: Dictionary, vr: Dictionary) -> void:
	grid_size = sz
	givens = gv.duplicate()
	cells = cr.duplicate()
	h_relations = hr
	v_relations = vr
	error_cells.clear()
	_broken_h_rel_keys.clear()
	_broken_v_rel_keys.clear()
	_rebuild_cell_buttons()
	queue_redraw()


func update_cells(cr: Array[int]) -> void:
	cells = cr.duplicate()
	_update_cell_button_texts()
	queue_redraw()


func update_errors(errs: Array[int]) -> void:
	error_cells = errs.duplicate()
	queue_redraw()


## Update which relation clues are currently violated.
## broken is the Array[Array] returned by EclipseGridLogic.get_broken_relations():
## each element is [left_cell_idx, right_cell_idx, is_horizontal: bool].
func update_error_relations(broken: Array[Array]) -> void:
	_broken_h_rel_keys.clear()
	_broken_v_rel_keys.clear()
	for entry in broken:
		if entry.size() < 3:
			continue
		var li: int = int(entry[0])
		var is_h: bool = bool(entry[2])
		if is_h:
			var r := li / grid_size
			var c := li % grid_size
			_broken_h_rel_keys[Vector2i(c, r)] = true
		else:
			var r := li / grid_size
			var c := li % grid_size
			_broken_v_rel_keys[Vector2i(c, r)] = true
	queue_redraw()


# ---------------------------------------------------------------------------
# Accessibility
# ---------------------------------------------------------------------------

## Rebuild invisible Button children used by screen readers.
func _rebuild_cell_buttons() -> void:
	for btn in _cell_buttons:
		if is_instance_valid(btn):
			btn.queue_free()
	_cell_buttons.clear()
	for idx in grid_size * grid_size:
		var btn := Button.new()
		btn.flat = true
		# Invisible to pointer; keyboard / AT navigation still works.
		btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.focus_mode = Control.FOCUS_NONE
		btn.self_modulate = Color(0.0, 0.0, 0.0, 0.0)
		btn.text = _cell_accessible_text(idx)
		add_child(btn)
		_cell_buttons.append(btn)


## Update accessible text for each cell without rebuilding the node tree.
func _update_cell_button_texts() -> void:
	for i in mini(cells.size(), _cell_buttons.size()):
		if is_instance_valid(_cell_buttons[i]):
			_cell_buttons[i].text = _cell_accessible_text(i)


## Return a human-readable description of the cell at flat index `idx`.
func _cell_accessible_text(idx: int) -> String:
	if grid_size <= 0:
		return ""
	var row := idx / grid_size
	var col := idx % grid_size
	var val: int = cells[idx] if idx < cells.size() else EMPTY
	var is_given: bool = idx < givens.size() and givens[idx] != EMPTY

	var glyph: String
	match val:
		PLUS:  glyph = "plus"
		MINUS: glyph = "minus"
		_:     glyph = "empty"

	var parts: Array[String] = [glyph]
	if is_given:
		parts.append("given")

	var pos := Vector2i(col, row)
	# Horizontal clues
	if h_relations.has(pos):
		parts.append("right neighbor %s" % ("equals" if h_relations[pos] == EQ else "not-equals"))
	if col > 0 and h_relations.has(Vector2i(col - 1, row)):
		parts.append("left neighbor %s" % ("equals" if h_relations[Vector2i(col - 1, row)] == EQ else "not-equals"))
	# Vertical clues
	if v_relations.has(pos):
		parts.append("below neighbor %s" % ("equals" if v_relations[pos] == EQ else "not-equals"))
	if row > 0 and v_relations.has(Vector2i(col, row - 1)):
		parts.append("above neighbor %s" % ("equals" if v_relations[Vector2i(col, row - 1)] == EQ else "not-equals"))

	return "Row %d col %d: %s" % [row + 1, col + 1, ", ".join(parts)]


# ---------------------------------------------------------------------------
# Layout helpers
# ---------------------------------------------------------------------------

func _get_cell_size() -> float:
	if grid_size <= 0:
		return 0.0
	var avail_w := size.x - BORDER_WIDTH * 2
	var avail_h := size.y - BORDER_WIDTH * 2
	return minf(avail_w / grid_size, avail_h / grid_size)


func _get_grid_origin() -> Vector2:
	var cs := _get_cell_size()
	if cs <= 0:
		return Vector2.ZERO
	var gw := cs * grid_size
	var gh := cs * grid_size
	return Vector2((size.x - gw) / 2.0, (size.y - gh) / 2.0)


func get_cell_rect(col: int, row: int) -> Rect2:
	var cs := _get_cell_size()
	var origin := _get_grid_origin()
	return Rect2(origin + Vector2(col * cs, row * cs), Vector2(cs, cs))


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	var pos := Vector2.ZERO
	var fired := false

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			pos = st.position
			fired = true
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			pos = mb.position
			fired = true

	if not fired or grid_size <= 0:
		return

	var index := _position_to_index(pos)
	if index < 0:
		return

	cell_tapped.emit(index)
	accept_event()


func _position_to_index(pos: Vector2) -> int:
	var cs := _get_cell_size()
	if grid_size <= 0 or cs <= 0.0:
		return -1
	var origin := _get_grid_origin()
	var grid_rect := Rect2(origin, Vector2.ONE * cs * grid_size)
	if not grid_rect.has_point(pos):
		return -1
	var col := int((pos.x - origin.x) / cs)
	var row := int((pos.y - origin.y) / cs)
	return row * grid_size + col


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	if grid_size <= 0:
		return

	var cs := _get_cell_size()
	var origin := _get_grid_origin()
	var tm := AppTheme
	var bg := tm.get_color("cell_background")
	var grid_rect := Rect2(origin, Vector2(cs * grid_size, cs * grid_size))
	var neon := tm.is_neon

	# Background
	draw_rect(grid_rect, bg)

	# Cells
	for r in grid_size:
		for c in grid_size:
			var idx: int = r * grid_size + c
			var v: int = cells[idx] if idx < cells.size() else EMPTY
			var is_given: bool = idx < givens.size() and givens[idx] != EMPTY
			var is_error: bool = error_cells.has(idx)
			_draw_cell(origin, cs, r, c, v, is_given, is_error, neon)

	# Grid lines (drawn before relation clues so lines never cross clue symbols)
	_draw_grid_lines(origin, cs, neon)

	# Relation clues (drawn last, on top of cells and grid lines)
	_draw_relations(origin, cs, neon)


func _draw_cell(
		origin: Vector2,
		cs: float,
		row: int,
		col: int,
		value: int,
		is_given: bool,
		is_error: bool,
		neon: bool) -> void:
	var cell_pos := origin + Vector2(col * cs, row * cs)
	var cell_rect := Rect2(cell_pos, Vector2(cs, cs))
	var tm := AppTheme

	# Error highlight
	if is_error and value != EMPTY:
		var err_color := Color(1.0, 0.3, 0.3, 0.35) if not neon else Color(1.5, 0.2, 0.2, 0.3)
		draw_rect(cell_rect, err_color)

	# Given highlight
	if is_given and value != EMPTY:
		var given_bg := tm.get_color("cell_given")
		if neon:
			given_bg = Color(0.1, 0.1, 0.3, 0.4)
		draw_rect(cell_rect, given_bg)

	if value == EMPTY:
		return

	var pad := cs * CELL_PAD_FRAC
	var inner := Rect2(cell_pos + Vector2(pad, pad), Vector2(cs - pad * 2, cs - pad * 2))

	if value == PLUS:
		_draw_plus(inner, is_given, neon)
	else:
		_draw_minus(inner, is_given, neon)


func _draw_plus(rect: Rect2, is_given: bool, neon: bool) -> void:
	var tm := AppTheme
	var color := tm.get_color("text_given")
	if neon:
		color = Color(0.0, 1.5, 1.5)
	if is_given:
		color = color.lightened(0.1)

	var cx := rect.position.x + rect.size.x * 0.5
	var cy := rect.position.y + rect.size.y * 0.5
	var arm := rect.size.x * GLYPH_ARM_FRAC
	var thick := maxf(rect.size.x * GLYPH_THICK_FRAC, 2.0)

	# Horizontal bar
	draw_rect(Rect2(cx - arm, cy - thick * 0.5, arm * 2, thick), color)
	# Vertical bar
	draw_rect(Rect2(cx - thick * 0.5, cy - arm, thick, arm * 2), color)

	if neon:
		var glow := Color(color.r * 0.4, color.g * 0.4, color.b * 0.4, 0.25)
		draw_rect(Rect2(cx - arm - 2, cy - thick - 1, arm * 2 + 4, thick * 2 + 2), glow)
		draw_rect(Rect2(cx - thick - 1, cy - arm - 2, thick * 2 + 2, arm * 2 + 4), glow)


func _draw_minus(rect: Rect2, is_given: bool, neon: bool) -> void:
	var tm := AppTheme
	var color := tm.get_color("text_placed")
	if neon:
		color = Color(1.5, 0.3, 1.5)
	if is_given:
		color = color.lightened(0.1)

	var cx := rect.position.x + rect.size.x * 0.5
	var cy := rect.position.y + rect.size.y * 0.5
	var arm := rect.size.x * GLYPH_ARM_FRAC
	var thick := maxf(rect.size.x * GLYPH_THICK_FRAC, 2.0)

	# Horizontal bar only
	draw_rect(Rect2(cx - arm, cy - thick * 0.5, arm * 2, thick), color)

	if neon:
		var glow := Color(color.r * 0.4, color.g * 0.4, color.b * 0.4, 0.25)
		draw_rect(Rect2(cx - arm - 2, cy - thick - 1, arm * 2 + 4, thick * 2 + 2), glow)


func _get_relation_badge_radius(cs: float) -> float:
	return clampf(cs * REL_BADGE_RADIUS_FRAC, REL_BADGE_MIN_RADIUS, REL_BADGE_MAX_RADIUS)


func _get_relation_center(origin: Vector2, cs: float, cell: Vector2i, is_horizontal: bool) -> Vector2:
	if is_horizontal:
		return Vector2(origin.x + (cell.x + 1) * cs, origin.y + (cell.y + 0.5) * cs)
	return Vector2(origin.x + (cell.x + 0.5) * cs, origin.y + (cell.y + 1) * cs)


func _draw_relations(origin: Vector2, cs: float, neon: bool) -> void:
	var radius := _get_relation_badge_radius(cs)

	# Horizontal relations: drawn on the vertical edge between (col, row) and (col+1, row)
	for pos in h_relations.keys():
		var cell: Vector2i = pos
		var rel: int = h_relations[pos]
		var center := _get_relation_center(origin, cs, cell, true)
		_draw_relation_badge(center, radius, rel, _broken_h_rel_keys.has(pos), neon)

	# Vertical relations: drawn on the horizontal edge between (col, row) and (col, row+1)
	for pos in v_relations.keys():
		var cell: Vector2i = pos
		var rel: int = v_relations[pos]
		var center := _get_relation_center(origin, cs, cell, false)
		_draw_relation_badge(center, radius, rel, _broken_v_rel_keys.has(pos), neon)


func _draw_relation_badge(
		center: Vector2,
		radius: float,
		rel: int,
		is_broken: bool,
		neon: bool) -> void:
	var tm := AppTheme
	var badge_bg: Color
	var badge_rim: Color
	var symbol_color: Color

	if is_broken:
		if neon:
			badge_bg = Color(0.28, 0.04, 0.08, 1.0)
			badge_rim = Color(1.3, 0.25, 0.28, 1.0)
			symbol_color = Color(1.45, 0.35, 0.35, 1.0)
		elif tm.is_dark:
			badge_bg = Color(0.32, 0.10, 0.12, 1.0)
			badge_rim = tm.get_color("text_error")
			symbol_color = Color(1.0, 0.55, 0.55, 1.0)
		else:
			badge_bg = Color(1.0, 0.90, 0.90, 1.0)
			badge_rim = tm.get_color("text_error")
			symbol_color = tm.get_color("text_error")
	elif neon:
		badge_bg = tm.get_color("cell_background").lightened(0.05)
		badge_bg.a = 1.0
		# Keep the rim below the 0.8 HDR bloom threshold so the symbol inside stays razor-sharp.
		badge_rim = Color(0.75, 0.70, 0.32, 1.0)
		symbol_color = Color(1.0, 0.94, 0.46, 1.0)
	elif tm.is_dark:
		badge_bg = tm.get_color("cell_background").lightened(0.10)
		badge_bg.a = 1.0
		badge_rim = Color(0.62, 0.62, 0.70, 1.0)
		symbol_color = Color(0.96, 0.96, 0.98, 1.0)
	else:
		badge_bg = Color(0.98, 0.98, 1.0, 1.0)
		badge_rim = Color(0.35, 0.35, 0.42, 1.0)
		symbol_color = tm.get_color("text_given")

	var rim_width := maxf(radius * 0.13, 1.2)
	draw_circle(center, radius, badge_bg)
	draw_arc(center, radius - rim_width * 0.5, 0.0, TAU, 32, badge_rim, rim_width, true)
	_draw_relation_symbol(center, radius, rel, symbol_color)


func _draw_relation_symbol(center: Vector2, radius: float, rel: int, color: Color) -> void:
	var bar_half_w := radius * 0.48
	var bar_thick := maxf(radius * 0.19, 1.8)
	var bar_offset := maxf(radius * 0.26, bar_thick * 1.25)

	# Top and bottom horizontal bars of '=' / '≠'
	draw_rect(Rect2(center.x - bar_half_w, center.y - bar_offset - bar_thick * 0.5,
			bar_half_w * 2.0, bar_thick), color)
	draw_rect(Rect2(center.x - bar_half_w, center.y + bar_offset - bar_thick * 0.5,
			bar_half_w * 2.0, bar_thick), color)

	if rel == NEQ:
		# Bold diagonal slash extending cleanly past both bars
		var slash_dx := radius * 0.35
		var slash_dy := radius * 0.62
		var slash_thick := maxf(radius * 0.19, 1.8)
		draw_line(
			Vector2(center.x - slash_dx, center.y + slash_dy),
			Vector2(center.x + slash_dx, center.y - slash_dy),
			color,
			slash_thick,
			true
		)


func _draw_grid_lines(origin: Vector2, cs: float, neon: bool) -> void:
	var tm := AppTheme
	var line_color := tm.get_color("grid_line_thin")
	var border_color := tm.get_color("grid_line_thick")

	for i in range(grid_size + 1):
		var x := origin.x + i * cs
		var y := origin.y + i * cs
		draw_line(Vector2(x, origin.y), Vector2(x, origin.y + grid_size * cs), line_color, 1.0)
		draw_line(Vector2(origin.x, y), Vector2(origin.x + grid_size * cs, y), line_color, 1.0)

	var grid_rect := Rect2(origin, Vector2(cs * grid_size, cs * grid_size))
	draw_rect(grid_rect, border_color, false, BORDER_WIDTH)

	if neon:
		var glow := Color(border_color.r * 0.4, border_color.g * 0.4, border_color.b * 0.4, 0.25)
		draw_rect(Rect2(origin - Vector2(3, 3), Vector2(cs * grid_size + 6, cs * grid_size + 6)), glow, false, 5.0)


## Flash all cells for the win celebration.
func flash_all(_color: Color, duration: float) -> void:
	var original := modulate
	modulate = Color(1.2, 1.1, 0.8)
	if AppTheme.is_neon:
		var cs := _get_cell_size()
		var orig := _get_grid_origin()
		EffectFactory.neon_burst(self, orig + Vector2(cs * grid_size * 0.5, cs * grid_size * 0.5),
				Color(0.0, 1.5, 1.5), 16, 1.4)
		AppTheme.screen_shake(8.0, 0.25)
	var t := create_tween()
	t.tween_interval(duration)
	t.tween_callback(func() -> void: modulate = original)
