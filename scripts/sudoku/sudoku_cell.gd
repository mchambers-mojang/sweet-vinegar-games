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
var show_diagonals := false
var thermo_in := Vector2.ZERO
var thermo_out := Vector2.ZERO
var dots: Array[int] = [0, 0, 0, 0]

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


func setup(cell_index: int, p_grid_size: int = 9, p_sym_count: int = 9) -> void:
	index = cell_index
	grid_size = p_grid_size
	sym_count = p_sym_count
	row = index / grid_size
	col = index % grid_size
	box = (row / 3) * 3 + col / 3


func set_value(val: int, given: bool = false) -> void:
	value = val
	is_given = given
	is_error = false
	if val != 0:
		pencil_marks.clear()
	_play_bounce()
	queue_redraw()


func set_pencil_mark(val: int, active: bool) -> void:
	if active and val not in pencil_marks:
		pencil_marks.append(val)
		pencil_marks.sort()
	elif not active and val in pencil_marks:
		pencil_marks.erase(val)
	queue_redraw()


func set_pencil_marks(marks: Array) -> void:
	pencil_marks.clear()
	for mark in marks:
		pencil_marks.append(int(mark))
	pencil_marks.sort()
	queue_redraw()


func toggle_pencil_mark(val: int) -> void:
	if val in pencil_marks:
		pencil_marks.erase(val)
	else:
		pencil_marks.append(val)
		pencil_marks.sort()
	queue_redraw()


func clear_cell() -> void:
	if is_given:
		return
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
	is_multi_selected = selected
	queue_redraw()


func set_error(error: bool) -> void:
	is_error = error
	queue_redraw()


func _play_bounce() -> void:
	if _bounce_tween and _bounce_tween.is_running():
		_bounce_tween.kill()
	_bounce_tween = create_tween()
	pivot_offset = size / 2.0
	_bounce_tween.tween_property(self, "scale", Vector2(1.15, 1.15), 0.05)
	_bounce_tween.tween_property(self, "scale", Vector2.ONE, 0.1)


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


func _draw() -> void:
	var tm := AppTheme
	var cell_size := size

	# Background
	var bg_color: Color
	var base_color: Color
	if is_given:
		base_color = tm.get_color("cell_given")
	else:
		base_color = tm.get_color("cell_background")

	if is_multi_selected:
		if cell_color != Color.TRANSPARENT:
			bg_color = cell_color.lerp(tm.get_color("cell_selected"), 0.5)
		else:
			bg_color = tm.get_color("cell_selected")
	elif cell_color != Color.TRANSPARENT:
		bg_color = cell_color
		if _select_alpha > 0.0:
			bg_color = bg_color.lerp(tm.get_color("cell_selected"), 0.5 * _select_alpha)
		elif _same_color_alpha > 0.0:
			bg_color = bg_color.lightened(0.15 * _same_color_alpha)
	elif _select_alpha > 0.0:
		bg_color = base_color.lerp(tm.get_color("cell_selected"), _select_alpha)
	elif _same_num_alpha > 0.0 and value != 0:
		bg_color = base_color.lerp(tm.get_color("cell_same_number"), _same_num_alpha)
	elif _highlight_alpha > 0.0:
		bg_color = base_color.lerp(tm.get_color("cell_highlighted"), _highlight_alpha)
	else:
		bg_color = base_color

	if is_error:
		bg_color = bg_color.lerp(tm.get_color("cell_error"), 0.6)

	# Apply flash overlay if active
	if _flash_alpha > 0.0:
		bg_color = bg_color.lerp(_flash_base_color, _flash_alpha)

	draw_rect(Rect2(Vector2.ZERO, cell_size), bg_color)
	_draw_variant_clues(bg_color)

	# Determine if we need contrasting text (when cell has a user-applied color)
	var has_custom_color := cell_color != Color.TRANSPARENT
	var on_clue := thermo_in != Vector2.ZERO or thermo_out != Vector2.ZERO \
			or (show_diagonals and (row == col or row + col == 8))

	# Draw number or pencil marks
	if value != 0:
		var text_color: Color
		if is_error:
			text_color = tm.get_color("text_error")
		elif has_custom_color:
			# Use dark text on light colored backgrounds for contrast
			text_color = Color(0.1, 0.1, 0.1) if bg_color.get_luminance() > 0.5 else Color(0.95, 0.95, 0.95)
		elif is_given:
			text_color = tm.get_color("text_given")
		else:
			text_color = tm.get_color("text_placed")

		var font := ThemeDB.fallback_font
		var font_size := int(cell_size.y * 0.6)
		var text := str(value)
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		var pos := (cell_size - text_size) / 2.0
		pos.y += text_size.y * 0.85
		if on_clue:
			draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 2, bg_color)
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)
	elif pencil_marks.size() > 0:
		var pencil_font := ThemeDB.fallback_font
		var pencil_size := int(cell_size.y * 0.28)
		var pencil_color: Color
		if has_custom_color:
			pencil_color = Color(0.2, 0.2, 0.2) if bg_color.get_luminance() > 0.5 else Color(0.85, 0.85, 0.85)
		else:
			pencil_color = tm.get_color("text_pencil")
		if on_clue:
			pencil_color = pencil_color.lerp(Color.BLACK if bg_color.get_luminance() > 0.5 else Color.WHITE, 0.45)
		# Pencil-mark grid: 3 columns, ceil(sym_count/3) rows.
		var pm_cols := 3
		var pm_rows := int(ceil(float(sym_count) / float(pm_cols)))
		var cell_w := cell_size.x / float(pm_cols)
		var cell_h := cell_size.y / float(pm_rows)
		# When a cage sum label occupies the top-left corner, nudge mark 1 to avoid overlap.
		var sum_label_w := int(cell_size.y * 0.22) * (2 if cage_anchor_sum >= 10 else 1)
		for mark in pencil_marks:
			var pm_col := (mark - 1) % pm_cols
			var pm_row := (mark - 1) / pm_cols
			var pencil_text := str(mark)
			var pencil_text_size := pencil_font.get_string_size(pencil_text, HORIZONTAL_ALIGNMENT_CENTER, -1, pencil_size)
			var px := pm_col * cell_w + (cell_w - pencil_text_size.x) / 2.0
			var py := pm_row * cell_h + (cell_h + pencil_text_size.y * 0.7) / 2.0
			# Nudge mark 1 (top-left grid cell) right when the cage sum label is present
			if mark == 1 and cage_anchor_sum > 0:
				px += sum_label_w * 0.5
			# Keep the four middle-edge notes clear of Kropki dots.
			if mark == 4 and dots[SIDE_LEFT]:
				px += cell_w * 0.25
			elif mark == 6 and dots[SIDE_RIGHT]:
				px -= cell_w * 0.25
			elif mark == 2 and dots[SIDE_TOP]:
				py += cell_h * 0.3
			elif mark == 8 and dots[SIDE_BOTTOM]:
				py -= cell_h * 0.3
			if on_clue:
				draw_string_outline(pencil_font, Vector2(px, py), pencil_text, HORIZONTAL_ALIGNMENT_LEFT, -1, pencil_size, 1, bg_color)
			draw_string(pencil_font, Vector2(px, py), pencil_text, HORIZONTAL_ALIGNMENT_LEFT, -1, pencil_size, pencil_color)

	# Killer Sudoku: sum label in the top-left corner of the anchor cell
	if cage_anchor_sum > 0:
		var sum_font := ThemeDB.fallback_font
		var sum_font_size := int(cell_size.y * 0.22)
		var sum_text := str(cage_anchor_sum)
		var sum_color: Color
		if bg_color.get_luminance() > 0.55:
			sum_color = Color(0.2, 0.2, 0.4, 0.85)
		else:
			sum_color = Color(0.85, 0.85, 1.0, 0.85)
		draw_string(sum_font, Vector2(2.0, sum_font_size + 1.0), sum_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, sum_font_size, sum_color)


func _draw_variant_clues(background: Color) -> void:
	var center := size * 0.5
	var ink := Color.BLACK if background.get_luminance() > 0.45 else Color.WHITE
	if show_diagonals:
		var line := background.lerp(ink, 0.10)
		if row == col:
			draw_line(Vector2.ONE, size - Vector2.ONE, line, 1.0, true)
		if row + col == 8:
			draw_line(Vector2(1, size.y - 1), Vector2(size.x - 1, 1), line, 1.0, true)
	if thermo_in != Vector2.ZERO or thermo_out != Vector2.ZERO:
		# Use a solid tint so overlapping strokes don't darken bends or tips.
		var stem := background.lerp(ink, 0.19)
		var width := size.x * 0.13
		for direction in [thermo_in, thermo_out]:
			if direction != Vector2.ZERO:
				draw_line(center, center + direction * (center - Vector2.ONE), stem, width, true)
		if thermo_in == Vector2.ZERO:
			var radius := size.x * 0.30
			draw_circle(center, radius, background.lerp(ink, 0.07), true, -1.0, true)
			draw_circle(center, radius, background.lerp(ink, 0.38), false, 1.5, true)
		elif thermo_in != -thermo_out:
			draw_circle(center, width / 2.0, stem, true, -1.0, true)
	if dots[SIDE_LEFT]:
		_draw_dot(Vector2(-1, center.y), dots[SIDE_LEFT])
	if dots[SIDE_TOP]:
		_draw_dot(Vector2(center.x, -1), dots[SIDE_TOP])


func _draw_dot(pos: Vector2, kind: int) -> void:
	var radius := maxf(4.5, size.x * 0.125)
	var fill := Color.WHITE if kind == KropkiConstraint.WHITE else Color.BLACK
	draw_circle(pos, radius + 1.0, fill, true, -1.0, true)
	draw_circle(pos, radius, fill.inverted(), true, -1.0, true)
	draw_circle(pos, radius - 1.5, fill, true, -1.0, true)
