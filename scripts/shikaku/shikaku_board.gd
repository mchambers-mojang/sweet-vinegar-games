class_name ShikakuBoard
extends GlassBoard

## The Shikaku grid UI — draws grid lines, anchors (area/shape clues), and placed rectangles.
## Accepts generalized anchor dictionaries { Vector2i -> {area: int, shape: int} }
## as well as legacy numbers dictionaries { Vector2i -> int } (auto-converted).

signal rectangle_placed(rect: Rect2i)
signal rectangle_tapped(index: int)
signal preview_changed(span: Vector2i)

var grid_width: int = 10
var grid_height: int = 10
## Primary anchor storage: { Vector2i -> {area: int, shape: int} }
var anchors: Dictionary = {}
var placed_rects: Array[Rect2i] = []
var rect_colors: Array[Color] = []
## Parallel flag array: true when the rect at the same index is a wrong placement.
var rect_is_wrong: Array[bool] = []

## Backward-compat computed property: { Vector2i -> int } for area-carrying anchors.
var numbers: Dictionary:
	get:
		var nums: Dictionary = {}
		for pos in anchors:
			var a: Dictionary = anchors[pos]
			var area: int = int(a.get("area", 0))
			if area > 0:
				nums[pos] = area
		return nums

# Drag state
var _dragging: bool = false
var _drag_start: Vector2i = Vector2i(-1, -1)
var _drag_end: Vector2i = Vector2i(-1, -1)
var _drag_preview: Rect2i = Rect2i()

const ERROR_COLOR := Color("ff8c87")
const PALETTE: Array[Color] = [
	Color("6ae6c5"), Color("ffcf62"), Color("75c7ff"), Color("c1e760"),
	Color("c1a9ff"), Color("ffad68"), Color("86efff"), Color("ffa8cf"),
]

var _color_index: int = 0
## Static tooltip text describing all anchors, set at setup time for screen readers.
var _full_anchor_description: String = ""


func _ready() -> void:
	super()
	add_to_group("debug_grid_source")


## Set up the board with generalized anchors or a legacy numbers dict.
## a: { Vector2i -> {area, shape} }  OR  { Vector2i -> int }  (auto-detected)
func setup(w: int, h: int, a: Dictionary) -> void:
	grid_width = w
	grid_height = h
	_setup_tiles(w, h, Color("104651"))
	anchors = _normalize_anchors(a)
	placed_rects.clear()
	rect_colors.clear()
	rect_is_wrong.clear()
	_color_index = 0
	# Build a static description of all anchor clues and set it as tooltip_text
	# so screen readers can access the full clue set without requiring mouse hover.
	_full_anchor_description = _build_anchor_description()
	tooltip_text = _full_anchor_description
	_setup_accessible_labels()
	queue_redraw()


## Convert legacy { Vector2i -> int } or mixed dicts to { Vector2i -> {area, shape} }.
func _normalize_anchors(a: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for pos in a.keys():
		var val = a[pos]
		if val is Dictionary:
			result[pos] = val
		elif val is int or val is float:
			result[pos] = {"area": int(val), "shape": ShikakuLogic.SHAPE_ABSENT}
	return result


## Build a human-readable description of all anchor clues for screen-reader accessibility.
func _build_anchor_description() -> String:
	var parts: PackedStringArray = []
	for pos in anchors.keys():
		var anchor: Dictionary = anchors[pos]
		var area: int = int(anchor.get("area", 0))
		var shape: int = int(anchor.get("shape", ShikakuLogic.SHAPE_ABSENT))
		var shape_name: String = str(ShikakuLogic.SHAPE_NAMES.get(shape, ""))
		var desc: String
		if area > 0 and shape != ShikakuLogic.SHAPE_ABSENT:
			desc = "%s, %d cells at (%d,%d)" % [shape_name, area, pos.x, pos.y]
		elif area > 0:
			desc = "%d cells at (%d,%d)" % [area, pos.x, pos.y]
		elif shape != ShikakuLogic.SHAPE_ABSENT:
			desc = "%s at (%d,%d)" % [shape_name, pos.x, pos.y]
		else:
			continue
		parts.append(desc)
	return "; ".join(parts)


## Build a description for a single anchor (used for per-anchor accessible labels).
func _build_single_anchor_description(anchor: Dictionary, pos: Vector2i) -> String:
	var area: int = int(anchor.get("area", 0))
	var shape: int = int(anchor.get("shape", ShikakuLogic.SHAPE_ABSENT))
	var shape_name: String = str(ShikakuLogic.SHAPE_NAMES.get(shape, ""))
	if area > 0 and shape != ShikakuLogic.SHAPE_ABSENT:
		return "%s, %d cells at (%d,%d)" % [shape_name, area, pos.x, pos.y]
	elif area > 0:
		return "%d cells at (%d,%d)" % [area, pos.x, pos.y]
	elif shape != ShikakuLogic.SHAPE_ABSENT:
		return "%s at (%d,%d)" % [shape_name, pos.x, pos.y]
	return ""


## Create (or recreate) per-anchor transparent Label controls so that screen
## readers can navigate directly to individual clues via keyboard focus (Tab).
## Each Label is invisible to sighted users but focusable and carries the clue
## text as its accessible name.
func _setup_accessible_labels() -> void:
	# Remove stale labels from a previous setup() call.
	# Use remove_child + queue_free so the node is immediately detached from the
	# tree (ensuring get_children() no longer returns it) while ownership cleanup
	# is deferred safely.
	for child in get_children():
		if child.is_in_group("shikaku_accessible_label"):
			remove_child(child)
			child.queue_free()
	for pos in anchors.keys():
		var anchor: Dictionary = anchors[pos]
		var desc := _build_single_anchor_description(anchor, pos)
		if desc.is_empty():
			continue
		var lbl := Label.new()
		lbl.add_to_group("shikaku_accessible_label")
		lbl.text = desc
		lbl.tooltip_text = desc
		lbl.focus_mode = Control.FOCUS_ALL
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Visually transparent: text colour with zero alpha so the label does
		# not obscure the drawn grid, but the control remains in the scene tree
		# and is discoverable by assistive technologies.
		lbl.add_theme_color_override("font_color", Color(0.0, 0.0, 0.0, 0.0))
		lbl.set_meta("anchor_pos", pos)
		add_child(lbl)
	_update_accessible_label_positions()


## Reposition all per-anchor accessible labels to match the current cell layout.
## Called on setup and whenever the board is resized.
func _update_accessible_label_positions() -> void:
	if grid_width <= 0 or grid_height <= 0:
		return
	var cell_size := _get_cell_size()
	var origin := _get_grid_origin()
	for child in get_children():
		if not child.is_in_group("shikaku_accessible_label"):
			continue
		var lbl: Label = child as Label
		var pos: Vector2i = lbl.get_meta("anchor_pos", Vector2i(-1, -1))
		if pos.x < 0:
			continue
		var cell_px := origin + Vector2(pos.x * cell_size, pos.y * cell_size)
		lbl.position = cell_px
		lbl.custom_minimum_size = Vector2(cell_size, cell_size)
		lbl.size = Vector2(cell_size, cell_size)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_update_accessible_label_positions()


## Mark which placed rects are wrong (not in the solution).
## Call this after any board state change to refresh the contradiction display.
func refresh_error_state(wrong_rects: Array[Rect2i]) -> void:
	rect_is_wrong.resize(placed_rects.size())
	for i in placed_rects.size():
		rect_is_wrong[i] = wrong_rects.has(placed_rects[i])
	queue_redraw()


func _get_cell_size() -> float:
	return grid_rect().size.x / grid_width


func _get_grid_origin() -> Vector2:
	return grid_rect().position


func get_cell_screen_rect(col: int, row: int) -> Rect2:
	var cell_size := _get_cell_size()
	var origin := _get_grid_origin()
	return Rect2(origin + Vector2(col * cell_size, row * cell_size), Vector2(cell_size, cell_size))


func get_cell_center(col: int, row: int) -> Vector2:
	return get_cell_screen_rect(col, row).get_center()


func screen_to_grid(local_pos: Vector2) -> Vector2i:
	return _pos_to_cell(local_pos)


func _pos_to_cell(pos: Vector2) -> Vector2i:
	var origin := _get_grid_origin()
	var cell_size := _get_cell_size()
	var col := int((pos.x - origin.x) / cell_size)
	var row := int((pos.y - origin.y) / cell_size)
	col = clampi(col, 0, grid_width - 1)
	row = clampi(row, 0, grid_height - 1)
	return Vector2i(col, row)


func debug_screen_to_grid(screen_pos: Vector2) -> Vector2i:
	var local_pos := screen_pos - global_position
	var origin := _get_grid_origin()
	var cell_size := _get_cell_size()
	var bounds := Rect2(origin, Vector2(cell_size * grid_width, cell_size * grid_height))
	if not bounds.has_point(local_pos):
		return Vector2i(-1, -1)
	return _pos_to_cell(local_pos)


func _gui_input(event: InputEvent) -> void:
	var touch_event: bool = false
	var pressed: bool = false
	var released: bool = false
	var pos := Vector2.ZERO
	var is_touch := DisplayServer.is_touchscreen_available()

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		touch_event = true
		pressed = st.pressed
		released = not st.pressed
		pos = st.position
	elif event is InputEventScreenDrag:
		if _dragging:
			var sd := event as InputEventScreenDrag
			_drag_end = _pos_to_cell(sd.position)
			_update_drag_preview()
			queue_redraw()
			accept_event()
		return
	elif event is InputEventMouseButton and not is_touch:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			touch_event = true
			pressed = mb.pressed
			released = not mb.pressed
			pos = mb.position
	elif event is InputEventMouseMotion and not is_touch:
		var mm := event as InputEventMouseMotion
		_update_anchor_tooltip(mm.position)
		if _dragging:
			_drag_end = _pos_to_cell(mm.position)
			_update_drag_preview()
			queue_redraw()
			accept_event()
		return

	if not touch_event:
		return

	if pressed:
		if not grid_rect().has_point(pos):
			return
		var cell := _pos_to_cell(pos)
		var tapped_idx := _find_rect_at(cell)
		if tapped_idx >= 0:
			rectangle_tapped.emit(tapped_idx)
			accept_event()
			return
		_dragging = true
		_drag_start = cell
		_drag_end = cell
		DragEffect.suppress()
		_update_drag_preview()
		queue_redraw()
		accept_event()
	elif released and _dragging:
		_dragging = false
		DragEffect.unsuppress()
		_drag_end = _pos_to_cell(pos)
		_update_drag_preview()
		if _drag_preview.size.x > 0 and _drag_preview.size.y > 0:
			if _drag_preview.size.x > 1 or _drag_preview.size.y > 1 or not is_touch:
				rectangle_placed.emit(_drag_preview)
		_drag_preview = Rect2i()
		preview_changed.emit(Vector2i.ZERO)
		queue_redraw()
		accept_event()


func _find_rect_at(cell: Vector2i) -> int:
	for i in range(placed_rects.size() - 1, -1, -1):
		if placed_rects[i].has_point(cell):
			return i
	return -1


## Update tooltip_text to describe the anchor clue (if any) under [param screen_pos].
## Falls back to the full board description when not hovering over a clue cell,
## so screen readers always have an accessible representation of all anchors.
func _update_anchor_tooltip(screen_pos: Vector2) -> void:
	var cell := _pos_to_cell(screen_pos)
	var anchor = anchors.get(cell, null)
	if anchor == null:
		tooltip_text = _full_anchor_description
		return
	var area: int = int((anchor as Dictionary).get("area", 0))
	var shape: int = int((anchor as Dictionary).get("shape", ShikakuLogic.SHAPE_ABSENT))
	var shape_name: String = str(ShikakuLogic.SHAPE_NAMES.get(shape, ""))
	if area > 0 and shape != ShikakuLogic.SHAPE_ABSENT:
		tooltip_text = "%s, %d cells" % [shape_name, area]
	elif area > 0:
		tooltip_text = "%d cells" % area
	elif shape != ShikakuLogic.SHAPE_ABSENT:
		tooltip_text = shape_name
	else:
		tooltip_text = _full_anchor_description


func _update_drag_preview() -> void:
	var min_c := mini(_drag_start.x, _drag_end.x)
	var max_c := maxi(_drag_start.x, _drag_end.x)
	var min_r := mini(_drag_start.y, _drag_end.y)
	var max_r := maxi(_drag_start.y, _drag_end.y)
	var preview := Rect2i(min_c, min_r, max_c - min_c + 1, max_r - min_r + 1)
	if preview != _drag_preview:
		_drag_preview = preview
		preview_changed.emit(preview.size)


func add_rect(rect: Rect2i) -> void:
	placed_rects.append(rect)
	rect_colors.append(PALETTE[_color_index % PALETTE.size()])
	rect_is_wrong.append(false)
	_color_index += 1
	queue_redraw()


func remove_rect(index: int) -> void:
	if index >= 0 and index < placed_rects.size():
		placed_rects.remove_at(index)
		rect_colors.remove_at(index)
		if index < rect_is_wrong.size():
			rect_is_wrong.remove_at(index)
		queue_redraw()


func is_fully_covered() -> bool:
	var covered := PackedByteArray()
	covered.resize(grid_width * grid_height)
	covered.fill(0)
	for rect in placed_rects:
		for r in range(rect.position.y, rect.position.y + rect.size.y):
			for c in range(rect.position.x, rect.position.x + rect.size.x):
				covered[r * grid_width + c] = 1
	for i in covered.size():
		if covered[i] == 0:
			return false
	return true


func _draw() -> void:
	var side := _get_cell_size()
	if side < 1.0:
		return
	var origin := _get_grid_origin()
	for i in placed_rects.size():
		var rect := placed_rects[i]
		var bounds := Rect2(origin + Vector2(rect.position) * side, Vector2(rect.size) * side)
		_draw_block(bounds, side, rect_colors[i], rect_is_wrong[i])
	if _dragging:
		var preview := Rect2(origin + Vector2(_drag_preview.position) * side, Vector2(_drag_preview.size) * side)
		var outline := MenuStyle.panel(AppTheme.custom_color("text_secondary", Color("6bfceb50")),
				roundi(side * 0.12), AppTheme.custom_color("text_secondary", Color("98fff1")))
		outline.set_border_width_all(2)
		draw_style_box(outline, preview.grow(-1))
	for pos: Vector2i in anchors:
		var anchor: Dictionary = anchors[pos]
		var area := int(anchor.get("area", 0))
		var shape := int(anchor.get("shape", ShikakuLogic.SHAPE_ABSENT))
		var index := _find_rect_at(pos)
		var ink := Color("08223c") if index >= 0 else AppTheme.custom_color("text_primary", Color.WHITE)
		if index >= 0 and rect_is_wrong[index] and AppTheme.palette.is_custom():
			ink = MenuStyle.on_accent(AppTheme.get_color("text_error").clamp())
		var center := origin + (Vector2(pos) + Vector2.ONE * 0.5) * side
		var both := area > 0 and shape != ShikakuLogic.SHAPE_ABSENT
		if area > 0:
			_draw_label(str(area), center - Vector2.DOWN * side * (0.15 if both else 0.0),
					side * (0.4 if both else 0.54), ink)
		if shape != ShikakuLogic.SHAPE_ABSENT:
			_draw_shape(shape, center + Vector2.DOWN * side * (0.2 if both else 0.0),
					side * (0.6 if both else 1.0), ink)


func _draw_block(bounds: Rect2, side: float, color: Color, wrong: bool) -> void:
	var block := bounds.grow(-maxf(1.3, side * 0.035))
	var fill := AppTheme.custom_color("text_error", ERROR_COLOR) if wrong else color
	if AppTheme.is_neon and not wrong:
		fill.s = minf(1.0, fill.s * 1.42)
	var box := MenuStyle.panel(fill, roundi(side * 0.12), fill.lightened(0.65))
	box.border_width_bottom = maxi(2, roundi(side * 0.095))
	draw_style_box(box, block)
	var face := block.grow(-side * 0.055)
	var right := Vector2.RIGHT * face.size.x
	var down := Vector2.DOWN * face.size.y
	draw_polygon([face.position, face.position + right, face.end, face.position + down],
			[Color("ffffff40"), Color.TRANSPARENT, Color("09264636"), Color.TRANSPARENT])
	for i in range(1, roundi(bounds.size.x / side)):
		var x := bounds.position.x + i * side
		draw_line(Vector2(x, block.position.y), Vector2(x, block.end.y), Color("0f304633"))
	for i in range(1, roundi(bounds.size.y / side)):
		var y := bounds.position.y + i * side
		draw_line(Vector2(block.position.x, y), Vector2(block.end.x, y), Color("0f304633"))
	if wrong:
		var stripe := MenuStyle.on_accent(fill) if AppTheme.palette.is_custom() else Color("991337")
		var x := block.position.x + side * 0.08
		while x < block.end.x - side * 0.15:
			var start := Vector2(x, block.position.y + side * 0.15)
			draw_line(start, start + Vector2(0.11, -0.11) * side, stripe, side * 0.07, true)
			x += side * 0.24


func _draw_label(text: String, center: Vector2, height: float, ink: Color) -> void:
	var font := get_theme_default_font()
	var px := maxi(1, roundi(height))
	var offset := Vector2(-height, (font.get_ascent(px) - font.get_descent(px)) * 0.5)
	draw_string(font, center + offset, text, HORIZONTAL_ALIGNMENT_CENTER, 2.0 * height, px, ink)


func _draw_shape(shape: int, center: Vector2, side: float, ink: Color) -> void:
	var stroke := maxf(1.3, side * 0.062)
	if shape == ShikakuLogic.SHAPE_ANY:
		_draw_label("?", center, side * 0.56, ink)
	elif shape == ShikakuLogic.SHAPE_SQUARE:
		draw_rect(Rect2(center - Vector2.ONE * side * 0.18, Vector2.ONE * side * 0.36), ink, false, stroke, true)
	else:
		var arrow := (Vector2.DOWN if shape == ShikakuLogic.SHAPE_TALL else Vector2.RIGHT) * side * 0.24
		draw_line(center - arrow, center + arrow, ink, stroke, true)
		for tip: Vector2 in [arrow, -arrow]:
			var wing := tip.orthogonal() * 0.52
			var base := center + tip * 0.48
			draw_polyline([base - wing, center + tip, base + wing], ink, stroke, true)


## Flash all cells for win celebration
func flash_all(color: Color, duration: float) -> void:
	var original_modulate := modulate
	modulate = Color(1.2, 1.1, 0.8)

	if AppTheme.is_neon:
		var cell_size := _get_cell_size()
		var origin := _get_grid_origin()
		for i in range(placed_rects.size()):
			var rect := placed_rects[i]
			var center := origin + Vector2(
				(rect.position.x + rect.size.x / 2.0) * cell_size,
				(rect.position.y + rect.size.y / 2.0) * cell_size
			)
			var rc: Color = rect_colors[i] if i < rect_colors.size() else Color(0.0, 1.5, 1.5)
			EffectFactory.neon_burst(self, center, rc, 12, 1.2)
		AppTheme.screen_shake(8.0, 0.25)

	var t := create_tween()
	t.tween_interval(duration)
	t.tween_callback(func() -> void: modulate = original_modulate)
