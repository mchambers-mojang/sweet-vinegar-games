class_name ShikakuBoard
extends GlassBoard

## Frosted acrylic quilt-tile board for Shikaku over a subtle drafting-glass /
## fine paper substrate. Draws anchors (area, shape or perimeter), raised beveled
## frosted-acrylic tiles with seam polish, and an illuminated live drag preview.
## Accepts anchor dictionaries and legacy numbers { Vector2i -> int } (auto-converted).

signal rectangle_placed(rect: Rect2i)
signal rectangle_tapped(index: int)
signal preview_changed(span: Vector2i)

const ACRYLIC_SHADER := preload("res://scripts/shikaku/shikaku_acrylic.gdshader")
const ERROR_COLOR := Color("ff8c87")
const PALETTE: Array[Color] = [
	Color("6ae6c5"), Color("ffcf62"), Color("75c7ff"), Color("c1e760"),
	Color("c1a9ff"), Color("ffad68"), Color("86efff"), Color("ffa8cf"),
]

var grid_width: int = 10
var grid_height: int = 10
var mode := ShikakuLogic.RULE_SET_STANDARD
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
var _drag_touch := -1
var _drag_start: Vector2i = Vector2i(-1, -1)
var _drag_end: Vector2i = Vector2i(-1, -1)
var _drag_preview: Rect2i = Rect2i()
var _corner := Vector2i(-1, -1)
var _lens := PrecisionLens.new()

var _color_index: int = 0
## Static tooltip text describing all anchors, set at setup time for screen readers.
var _full_anchor_description: String = ""
var _bold: FontVariation = MenuStyle.bold()
var _gleam_index: int = -1
var _gleam_progress: float = 0.0
var _gleam_tween: Tween


func _init() -> void:
	super(ACRYLIC_SHADER)
	set_process(false)


func _ready() -> void:
	super()
	if _surface.shader != ACRYLIC_SHADER:
		_surface.shader = ACRYLIC_SHADER
	add_to_group("debug_grid_source")
	hidden.connect(_stop_gleam)
	if not PlatformSettings.settings_changed.is_connected(_on_settings_changed):
		PlatformSettings.settings_changed.connect(_on_settings_changed)
	_sync_acrylic_uniforms()


func _on_settings_changed() -> void:
	if not PlatformSettings.precision_lens_enabled:
		_lens.dismiss()
	if PlatformSettings.reduce_motion:
		_stop_gleam()
	_sync_acrylic_uniforms()
	queue_redraw()


func _stop_gleam() -> void:
	if _gleam_tween:
		_gleam_tween.kill()
		_gleam_tween = null
	_gleam_index = -1
	_gleam_progress = 0.0


func _apply_glass_theme() -> void:
	super._apply_glass_theme()
	var dark := AppTheme.is_dark
	var neon := AppTheme.is_neon
	var rim := AppTheme.get_color("grid_line_thick").clamp()
	var frame_bg := AppTheme.get_color("background").clamp() if neon else (Color("0b1022") if dark else Color("d8e1f0"))
	var raw_border := rim if dark else (AppTheme.custom_color("text_primary", Color("4a5e80")))
	var border_col := Color(raw_border.r * 0.68, raw_border.g * 0.68, raw_border.b * 0.68) if AppTheme.uses_glow() else raw_border
	var frame := MenuStyle.panel(frame_bg, 14, Color(border_col, 0.80 if dark else 0.52))
	frame.set_expand_margin_all(5)
	frame.set_border_width_all(2 if dark else 1)
	frame.shadow_color = Color(border_col, 0.14) if AppTheme.uses_glow() else (Color("05091866") if dark else Color("1420382a"))
	frame.shadow_size = 10
	frame.shadow_offset = Vector2.ZERO if AppTheme.uses_glow() else Vector2(0, 4)
	_tray.add_theme_stylebox_override("panel", frame)
	_sync_acrylic_uniforms()
	queue_redraw()


func _sync_acrylic_uniforms() -> void:
	if _surface == null or _surface.shader != ACRYLIC_SHADER:
		return
	_surface.set_shader_parameter("dimensions", Vector2(maxi(1, grid_width), maxi(1, grid_height)))
	_surface.set_shader_parameter("neon", AppTheme.is_neon)
	_surface.set_shader_parameter("dark_mode", AppTheme.is_dark)
	_surface.set_shader_parameter("uses_glow", AppTheme.uses_glow())
	_surface.set_shader_parameter("custom_palette", AppTheme.palette.is_custom())
	_surface.set_shader_parameter("paper", AppTheme.get_color("cell_background").clamp())
	_surface.set_shader_parameter("primary", AppTheme.get_color("text_primary").clamp())
	_surface.set_shader_parameter("secondary", AppTheme.get_color("text_secondary").clamp())


## Set up the board with generalized anchors or a legacy numbers dict.
func setup(w: int, h: int, a: Dictionary, rule_set := ShikakuLogic.RULE_SET_STANDARD) -> void:
	_end_drag()
	_corner = Vector2i(-1, -1)
	mode = rule_set
	grid_width = w
	grid_height = h
	_stop_gleam()
	_setup_tiles(w, h, Color("104651"))
	_sync_acrylic_uniforms()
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


## Convert legacy { Vector2i -> int } to area anchors.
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
		var desc := _build_single_anchor_description(anchors[pos], pos)
		if not desc.is_empty():
			parts.append(desc)
	return "; ".join(parts)


## Build a description for a single anchor (used for per-anchor accessible labels).
func _build_single_anchor_description(anchor: Dictionary, pos: Vector2i) -> String:
	if anchor.has("perimeter"):
		return "Perimeter %d at (%d,%d)" % [anchor.perimeter, pos.x, pos.y]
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
		_end_drag()
		_update_accessible_label_positions()
	elif what == NOTIFICATION_EXIT_TREE:
		_end_drag()
		_stop_gleam()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_PAUSED \
			or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		_end_drag()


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
	if mouse_filter == MOUSE_FILTER_IGNORE:
		return
	var pointer: int = event.index if event is InputEventScreenTouch or event is InputEventScreenDrag else -1
	if _dragging and pointer != _drag_touch:
		return
	if (event is InputEventScreenTouch or event is InputEventMouseButton) and event.canceled:
		_end_drag()
		return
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
		if _dragging or not grid_rect().has_point(pos):
			return
		var cell := _pos_to_cell(pos)
		var tapped_idx := _find_rect_at(cell)
		if tapped_idx >= 0 and mode != ShikakuLogic.RULE_SET_PERIMETERS:
			rectangle_tapped.emit(tapped_idx)
			accept_event()
			return
		_dragging = true
		_drag_touch = pointer
		_drag_start = _corner if has_corner() else cell
		_drag_end = cell
		DragEffect.suppress()
		_update_drag_preview()
		queue_redraw()
		accept_event()
	elif released and _dragging:
		if mode == ShikakuLogic.RULE_SET_PERIMETERS and not grid_rect().has_point(pos):
			_end_drag()
			accept_event()
			return
		_drag_end = _pos_to_cell(pos)
		_update_drag_preview()
		if mode == ShikakuLogic.RULE_SET_PERIMETERS:
			_finish_perimeter_gesture()
		else:
			_end_drag(_drag_preview.size.x > 1 or _drag_preview.size.y > 1 or not is_touch)
		accept_event()


func has_corner() -> bool:
	return _corner.x >= 0


func _finish_perimeter_gesture() -> void:
	if has_corner() or _drag_start != _drag_end:
		_corner = Vector2i(-1, -1)
		_end_drag(_drag_start != _drag_end)
		return
	# Erase only on a completed tap, not a canceled press or an overlapping drag.
	var index := _find_rect_at(_drag_end)
	if index < 0:
		_corner = _drag_end
	_end_drag()
	if index >= 0:
		rectangle_tapped.emit(index)


func _end_drag(place := false) -> void:
	if not _dragging:
		return
	_dragging = false
	_lens.dismiss()
	DragEffect.unsuppress()
	var rect := _drag_preview
	_drag_preview = Rect2i()
	preview_changed.emit(Vector2i.ZERO)
	if place:
		rectangle_placed.emit(rect)
	queue_redraw()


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
	if anchor.has("perimeter"):
		tooltip_text = "Perimeter %d" % anchor.perimeter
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
		if grid_width == 15 and grid_height == 15:
			_lens.show_cell(self, get_cell_screen_rect(_drag_end.x, _drag_end.y))
		preview_changed.emit(preview.size)


func add_rect(rect: Rect2i, animate := true) -> void:
	_corner = Vector2i(-1, -1)
	placed_rects.append(rect)
	rect_colors.append(PALETTE[_color_index % PALETTE.size()])
	rect_is_wrong.append(false)
	_color_index += 1
	_stop_gleam()
	if animate and mouse_filter != MOUSE_FILTER_IGNORE \
			and not PlatformSettings.reduce_motion \
			and is_inside_tree() \
			and is_visible_in_tree():
		_gleam_index = placed_rects.size() - 1
		_gleam_progress = 1.0
		_gleam_tween = create_tween()
		_gleam_tween.tween_method(_set_gleam, 1.0, 0.0, 0.42 if mode == ShikakuLogic.RULE_SET_PERIMETERS else 0.20)
		_gleam_tween.finished.connect(func() -> void:
			_gleam_tween = null
			_gleam_index = -1
			_gleam_progress = 0.0
		)
	queue_redraw()


func _set_gleam(value: float) -> void:
	_gleam_progress = value
	queue_redraw()


func remove_rect(index: int) -> void:
	if index >= 0 and index < placed_rects.size():
		_corner = Vector2i(-1, -1)
		_stop_gleam()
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
	var dark_target := Color("07152a")
	var light_target := Color.WHITE
	var dark_r := ThemePalette.contrast_ratio(dark_target * tint, b * tint)
	var light_r := ThemePalette.contrast_ratio(light_target * tint, b * tint)
	var target := light_target if light_r > dark_r else dark_target
	for step in range(1, 21):
		var mixed := c.lerp(target, step * 0.05)
		if ThemePalette.contrast_ratio(mixed * tint, b * tint) >= eff_ratio:
			return mixed
	return target


static func _ensure_readable_tile(base_fill: Color, min_ratio := 5.2) -> Dictionary:
	var fill := base_fill.clamp()
	var tint := MenuStyle.content_tint()
	var dark_ink := Color.BLACK if AppTheme.uses_glow() else Color("07152a")
	var light_ink := Color.WHITE
	var dark_ratio := ThemePalette.contrast_ratio(dark_ink * tint, fill * tint)
	var light_ratio := ThemePalette.contrast_ratio(light_ink * tint, fill * tint)
	if maxf(dark_ratio, light_ratio) >= min_ratio:
		return {"fill": fill, "ink": dark_ink if dark_ratio >= light_ratio else light_ink}
	var prefer_light_fill := dark_ratio >= light_ratio
	var ink := dark_ink if prefer_light_fill else light_ink
	var target := Color.WHITE if prefer_light_fill else Color("120918")
	for step in range(1, 26):
		var candidate := fill.lerp(target, step * 0.035)
		if ThemePalette.contrast_ratio(ink * tint, candidate * tint) >= min_ratio:
			return {"fill": candidate, "ink": ink}
	return {"fill": target, "ink": ink}


func _substrate_sample_color() -> Color:
	if AppTheme.palette.is_custom():
		var paper := AppTheme.get_color("cell_background").clamp()
		if AppTheme.is_dark:
			return Color(minf(paper.r, 0.24), minf(paper.g, 0.24), minf(paper.b, 0.24))
		return paper.lerp(AppTheme.get_color("text_primary").clamp(), 0.02)
	if AppTheme.palette.get_mode() == "neon":
		return Color(0.056, 0.106, 0.190)
	if AppTheme.is_dark:
		return Color(0.095, 0.132, 0.205)
	return Color(0.935, 0.948, 0.970)


func _tile_fill_color(base_color: Color, wrong: bool) -> Color:
	var fill: Color
	if wrong:
		fill = AppTheme.custom_color("text_error", ERROR_COLOR).clamp()
	else:
		fill = base_color.clamp()
		if AppTheme.palette.is_custom():
			var accent := AppTheme.get_color("text_secondary").clamp()
			fill = fill.lerp(accent, 0.06)
			if not AppTheme.is_dark:
				fill.v = minf(0.90, fill.v * 0.95)
		elif AppTheme.palette.get_mode() == "neon":
			fill.s = minf(0.86, fill.s * 1.08)
		elif AppTheme.is_dark:
			fill.s = minf(0.86, fill.s * 1.04)
		else:
			fill.v = minf(0.90, fill.v * 0.95)
	return _ensure_readable_tile(fill, 5.2)["fill"]


func _anchor_ink(surface_bg: Color, covered: bool, wrong: bool) -> Color:
	if covered:
		return _ensure_readable_tile(surface_bg, 5.2)["ink"]
	var preferred: Color
	if AppTheme.palette.is_custom():
		preferred = AppTheme.get_color("text_primary").clamp()
	elif AppTheme.is_dark:
		preferred = Color("f4f8ff")
	else:
		preferred = Color("101f3d")
	return _ensure_contrast(preferred, surface_bg, 5.2)


# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

func _draw() -> void:
	var side := _get_cell_size()
	if side < 1.0:
		return
	var origin := _get_grid_origin()
	for i in placed_rects.size():
		var rect := placed_rects[i]
		var bounds := Rect2(origin + Vector2(rect.position) * side, Vector2(rect.size) * side)
		var wrong := rect_is_wrong[i] if i < rect_is_wrong.size() else false
		var gleam := _gleam_progress if i == _gleam_index else 0.0
		var seat := minf(1.0, (1.0 - gleam) * (3.0 if mode == ShikakuLogic.RULE_SET_PERIMETERS else 1.5))
		_draw_block(bounds.grow(-side * 0.085 * (1.0 - BoardMotion.settle(seat))), side, rect_colors[i], wrong, 1.0 - seat)
		if gleam > 0:
			_draw_join(bounds, side, seat, gleam, wrong)
	if placed_rects.size() > 1:
		_draw_locked_seams(origin, side)
	if _dragging and _drag_preview.size.x > 0 and _drag_preview.size.y > 0:
		_draw_drag_preview(origin, side)
	elif has_corner():
		var cell := get_cell_screen_rect(_corner.x, _corner.y).grow(-3.0)
		var ink := _ensure_contrast(AppTheme.get_color("text_secondary"), _substrate_sample_color())
		draw_rect(cell, ink, false, 3.0)
	_draw_anchors(origin, side)


func _draw_join(bounds: Rect2, side: float, seat: float, gleam: float, wrong: bool) -> void:
	var box := bounds.grow(-side * 0.085)
	var corners := PackedVector2Array([box.position, Vector2(box.end.x, box.position.y),
			box.end, Vector2(box.position.x, box.end.y), box.position])
	var color := AppTheme.custom_color("text_error" if wrong else "text_secondary",
			Color("ff908c") if wrong else Color("fff3bd"))
	if seat < 1.0:
		for i in 4:
			var a := corners[i]
			var b := corners[i + 1]
			var reach := 0.5 * BoardMotion.ease_out(seat)
			var ink := Color(color, 1.0 - seat * seat)
			draw_line(a, a.lerp(b, reach), ink, side * 0.045, true)
			draw_line(b, b.lerp(a, reach), ink, side * 0.045, true)
			draw_circle(a, side * 0.075 * (1.0 - seat), ink, true, -1, true)
	if mode == ShikakuLogic.RULE_SET_PERIMETERS:
		var head := (1.0 - gleam) * 1.45 - 0.28
		BoardMotion.trace_line(self, corners, head - 0.17, head, color, maxf(2, side * 0.065))


func _draw_block(bounds: Rect2, side: float, color: Color, wrong: bool, gleam: float = 0.0) -> void:
	var dark := AppTheme.is_dark
	var margin := clampf(side * 0.040, 1.4, 3.0)
	var block := bounds.grow(-margin)
	var fill := _tile_fill_color(color, wrong)
	var radius := clampi(roundi(side * 0.14), 4, 12)

	# 1. Soft two-stage contact drop shadow so the frosted acrylic tile lifts off the substrate.
	var shadow_far := MenuStyle.panel(Color("040a1828") if dark else Color("10203a16"), radius + 1)
	var shadow_near := MenuStyle.panel(Color("040a1848") if dark else Color("10203a28"), radius)
	draw_style_box(shadow_far, Rect2(block.position + Vector2(maxf(0.8, side * 0.02), maxf(2.6, side * 0.075)), block.size))
	draw_style_box(shadow_near, Rect2(block.position + Vector2(0.0, maxf(1.4, side * 0.042)), block.size))

	# 2. Raised beveled frosted-acrylic slab with crisp rounded outer bezel and lower acrylic lip.
	var outer_rim := (fill.lightened(0.26) if AppTheme.uses_glow() else fill.lightened(0.44)) if dark else fill.darkened(0.30)
	if wrong:
		outer_rim = _ensure_contrast(Color("7d0c28") if not dark else Color("ffd6dd"), fill, 3.2)
	var lip_h := maxi(2, roundi(side * 0.092))
	var box := MenuStyle.panel(fill, radius, outer_rim)
	box.border_width_left = 1
	box.border_width_top = 1
	box.border_width_right = 1
	box.border_width_bottom = lip_h
	draw_style_box(box, block)

	# 3. Directional top-left inner glass highlight sheen & bottom-right acrylic depth.
	var face := block.grow(-maxf(1.5, side * 0.055))
	if face.size.x > 4.0 and face.size.y > 4.0:
		var right := Vector2.RIGHT * face.size.x
		var down := Vector2.DOWN * face.size.y
		var hi_alpha := 0.18 if AppTheme.uses_glow() else (0.36 if dark else 0.48)
		draw_polygon(
			[face.position, face.position + right, face.end, face.position + down],
			[
				Color(1.0, 1.0, 1.0, hi_alpha),
				Color(1.0, 1.0, 1.0, hi_alpha * 0.14),
				Color(0.03, 0.11, 0.22, 0.20 if dark else 0.14),
				Color(1.0, 1.0, 1.0, hi_alpha * 0.10),
			]
		)
		# Crisp top & left inner frosted bevel specular catch-lights.
		var bevel_pad := clampf(float(radius) * 0.55, 2.5, 8.0)
		var spec := Color(1.0, 1.0, 1.0, 0.28 if AppTheme.uses_glow() else (0.48 if dark else 0.68))
		if face.size.x > bevel_pad * 2.0 + 2.0:
			draw_line(
				Vector2(face.position.x + bevel_pad, face.position.y + 0.8),
				Vector2(face.end.x - bevel_pad, face.position.y + 0.8),
				spec,
				maxf(1.1, side * 0.025),
				true
			)
		if face.size.y > bevel_pad * 2.0 + 2.0:
			draw_line(
				Vector2(face.position.x + 0.8, face.position.y + bevel_pad),
				Vector2(face.position.x + 0.8, face.end.y - bevel_pad),
				Color(spec, spec.a * 0.72),
				maxf(1.0, side * 0.022),
				true
			)
		if gleam > 0.01:
			draw_rect(face, Color(1.0, 1.0, 1.0, gleam * (0.18 if AppTheme.uses_glow() else 0.26)), true)

	# 4. Delicate etched internal cell score lines for instant area counting.
	var score_col := Color("0a243a36") if not dark else Color("09223842")
	var score_inset := maxf(3.0, side * 0.10)
	var cols := roundi(bounds.size.x / side)
	var rows := roundi(bounds.size.y / side)
	for i in range(1, cols):
		var x := bounds.position.x + i * side
		draw_line(Vector2(x, block.position.y + score_inset), Vector2(x, block.end.y - score_inset), score_col, 1.0)
	for i in range(1, rows):
		var y := bounds.position.y + i * side
		draw_line(Vector2(block.position.x + score_inset, y), Vector2(block.end.x - score_inset, y), score_col, 1.0)

	# 5. High-contrast non-color diagonal warning hatch stripes on wrong placements.
	if wrong:
		var stripe := MenuStyle.on_accent(fill) if AppTheme.palette.is_custom() else Color("8f0d30")
		stripe = _ensure_contrast(stripe, fill, 4.5)
		var step := maxf(8.0, side * 0.24)
		var stroke_w := clampf(side * 0.065, 1.8, 3.8)
		var inset_b := block.grow(-maxf(2.0, side * 0.06))
		var span_y := inset_b.size.y
		var x := inset_b.position.x - span_y
		while x < inset_b.end.x:
			var p0 := Vector2(x, inset_b.end.y)
			var p1 := Vector2(x + span_y, inset_b.position.y)
			if p0.x < inset_b.position.x:
				var dx := inset_b.position.x - p0.x
				p0 = Vector2(inset_b.position.x, p0.y - dx)
			if p1.x > inset_b.end.x:
				var dx := p1.x - inset_b.end.x
				p1 = Vector2(inset_b.end.x, p1.y + dx)
			if p0.y >= inset_b.position.y and p1.y <= inset_b.end.y and p0.distance_to(p1) > 2.0:
				draw_line(p0, p1, Color(stripe, 0.55), stroke_w, true)
			x += step


func _draw_locked_seams(origin: Vector2, side: float) -> void:
	var dark := AppTheme.is_dark
	var pad := clampf(side * 0.14, 3.5, 9.0)
	var seam_dark := Color(0.03, 0.09, 0.18, 0.42 if dark else 0.26)
	var seam_glint := Color(1.0, 1.0, 1.0, 0.26 if AppTheme.uses_glow() else (0.36 if dark else 0.62))
	var count := placed_rects.size()
	for i in count:
		var a := placed_rects[i]
		for j in range(i + 1, count):
			var b := placed_rects[j]
			# Shared vertical seam
			if a.end.x == b.position.x or b.end.x == a.position.x:
				var y0 := maxi(a.position.y, b.position.y)
				var y1 := mini(a.end.y, b.end.y)
				if y1 > y0:
					var sx := origin.x + float(a.end.x if a.end.x == b.position.x else b.end.x) * side
					var py0 := origin.y + float(y0) * side + pad
					var py1 := origin.y + float(y1) * side - pad
					if py1 > py0 + 2.0:
						draw_line(Vector2(sx, py0), Vector2(sx, py1), seam_dark, 1.6)
						draw_line(Vector2(sx - 1.1, py0 + 1.0), Vector2(sx - 1.1, py1 - 1.0), seam_glint, 0.9)
			# Shared horizontal seam
			elif a.end.y == b.position.y or b.end.y == a.position.y:
				var x0 := maxi(a.position.x, b.position.x)
				var x1 := mini(a.end.x, b.end.x)
				if x1 > x0:
					var sy := origin.y + float(a.end.y if a.end.y == b.position.y else b.end.y) * side
					var px0 := origin.x + float(x0) * side + pad
					var px1 := origin.x + float(x1) * side - pad
					if px1 > px0 + 2.0:
						draw_line(Vector2(px0, sy), Vector2(px1, sy), seam_dark, 1.6)
						draw_line(Vector2(px0 + 1.0, sy - 1.1), Vector2(px1 - 1.0, sy - 1.1), seam_glint, 0.9)


func _preview_feedback_state() -> Dictionary:
	var overlaps := false
	for r in placed_rects:
		if r.intersects(_drag_preview):
			overlaps = true
			break
	var anchor_count := 0
	var matched_anchor := false
	var area := _drag_preview.size.x * _drag_preview.size.y
	for pos: Vector2i in anchors:
		if _drag_preview.has_point(pos):
			anchor_count += 1
			if anchor_count == 1:
				matched_anchor = ShikakuSolver.matches_anchor(_drag_preview.size, anchors[pos])
			else:
				matched_anchor = false
	return {
		"overlaps": overlaps,
		"anchor_count": anchor_count,
		"valid_match": (not overlaps) and anchor_count == 1 and matched_anchor,
		"area": area,
	}


func _draw_drag_preview(origin: Vector2, side: float) -> void:
	var dark := AppTheme.is_dark
	var state := _preview_feedback_state()
	var overlaps: bool = bool(state["overlaps"])
	var valid_match: bool = bool(state["valid_match"])
	var measure: int = int(state["area"])

	var substrate := _substrate_sample_color()
	var accent: Color
	if overlaps or int(state["anchor_count"]) > 1:
		accent = _ensure_contrast(AppTheme.custom_color("text_error", Color("ff6e7f") if dark else Color("c41634")), substrate, 4.5)
	elif valid_match:
		accent = _ensure_contrast(AppTheme.custom_color("text_secondary", Color("6bfceb") if dark else Color("0b7a5e")), substrate, 4.5)
	else:
		accent = _ensure_contrast(AppTheme.custom_color("text_primary", Color("8ce8ff") if dark else Color("1753b8")), substrate, 4.5)

	var preview := Rect2(origin + Vector2(_drag_preview.position) * side, Vector2(_drag_preview.size) * side)
	var frame_rect := preview.grow(-1.5)
	var rad := clampi(roundi(side * 0.13), 4, 11)

	# Translucent illuminated drafting wash + contrast backing + crisp drafting border.
	var wash := MenuStyle.panel(Color(accent, 0.22 if valid_match else 0.15), rad, Color.TRANSPARENT)
	draw_style_box(wash, frame_rect)

	# Subtle interior grid preview hairlines.
	var hair := Color(accent, 0.30)
	for i in range(1, _drag_preview.size.x):
		var x := preview.position.x + float(i) * side
		draw_line(Vector2(x, frame_rect.position.y + 3.0), Vector2(x, frame_rect.end.y - 3.0), hair, 1.0)
	for i in range(1, _drag_preview.size.y):
		var y := preview.position.y + float(i) * side
		draw_line(Vector2(frame_rect.position.x + 3.0, y), Vector2(frame_rect.end.x - 3.0, y), hair, 1.0)

	var halo_col := Color("070c1a") if dark else Color.WHITE
	var halo_box := StyleBoxFlat.new()
	halo_box.draw_center = false
	halo_box.set_corner_radius_all(rad)
	halo_box.set_border_width_all(4)
	halo_box.border_color = Color(halo_col, 0.78)
	draw_style_box(halo_box, frame_rect)

	var border_box := StyleBoxFlat.new()
	border_box.draw_center = false
	border_box.set_corner_radius_all(rad)
	border_box.set_border_width_all(2)
	border_box.border_color = accent
	draw_style_box(border_box, frame_rect.grow(-0.8))

	# Precision architectural L-corner registration brackets.
	var arm := clampf(side * 0.24, 6.0, 14.0)
	var bw := maxf(2.4, side * 0.05)
	var b_rect := frame_rect.grow(1.0)
	var corners := [
		[b_rect.position, Vector2.RIGHT, Vector2.DOWN],
		[Vector2(b_rect.end.x, b_rect.position.y), Vector2.LEFT, Vector2.DOWN],
		[Vector2(b_rect.position.x, b_rect.end.y), Vector2.RIGHT, Vector2.UP],
		[b_rect.end, Vector2.LEFT, Vector2.UP],
	]
	for item: Array in corners:
		var pt: Vector2 = item[0]
		var dx: Vector2 = item[1]
		var dy: Vector2 = item[2]
		draw_polyline(PackedVector2Array([pt + dx * arm, pt, pt + dy * arm]), accent, bw, true)

	var long_text := "%d×%d = %d" % [_drag_preview.size.x, _drag_preview.size.y, measure]
	if mode == ShikakuLogic.RULE_SET_PERIMETERS:
		measure = ShikakuLogic.perimeter(_drag_preview.size)
		long_text = "%d edges" % measure
	var pill_px := clampi(roundi(side * 0.27), 10, 15)
	var use_long := frame_rect.size.x >= _bold.get_string_size(long_text, HORIZONTAL_ALIGNMENT_LEFT, -1, pill_px).x + 18.0
	var badge_text := long_text if use_long else str(measure)
	var text_w := _bold.get_string_size(badge_text, HORIZONTAL_ALIGNMENT_LEFT, -1, pill_px).x
	var pill_w := text_w + 12.0
	var pill_h := _bold.get_ascent(pill_px) + _bold.get_descent(pill_px) + 6.0
	var grid := grid_rect()
	var pill_pos := Vector2(frame_rect.end.x - pill_w - 4.0, frame_rect.position.y - pill_h - 4.0)
	if pill_pos.y < grid.position.y - 2.0:
		pill_pos.y = frame_rect.end.y + 4.0
	if pill_pos.y + pill_h > grid.end.y + 2.0:
		pill_pos.y = frame_rect.position.y + 4.0
	pill_pos.x = clampf(pill_pos.x, grid.position.x + 2.0, grid.end.x - pill_w - 2.0)

	var pill_rect := Rect2(pill_pos, Vector2(pill_w, pill_h))
	var pill_bg := Color("0a1428eb") if dark else Color("f8fbffeb")
	var pill_fg := _ensure_contrast(accent, pill_bg, 5.2)
	var pill_box := MenuStyle.panel(pill_bg, clampi(roundi(pill_h * 0.38), 5, 9), accent)
	pill_box.set_border_width_all(1)
	draw_style_box(pill_box, pill_rect)
	var baseline := pill_rect.position.y + pill_rect.size.y * 0.52 + (_bold.get_ascent(pill_px) - _bold.get_descent(pill_px)) * 0.5
	draw_string(_bold, Vector2(pill_rect.position.x, baseline), badge_text,
			HORIZONTAL_ALIGNMENT_CENTER, pill_rect.size.x, pill_px, pill_fg)


func _draw_anchors(origin: Vector2, side: float) -> void:
	var substrate := _substrate_sample_color()
	var dense_perimeters := mode == ShikakuLogic.RULE_SET_PERIMETERS and grid_width == 15
	var reinforce := dense_perimeters and side * get_viewport().get_final_transform().get_scale().x < 22.0
	for pos: Vector2i in anchors:
		var anchor: Dictionary = anchors[pos]
		var number := int(anchor.get("perimeter", anchor.get("area", 0)))
		var shape := int(anchor.get("shape", ShikakuLogic.SHAPE_ABSENT))
		var index := _find_rect_at(pos)
		var covered := index >= 0
		var wrong := covered and index < rect_is_wrong.size() and rect_is_wrong[index]
		var surface_bg := _tile_fill_color(rect_colors[index], wrong) if covered else substrate
		var ink := _anchor_ink(surface_bg, covered, wrong)
		var center := origin + (Vector2(pos) + Vector2.ONE * 0.5) * side
		var both := number > 0 and shape != ShikakuLogic.SHAPE_ABSENT

		# Separate small perimeter digits from the colored tiles and their bloom.
		var protect_clue := covered and mode == ShikakuLogic.RULE_SET_PERIMETERS and grid_width >= 8
		if wrong or protect_clue:
			var plate_r := side * 0.43 if protect_clue else maxf(side * (0.40 if number >= 10 else 0.36), 9.0)
			var plate_rect := Rect2(center - Vector2.ONE * plate_r, Vector2.ONE * (plate_r * 2.0))
			var plate_color := surface_bg
			if protect_clue:
				plate_color = Color("030817")
				ink = Color.WHITE / MenuStyle.content_tint()
			elif AppTheme.uses_glow():
				plate_color = _ensure_readable_tile(surface_bg, 7.0)["fill"]
			var plate_box := MenuStyle.panel(plate_color, clampi(roundi(plate_r * 0.45), 4, 9), Color(ink, 0.32))
			plate_box.set_border_width_all(0 if protect_clue else 1)
			draw_style_box(plate_box, plate_rect)

		if number > 0:
			var number_scale := 0.60 if dense_perimeters and not covered else 0.53
			var label_center := center - Vector2.DOWN * side * (0.16 if both else 0.0)
			var label_height := side * (0.39 if both else number_scale)
			_draw_label(str(number), label_center, label_height, ink)
			# A second pass strengthens antialiased strokes on downscaled cells.
			if reinforce and not covered:
				_draw_label(str(number), label_center, label_height, ink)
		if shape != ShikakuLogic.SHAPE_ABSENT:
			_draw_shape(shape, center + Vector2.DOWN * side * (0.21 if both else 0.0),
					side * (0.58 if both else 0.96), ink)


func _draw_label(text: String, center: Vector2, height: float, ink: Color) -> void:
	var px := maxi(1, roundi(height))
	var offset := Vector2(-height, (_bold.get_ascent(px) - _bold.get_descent(px)) * 0.5)
	draw_string(_bold, center + offset, text, HORIZONTAL_ALIGNMENT_CENTER, 2.0 * height, px, ink)


func _draw_shape(shape: int, center: Vector2, side: float, ink: Color) -> void:
	var stroke := maxf(1.5, side * 0.068)
	if shape == ShikakuLogic.SHAPE_ANY:
		_draw_label("?", center, side * 0.56, ink)
	elif shape == ShikakuLogic.SHAPE_SQUARE:
		var half := side * 0.19
		var sq := Rect2(center - Vector2.ONE * half, Vector2.ONE * (half * 2.0))
		draw_rect(sq, ink, false, stroke, true)
	else:
		var arrow := (Vector2.DOWN if shape == ShikakuLogic.SHAPE_TALL else Vector2.RIGHT) * side * 0.25
		var shaft_end := arrow * 0.72
		draw_line(center - shaft_end, center + shaft_end, ink, stroke, true)
		for tip: Vector2 in [arrow, -arrow]:
			var wing := tip.orthogonal() * 0.48
			var base := center + tip * 0.46
			draw_polyline(PackedVector2Array([base - wing, center + tip, base + wing]), ink, stroke, true)


## Flash all cells for win celebration
func flash_all(color: Color, duration: float) -> void:
	if PlatformSettings.reduce_motion:
		return
	var original_modulate := modulate
	modulate = Color(1.16, 1.10, 0.92) if not AppTheme.uses_glow() else Color(1.06, 1.04, 0.96)

	if AppTheme.uses_glow():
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
