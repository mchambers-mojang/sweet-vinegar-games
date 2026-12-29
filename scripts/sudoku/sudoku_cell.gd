class_name SudokuCell
extends Control

## A single cell in the Sudoku grid

signal cell_pressed(index: int)

var index: int = 0
var row: int = 0
var col: int = 0
var box: int = 0

## Number of symbols in the grid (9 for standard, 6 for mini).
## Used to determine the pencil-mark grid layout.
var sym_count: int = 9
## Grid size (number of columns/rows) — used for row/col/box computation.
var grid_size: int = 9

var value: int = 0          # Current displayed number (0 = empty)
var is_given: bool = false   # Whether this was part of the original puzzle
var is_error: bool = false   # Whether this cell has a conflict
var is_selected: bool = false
var is_highlighted: bool = false       # Same row/col/box as selected
var is_same_number: bool = false       # Same number as selected cell
var is_same_color: bool = false        # Same user-applied color as selected cell
var is_multi_selected: bool = false    # Part of a multi-selection group
var pencil_marks: Array[int] = []
var cell_color: Color = Color.TRANSPARENT  # User-applied color coding

## Killer Sudoku: target sum label shown in the top-left corner.
## 0 = not a cage anchor; positive = display this sum.
var cage_anchor_sum: int = 0
var cage_edges: Array[bool] = [false, false, false, false]
var show_diagonals := false
var thermo_in := Vector2.ZERO
var thermo_out := Vector2.ZERO
var dots: Array[int] = [0, 0, 0, 0]

const PAINT := [Color.TRANSPARENT, Color("ff7487"), Color("ffa047"), Color("ffe455"),
		Color("50da95"), Color("63baff"), Color("c993ff")]
static var _digit_font := MenuStyle.bold()
const PencilFold := preload("res://scripts/ui/pencil_fold.gd")
var _fold: PencilFold
var _digit_scale := 1.0
var _bounce_tween: Tween
var _flash_tween: Tween
var _select_tween: Tween
var _highlight_tween: Tween
var _same_num_tween: Tween
var _same_color_tween: Tween
var _flash_base_color: Color = Color.TRANSPARENT
var _flash_alpha: float = 0.0  # 0 = no flash, 1 = full flash
var _select_alpha: float = 0.0  # 0 = unselected, 1 = fully selected
var _highlight_alpha: float = 0.0  # row/col/box highlight
var _same_num_alpha: float = 0.0  # same number highlight
var _same_color_alpha: float = 0.0  # same color highlight


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	gui_input.connect(_on_gui_input)


func setup(cell_index: int, spec: SudokuGridSpec) -> void:
	index = cell_index
	grid_size = spec.size
	sym_count = spec.sym_max
	row = index / grid_size
	col = index % grid_size
	box = (row / spec.region_h) * (grid_size / spec.region_w) + col / spec.region_w


func set_value(val: int, given: bool = false) -> void:
	_transition_notes(val, [], not given)
	value = val
	is_given = given
	is_error = false
	if val != 0:
		pencil_marks.clear()
	if not given and not PlatformSettings.reduce_motion and not (_fold and _fold.poses.has(0)):
		_play_bounce()
	queue_redraw()


func restore_move(val: int, marks: Array) -> void:
	_transition_notes(val, marks, true)
	value = val
	is_error = false
	pencil_marks.assign(marks)
	pencil_marks.sort()
	queue_redraw()


func _transition_notes(val: int, marks: Array, animate: bool) -> void:
	if not animate or not ((val and not pencil_marks.is_empty()) or (value and not marks.is_empty())) \
			or get_mouse_filter_with_override() == MOUSE_FILTER_IGNORE:
		if _fold:
			_fold.clear()
		return
	if _bounce_tween:
		_bounce_tween.kill()
		_digit_scale = 1.0
	if not _fold:
		_fold = PencilFold.new(self)
	var mask := 0
	for mark in (pencil_marks if val else marks):
		mask |= 1 << (int(mark) - 1)
	_fold.change(0, value, mask if val else 0, val, 0 if val else mask)


func set_pencil_mark(val: int, active: bool) -> void:
	if _fold:
		_fold.clear()
	if active and val not in pencil_marks:
		pencil_marks.append(val)
		pencil_marks.sort()
	elif not active and val in pencil_marks:
		pencil_marks.erase(val)
	queue_redraw()


func set_pencil_marks(marks: Array) -> void:
	if _fold:
		_fold.clear()
	pencil_marks.clear()
	for mark in marks:
		pencil_marks.append(int(mark))
	pencil_marks.sort()
	queue_redraw()


func toggle_pencil_mark(val: int) -> void:
	if _fold:
		_fold.clear()
	if val in pencil_marks:
		pencil_marks.erase(val)
	else:
		pencil_marks.append(val)
		pencil_marks.sort()
	queue_redraw()


func clear_cell() -> void:
	if is_given:
		return
	if _fold:
		_fold.clear()
	value = 0
	is_error = false
	pencil_marks.clear()
	queue_redraw()


func set_cell_color(color: Color) -> void:
	cell_color = color
	queue_redraw()


func set_selected(selected: bool) -> void:
	if is_selected == selected:
		return
	is_selected = selected
	if _select_tween and _select_tween.is_running():
		_select_tween.kill()
	_select_tween = create_tween()
	if selected:
		_select_tween.tween_method(_set_select_alpha, _select_alpha, 1.0, 0.12)
	else:
		_select_tween.tween_method(_set_select_alpha, _select_alpha, 0.0, 0.08)


func _set_select_alpha(val: float) -> void:
	_select_alpha = val
	queue_redraw()


func set_highlighted(highlighted: bool) -> void:
	if is_highlighted == highlighted:
		return
	is_highlighted = highlighted
	if _highlight_tween and _highlight_tween.is_running():
		_highlight_tween.kill()
	_highlight_tween = create_tween()
	if highlighted:
		_highlight_tween.tween_method(_set_highlight_alpha, _highlight_alpha, 1.0, 0.12)
	else:
		_highlight_tween.tween_method(_set_highlight_alpha, _highlight_alpha, 0.0, 0.08)


func _set_highlight_alpha(val: float) -> void:
	_highlight_alpha = val
	queue_redraw()


func set_same_number(same: bool) -> void:
	if is_same_number == same:
		return
	is_same_number = same
	if _same_num_tween and _same_num_tween.is_running():
		_same_num_tween.kill()
	_same_num_tween = create_tween()
	if same:
		_same_num_tween.tween_method(_set_same_num_alpha, _same_num_alpha, 1.0, 0.12)
	else:
		_same_num_tween.tween_method(_set_same_num_alpha, _same_num_alpha, 0.0, 0.08)


func _set_same_num_alpha(val: float) -> void:
	_same_num_alpha = val
	queue_redraw()


func set_same_color(same: bool) -> void:
	if is_same_color == same:
		return
	is_same_color = same
	if _same_color_tween and _same_color_tween.is_running():
		_same_color_tween.kill()
	_same_color_tween = create_tween()
	if same:
		_same_color_tween.tween_method(_set_same_color_alpha, _same_color_alpha, 1.0, 0.12)
	else:
		_same_color_tween.tween_method(_set_same_color_alpha, _same_color_alpha, 0.0, 0.08)


func _set_same_color_alpha(val: float) -> void:
	_same_color_alpha = val
	queue_redraw()


func set_multi_selected(selected: bool) -> void:
	if is_multi_selected == selected:
		return
	is_multi_selected = selected
	queue_redraw()


func set_error(error: bool) -> void:
	is_error = error
	queue_redraw()


func _play_bounce() -> void:
	if _bounce_tween and _bounce_tween.is_running():
		_bounce_tween.kill()
	_bounce_tween = create_tween()
	_bounce_tween.tween_method(_set_digit_scale, 1.0, 1.15, 0.05)
	_bounce_tween.tween_method(_set_digit_scale, 1.15, 1.0, 0.1)


func _set_digit_scale(factor: float) -> void:
	_digit_scale = factor
	queue_redraw()


func flash(color: Color, duration: float) -> void:
	_flash_base_color = color
	if _flash_tween and _flash_tween.is_running():
		_flash_tween.kill()
	_flash_tween = create_tween()
	var fade_in := duration * 0.15
	var hold := duration * 0.35
	var fade_out := duration * 0.5
	_flash_tween.tween_method(_set_flash_alpha, 0.0, 1.0, fade_in)
	_flash_tween.tween_interval(hold)
	_flash_tween.tween_method(_set_flash_alpha, 1.0, 0.0, fade_out)


func _set_flash_alpha(val: float) -> void:
	_flash_alpha = val
	queue_redraw()


func _on_gui_input(event: InputEvent) -> void:
	# On touch devices, Godot emits both ScreenTouch and MouseButton for a single tap.
	# Only handle ScreenTouch on mobile and MouseButton on desktop to prevent double-fire.
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			cell_pressed.emit(index)
			accept_event()
	elif event is InputEventMouseButton and not DisplayServer.is_touchscreen_available():
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			cell_pressed.emit(index)
			accept_event()


static func paint_fill(color: Color) -> Color:
	var slot := SudokuInteraction.paint_slot(color)
	return PAINT[slot] if slot >= 0 else color


func _draw() -> void:
	if size.x < 1.0:
		return
	var bg := _draw_face()
	_draw_variant_clues(bg)
	var ink := MenuStyle.on_accent(bg)
	if cage_anchor_sum or cage_edges.has(true):
		_draw_cage(ink)
	var on_clue := thermo_in != Vector2.ZERO or thermo_out != Vector2.ZERO \
			or (show_diagonals and (row == col or row + col == grid_size - 1))
	var pose: PencilFold.Pose = _fold.poses.get(0) if _fold else null
	var center := size * 0.5
	if cage_anchor_sum:
		center += size * Vector2(0.055, 0.09)
	if pose or (not value and not pencil_marks.is_empty()):
		center = _draw_notes(ink, bg, on_clue, center, pose)
	if value or pose:
		if cell_color == Color.TRANSPARENT and not is_error and _select_alpha < 0.5 and not is_multi_selected:
			var digit := AppTheme.get_color("text_given" if is_given else "text_placed")
			if ThemePalette.contrast_ratio(digit, bg) >= 4.5:
				ink = digit
			else:
				var stronger := digit.clamp().lerp(ink, 0.45)
				if ThemePalette.contrast_ratio(stronger, bg) >= 4.5:
					ink = stronger
		var factor := 0.54 if cage_anchor_sum else 0.63
		var outline := maxi(2, roundi(size.y * 0.055)) if on_clue else 0
		if pose:
			factor *= pose.digit_scale()
			ink.a *= pose.digit_alpha()
			bg.a *= pose.digit_alpha()
		_draw_digit(str(pose.digit if pose else value), center, roundi(size.y * factor * _digit_scale), ink, bg, outline)


func _draw_face() -> Color:
	var neon := AppTheme.uses_glow()
	var base := AppTheme.get_color("cell_background")
	var accent := AppTheme.custom_color("text_primary", Color("72eaff") if neon else MenuStyle.accent())
	var secondary := AppTheme.get_color("text_placed").clamp()
	var placed := value != 0 and not is_given
	var fill := Color.TRANSPARENT
	if cell_color != Color.TRANSPARENT:
		fill = paint_fill(cell_color)
	else:
		if placed:
			fill = base.lerp(secondary, 0.18) if neon else AppTheme.get_color("cell_given")
		if _highlight_alpha > 0:
			var highlight := base.lerp(accent, 0.30 if AppTheme.is_dark else 0.23)
			if neon and placed:
				highlight = base.lerp(secondary, 0.23)
			fill = base.blend(fill).lerp(highlight, _highlight_alpha)

	var rect := Rect2(Vector2.ZERO, size).grow(-size.x * 0.076)
	var radius := roundi(size.x * 0.14)
	var selection := 1.0 if is_multi_selected else _select_alpha
	var match_alpha := maxf(_same_num_alpha, _same_color_alpha)
	var rim := Color.TRANSPARENT
	if selection > 0:
		if cell_color == Color.TRANSPARENT:
			fill = base.blend(fill).lerp(accent, selection)
		rim = MenuStyle.on_accent(base.blend(fill))
	elif match_alpha > 0:
		var match_color := AppTheme.custom_color("text_secondary", Color("ffdc84") if neon else MenuStyle.accent())
		if cell_color != Color.TRANSPARENT:
			match_color = MenuStyle.on_accent(fill)
		rim = Color(match_color, match_alpha)
		if cell_color == Color.TRANSPARENT:
			fill = base.blend(fill).lerp(base.lerp(match_color, 0.17), match_alpha)
	if is_error:
		fill = AppTheme.get_color("cell_error")
		if neon:
			fill = fill.lerp(AppTheme.get_color("text_error").clamp(), 0.35)
		rim = MenuStyle.on_accent(fill)
	if _flash_alpha > 0:
		fill = base.blend(fill).lerp(_flash_base_color, _flash_alpha)
	if fill.a > 0 or rim.a > 0:
		var panel := MenuStyle.panel(fill, radius, rim)
		if rim.a > 0:
			panel.set_border_width_all(maxi(2, roundi(size.x * 0.055)))
			if cell_color != Color.TRANSPARENT and selection > 0 and not is_error:
				var outer := MenuStyle.panel(Color.TRANSPARENT, radius + 1, Color(rim.inverted(), selection))
				outer.set_border_width_all(maxi(1, roundi(size.x * 0.038)))
				draw_style_box(outer, rect.grow(outer.border_width_left))
		elif placed and neon:
			panel.border_color = Color(secondary.lightened(0.26), 0.55)
			panel.border_width_top = maxi(1, roundi(size.y * 0.035))
			panel.border_width_left = 1
		draw_style_box(panel, rect)
		if is_error:
			draw_line(size * Vector2(0.34, 0.81), size * Vector2(0.66, 0.81), rim, size.y * 0.05)
	return base.blend(fill)


func _draw_digit(text: String, center: Vector2, pixels: int, ink: Color, bg: Color, outline: int) -> void:
	var width := _digit_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var origin := center + Vector2(-width, _digit_font.get_ascent(pixels) - _digit_font.get_descent(pixels)) * 0.5
	if outline:
		draw_string_outline(_digit_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, outline, bg)
	draw_string(_digit_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, ink)


func _draw_notes(ink: Color, bg: Color, on_clue: bool, destination: Vector2, pose: PencilFold.Pose) -> Vector2:
	var digit_center := destination
	var rows := ceili(sym_count / 3.0)
	var painted := cell_color != Color.TRANSPARENT
	var inset := size.x * (0.14 if cage_edges.has(true) or painted else 0.115)
	var slot := (size - Vector2.ONE * 2 * inset) / Vector2(3, rows)
	var pixels := roundi(minf(slot.x, slot.y) * (1.25 if painted else 1.15))
	if pose:
		ink.a *= pose.note_alpha()
		bg.a *= pose.note_alpha()
	for mark in range(1, sym_count + 1):
		if not (pose.mask & (1 << (mark - 1)) if pose else mark in pencil_marks):
			continue
		var center := Vector2.ONE * inset + slot * (Vector2((mark - 1) % 3, (mark - 1) / 3) + Vector2.ONE * 0.5)
		var font_size := pixels
		# Only the first row shares space with the sum; keep 4-9 in their usual places.
		if cage_anchor_sum and mark <= 3:
			var left := _sum_tag_rect().end.x
			var pitch := (size.x - left - inset) / 3
			center.x = left + pitch * (mark - 0.5)
			font_size = mini(pixels, roundi(pitch * 1.5))
		# Keep edge notes clear of Kropki dots shared with adjacent cells.
		if mark == 4 and dots[SIDE_LEFT]:
			center.x += slot.x * 0.14
		elif mark == 6 and dots[SIDE_RIGHT]:
			center.x -= slot.x * 0.14
		elif mark == 2 and dots[SIDE_TOP]:
			center.y += slot.y * 0.14
		elif mark == 8 and dots[SIDE_BOTTOM]:
			center.y -= slot.y * 0.14
		if pose:
			center = pose.note_position(center, destination)
			if mark == pose.digit:
				digit_center = center
				continue
		_draw_digit(str(mark), center, font_size, ink, bg, roundi(size.y * 0.05) if on_clue else 0)
	return digit_center


func _sum_tag_rect() -> Rect2:
	var width := 0.31 if cage_anchor_sum < 10 else 0.44
	return Rect2(size * Vector2(0.06, 0.055), size * Vector2(width, 0.30))


func _draw_cage(ink: Color) -> void:
	var inset := size.x * 0.095
	var dash := size.x * 0.087
	var width := maxf(1.5, size.x * 0.031)
	for side in 4:
		if not cage_edges[side]:
			continue
		var start := Vector2.ZERO
		var end := size
		if side == SIDE_TOP or side == SIDE_BOTTOM:
			start.y = inset if side == SIDE_TOP else size.y - inset
			end.y = start.y
			start.x = inset if cage_edges[SIDE_LEFT] else 0.0
			end.x -= inset if cage_edges[SIDE_RIGHT] else 0.0
		else:
			start.x = inset if side == SIDE_LEFT else size.x - inset
			end.x = start.x
			start.y = inset if cage_edges[SIDE_TOP] else 0.0
			end.y -= inset if cage_edges[SIDE_BOTTOM] else 0.0
		draw_dashed_line(start, end, ink, width, dash)
	if cage_anchor_sum:
		var tag := _sum_tag_rect()
		var fill := AppTheme.get_color("button_bg") if AppTheme.is_neon else Color("10092e")
		draw_style_box(MenuStyle.panel(fill, 3), tag)
		_draw_digit(str(cage_anchor_sum), tag.get_center(), roundi(size.y * 0.27), MenuStyle.on_accent(fill), Color.TRANSPARENT, 0)


func _draw_variant_clues(background: Color) -> void:
	var center := size * 0.5
	var ink := MenuStyle.on_accent(background)
	if show_diagonals:
		var line := background.lerp(ink, 0.26)
		if row == col:
			draw_line(Vector2.ZERO, size, line, size.x * 0.043, true)
		if row + col == grid_size - 1:
			draw_line(Vector2(0, size.y), Vector2(size.x, 0), line, size.x * 0.043, true)
	if thermo_in != Vector2.ZERO or thermo_out != Vector2.ZERO:
		# Use a solid tint so overlapping strokes don't darken bends or tips.
		var stem := background.lerp(ink, 0.36)
		var width := size.x * 0.13
		for direction in [thermo_in, thermo_out]:
			if direction != Vector2.ZERO:
				draw_line(center, center + direction * center, stem, width, true)
		if thermo_in == Vector2.ZERO:
			var radius := size.x * 0.30
			draw_circle(center, radius, background.lerp(ink, 0.07), true, -1.0, true)
			draw_circle(center, radius, background.lerp(ink, 0.64), false, size.x * 0.053, true)
		elif thermo_in != -thermo_out:
			draw_circle(center, width / 2.0, stem, true, -1.0, true)
	if dots[SIDE_LEFT]:
		_draw_dot(Vector2(0, center.y), dots[SIDE_LEFT])
	if dots[SIDE_TOP]:
		_draw_dot(Vector2(center.x, 0), dots[SIDE_TOP])


func _draw_dot(pos: Vector2, kind: int) -> void:
	var radius := maxf(4.5, size.x * 0.125)
	var fill := Color.WHITE if kind == KropkiConstraint.WHITE else Color.BLACK
	draw_circle(pos, radius + 1.0, fill, true, -1.0, true)
	draw_circle(pos, radius, fill.inverted(), true, -1.0, true)
	draw_circle(pos, radius - 1.5, fill, true, -1.0, true)
