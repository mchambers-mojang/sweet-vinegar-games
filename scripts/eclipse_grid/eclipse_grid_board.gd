class_name EclipseGridBoard
extends GlassBoard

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

const SOLAR := preload("res://assets/icons/solar_disc.svg")
const LUNAR := preload("res://assets/icons/lunar_disc.svg")
const CELL_PAD_FRAC := 0.08   ## Fraction of cell size used as padding around glyph
const GLYPH_ARM_FRAC := 0.20 ## Half-span of +/− arms relative to padded inner cell
const GLYPH_THICK_FRAC := 0.10
const REL_BADGE_RADIUS_FRAC := 0.24
const REL_BADGE_MIN_RADIUS := 6.0
const REL_BADGE_MAX_RADIUS := 18.0


func setup(sz: int, gv: Array[int], cr: Array[int], hr: Dictionary, vr: Dictionary) -> void:
	grid_size = sz
	_setup_tiles(sz, sz, Color("422340"))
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
	return grid_rect().size.x / grid_size if grid_size > 0 else 0.0


func _get_grid_origin() -> Vector2:
	return grid_rect().position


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
	if not grid_rect().has_point(pos):
		return -1
	var origin := _get_grid_origin()
	var col := int((pos.x - origin.x) / cs)
	var row := int((pos.y - origin.y) / cs)
	return row * grid_size + col


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	var cs := _get_cell_size()
	if cs < 1.0:
		return
	var origin := _get_grid_origin()
	var inner := cs * (1.0 - 2.0 * CELL_PAD_FRAC)
	var arm := inner * GLYPH_ARM_FRAC
	var stroke := inner * GLYPH_THICK_FRAC
	for i in cells.size():
		if cells[i] == EMPTY:
			continue
		var rect := Rect2(origin + Vector2(i % grid_size, i / grid_size) * cs, Vector2.ONE * cs)
		var center := rect.get_center()
		var plus := cells[i] == PLUS
		var ink := Color("421d39") if plus else Color("fff3c1")
		draw_texture_rect(SOLAR if plus else LUNAR, rect, false)
		if i < givens.size() and givens[i] != EMPTY:
			draw_circle(center, cs * 0.41, Color("ffe1ab"), false, maxf(1.4, cs * 0.034), true)
		draw_line(center - Vector2.RIGHT * arm, center + Vector2.RIGHT * arm, ink, stroke, true)
		if plus:
			draw_line(center - Vector2.DOWN * arm, center + Vector2.DOWN * arm, ink, stroke, true)
		if error_cells.has(i):
			var warning := MenuStyle.panel(Color.TRANSPARENT, roundi(cs * 0.14), Color("ff4966"))
			warning.set_border_width_all(maxi(2, roundi(cs * 0.065)))
			draw_style_box(warning, rect.grow(-cs * 0.035))
	_draw_relations(origin, cs)


func _get_relation_badge_radius(cs: float) -> float:
	return clampf(cs * REL_BADGE_RADIUS_FRAC, REL_BADGE_MIN_RADIUS, REL_BADGE_MAX_RADIUS)


func _get_relation_center(origin: Vector2, cs: float, cell: Vector2i, is_horizontal: bool) -> Vector2:
	if is_horizontal:
		return Vector2(origin.x + (cell.x + 1) * cs, origin.y + (cell.y + 0.5) * cs)
	return Vector2(origin.x + (cell.x + 0.5) * cs, origin.y + (cell.y + 1) * cs)


func _draw_relations(origin: Vector2, cs: float) -> void:
	var radius := _get_relation_badge_radius(cs)

	# Horizontal relations: drawn on the vertical edge between (col, row) and (col+1, row)
	for pos in h_relations.keys():
		var cell: Vector2i = pos
		var rel: int = h_relations[pos]
		var center := _get_relation_center(origin, cs, cell, true)
		_draw_relation_badge(center, radius, rel, _broken_h_rel_keys.has(pos))

	# Vertical relations: drawn on the horizontal edge between (col, row) and (col, row+1)
	for pos in v_relations.keys():
		var cell: Vector2i = pos
		var rel: int = v_relations[pos]
		var center := _get_relation_center(origin, cs, cell, false)
		_draw_relation_badge(center, radius, rel, _broken_v_rel_keys.has(pos))


func _draw_relation_badge(center: Vector2, radius: float, rel: int, broken: bool) -> void:
	draw_circle(center, radius, Color("160b26"), true, -1, true)
	draw_circle(center, radius * 0.9, Color("ff5168") if broken else Color("ffe5bb"), true, -1, true)
	_draw_relation_symbol(center, radius, rel, Color("231128"))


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
