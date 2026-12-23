class_name AkariBoard
extends Control

signal cell_tapped(index: int, mark: bool)

const INK := Color("141724")
const SUN := Color("ffbd33")

var logic: AkariLogic
var _highlight := -1
var _pulse := 0.0
var _tween: Tween


func _ready() -> void:
	AppTheme.bind_theme_changed(self, queue_redraw)


func setup(model: AkariLogic) -> void:
	logic = model
	refresh()


func refresh(index := -1) -> void:
	if _tween:
		_tween.kill()
	_highlight = index
	if index >= 0 and is_inside_tree():
		_tween = create_tween()
		_tween.tween_method(_set_pulse, 1.0, 0.0, 0.55)
	queue_redraw()


func _set_pulse(value: float) -> void:
	_pulse = value
	queue_redraw()


func grid_rect() -> Rect2:
	var extent := Vector2.ONE * maxf(0.0, minf(size.x, size.y) - 4.0)
	return Rect2((size - extent) * 0.5, extent)


func _gui_input(event: InputEvent) -> void:
	if logic == null or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var mark := false
	if event is InputEventScreenTouch:
		if not event.pressed or event.index != 0:
			return
	elif event is InputEventMouseButton:
		if not event.pressed or not event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			return
		mark = event.button_index == MOUSE_BUTTON_RIGHT
	else:
		return
	var grid := grid_rect()
	if not grid.has_point(event.position):
		return
	var n := logic.puzzle.size
	var pos: Vector2 = (event.position - grid.position) * n / grid.size.x
	var index := int(pos.y) * n + int(pos.x)
	if logic.can_edit(index):
		cell_tapped.emit(index, mark)
		accept_event()


func _draw() -> void:
	if logic == null:
		return
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	if side < 1.0:
		return
	var accent := AppTheme.get_color("text_primary").clamp()
	var wall := INK.lerp(accent, 0.04)
	var dim := Color("444859").lerp(accent, 0.08) if AppTheme.is_dark else Color("abb5c4")
	# Reserve peak brightness for the filaments, not whole glowing rows.
	var light := Color("b79043") if AppTheme.is_neon else Color("ffe59b").lerp(accent, 0.06)
	draw_rect(grid.grow(1.0), INK)
	draw_rect(grid.grow(1.0), AppTheme.get_color("grid_line_thick"), false, 1.5)
	for i in logic.cells.size():
		var pos := grid.position + Vector2(i % n, i / n) * side
		var rect := Rect2(pos, Vector2.ONE * side).grow(-0.8)
		var center := rect.get_center()
		var tile := logic.puzzle.tiles[i]
		if tile != AkariPuzzle.OPEN:
			draw_rect(rect, wall)
			_draw_wall(i, rect, tile, accent)
			continue
		var lit := logic.counts[i] > 0
		draw_rect(rect, light if lit else dim)
		if lit:
			_draw_beams(i, center, side)
		if logic.cells[i] == AkariLogic.BULB:
			_draw_bulb(center, side, logic.conflicts[i] != 0)
		elif logic.cells[i] == AkariLogic.MARK:
			var color := INK if lit or not AppTheme.is_dark else Color.WHITE
			for d in [Vector2(1, 1), Vector2(-1, 1)]:
				var offset: Vector2 = d * side * 0.14
				draw_line(center - offset, center + offset, color, side * 0.065, true)
		if i == _highlight and _pulse > 0.0:
			draw_rect(rect.grow(-2.0), Color(INK if lit else Color.WHITE, _pulse), false, 3.0)


func _draw_wall(index: int, rect: Rect2, clue: int, accent: Color) -> void:
	var side := rect.size.x
	var center := rect.get_center()
	if clue == AkariPuzzle.WALL:
		# A recessed diamond keeps blank walls distinct from unlit cells.
		var r := side * 0.105
		draw_colored_polygon(PackedVector2Array([
			center + Vector2.UP * r, center + Vector2.RIGHT * r,
			center + Vector2.DOWN * r, center + Vector2.LEFT * r,
		]), Color.WHITE.lerp(accent, 0.4).darkened(0.68))
		return
	var font := get_theme_default_font()
	var font_size := maxi(1, roundi(side * 0.53))
	var text_pos := rect.position + Vector2(0, side * 0.47 + (
			font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
	var color := Color.WHITE.lerp(accent, 0.25)
	draw_string(font, text_pos, str(clue), HORIZONTAL_ALIGNMENT_CENTER, side, font_size, color)
	if logic.conflicts[index]:
		draw_rect(rect.grow(-1.5), AppTheme.get_color("text_error"), false, 3.0)
		draw_string(font, rect.position + Vector2(side * 0.74, side * 0.4), "!",
				HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(1, int(side * 0.32)), Color.WHITE)
	elif logic.counts[index] == clue:
		var base := center + Vector2.DOWN * side * 0.34
		draw_line(base - Vector2.RIGHT * side * 0.18, base + Vector2.RIGHT * side * 0.18,
				color, side * 0.055, true)


func _draw_beams(index: int, center: Vector2, side: float) -> void:
	for source in logic.puzzle.sources[index]:
		if source == index or logic.cells[source] != AkariLogic.BULB:
			continue
		var horizontal := source / logic.puzzle.size == index / logic.puzzle.size
		var half := (Vector2.RIGHT if horizontal else Vector2.DOWN) * side * 0.5
		draw_line(center - half, center + half, Color(Color.WHITE, 0.18), side * 0.36, true)
		draw_line(center - half, center + half, Color(Color.WHITE, 0.38), side * 0.08, true)


func _draw_bulb(center: Vector2, side: float, conflict: bool) -> void:
	var top := center - Vector2.DOWN * side * 0.055
	var stroke := side * 0.056
	draw_circle(top, side * 0.36, Color(Color.WHITE, 0.46), true, -1.0, true)
	draw_circle(top, side * 0.235, INK, true, -1.0, true)
	draw_circle(top, side * 0.18, SUN, true, -1.0, true)
	draw_arc(top, side * 0.115, PI, PI * 1.45, 10, Color.WHITE, stroke, true)
	for y: float in [0.21, 0.3]:
		var base := center + Vector2.DOWN * side * y
		var offset := Vector2.RIGHT * side * (0.12 if y == 0.21 else 0.08)
		draw_line(base - offset, base + offset, INK, stroke, true)
	if conflict:
		draw_circle(center, side * 0.405, INK, false, stroke * 1.7, true)
		draw_circle(center, side * 0.405, AppTheme.get_color("text_error"), false, stroke, true)
		var slash := Vector2(1, -1) * side * 0.28
		draw_line(center - slash, center + slash, INK, stroke, true)
