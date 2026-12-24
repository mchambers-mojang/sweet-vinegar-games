class_name SlitherlinkBoard
extends DeductionBoard

const GOLD := Color("ffcf80")
const ERROR := Color("ff899f")
const MINT := Color("6af4d5")

var logic: SlitherlinkLogic:
	get:
		return puzzle as SlitherlinkLogic


func setup(model: DeductionPuzzle) -> void:
	_tray.visible = model != null
	if model:
		# One uninterrupted pane; the dotted guides form the grid.
		_setup_tiles(1, 1, Color("38286a"))
	super(model)


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventKey:
		handle_link_key(event, _cycle)
		return
	var cross := false
	if event is InputEventScreenTouch:
		if not event.pressed or event.index != 0:
			return
	elif event is InputEventMouseButton:
		if not event.pressed or not event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			return
		cross = event.button_index == MOUSE_BUTTON_RIGHT
	else:
		return
	var index := _edge_at(event.position)
	accept_event()
	if index < 0:
		set_notice("Tap between two dots to edit an edge.")
		return
	_cycle(index, cross)


func _cycle(index: int, cross := false) -> void:
	var value := logic.values[index]
	if cross:
		value = SlitherlinkLogic.EMPTY if value == SlitherlinkLogic.CROSS else SlitherlinkLogic.CROSS
	else:
		value = SlitherlinkLogic.CROSS if value == SlitherlinkLogic.LINE else value + 1
	move_requested.emit(index, value)


func _dot_position(dot: int, grid: Rect2, step: float) -> Vector2:
	var width := logic.size + 1
	return grid.position + Vector2(dot % width + 0.5, dot / width + 0.5) * step


func _edge_at(point: Vector2) -> int:
	var grid := grid_rect()
	var step := grid.size.x / (logic.size + 1)
	var nearest := -1
	var distance := step * 0.44
	for i in logic.edges.size():
		var edge := logic.edges[i]
		var a := _dot_position(edge.x, grid, step)
		var b := _dot_position(edge.y, grid, step)
		var gap := point.distance_to((a + b) * 0.5)
		if gap < distance:
			distance = gap
			nearest = i
	return nearest


func _draw() -> void:
	if not logic:
		return
	var grid := grid_rect()
	var step := grid.size.x / (logic.size + 1)
	if step < 1.0:
		return
	_draw_sky(grid)
	for cell in logic.clues.size():
		if logic.clues[cell] != SlitherlinkLogic.BLANK:
			var center := grid.position + Vector2(cell % logic.size + 1, cell / logic.size + 1) * step
			_draw_clue(cell, center, step)
	for i in logic.edges.size():
		var edge := logic.edges[i]
		_draw_edge(i, _dot_position(edge.x, grid, step), _dot_position(edge.y, grid, step), step)
	var dot_color := AppTheme.custom_color("text_primary", Color.WHITE)
	var error_color := AppTheme.custom_color("text_error", ERROR)
	var dot_radius := maxf(step * 0.076, 2.7)
	for dot in logic.dots.size():
		var center := _dot_position(dot, grid, step)
		var bad := logic.dot_conflict(dot)
		draw_circle(center, dot_radius, error_color if bad else dot_color, true, -1, true)
		if bad:
			draw_circle(center, maxf(step * 0.15, 5.2), error_color, false, maxf(step * 0.04, 1.5), true)


func _draw_sky(grid: Rect2) -> void:
	if AppTheme.palette.is_custom() and not AppTheme.is_dark:
		return
	for i in 85:
		var point := Vector2(11 + (i * 137) % 458, 11 + (i * 53) % 458) / 480.0
		var radius := grid.size.x * (0.003 if i % 3 == 0 else 0.002)
		draw_circle(grid.position + point * grid.size, radius, Color("d8ceff66"), true, -1, true)
	var ridge := PackedVector2Array()
	for point: Vector2 in [Vector2(0, 417), Vector2(46, 451), Vector2(107, 435),
			Vector2(185, 477), Vector2(305, 446), Vector2(355, 466), Vector2(424, 423),
			Vector2(480, 458), Vector2(480, 480), Vector2(0, 480)]:
		ridge.append(grid.position + point * grid.size / 480.0)
	draw_colored_polygon(ridge, Color("10143577"))


func _draw_edge(index: int, a: Vector2, b: Vector2, step: float) -> void:
	var center := (a + b) * 0.5
	var hint := index == highlight
	var accent := AppTheme.custom_color("text_secondary", GOLD)
	if logic.values[index] == SlitherlinkLogic.LINE:
		var line_color := accent if hint else AppTheme.custom_color("text_secondary", Color("d9bcff"))
		var halo := Color(accent, 0.32) if hint else AppTheme.custom_color("text_secondary", Color("a077ff55"))
		draw_line(a, b, halo, maxf(step * 0.18, 6.0), true)
		draw_line(a, b, line_color, maxf(step * 0.09, 3.0), true)
	else:
		var guide := accent if hint else AppTheme.custom_color("text_primary", Color("aaa3e099"))
		draw_dashed_line(a, b, guide,
				maxf(step * (0.055 if hint else 0.032), 2.0 if hint else 1.3),
				maxf(step * 0.065, 2.5), true, true)
		if logic.values[index] == SlitherlinkLogic.CROSS:
			_draw_mark(center, step * 0.65, AppTheme.custom_color("text_error", Color("f39ac9")))
	if hint or (index == keyboard_link and has_focus(true) and not logic.is_completed):
		# Removals need a visible target even when the edge is now empty.
		draw_circle(center, maxf(step * 0.18, 6.0), accent, false, maxf(step * 0.038, 1.5), true)


func _draw_clue(cell: int, center: Vector2, step: float) -> void:
	var check := logic.clue_check(cell)
	var ink := AppTheme.custom_color("text_primary", Color("f1eaff"))
	var font := get_theme_default_font()
	var font_size := maxi(1, roundi(step * 0.46))
	if check == SlitherlinkLogic.Check.CONFLICT:
		ink = AppTheme.custom_color("text_error", ERROR)
		draw_string(font, center + Vector2(0.18, 0.09) * step, "!", HORIZONTAL_ALIGNMENT_LEFT,
				-1, maxi(1, roundi(step * 0.32)), ink)
	elif check == SlitherlinkLogic.Check.MET:
		ink = AppTheme.custom_color("text_secondary", MINT)
		draw_line(center + Vector2(-0.15, 0.26) * step, center + Vector2(0.15, 0.26) * step,
				ink, maxf(step * 0.04, 1.5), true)
	var baseline := (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	draw_string(font, center + Vector2(-step * 0.5, baseline), str(logic.clues[cell]),
			HORIZONTAL_ALIGNMENT_CENTER, step, font_size, ink)
