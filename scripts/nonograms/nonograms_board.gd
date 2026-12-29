class_name NonogramsBoard
extends GlassBoard

## Neon Glass Nonograms board with top column clues, left row clues,
## satisfied/conflict non-color indicators, 5x5 subdivision lines on 10x10 grids,
## hint cell highlight, and silky mouse + touch drag-paint input.

signal stroke_started(cell_index: int, right_click: bool)
signal stroke_continued(cell_index: int)
signal stroke_retracted(cell_index: int)
signal stroke_ended()

const FILL_NEON := Color("46e6dc")
const FILL_DARK := Color("3ec8c4")
const FILL_LIGHT := Color("1a4a68")
const HINT_FALLBACK := Color("ffe082")
const ERROR_DARK := Color("ff5573")
const ERROR_LIGHT := Color("b81434")
const REVEAL_DURATION := 0.45

var logic: NonogramsLogic
var _bold := MenuStyle.bold()

# Visual feedback state
var _highlight_index: int = -1
var _hint_index: int = -1
var _pulse: float = 0.0
var _pulse_tween: Tween
var _motion := BoardMotion.new(self)
var _last_cells := PackedByteArray()
var _last_lines := PackedByteArray()
var _active_cell: Vector2i = Vector2i(-1, -1)

# Clean picture reveal state (0.0 = gameplay board, 1.0 = framed pixel-art reveal)
var _reveal_progress: float = 0.0
var _reveal_tween: Tween

# Drag-paint state
var _dragging: bool = false
var _drag_pointer: int = -1
var _straight_drag := false
var _press_pos := Vector2.ZERO
var _drag_pos := Vector2.ZERO
var _anchor_cell := Vector2i.ZERO
var _drag_axis := Vector2i.ZERO

const POINTER_MOUSE_LEFT := -100
const POINTER_MOUSE_RIGHT := -101


class ArtworkPreview extends Control:
	var model: NonogramsLogic

	func _init(p_logic: NonogramsLogic, preview_side: float) -> void:
		model = p_logic
		custom_minimum_size = Vector2(preview_side, preview_side)
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_PASS
		accessibility_name = model.reveal_message() if model else ""

	func _ready() -> void:
		AppTheme.bind_theme_changed(self, queue_redraw)

	func art_rect() -> Rect2:
		var side := minf(size.x, size.y)
		var mat_pad := maxf(8.0, floorf(side * 0.095))
		var canvas_max := maxf(4.0, side - mat_pad * 2.0)
		var cs := floorf(canvas_max / float(model.size))
		var art_side := cs * float(model.size)
		return Rect2(((size - Vector2(art_side, art_side)) * 0.5).floor(), Vector2(art_side, art_side))

	func _draw() -> void:
		var side := minf(size.x, size.y)
		if not model or not model.is_completed or side < 16.0:
			return
		var outer := Rect2(((size - Vector2(side, side)) * 0.5).floor(), Vector2(side, side))
		NonogramsBoard._draw_framed_artwork(self, outer, art_rect(), model)


static func create_artwork_preview(p_logic: NonogramsLogic, preview_side: float = 136.0) -> Control:
	return ArtworkPreview.new(p_logic, preview_side)


func _init() -> void:
	super()


func _ready() -> void:
	super()
	hidden.connect(cancel_drag)


func _notification(what: int) -> void:
	if _lost_input_focus(what) or what == NOTIFICATION_EXIT_TREE:
		cancel_drag()


func setup(model: NonogramsLogic) -> void:
	_motion.clear()
	cancel_drag()
	_kill_pulse()
	reset_picture_reveal()
	logic = model
	_highlight_index = -1
	_hint_index = -1
	_active_cell = Vector2i(-1, -1)
	if logic == null or logic.size <= 0:
		_tray.hide()
		queue_redraw()
		return
	_last_cells = logic.cells.duplicate()
	_last_lines = logic.row_satisfied + logic.col_satisfied
	_setup_tiles(logic.size, logic.size, _board_tint())
	_apply_glass_theme()
	queue_redraw()


func get_reveal_progress() -> float:
	return _reveal_progress


func is_picture_revealed() -> bool:
	return _reveal_progress >= 0.99


func start_picture_reveal(animate := true) -> void:
	if logic == null or not logic.is_completed:
		return
	accessibility_name = logic.reveal_message()
	_motion.clear()
	cancel_drag()
	clear_hint()
	_kill_pulse()
	_pulse = 0.0
	_kill_reveal_tween()
	var should_animate := animate and is_inside_tree() and not PlatformSettings.reduce_motion
	if not should_animate:
		_set_reveal_progress(1.0)
		return
	_reveal_tween = create_tween()
	_reveal_tween.tween_method(_set_reveal_progress, _reveal_progress, 1.0, REVEAL_DURATION) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func reset_picture_reveal() -> void:
	accessibility_name = ""
	_kill_reveal_tween()
	_set_reveal_progress(0.0)


func _set_reveal_progress(value: float) -> void:
	_reveal_progress = clampf(value, 0.0, 1.0)
	if is_instance_valid(_tray):
		_tray.modulate.a = clampf(1.0 - _reveal_progress * 1.45, 0.0, 1.0)
	queue_redraw()


func _kill_reveal_tween() -> void:
	if _reveal_tween != null:
		_reveal_tween.kill()
		_reveal_tween = null


func refresh(index: int = -1) -> void:
	if logic:
		for i in logic.cells.size():
			if _last_cells[i] == logic.cells[i]:
				continue
			_last_cells[i] = logic.cells[i]
			if logic.cells[i] == NonogramsLogic.FILLED:
				_motion.play(0.13, i)
			else:
				_motion.stop(i)
		var lines := logic.row_satisfied + logic.col_satisfied
		for i in lines.size():
			if _last_lines[i] == lines[i]:
				continue
			if lines[i]:
				_motion.play(0.26, -1 - i)
			else:
				_motion.stop(-1 - i)
		_last_lines = lines
	_highlight_index = index
	if index >= 0 and is_inside_tree():
		_start_pulse(0.32)
	else:
		_kill_pulse()
		_pulse = 0.0
	queue_redraw()


func show_hint(index: int) -> void:
	_hint_index = index
	_highlight_index = index
	if is_inside_tree():
		_start_pulse(0.7)
	else:
		_pulse = 1.0
	queue_redraw()


func clear_hint() -> void:
	if _hint_index >= 0:
		_hint_index = -1
		queue_redraw()


func cancel_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	_drag_pointer = -1
	_drag_axis = Vector2i.ZERO
	_active_cell = Vector2i(-1, -1)
	DragEffect.unsuppress()
	# Interruption keeps the visible edits, just like lifting the pointer.
	stroke_ended.emit()
	queue_redraw()


func flash_all(color: Color, duration: float) -> void:
	if not is_inside_tree():
		return
	var original_modulate := modulate
	modulate = color
	var t := create_tween()
	t.tween_interval(duration)
	t.tween_callback(func() -> void:
		modulate = original_modulate
	)
	if AppTheme.is_neon:
		var grid := grid_rect()
		EffectFactory.neon_burst(self, grid.get_center(), Color(0.3, 1.4, 1.3), 16, 1.3)


func _apply_glass_theme() -> void:
	if logic != null and logic.size > 0:
		_surface.set_shader_parameter("tint", _board_tint())
	super._apply_glass_theme()
	_layout_glass()


func _board_tint() -> Color:
	if AppTheme.palette.is_custom():
		return AppTheme.get_color("cell_background").clamp()
	if AppTheme.is_neon:
		return Color("15203d")
	if AppTheme.is_dark:
		return Color("1c2334")
	return Color("dce6f2")


# ---------------------------------------------------------------------------
# Geometry — shared across drawing, hit testing, replays, and visual checks
# ---------------------------------------------------------------------------

func _gutter_units() -> Vector2:
	if logic == null or logic.size <= 0:
		return Vector2(2.0, 2.0)
	var max_r := maxi(2, logic.max_row_clue_length())
	var max_c := maxi(2, logic.max_col_clue_length())
	return Vector2(
		clampf(max_r * 0.60 + 0.58, 1.80, 3.60),
		clampf(max_c * 0.60 + 0.58, 1.80, 3.60)
	)


func _compute_layout() -> Dictionary:
	var n := logic.size if (logic != null and logic.size > 0) else 5
	var gutter := _gutter_units()
	var margin := 10.0
	var avail := Vector2(maxf(0.0, size.x - margin), maxf(0.0, size.y - margin))
	var cs := floorf(minf(avail.x / (n + gutter.x), avail.y / (n + gutter.y)))
	if cs < 1.0:
		return {
			"cs": 0.0,
			"gutter_w": 0.0,
			"gutter_h": 0.0,
			"origin": Vector2.ZERO,
			"grid": Rect2(),
		}
	var gutter_w := floorf(gutter.x * cs)
	var gutter_h := floorf(gutter.y * cs)
	var grid_side := cs * n
	var total := Vector2(gutter_w + grid_side, gutter_h + grid_side)
	var origin := ((size - total) * 0.5).floor()
	var grid_pos := origin + Vector2(gutter_w, gutter_h)
	return {
		"cs": cs,
		"gutter_w": gutter_w,
		"gutter_h": gutter_h,
		"origin": origin,
		"grid": Rect2(grid_pos, Vector2(grid_side, grid_side)),
	}


func grid_rect() -> Rect2:
	return _compute_layout()["grid"]


func _caption_height() -> float:
	return clampf(roundf(minf(size.x, size.y) * 0.12), 28.0, 56.0)


func _compute_reveal_grid() -> Rect2:
	var n := logic.size if (logic != null and logic.size > 0) else 5
	var min_dim := minf(size.x, size.y - _caption_height())
	var frame_margin := maxf(22.0, min_dim * 0.09)
	var avail_side := maxf(0.0, min_dim - frame_margin * 2.0)
	var cs := floorf(avail_side / float(n))
	if cs < 1.0:
		return grid_rect()
	var side := cs * float(n)
	var pos := ((size - Vector2(side, side + _caption_height())) * 0.5).floor()
	return Rect2(pos, Vector2(side, side))


func get_reveal_frame_rect() -> Rect2:
	var rev_grid := _compute_reveal_grid()
	var n := logic.size if (logic != null and logic.size > 0) else 5
	var cs := rev_grid.size.x / float(maxi(1, n))
	var mat_pad := maxf(10.0, floorf(cs * 0.42))
	return rev_grid.grow(mat_pad).grow_side(SIDE_BOTTOM, _caption_height())


func get_cell_size() -> float:
	return float(_compute_layout()["cs"])


func get_cell_rect(col: int, row: int) -> Rect2:
	var layout := _compute_layout()
	var cs: float = layout["cs"]
	var grid: Rect2 = layout["grid"]
	return Rect2(grid.position + Vector2(col * cs, row * cs), Vector2(cs, cs))


func get_row_clue_rect(row: int) -> Rect2:
	var layout := _compute_layout()
	var cs: float = layout["cs"]
	var grid: Rect2 = layout["grid"]
	var gw: float = layout["gutter_w"]
	var gap := maxf(4.0, floorf(cs * 0.14))
	return Rect2(grid.position.x - gw, grid.position.y + row * cs + 1.5, gw - gap, cs - 3.0)


func get_col_clue_rect(col: int) -> Rect2:
	var layout := _compute_layout()
	var cs: float = layout["cs"]
	var grid: Rect2 = layout["grid"]
	var gh: float = layout["gutter_h"]
	var gap := maxf(4.0, floorf(cs * 0.14))
	return Rect2(grid.position.x + col * cs + 1.5, grid.position.y - gh, cs - 3.0, gh - gap)


func _pos_to_cell(pos: Vector2, clamp_to_grid := false) -> Vector2i:
	var layout := _compute_layout()
	var grid: Rect2 = layout["grid"]
	var cs: float = layout["cs"]
	if cs <= 0.0 or (not clamp_to_grid and not grid.has_point(pos)):
		return Vector2i(-1, -1)
	var n := logic.size
	var col := clampi(int((pos.x - grid.position.x) / cs), 0, n - 1)
	var row := clampi(int((pos.y - grid.position.y) / cs), 0, n - 1)
	return Vector2i(col, row)


# ---------------------------------------------------------------------------
# Mouse & Touch Drag-Paint Input
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if logic == null or logic.size <= 0 or logic.is_completed or _reveal_progress > 0.0 or mouse_filter == MOUSE_FILTER_IGNORE:
		return
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return

	var pointer := -1
	var pressed := false
	var released := false
	var canceled := false
	var right_click := false
	var pos := Vector2.ZERO

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.index != 0 and not _dragging:
			return
		pointer = st.index
		pressed = st.pressed
		released = not st.pressed
		canceled = st.canceled
		pos = st.position
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		pointer = sd.index
		pos = sd.position
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			pointer = POINTER_MOUSE_LEFT
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			pointer = POINTER_MOUSE_RIGHT
			right_click = true
		else:
			return
		pressed = mb.pressed
		released = not mb.pressed
		canceled = mb.canceled
		pos = mb.position
	elif event is InputEventMouseMotion:
		if not _dragging or (_drag_pointer != POINTER_MOUSE_LEFT and _drag_pointer != POINTER_MOUSE_RIGHT):
			return
		pointer = _drag_pointer
		pos = (event as InputEventMouseMotion).position
	else:
		return

	if _dragging and pointer != _drag_pointer:
		return

	if canceled:
		if _dragging:
			cancel_drag()
			accept_event()
		return

	if pressed:
		cancel_drag()
		var cell := _pos_to_cell(pos)
		if cell.x < 0:
			return
		_dragging = true
		_drag_pointer = pointer
		_straight_drag = GameRulesRegistry.get_rule("nonograms", "drag_style") != "freehand"
		_press_pos = pos
		_anchor_cell = cell
		_active_cell = cell
		DragEffect.suppress()
		stroke_started.emit(cell.y * logic.size + cell.x, right_click)
		queue_redraw()
		accept_event()
		return

	if not _dragging:
		return

	_drag_pos = pos
	var cur_cell := _drag_target(pos)
	if cur_cell.x >= 0 and cur_cell != _active_cell:
		_extend_drag_to(cur_cell)
	if released:
		cancel_drag()
	else:
		queue_redraw()
	accept_event()


func _drag_target(pos: Vector2) -> Vector2i:
	var cell := _pos_to_cell(pos, _straight_drag)
	if not _straight_drag or cell.x < 0:
		return cell
	if _drag_axis == Vector2i.ZERO:
		# Crossing a corner or starting near a cell edge isn't enough to pick an axis.
		var travel := (pos - _press_pos).abs()
		var threshold := maxf(6.0, get_cell_size() * 0.35)
		if cell.x != _anchor_cell.x and travel.x >= threshold and travel.x > travel.y * 1.5:
			_drag_axis = Vector2i.RIGHT
		elif cell.y != _anchor_cell.y and travel.y >= threshold and travel.y > travel.x * 1.5:
			_drag_axis = Vector2i.DOWN
	return _anchor_cell + (cell - _anchor_cell) * _drag_axis


func _extend_drag_to(target: Vector2i) -> void:
	var n := logic.size
	for step in Geometry2D.bresenham_line(_active_cell, target):
		var previous := _active_cell
		if step == previous:
			continue
		_active_cell = step
		if _drag_axis != Vector2i.ZERO and (
				step.distance_squared_to(_anchor_cell) < previous.distance_squared_to(_anchor_cell)):
			stroke_retracted.emit(previous.y * n + previous.x)
		else:
			stroke_continued.emit(step.y * n + step.x)
		if not _dragging:
			return


func stroke_length() -> int:
	if _drag_axis == Vector2i.ZERO:
		return 0
	var span := (_active_cell - _anchor_cell).abs()
	return 1 + span.x + span.y


func stroke_badge_rect() -> Rect2:
	if stroke_length() == 0:
		return Rect2()
	var grid := grid_rect()
	var cs := grid.size.x / logic.size
	var height := clampf(roundf(cs * 0.8), 36.0, 40.0)
	var extent := Vector2(height + 8.0, height)
	var clearance := maxf(minf(height * 1.3, grid.size.x * 0.25), (cs + extent.x) * 0.5 + 3.0)
	var offset := Vector2(1.0 if PlatformSettings.mirror_controls else -1.0, -1.0) * clearance
	# Flip at the edges so the count doesn't cover the clue strips or the active line.
	var bounds := Rect2(grid.position + extent * 0.5, grid.size - extent)
	if _drag_pos.x + offset.x < bounds.position.x or _drag_pos.x + offset.x > bounds.end.x:
		offset.x = -offset.x
	if _drag_pos.y + offset.y < bounds.position.y:
		offset.y = -offset.y
	var center := (_drag_pos + offset).clamp(bounds.position, bounds.end)
	return Rect2((center - extent * 0.5).round(), extent)


# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

func _draw() -> void:
	if logic == null or logic.size <= 0:
		return
	if is_picture_revealed():
		var frame := get_reveal_frame_rect()
		var art := _compute_reveal_grid()
		_draw_framed_artwork(self, frame, art, logic)
		_draw_caption(frame, art)
		return
	var layout := _compute_layout()
	var cs: float = layout["cs"]
	if cs < 4.0:
		return
	var play_grid: Rect2 = layout["grid"]
	var n := logic.size

	var active_grid := play_grid
	var active_cs := cs
	if _reveal_progress > 0.001:
		var rev_grid := _compute_reveal_grid()
		active_grid = Rect2(
			play_grid.position.lerp(rev_grid.position, _reveal_progress),
			play_grid.size.lerp(rev_grid.size, _reveal_progress)
		)
		active_cs = active_grid.size.x / float(n)

	var clue_alpha := clampf(1.0 - _reveal_progress * 2.1, 0.0, 1.0)
	if clue_alpha > 0.01:
		_draw_clue_headers(cs, play_grid, clue_alpha)

	var frame_alpha := clampf((_reveal_progress - 0.10) / 0.90, 0.0, 1.0)
	if frame_alpha > 0.01:
		var mat_pad := maxf(10.0, floorf(active_cs * 0.42))
		var outer := active_grid.grow(mat_pad).grow_side(SIDE_BOTTOM, _caption_height() * frame_alpha)
		_draw_reveal_frame_chrome(self, outer, active_grid, frame_alpha, logic.picture != null)

	_draw_cells(active_cs, active_grid)
	if clue_alpha > 0.0:
		for i in 2 * n:
			var t := _motion.progress(-1 - i)
			if t >= 0.76:
				continue
			var along := Vector2.RIGHT if i < n else Vector2.DOWN
			var across := Vector2.DOWN if i < n else Vector2.RIGHT
			var end := play_grid.position + across * ((i % n) + 0.5) * cs
			var head := t / 0.61
			var path := PackedVector2Array([end + along * cs * n, end])
			BoardMotion.trace_line(self, path, head - 0.22, head,
					AppTheme.custom_color("text_secondary", Color("ffde87")), maxf(1.5, cs * 0.05))

	var subdiv_alpha := clampf(1.0 - _reveal_progress * 2.0, 0.0, 1.0)
	if n >= 10 and subdiv_alpha > 0.01:
		_draw_subdivisions(cs, play_grid, subdiv_alpha)
	if _hint_index >= 0 and _hint_index < n * n and _reveal_progress < 0.01:
		_draw_hint_ring(cs)
	if stroke_length() > 0:
		_draw_stroke_badge()


func _draw_stroke_badge() -> void:
	var rect := stroke_badge_rect()
	var bg := _reveal_canvas_bg()
	var ink := _readable_ink(_filled_cell_color(), bg)
	var box := MenuStyle.panel(bg, roundi(rect.size.y * 0.5), ink)
	box.set_border_width_all(2)
	draw_style_box(box, rect)
	var font_size := roundi(rect.size.y * 0.62)
	var baseline := rect.get_center().y + (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5
	draw_string(_bold, Vector2(rect.position.x, roundf(baseline)), str(stroke_length()),
			HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, ink)


func _draw_clue_headers(cs: float, grid: Rect2, alpha: float = 1.0) -> void:
	var n := logic.size
	# On short phones the canvas scales down. Keep clues near 12 rendered pixels where they fit.
	var min_font := minf(cs * 0.5, 12.0 / get_viewport().get_final_transform().get_scale().y)
	var font_size := roundi(clampf(maxf(cs * 0.44, min_font), 11.0, 21.0))

	for r in n:
		var rect := get_row_clue_rect(r)
		var sat := logic.row_satisfied[r] != 0
		var err := logic.row_conflict[r] != 0
		var hovered := _dragging and _active_cell.y == r
		_draw_clue_strip(rect, logic.row_clues[r], true, sat, err, hovered, r, cs, font_size, alpha)

	for c in n:
		var rect := get_col_clue_rect(c)
		var sat := logic.col_satisfied[c] != 0
		var err := logic.col_conflict[c] != 0
		var hovered := _dragging and _active_cell.x == c
		_draw_clue_strip(rect, logic.col_clues[c], false, sat, err, hovered, c, cs, font_size, alpha)

	# Subtle corner emblem anchoring the header axes.
	var corner_size := minf(grid.position.x - _compute_layout()["origin"].x,
			grid.position.y - _compute_layout()["origin"].y) - maxf(6.0, cs * 0.22)
	if corner_size >= 16.0:
		var corner := Rect2(_compute_layout()["origin"] + Vector2(2.0, 2.0), Vector2(corner_size, corner_size))
		var accent := _divider_color()
		var center := corner.get_center()
		var s := minf(corner.size.x * 0.22, 10.0)
		draw_rect(Rect2(center - Vector2(s, s), Vector2(s * 0.85, s * 0.85)), Color(accent, 0.35 * alpha), true)
		draw_rect(Rect2(center + Vector2(s * 0.15, s * 0.15), Vector2(s * 0.85, s * 0.85)), Color(accent, 0.35 * alpha), true)
		draw_rect(Rect2(center + Vector2(s * 0.15, -s), Vector2(s * 0.85, s * 0.85)), Color(accent, 0.18 * alpha), false, 1.5)
		draw_rect(Rect2(center + Vector2(-s, s * 0.15), Vector2(s * 0.85, s * 0.85)), Color(accent, 0.18 * alpha), false, 1.5)


func _draw_clue_strip(
	rect: Rect2,
	clues: Array,
	is_row: bool,
	satisfied: bool,
	conflict: bool,
	hovered: bool,
	line_idx: int,
	cs: float,
	font_size: int,
	alpha: float = 1.0
) -> void:
	var colors := _clue_strip_colors(satisfied, conflict, hovered, line_idx)
	var bg: Color = colors["bg"]
	var border: Color = colors["border"]
	var ink: Color = colors["ink"]
	if conflict and not AppTheme.is_dark:
		ink = ink.darkened(0.45)
	bg.a *= alpha
	border.a *= alpha
	ink.a *= alpha

	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(clampi(roundi(cs * 0.16), 4, 9))
	if conflict:
		box.set_border_width_all(2)
		box.border_color = border
	elif hovered or satisfied:
		box.set_border_width_all(1)
		box.border_color = border
	elif border.a > 0.0:
		box.set_border_width_all(1)
		box.border_color = border
	draw_style_box(box, rect)

	# Non-color state badge on the outer edge (checkmark for satisfied, ! for conflict).
	var badge_reserve := 0.0
	if satisfied or conflict:
		badge_reserve = clampf(cs * 0.36, 10.0, 17.0)
		var inset_pad := maxf(2.0, cs * 0.07)
		var badge_center := Vector2(rect.position.x + inset_pad + badge_reserve * 0.48, rect.get_center().y) if is_row \
				else Vector2(rect.get_center().x, rect.position.y + inset_pad + badge_reserve * 0.48)
		if conflict:
			_draw_conflict_badge(badge_center, badge_reserve * 0.38, ink)
		else:
			var t := _motion.progress(-1 - line_idx - (0 if is_row else logic.size))
			_draw_check_badge(badge_center, badge_reserve * 0.38, ink, smoothstep(0.56, 1.0, t))

	# Lay out clue numbers aligned toward the grid edge (right for rows, bottom for columns).
	var count := clues.size()
	if count <= 0:
		return
	var pad := maxf(3.0, cs * 0.10)
	var ascent := _bold.get_ascent(font_size)
	var descent := _bold.get_descent(font_size)
	var baseline_off := (ascent - descent) * 0.5
	# Keep the strike distinct from narrow digits as the stroke satisfies each clue.
	var strike := Color(ink, (0.52 if AppTheme.is_dark else 0.8) * alpha)

	if is_row:
		var usable_left := rect.position.x + badge_reserve + pad * 0.5
		var usable_right := rect.end.x - pad
		var usable_w := maxf(1.0, usable_right - usable_left)
		var slot_w := minf(cs * 0.56, usable_w / count)
		var group_w := slot_w * count
		var start_x := usable_right - group_w
		var cy := rect.get_center().y
		for i in count:
			var num_str := str(int(clues[i]))
			var cx := start_x + (i + 0.5) * slot_w
			_draw_fitted_clue_text(Vector2(cx, cy), slot_w, num_str, font_size, baseline_off, ink)
		if satisfied:
			var strike_y := cy + 0.5
			draw_line(
				Vector2(start_x + 1.0, strike_y),
				Vector2(usable_right - 1.0, strike_y),
				strike,
				maxf(1.2, cs * 0.045),
				true
			)
	else:
		var usable_top := rect.position.y + badge_reserve + pad * 0.5
		var usable_bottom := rect.end.y - pad
		var usable_h := maxf(1.0, usable_bottom - usable_top)
		var slot_h := minf(cs * 0.56, usable_h / count)
		var group_h := slot_h * count
		var start_y := usable_bottom - group_h
		var cx := rect.get_center().x
		var max_w := maxf(4.0, rect.size.x - 3.0)
		for i in count:
			var num_str := str(int(clues[i]))
			var cy := start_y + (i + 0.5) * slot_h
			_draw_fitted_clue_text(Vector2(cx, cy), max_w, num_str, font_size, baseline_off, ink)
		if satisfied:
			var half_w := minf(rect.size.x * 0.34, 9.0)
			for i in count:
				var cy := start_y + (i + 0.5) * slot_h + 0.5
				draw_line(
					Vector2(cx - half_w, cy),
					Vector2(cx + half_w, cy),
					strike,
					maxf(1.2, cs * 0.045),
					true
				)


func _draw_fitted_clue_text(
	center: Vector2,
	max_width: float,
	text: String,
	font_size: int,
	baseline_off: float,
	color: Color
) -> void:
	var measured := _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if measured > max_width and measured > 1.0:
		var sx := max_width / measured
		draw_set_transform(center.round(), 0.0, Vector2(sx, 1.0))
		draw_string(_bold, Vector2(-measured * 0.5, roundf(baseline_off)), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
		draw_set_transform(Vector2.ZERO)
		return
	draw_string(_bold, Vector2(roundf(center.x - max_width * 0.5), roundf(center.y + baseline_off)),
			text, HORIZONTAL_ALIGNMENT_CENTER, max_width, font_size, color)


func _draw_check_badge(center: Vector2, radius: float, color: Color, t: float) -> void:
	var r := maxf(3.0, radius)
	var pts := PackedVector2Array([
		center + Vector2(-r * 0.75, 0.0),
		center + Vector2(-r * 0.15, r * 0.62),
		center + Vector2(r * 0.85, -r * 0.65),
	])
	if t < 0.35:
		draw_line(pts[0], pts[0].lerp(pts[1], t / 0.35), color, maxf(1.6, r * 0.36), true)
	else:
		pts[2] = pts[1].lerp(pts[2], (t - 0.35) / 0.65)
		draw_polyline(pts, color, maxf(1.6, r * 0.36), true)


func _draw_conflict_badge(center: Vector2, radius: float, color: Color) -> void:
	var r := maxf(3.2, radius)
	var stroke := maxf(1.6, r * 0.42)
	draw_line(center + Vector2(0.0, -r * 0.75), center + Vector2(0.0, r * 0.18), color, stroke, true)
	draw_circle(center + Vector2(0.0, r * 0.68), stroke * 0.58, color, true, -1, true)


func _draw_cells(cs: float, grid: Rect2) -> void:
	var n := logic.size
	var reveal_canvas := _reveal_canvas_bg()
	var fill_color := _readable_ink(_filled_cell_color(), reveal_canvas) if _reveal_progress > 0.5 else _filled_cell_color()
	var fill_border := _filled_cell_border(fill_color)
	var mark_color := _mark_color()
	var err_color := _error_color()
	var play_inset := maxf(1.5, cs * 0.085)
	var inset := lerpf(play_inset, 0.0, _reveal_progress)
	var play_radius := float(clampi(roundi(cs * 0.16), 3, 9))
	var radius := roundi(lerpf(play_radius, 0.0, _reveal_progress))
	var x_alpha := clampf(1.0 - _reveal_progress * 2.4, 0.0, 1.0)
	var detail_alpha := clampf(1.0 - _reveal_progress * 1.4, 0.0, 1.0)

	# Subtle crosshair tint on active drag row/column.
	if _dragging and _active_cell.x >= 0 and _reveal_progress < 0.01:
		var band_tint := Color(fill_color, 0.09 if AppTheme.is_dark else 0.08)
		draw_rect(Rect2(grid.position.x, grid.position.y + _active_cell.y * cs, grid.size.x, cs), band_tint)
		draw_rect(Rect2(grid.position.x + _active_cell.x * cs, grid.position.y, cs, grid.size.y), band_tint)

	for i in n * n:
		var r := i / n
		var c := i % n
		var rect := Rect2(grid.position + Vector2(c * cs, r * cs), Vector2(cs, cs))
		var state := logic.cells[i]

		if state == NonogramsLogic.FILLED:
			var tile_rect := rect.grow(-inset)
			var stamp := _motion.progress(i)
			if stamp < 1.0:
				var pressure := BoardMotion.settle(stamp)
				tile_rect = tile_rect.grow(-cs * 0.16 * (1.0 - pressure))
				tile_rect.position.y -= cs * 0.10 * (1.0 - pressure)
				draw_rect(rect.grow(-inset * 0.5), Color(fill_color, 0.36 * (1.0 - stamp)), false, cs * 0.04)
			var border_col := Color(fill_border, detail_alpha)
			var box := MenuStyle.panel(fill_color, radius, border_col)
			box.set_border_width_all(1 if detail_alpha > 0.05 else 0)
			draw_style_box(box, tile_rect)
			if detail_alpha > 0.05:
				# Crisp top bevel highlight for glass depth without triggering HDR bloom.
				var sheen_h := maxf(1.5, tile_rect.size.y * 0.14)
				var sheen_color := Color.WHITE if not AppTheme.uses_glow() else Color(0.95, 0.98, 1.0)
				draw_rect(
					Rect2(tile_rect.position + Vector2(radius * 0.45, 1.5),
						Vector2(maxf(0.0, tile_rect.size.x - radius * 0.9), sheen_h)),
					Color(sheen_color, 0.20 * detail_alpha)
				)
			if _reveal_progress < 0.01 and (logic.row_conflict[r] != 0 or logic.col_conflict[c] != 0):
				var warn_box := MenuStyle.panel(Color.TRANSPARENT, radius, err_color)
				warn_box.set_border_width_all(maxi(2, roundi(cs * 0.065)))
				draw_style_box(warn_box, tile_rect)
		elif state == NonogramsLogic.MARKED_X and x_alpha > 0.01:
			var base_a := 0.22 if (logic.is_completed and _reveal_progress <= 0.001) else 1.0
			_draw_x_mark(rect.get_center(), cs, Color(mark_color, mark_color.a * base_a * x_alpha))

		if _reveal_progress < 0.01 and i == _highlight_index and _pulse > 0.0 and i != _hint_index:
			var ring_col := _readable_ink(fill_color, _board_tint())
			draw_rect(rect.grow(-2.0), Color(ring_col, _pulse * 0.85), false, 2.0)


func _draw_x_mark(center: Vector2, side: float, color: Color) -> void:
	var arm := side * 0.17
	var stroke := maxf(1.6, side * 0.072)
	var a := Vector2(arm, arm)
	var b := Vector2(arm, -arm)
	draw_line(center - a, center + a, color, stroke, true)
	draw_line(center - b, center + b, color, stroke, true)


func _draw_subdivisions(cs: float, grid: Rect2, alpha: float = 1.0) -> void:
	var n := logic.size
	var color := _divider_color()
	color.a *= alpha
	var width := maxf(2.4, cs * 0.095)
	var layout := _compute_layout()
	var gw: float = layout["gutter_w"]
	var gh: float = layout["gutter_h"]
	var step := 5
	for k in range(step, n, step):
		var x := grid.position.x + k * cs
		var y := grid.position.y + k * cs
		# Grid dividers
		draw_line(Vector2(x, grid.position.y), Vector2(x, grid.end.y), color, width, false)
		draw_line(Vector2(grid.position.x, y), Vector2(grid.end.x, y), color, width, false)
		# Subtle guide extension into clue headers so groups of 5 align visually
		draw_line(Vector2(x, grid.position.y - gh), Vector2(x, grid.position.y), Color(color.r, color.g, color.b, 0.42 * alpha), 1.5, false)
		draw_line(Vector2(grid.position.x - gw, y), Vector2(grid.position.x, y), Color(color.r, color.g, color.b, 0.42 * alpha), 1.5, false)


static func _reveal_canvas_bg() -> Color:
	if AppTheme.palette.is_custom():
		var bg := AppTheme.get_color("background").clamp()
		return bg.darkened(0.18) if AppTheme.is_dark else bg.lerp(Color.WHITE, 0.45)
	if AppTheme.is_neon:
		return Color("091024")
	if AppTheme.is_dark:
		return Color("121826")
	return Color("f8fbff")


static func _reveal_fill_color(canvas_bg: Color) -> Color:
	var preferred: Color
	if AppTheme.palette.is_custom():
		preferred = AppTheme.custom_color("text_primary", FILL_NEON)
	elif AppTheme.is_neon:
		preferred = FILL_NEON
	elif AppTheme.is_dark:
		preferred = FILL_DARK
	else:
		preferred = FILL_LIGHT
	return _readable_ink(preferred, canvas_bg)


static func _draw_reveal_frame_chrome(
	canvas: CanvasItem,
	outer: Rect2,
	art_rect: Rect2,
	alpha: float,
	has_picture: bool
) -> void:
	var canvas_bg := _reveal_canvas_bg()
	var mat_bg := canvas_bg.lightened(0.09) if ThemePalette.is_dark_color(canvas_bg) else canvas_bg.darkened(0.06)
	var accent := _reveal_fill_color(canvas_bg)
	var border_col := _readable_ink(accent, mat_bg)
	var radius := clampi(roundi(minf(outer.size.x, outer.size.y) * 0.065), 8, 16)

	var outer_box := StyleBoxFlat.new()
	outer_box.bg_color = Color(mat_bg, alpha)
	outer_box.set_corner_radius_all(radius)
	outer_box.set_border_width_all(2)
	outer_box.border_color = Color(border_col, alpha)
	if AppTheme.uses_glow():
		outer_box.shadow_color = Color(border_col, 0.16 * alpha)
		outer_box.shadow_size = 10
	else:
		outer_box.shadow_color = Color(0.0, 0.0, 0.0, 0.16 * alpha)
		outer_box.shadow_size = 8
		outer_box.shadow_offset = Vector2(0, 3)
	canvas.draw_style_box(outer_box, outer)

	# Keep the authored colors on dark paper, even inside a light gallery mat.
	var paper := NonogramsPicture.CANVAS if has_picture else canvas_bg
	canvas.draw_rect(art_rect.grow(2.0), Color(paper, alpha), true)
	canvas.draw_rect(art_rect.grow(2.0), Color(border_col, 0.42 * alpha), false, 1.5)


static func _draw_framed_artwork(
	canvas: CanvasItem,
	outer: Rect2,
	art_rect: Rect2,
	model: NonogramsLogic
) -> void:
	_draw_reveal_frame_chrome(canvas, outer, art_rect, 1.0, model.picture != null)
	var fill_col := _reveal_fill_color(_reveal_canvas_bg())
	var n := model.size
	var cs := art_rect.size.x / float(maxi(1, n))
	for i in n * n:
		if model.cells[i] != NonogramsLogic.FILLED:
			continue
		if model.picture:
			fill_col = NonogramsPicture.COLORS[model.picture.pixels[i]]
		var r := i / n
		var c := i % n
		var x0 := floorf(art_rect.position.x + c * cs)
		var y0 := floorf(art_rect.position.y + r * cs)
		var x1 := floorf(art_rect.position.x + (c + 1) * cs)
		var y1 := floorf(art_rect.position.y + (r + 1) * cs)
		canvas.draw_rect(Rect2(x0, y0, maxf(1.0, x1 - x0), maxf(1.0, y1 - y0)), fill_col, true)


func _draw_caption(frame: Rect2, art: Rect2) -> void:
	var message := logic.reveal_message()
	var width := frame.size.x - 16.0
	var font_size := roundi(_caption_height() * 0.5)
	var measured := _bold.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if measured > width:
		font_size = maxi(1, floori(font_size * width / measured))
	var baseline := (art.end.y + frame.end.y + _bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5
	var origin := Vector2(frame.position.x + 8.0, roundf(baseline))
	draw_string(_bold, origin, message, HORIZONTAL_ALIGNMENT_CENTER, width, font_size,
			_readable_ink(MenuStyle.ink(), _reveal_canvas_bg()))


func _draw_hint_ring(cs: float) -> void:
	var n := logic.size
	var col := _hint_index % n
	var row := _hint_index / n
	var rect := get_cell_rect(col, row).grow(-maxf(1.5, cs * 0.06))
	var hint_col := AppTheme.custom_color("text_secondary", HINT_FALLBACK)
	if not AppTheme.is_dark and not AppTheme.palette.is_custom():
		hint_col = Color("8c4b00")
	var outline := MenuStyle.on_accent(hint_col)
	var boost := 1.0 + _pulse * 0.25
	draw_rect(rect, outline, false, maxf(3.0, cs * 0.12) * boost)
	draw_rect(rect, hint_col, false, maxf(2.0, cs * 0.07) * boost)


# ---------------------------------------------------------------------------
# Theme-aware high-contrast color resolution
# ---------------------------------------------------------------------------

func _clue_strip_colors(satisfied: bool, conflict: bool, hovered: bool, line_idx: int) -> Dictionary:
	var alt := (line_idx % 2) == 1
	if AppTheme.palette.is_custom():
		var page_bg := AppTheme.get_color("background").clamp()
		var base_bg := page_bg.lightened(0.07 if alt else 0.04) if AppTheme.is_dark \
				else page_bg.darkened(0.06 if alt else 0.03)
		var primary := AppTheme.custom_color("text_primary", Color.WHITE)
		var secondary := AppTheme.custom_color("text_secondary", Color("66e0d0"))
		var err := AppTheme.custom_color("text_error", ERROR_DARK)
		if conflict:
			var bg := base_bg.lerp(err, 0.16)
			return {"bg": bg, "border": err, "ink": _readable_ink(err, bg)}
		if satisfied:
			var bg := base_bg.lerp(secondary, 0.10)
			return {"bg": bg, "border": Color(secondary, 0.82), "ink": _readable_ink(secondary, bg)}
		var bg := base_bg.lerp(primary, 0.12) if hovered else base_bg
		var border := primary if hovered else Color(primary, 0.25)
		return {"bg": bg, "border": border, "ink": _readable_ink(primary, bg)}

	if AppTheme.is_neon:
		if conflict:
			return {"bg": Color("380918"), "border": ERROR_DARK, "ink": Color("ffe0e6")}
		if satisfied:
			return {"bg": Color("0b2328"), "border": Color("38cbb8"), "ink": Color("9cf0e5")}
		var bg := Color("162244") if hovered else (Color("0f1730") if alt else Color("0c1227"))
		var border := Color("5cf0e8") if hovered else Color("344978")
		return {"bg": bg, "border": border, "ink": Color("f0f7ff")}

	if AppTheme.is_dark:
		if conflict:
			return {"bg": Color("441220"), "border": Color("ff667c"), "ink": Color("ffe3e8")}
		if satisfied:
			return {"bg": Color("152e2d"), "border": Color("49c4b0"), "ink": Color("a6f2e4")}
		var bg := Color("27314a") if hovered else (Color("212738") if alt else Color("1b2030"))
		var border := Color("6ec2ff") if hovered else Color("39435c")
		return {"bg": bg, "border": border, "ink": Color("f2f6fc")}

	# Light mode
	if conflict:
		return {"bg": Color("fbd4dc"), "border": ERROR_LIGHT, "ink": Color("72071d")}
	if satisfied:
		return {"bg": Color("cbece3"), "border": Color("1d7a66"), "ink": Color("0c4237")}
	var bg := Color("cfe0f2") if hovered else (Color("dfe9f4") if alt else Color("e9f0f7"))
	var border := Color("1a4a68") if hovered else Color("b4c6db")
	return {"bg": bg, "border": border, "ink": Color("102038")}


func _filled_cell_color() -> Color:
	if AppTheme.palette.is_custom():
		var primary := AppTheme.custom_color("text_primary", FILL_NEON)
		return _readable_ink(primary, _board_tint())
	if AppTheme.is_neon:
		return FILL_NEON
	if AppTheme.is_dark:
		return FILL_DARK
	return FILL_LIGHT


func _filled_cell_border(fill: Color) -> Color:
	if AppTheme.is_dark:
		return fill.lightened(0.24)
	return fill.darkened(0.24)


func _mark_color() -> Color:
	var bg := _board_tint()
	if AppTheme.palette.is_custom():
		var sec := AppTheme.custom_color("text_secondary", Color("b6cbe8"))
		return _readable_ink(sec, bg)
	if AppTheme.is_neon:
		return Color("b8d0ee")
	if AppTheme.is_dark:
		return Color("b8c9e0")
	return Color("304560")


func _error_color() -> Color:
	if AppTheme.palette.is_custom():
		return AppTheme.custom_color("text_error", ERROR_DARK)
	return ERROR_DARK if AppTheme.is_dark else ERROR_LIGHT


func _divider_color() -> Color:
	if AppTheme.palette.is_custom():
		return AppTheme.custom_color("text_primary", Color("8ce8ff"))
	if AppTheme.is_neon:
		return Color("6fe8e8")
	if AppTheme.is_dark:
		return Color("7c92b4")
	return Color("3e5775")


static func _readable_ink(preferred: Color, bg: Color) -> Color:
	var clean := Color(preferred.r, preferred.g, preferred.b, 1.0).clamp()
	var clean_bg := Color(bg.r, bg.g, bg.b, 1.0).clamp()
	var tint := 0.7 if AppTheme.uses_glow() else 1.0
	var eff_bg := Color(clean_bg.r * tint, clean_bg.g * tint, clean_bg.b * tint, 1.0)
	var eff_clean := Color(clean.r * tint, clean.g * tint, clean.b * tint, 1.0)
	# Require headroom above WCAG 4.5:1 after content_tint() and ACES tonemapping.
	if ThemePalette.contrast_ratio(eff_clean, eff_bg) >= 6.0:
		return clean
	var white_c := ThemePalette.contrast_ratio(Color(tint, tint, tint, 1.0), eff_bg)
	var dark_target := Color("0a1020")
	var dark_c := ThemePalette.contrast_ratio(
			Color(dark_target.r * tint, dark_target.g * tint, dark_target.b * tint, 1.0), eff_bg)
	var target := Color.WHITE if white_c >= dark_c else dark_target
	# Preserve the custom hue while lifting/deepening enough to exceed 6:1 rendered contrast.
	for step in range(1, 11):
		var candidate := clean.lerp(target, float(step) / 10.0)
		var eff_cand := Color(candidate.r * tint, candidate.g * tint, candidate.b * tint, 1.0)
		if ThemePalette.contrast_ratio(eff_cand, eff_bg) >= 6.0:
			return candidate
	return target


func _start_pulse(duration: float) -> void:
	_kill_pulse()
	_pulse = 1.0
	_pulse_tween = create_tween()
	_pulse_tween.tween_method(func(v: float) -> void:
		_pulse = v
		queue_redraw()
	, 1.0, 0.0, duration)


func _kill_pulse() -> void:
	if _pulse_tween != null:
		_pulse_tween.kill()
		_pulse_tween = null
