class_name TentsBoard
extends GlassBoard

signal cell_tapped(index: int)
signal tent_toggled(index: int)
signal grass_swiped(indices: PackedInt32Array, target_state: int)

const TOOL_PLAY := 0
const TOOL_GRASS := 1

var logic: TentsLogic
var active_tool: int = TOOL_PLAY

var _bold := MenuStyle.bold()
var _hint_cell: int = -1
var _pulse: float = 0.0
var _tween: Tween

# Pointer tap / Grass-swipe state
var _drag_pointer: int = -1
var _drag_cells: Array[Vector2i] = []
var _last_drag_cell := Vector2i(-1, -1)
var _drag_start_state: int = TentsLogic.EMPTY


func _init() -> void:
	super(preload("res://shaders/tile_grid.gdshader"))


func _ready() -> void:
	super._ready()
	hidden.connect(_cancel_drag)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_EXIT_TREE:
		_cancel_drag()


func setup(model: TentsLogic) -> void:
	_cancel_drag()
	if _tween:
		_tween.kill()
		_tween = null
	logic = model
	_hint_cell = -1
	_pulse = 0.0
	if logic != null:
		var n := logic.puzzle.size
		_setup_tiles(n, n, Color("1f4933"))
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


## Reserve top and left gutters for column/row tent counts in the same rect
## used for GlassBoard tray placement, hit-testing, and replay previews.
func grid_rect() -> Rect2:
	var base := super.grid_rect()
	if logic == null:
		return base
	var n := logic.puzzle.size
	var gutter := base.size.x * 0.88 / (n + 0.88)
	return Rect2(base.position + Vector2.ONE * gutter, base.size - Vector2.ONE * gutter)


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
			if event.pressed and not event.canceled and _drag_cells.is_empty() \
					and grid_rect().has_point(event.position):
				var cell := _pos_to_cell(event.position)
				var idx := cell.y * logic.puzzle.size + cell.x
				if logic.can_edit(idx):
					tent_toggled.emit(idx)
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

	if not _drag_cells.is_empty() and pointer != _drag_pointer:
		return

	if canceled:
		_cancel_drag()
		accept_event()
		return

	if pressed:
		if not grid_rect().has_point(pos):
			return
		var cell := _pos_to_cell(pos)
		var idx := cell.y * logic.puzzle.size + cell.x
		if not logic.can_edit(idx):
			return
		_drag_pointer = pointer
		_last_drag_cell = cell
		_drag_cells = [cell]
		_drag_start_state = logic.cells[idx]
		DragEffect.suppress()
		queue_redraw()
		accept_event()
	elif not _drag_cells.is_empty():
		if grid_rect().has_point(pos):
			_extend_drag(_pos_to_cell(pos))
		if released:
			var path := _drag_cells.duplicate()
			var start_state := _drag_start_state
			_cancel_drag()
			var n := logic.puzzle.size
			if path.size() == 1:
				var c0: Vector2i = path[0]
				cell_tapped.emit(c0.y * n + c0.x)
			else:
				var indices := PackedInt32Array()
				for c in path:
					indices.append(c.y * n + c.x)
				grass_swiped.emit(indices, TentsLogic.swipe_grass_target(start_state))
		accept_event()


func _extend_drag(cell: Vector2i) -> void:
	if cell == _last_drag_cell:
		return
	for step in Geometry2D.bresenham_line(_last_drag_cell, cell):
		if not _drag_cells.has(step):
			_drag_cells.append(step)
	_last_drag_cell = cell
	queue_redraw()


func _cancel_drag() -> void:
	if _drag_cells.is_empty():
		return
	_drag_cells.clear()
	_drag_pointer = -1
	DragEffect.unsuppress()
	queue_redraw()


func _badge_pair(base_bg: Color, min_ratio: float = 6.5) -> Array[Color]:
	var bg := base_bg.clamp()
	var white_c := ThemePalette.contrast_ratio(Color.WHITE, bg)
	var black_c := ThemePalette.contrast_ratio(Color.BLACK, bg)
	if white_c >= min_ratio:
		return [bg, Color.WHITE]
	if black_c >= min_ratio:
		return [bg, Color.BLACK]
	# Gently darken for crisp white ink while preserving the custom hue.
	for step in 8:
		bg = bg.darkened(0.14)
		if ThemePalette.contrast_ratio(Color.WHITE, bg) >= min_ratio:
			return [bg, Color.WHITE]
	return [Color("141a28"), Color.WHITE]


func _palette_colors() -> Dictionary:
	var custom := AppTheme.palette.is_custom()
	var err := AppTheme.custom_color("text_error", Color("d92646"))
	if custom:
		var paper := AppTheme.get_color("cell_background").clamp()
		var bg := AppTheme.get_color("background").clamp()
		var btn_bg := AppTheme.get_color("button_bg").clamp()
		var primary := AppTheme.get_color("text_primary").clamp()
		var secondary := AppTheme.get_color("text_secondary").clamp()
		var dark_paper := ThemePalette.is_dark_color(paper)
		var grass_bg := paper.lerp(secondary if not dark_paper else bg, 0.20)
		var grass_ink := primary if ThemePalette.contrast_ratio(primary, grass_bg) >= 4.5 else MenuStyle.on_accent(grass_bg)
		var tree_fill := secondary if ThemePalette.contrast_ratio(secondary, paper) >= 3.2 else primary
		var tree_outline := MenuStyle.on_accent(tree_fill)
		var tent_fill := primary
		if ThemePalette.contrast_ratio(tent_fill, paper) < 3.5:
			tent_fill = Color("ffb547") if dark_paper else Color("c94a1c")
		var tent_outline := MenuStyle.on_accent(tent_fill)
		# Separate open clue badges cleanly from the page background while keeping >= 6.5:1 ink contrast.
		var open_bg := btn_bg.lightened(0.18) if dark_paper else btn_bg.darkened(0.14)
		if ThemePalette.contrast_ratio(open_bg, bg) < 1.8:
			open_bg = Color("2a3548") if dark_paper else Color("cfd9e2")
		var target_ratio := 9.0 if AppTheme.uses_glow() else 6.5
		var open_pair := _badge_pair(open_bg, target_ratio)
		var clue_bg := open_pair[0]
		var clue_ink := primary if ThemePalette.contrast_ratio(primary, clue_bg) >= target_ratio else open_pair[1]
		var met_pair := _badge_pair(secondary, target_ratio)
		var over_pair := _badge_pair(err, target_ratio)
		return {
			"tile": paper,
			"grass_bg": grass_bg,
			"grass_ink": grass_ink,
			"grid": Color(grass_ink, 0.26),
			"tree_fill": tree_fill,
			"tree_hi": tree_fill.lightened(0.22),
			"tree_outline": tree_outline,
			"trunk": Color("5e3d24") if not dark_paper else Color("c89d76"),
			"tent_fill": tent_fill,
			"tent_door": tent_outline,
			"tent_outline": tent_outline,
			"clue_bg": clue_bg,
			"clue_ink": clue_ink,
			"met_bg": met_pair[0],
			"met_ink": met_pair[1],
			"over_bg": over_pair[0],
			"over_ink": over_pair[1],
			"err": err,
			"hint": secondary,
		}
	if AppTheme.is_neon:
		return {
			"tile": Color("132620"),
			"grass_bg": Color("1b3d2f"),
			"grass_ink": Color("8cf2b8"),
			"grid": Color("396b57"),
			"tree_fill": Color("27a866"),
			"tree_hi": Color("6ef0a4"),
			"tree_outline": Color("071710"),
			"trunk": Color("b87b4a"),
			"tent_fill": Color("ffb247"),
			"tent_door": Color("2b1507"),
			"tent_outline": Color("140a04"),
			"clue_bg": Color("264152"),
			"clue_ink": Color("f5fff9"),
			"met_bg": Color("094d2f"),
			"met_ink": Color("ffffff"),
			"over_bg": Color("8f1128"),
			"over_ink": Color("ffffff"),
			"err": Color("ff4763"),
			"hint": Color("55f2c5"),
		}
	if AppTheme.is_dark:
		return {
			"tile": Color("1c2b24"),
			"grass_bg": Color("244032"),
			"grass_ink": Color("90e4b2"),
			"grid": Color("476657"),
			"tree_fill": Color("2fa363"),
			"tree_hi": Color("68db98"),
			"tree_outline": Color("0a1711"),
			"trunk": Color("b57b4a"),
			"tent_fill": Color("f5a63d"),
			"tent_door": Color("2a1408"),
			"tent_outline": Color("170b04"),
			"clue_bg": Color("2d4658"),
			"clue_ink": Color("f7fffb"),
			"met_bg": Color("0b5233"),
			"met_ink": Color("ffffff"),
			"over_bg": Color("96142b"),
			"over_ink": Color("ffffff"),
			"err": Color("ff4f6a"),
			"hint": Color("32d4a5"),
		}
	return {
		"tile": Color("f4f2e6"),
		"grass_bg": Color("d5ebd9"),
		"grass_ink": Color("185c37"),
		"grid": Color("97ab9c"),
		"tree_fill": Color("1d7a46"),
		"tree_hi": Color("3da368"),
		"tree_outline": Color("0c361e"),
		"trunk": Color("6e4323"),
		"tent_fill": Color("e06824"),
		"tent_door": Color("260f05"),
		"tent_outline": Color("260f05"),
		"clue_bg": Color("244038"),
		"clue_ink": Color("ffffff"),
		"met_bg": Color("0d5936"),
		"met_ink": Color("ffffff"),
		"over_bg": Color("96142c"),
		"over_ink": Color("ffffff"),
		"err": Color("c91c3b"),
		"hint": Color("0b8a6a"),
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
	_draw_clue_gutters(grid, side, pal)

	var pad := maxf(1.2, side * 0.032)
	var radius := maxi(3, roundi(side * 0.14))
	var previewing := _drag_cells.size() > 1
	var preview_target := TentsLogic.swipe_grass_target(_drag_start_state)

	for i in logic.cells.size():
		var col := i % n
		var row := i / n
		var cell := Vector2i(col, row)
		var full := Rect2(grid.position + Vector2(col * side, row * side), Vector2(side, side))
		var tile := full.grow(-pad)
		var center := tile.get_center()
		var is_tree := logic.puzzle.trees[i] == 1
		var state := logic.cells[i]

		var is_preview_cell := previewing and not is_tree and state != TentsLogic.TENT and _drag_cells.has(cell)
		var shown_state := preview_target if is_preview_cell else state

		var bg: Color = pal["grass_bg"] if shown_state == TentsLogic.GRASS else pal["tile"]
		var box := MenuStyle.panel(bg, radius, pal["grid"])
		draw_style_box(box, tile)

		if is_tree:
			_draw_tree(center, side, pal)
		elif is_preview_cell:
			_draw_swipe_preview(center, side, preview_target, pal)
		elif state == TentsLogic.GRASS:
			_draw_grass_tuft(center, side, pal["grass_ink"])
		elif state == TentsLogic.TENT:
			_draw_tent(center, side, pal)
			if logic.touching_conflicts[i] != 0 or logic.orphan_conflicts[i] != 0:
				_draw_tent_conflict(tile, side, pal["err"])

		if i == _hint_cell and _pulse > 0.0:
			var h_col := Color(pal["hint"], _pulse)
			var outline := Color(MenuStyle.on_accent(pal["hint"]), _pulse * 0.9)
			var h_rect := tile.grow(-side * 0.04)
			draw_rect(h_rect, outline, false, maxf(3.5, side * 0.095))
			draw_rect(h_rect, h_col, false, maxf(2.0, side * 0.055))

	if logic.has_touching_conflict:
		_draw_touching_links(grid, side, pal["err"])

	if _drag_cells.size() == 1 and _drag_start_state != TentsLogic.TENT:
		_draw_swipe_cues(_drag_cells[0], grid, side, pal)


func _draw_clue_gutters(grid: Rect2, side: float, pal: Dictionary) -> void:
	var n := logic.puzzle.size
	var badge_w := side * 0.78
	var badge_h := side * 0.72
	var radius := maxi(4, roundi(side * 0.18))
	var font_size := maxi(11, roundi(side * 0.44))
	var baseline := (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5

	for r in n:
		var center := Vector2(grid.position.x - side * 0.46, grid.position.y + (r + 0.5) * side)
		_draw_clue_badge(
			center, Vector2(badge_w, badge_h), radius, font_size, baseline,
			logic.puzzle.row_clues[r],
			logic.row_met[r] != 0,
			logic.row_over[r] != 0,
			pal
		)
	for c in n:
		var center := Vector2(grid.position.x + (c + 0.5) * side, grid.position.y - side * 0.46)
		_draw_clue_badge(
			center, Vector2(badge_w, badge_h), radius, font_size, baseline,
			logic.puzzle.col_clues[c],
			logic.col_met[c] != 0,
			logic.col_over[c] != 0,
			pal
		)


func _draw_clue_badge(
		center: Vector2,
		extent: Vector2,
		radius: int,
		font_size: int,
		baseline: float,
		target: int,
		met: bool,
		over: bool,
		pal: Dictionary) -> void:
	var bg: Color = pal["over_bg"] if over else (pal["met_bg"] if met else pal["clue_bg"])
	var ink: Color = pal["over_ink"] if over else (pal["met_ink"] if met else pal["clue_ink"])
	var border := Color(ink, 0.45) if (met or over) else Color(pal["clue_ink"], 0.25)
	var box := MenuStyle.panel(bg, radius, border)
	if over:
		box.set_border_width_all(2)
	var rect := Rect2(center - extent * 0.5, extent)
	draw_style_box(box, rect)

	var text := "%d!" % target if over else str(target)
	var x_shift := -extent.x * 0.13 if met else 0.0
	draw_string(
		_bold,
		Vector2(rect.position.x + x_shift, center.y + baseline),
		text,
		HORIZONTAL_ALIGNMENT_CENTER,
		extent.x,
		font_size,
		ink
	)
	if met:
		var ck := center + Vector2(extent.x * 0.24, extent.y * 0.04)
		var s := minf(extent.x, extent.y)
		var pts := PackedVector2Array([
			ck + Vector2(-s * 0.12, 0.0),
			ck + Vector2(-s * 0.03, s * 0.10),
			ck + Vector2(s * 0.13, -s * 0.10),
		])
		draw_polyline(pts, ink, maxf(1.6, s * 0.075), true)


func _draw_tree(center: Vector2, side: float, pal: Dictionary) -> void:
	var outline: Color = pal["tree_outline"]
	var fill: Color = pal["tree_fill"]
	var hi: Color = pal["tree_hi"]
	var trunk_w := side * 0.14
	var trunk_h := side * 0.18
	var trunk := Rect2(center + Vector2(-trunk_w * 0.5, side * 0.17), Vector2(trunk_w, trunk_h))
	draw_rect(trunk.grow(maxf(1.0, side * 0.025)), outline, true)
	draw_rect(trunk, pal["trunk"], true)

	# Lower pine tier
	var low := PackedVector2Array([
		center + Vector2(0.0, -side * 0.16),
		center + Vector2(side * 0.34, side * 0.21),
		center + Vector2(-side * 0.34, side * 0.21),
	])
	# Upper pine tier
	var top := PackedVector2Array([
		center + Vector2(0.0, -side * 0.36),
		center + Vector2(side * 0.26, -side * 0.01),
		center + Vector2(-side * 0.26, -side * 0.01),
	])
	var stroke := maxf(1.5, side * 0.042)
	draw_colored_polygon(low, fill)
	draw_polyline(PackedVector2Array([low[0], low[1], low[2], low[0]]), outline, stroke, true)
	draw_colored_polygon(top, hi)
	draw_polyline(PackedVector2Array([top[0], top[1], top[2], top[0]]), outline, stroke, true)


func _draw_tent(center: Vector2, side: float, pal: Dictionary) -> void:
	var outline: Color = pal["tent_outline"]
	var fill: Color = pal["tent_fill"]
	var door_col: Color = pal["tent_door"]
	var stroke := maxf(1.6, side * 0.048)

	# Tiny crossed tent poles above the ridge
	draw_line(center + Vector2(-side * 0.06, -side * 0.36), center + Vector2(side * 0.05, -side * 0.23), outline, stroke, true)
	draw_line(center + Vector2(side * 0.06, -side * 0.36), center + Vector2(-side * 0.05, -side * 0.23), outline, stroke, true)

	# Wide A-frame canvas body
	var body := PackedVector2Array([
		center + Vector2(0.0, -side * 0.28),
		center + Vector2(side * 0.35, side * 0.28),
		center + Vector2(-side * 0.35, side * 0.28),
	])
	draw_colored_polygon(body, fill)
	draw_polyline(PackedVector2Array([body[0], body[1], body[2], body[0]]), outline, stroke, true)

	# Dark triangular entrance flap (high-contrast internal shape cue)
	var door := PackedVector2Array([
		center + Vector2(0.0, -side * 0.04),
		center + Vector2(side * 0.13, side * 0.28),
		center + Vector2(-side * 0.13, side * 0.28),
	])
	draw_colored_polygon(door, door_col)


func _draw_grass_tuft(center: Vector2, side: float, color: Color) -> void:
	var stroke := maxf(1.6, side * 0.052)
	var base_y := center.y + side * 0.15
	draw_line(Vector2(center.x, base_y), Vector2(center.x, center.y - side * 0.15), color, stroke, true)
	draw_line(Vector2(center.x - side * 0.05, base_y), Vector2(center.x - side * 0.19, center.y - side * 0.06), color, stroke, true)
	draw_line(Vector2(center.x + side * 0.05, base_y), Vector2(center.x + side * 0.19, center.y - side * 0.06), color, stroke, true)
	draw_line(Vector2(center.x - side * 0.18, base_y + side * 0.02), Vector2(center.x + side * 0.18, base_y + side * 0.02), Color(color, 0.7), stroke * 0.8, true)


func _draw_swipe_preview(center: Vector2, side: float, target: int, pal: Dictionary) -> void:
	var radius := side * 0.30
	var ink: Color = pal["grass_ink"]
	if target == TentsLogic.GRASS:
		_draw_grass_tuft(center, side, ink)
		draw_circle(center, radius, ink, false, maxf(1.5, side * 0.045), true)
	else:
		draw_circle(center, radius, Color(ink, 0.7), false, maxf(1.6, side * 0.05), true)
		var d := side * 0.12
		draw_line(center + Vector2(-d, -d), center + Vector2(d, d), ink, maxf(1.5, side * 0.045), true)
		draw_line(center + Vector2(d, -d), center + Vector2(-d, d), ink, maxf(1.5, side * 0.045), true)


func _draw_swipe_cues(cell: Vector2i, grid: Rect2, side: float, pal: Dictionary) -> void:
	var n := logic.puzzle.size
	var center := grid.position + (Vector2(cell) + Vector2(0.5, 0.5)) * side
	var ink: Color = pal["grass_ink"]
	var outline := MenuStyle.on_accent(ink)
	for dir: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var nxt := cell + dir
		if nxt.x < 0 or nxt.y < 0 or nxt.x >= n or nxt.y >= n:
			continue
		var axis := Vector2(dir) * side
		var tip := center + axis * 0.68
		var base := tip - axis * 0.09
		var wing := axis.orthogonal() * 0.10
		var arrow := PackedVector2Array([base - wing, tip, base + wing])
		draw_polyline(arrow, outline, maxf(2.4, side * 0.095), true)
		draw_polyline(arrow, ink, maxf(1.4, side * 0.048), true)


func _draw_tent_conflict(tile: Rect2, side: float, err: Color) -> void:
	var inset := tile.grow(-side * 0.04)
	var ink := MenuStyle.on_accent(err)
	var stroke := maxf(2.0, side * 0.06)
	draw_rect(inset, ink, false, stroke * 1.5)
	draw_rect(inset, err, false, stroke)
	var badge := Vector2(tile.end.x - side * 0.19, tile.position.y + side * 0.19)
	draw_circle(badge, side * 0.15, ink, true, -1.0, true)
	draw_circle(badge, side * 0.125, err, true, -1.0, true)
	draw_line(badge + Vector2(0, -side * 0.068), badge + Vector2(0, side * 0.018),
			ink, maxf(1.5, side * 0.042), true)
	draw_circle(badge + Vector2(0, side * 0.062), maxf(1.2, side * 0.024), ink, true, -1.0, true)


func _draw_touching_links(grid: Rect2, side: float, err: Color) -> void:
	var n := logic.puzzle.size
	var outline := MenuStyle.on_accent(err)
	for i in logic.cells.size():
		if logic.cells[i] != TentsLogic.TENT or logic.touching_conflicts[i] == 0:
			continue
		var a := grid.position + Vector2(i % n + 0.5, i / n + 0.5) * side
		for nb in logic.puzzle.king_neighbors[i]:
			if nb > i and logic.cells[nb] == TentsLogic.TENT:
				var b := grid.position + Vector2(nb % n + 0.5, nb / n + 0.5) * side
				draw_dashed_line(a, b, outline, maxf(3.0, side * 0.11), side * 0.13)
				draw_dashed_line(a, b, err, maxf(1.8, side * 0.065), side * 0.13)
