class_name AkariBoard
extends GlassBoard

signal cell_tapped(index: int, mark: bool)

const BULB := preload("res://assets/icons/golden_bulb.svg")
const INK := Color("28213b")
const MAX_SIDE: int = AkariPuzzle.SIZES[-1]
const UNLIT := float(MAX_SIDE)

var logic: AkariLogic
var _highlight := -1
var _pulse := 0.0
var _tween: Tween
var _rays := PackedVector2Array()
var _retract_length := 0.0
var _bold := MenuStyle.bold()


func _init() -> void:
	super(preload("res://scripts/akari/golden_hour.gdshader"))
	_rays.resize(MAX_SIDE * MAX_SIDE)
	hidden.connect(_stop_light)
	tree_exiting.connect(_stop_light)


func _ready() -> void:
	super()
	PlatformSettings.settings_changed.connect(_sync_motion)


func _sync_motion() -> void:
	if PlatformSettings.reduce_motion:
		_stop_light()


func _stop_light() -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_retract_length = 0.0
	_highlight = -1
	_set_pulse(0.0)


func setup(model: AkariLogic) -> void:
	_finish_motion.clear()
	logic = model
	_tray.visible = logic != null
	if logic:
		_surface.set_shader_parameter("side", logic.puzzle.size)
	refresh()


func refresh(index := -1) -> void:
	_stop_light()
	if not logic:
		return
	var n := logic.puzzle.size
	var animate := index >= 0 and is_visible_in_tree() and not PlatformSettings.reduce_motion
	var removing := animate and _rays[index] == Vector2.ZERO and logic.cells[index] != AkariLogic.BULB
	if removing:
		_surface.set_shader_parameter("previous_rays", _rays.duplicate())
		_retract_length = 0.75
	for i in logic.cells.size():
		if logic.puzzle.tiles[i] != AkariPuzzle.OPEN:
			_rays[i] = -Vector2.ONE
		elif logic.cells[i] == AkariLogic.BULB:
			_rays[i] = Vector2.ZERO
		else:
			var rays := Vector2(UNLIT, UNLIT)
			for source in logic.puzzle.sources[i]:
				if logic.cells[source] != AkariLogic.BULB:
					continue
				if source / n == i / n:
					rays.x = minf(rays.x, absi(source - i))
				else:
					rays.y = minf(rays.y, absi(source - i) / n)
			_rays[i] = rays
			if removing and minf(rays.x, rays.y) >= n and index in logic.puzzle.sources[i]:
				var distance := absi(i % n - index % n) + absi(i / n - index / n)
				_retract_length = maxf(_retract_length, distance + 0.75)
	_surface.set_shader_parameter("rays", _rays)
	if animate:
		_highlight = index
		_surface.set_shader_parameter("source", Vector2(index % n, index / n))
		_set_pulse(1.0)
		_tween = create_tween()
		_tween.tween_method(_set_pulse, 1.0, 0.0, 0.24 if removing else 0.55)
		_tween.finished.connect(func() -> void: _tween = null)


func _set_pulse(value: float) -> void:
	_pulse = value
	var placing := _highlight >= 0 and logic.cells[_highlight] == AkariLogic.BULB
	_surface.set_shader_parameter("pulse", value if placing else 0.0)
	_surface.set_shader_parameter("retract", _retract_length * value)
	queue_redraw()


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
	_surface.set_shader_parameter("sunset", _finish_motion.progress())
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	if side < 1.0:
		return
	if logic.bulb_conflict:
		_draw_collisions(grid, side)
	for i in logic.cells.size():
		var pos := grid.position + Vector2(i % n, i / n) * side
		var rect := Rect2(pos, Vector2.ONE * side)
		var center := rect.get_center()
		var tile := logic.puzzle.tiles[i]
		if tile != AkariPuzzle.OPEN:
			_draw_wall(i, rect, tile)
			continue
		var lit := logic.counts[i] > 0
		if logic.cells[i] == AkariLogic.BULB:
			draw_texture_rect(BULB, rect, false)
			if logic.conflicts[i]:
				_draw_slash(center, side)
		elif logic.cells[i] == AkariLogic.MARK:
			_draw_mark(center, side, INK if lit else Color.WHITE)
		if i == _highlight and _pulse > 0.0:
			draw_rect(rect.grow(-3.0), Color(INK if lit else Color.WHITE, _pulse), false, 2.0)


func _draw_wall(index: int, rect: Rect2, clue: int) -> void:
	var side := rect.size.x
	var center := rect.get_center()
	var n := logic.puzzle.size
	for neighbor in logic.puzzle.sources[index]:
		var horizontal := neighbor / n == index / n
		if (_rays[neighbor].x if horizontal else _rays[neighbor].y) == UNLIT:
			continue
		var normal := (Vector2.RIGHT if horizontal else Vector2.DOWN) * signi(neighbor - index)
		var hit := center + normal * side * 0.46
		var span := normal.orthogonal() * side * 0.32
		draw_line(hit - span, hit + span, Color("ffcd79"), side * 0.04, true)
	if clue == AkariPuzzle.WALL:
		# A recessed diamond keeps blank walls distinct from unlit cells.
		var r := side * 0.12
		draw_colored_polygon(PackedVector2Array([
			center + Vector2.UP * r, center + Vector2.RIGHT * r,
			center + Vector2.DOWN * r, center + Vector2.LEFT * r,
		]), Color("514663"))
		return
	var font := _bold if n > 9 else get_theme_default_font()
	var font_size := maxi(1, roundi(side * (0.58 if n > 9 else 0.53)))
	var text_pos := rect.position + Vector2(0, side * 0.47 + (
			font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
	var color := AppTheme.custom_color("text_primary", Color.WHITE)
	if logic.counts[index] == clue:
		color = AppTheme.custom_color("text_secondary", Color("ffe094"))
	# Leave headroom for the glass tint, subpixel strokes and bloom from neighboring beams.
	if n > 9 and AppTheme.palette.is_custom():
		var paper := AppTheme.get_color("cell_background")
		if ThemePalette.contrast_ratio(color * self_modulate, paper) < 10.0:
			color = color.lerp(MenuStyle.on_accent(paper), 0.75)
	draw_string(font, text_pos, str(clue), HORIZONTAL_ALIGNMENT_CENTER, side, font_size, color)
	if logic.conflicts[index]:
		draw_rect(rect.grow(-side * 0.05), AppTheme.custom_color("text_error", Color("ff556b")), false, side * 0.055)
		draw_string(font, rect.position + Vector2(side * 0.74, side * 0.4), "!",
				HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(1, int(side * 0.32)), AppTheme.custom_color("text_error", Color("ff8b99")))
	elif logic.counts[index] == clue:
		var base := center + Vector2.DOWN * side * 0.34
		draw_line(base - Vector2.RIGHT * side * 0.18, base + Vector2.RIGHT * side * 0.18,
				color, side * 0.055, true)


func _draw_collisions(grid: Rect2, side: float) -> void:
	var n := logic.puzzle.size
	for i in logic.cells.size():
		if not logic.conflicts[i] or logic.cells[i] != AkariLogic.BULB:
			continue
		var start := grid.position + Vector2(i % n + 0.5, i / n + 0.5) * side
		for other in logic.puzzle.sources[i]:
			if other > i and logic.cells[other] == AkariLogic.BULB:
				var end := grid.position + Vector2(other % n + 0.5, other / n + 0.5) * side
				var warning := AppTheme.custom_color("text_error", Color("b20034"))
				if AppTheme.palette.is_custom():
					draw_dashed_line(start, end, MenuStyle.on_accent(warning), side * 0.14, side * 0.13)
				draw_dashed_line(start, end, warning, side * 0.09, side * 0.13)


func _draw_slash(center: Vector2, side: float) -> void:
	var stroke := side * 0.056
	var slash := Vector2(1, -1) * side * 0.29
	var warning := AppTheme.custom_color("text_error", Color("ff435b"))
	var outline := MenuStyle.on_accent(warning) if AppTheme.palette.is_custom() else INK
	for color: Color in [outline, warning]:
		var width := stroke * 2.0 if color == outline else stroke
		draw_circle(center, side * 0.41, color, false, width, true)
		draw_line(center - slash, center + slash, color, width, true)
