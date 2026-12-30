class_name HarborBoard
extends GlassBoard

signal cell_tapped(index: int, water: bool)
signal line_tapped(line: int)

const WATER_SHADER := preload("res://scripts/harbor/harbor_water.gdshader")
const HULL := Color("ffc46b")
const SEA := Color("98eeff")
const INK := Color("0a1c31")

var logic: HarborLogic
var hint := -1
var show_counts := false
var _cursor := Vector2i.ONE
var _keyboard := false
var _font := MenuStyle.bold()
var _motion := BoardMotion.new(self)
var _last_cells := PackedByteArray()
var _last_counts := PackedInt32Array()


func _init() -> void:
	super(WATER_SHADER)


func _layout_glass() -> void:
	if not logic:
		return
	# The counts are still hit targets, but only the playable squares sit on water.
	var grid := grid_rect()
	var gutter := grid.size / (logic.puzzle.size + 1)
	_tray.position = grid.position + gutter
	_tray.size = grid.size - gutter


func _ready() -> void:
	super()
	focus_entered.connect(func() -> void:
		_keyboard = true
		refresh()
	)
	focus_exited.connect(refresh)


func setup(model: HarborLogic) -> void:
	_motion.clear()
	logic = model
	hint = -1
	_cursor = Vector2i.ONE
	_keyboard = false
	focus_mode = FOCUS_ALL if model and mouse_filter != MOUSE_FILTER_IGNORE else FOCUS_NONE
	if model:
		_last_cells = model.cells.duplicate()
		_last_counts = model.counts.duplicate()
		_setup_tiles(model.puzzle.size, model.puzzle.size, Color("072345"))
	else:
		_tray.hide()
	refresh()


func refresh() -> void:
	if logic and _last_cells != logic.cells:
		for i in logic.cells.size():
			if logic.cells[i] != _last_cells[i]:
				_motion.play(0.19, i)
		for line in logic.counts.size():
			if logic.counts[line] != _last_counts[line] and logic.counts[line] == logic.puzzle.targets[line]:
				_motion.play(0.14, -1 - line)
		_last_cells = logic.cells.duplicate()
		_last_counts = logic.counts.duplicate()
	accessibility_name = _focus_description() if logic and has_focus() and _keyboard else "Harbor chart"
	queue_redraw()


func _tile(pos: Vector2i) -> Rect2:
	var grid := grid_rect()
	var side := grid.size.x / (logic.puzzle.size + 1)
	return Rect2(grid.position + Vector2(pos) * side, Vector2.ONE * side)


func cell_rect(index: int) -> Rect2:
	var n := logic.puzzle.size
	return _tile(Vector2i(index % n + 1, index / n + 1))


func line_rect(line: int) -> Rect2:
	var n := logic.puzzle.size
	return _tile(Vector2i(0, line + 1) if line < n else Vector2i(line - n + 1, 0))


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var n := logic.puzzle.size
	if event is InputEventKey:
		if not has_focus() or not event.pressed or event.alt_pressed or event.ctrl_pressed or event.meta_pressed:
			return
		match event.keycode:
			KEY_LEFT: _cursor.x = maxi(0, _cursor.x - 1)
			KEY_RIGHT: _cursor.x = mini(n, _cursor.x + 1)
			KEY_UP: _cursor.y = maxi(0, _cursor.y - 1)
			KEY_DOWN: _cursor.y = mini(n, _cursor.y + 1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_W:
				if not event.echo:
					_activate(_cursor, event.keycode == KEY_W)
			_: return
		_keyboard = true
		refresh()
		accept_event()
		return
	var pos: Vector2
	var water := false
	if event is InputEventScreenTouch and event.index == 0 and event.pressed and not event.canceled:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed and not event.canceled \
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		pos = event.position
		water = event.button_index == MOUSE_BUTTON_RIGHT
	else:
		return
	var grid := grid_rect()
	if grid.has_point(pos):
		_keyboard = false
		_cursor = Vector2i((pos - grid.position) * (n + 1) / grid.size.x)
		_activate(_cursor, water)
		refresh()
		accept_event()


func _activate(pos: Vector2i, water: bool) -> void:
	var n := logic.puzzle.size
	if pos.x > 0 and pos.y > 0:
		cell_tapped.emit((pos.y - 1) * n + pos.x - 1, water)
	elif not water and pos != Vector2i.ZERO:
		line_tapped.emit(pos.y - 1 if pos.x == 0 else n + pos.x - 1)


func _draw() -> void:
	if not logic or grid_rect().size.x < 1.0:
		return
	var primary := AppTheme.custom_color("text_primary", Color("f1fbff"))
	var secondary := AppTheme.custom_color("text_secondary", HULL)
	var error := AppTheme.custom_color("text_error", Color("ff9a9a"))
	var tile := _tile(Vector2i.ZERO)
	var side := tile.size.x
	_draw_compass(tile.get_center(), side, primary, secondary)
	for line in logic.counts.size():
		_draw_number(line, primary, error)
	for i in logic.cells.size():
		var rect := cell_rect(i)
		var mark := logic.cells[i]
		var t := _motion.progress(i)
		var center := rect.get_center()
		var scale_factor := 1.0
		if t < 1.0:
			var wake := Color(AppTheme.custom_color("text_secondary", SEA), 0.8 * (1.0 - t))
			draw_arc(center, side * (0.18 + 0.38 * BoardMotion.ease_out(t)), 0, TAU, 32, wake, side * 0.045, true)
			scale_factor = lerpf(0.58, 1.0, BoardMotion.settle(minf(1.0, t * 1.5)))
		if mark == HarborLogic.SHIP:
			_draw_hull(i, center + Vector2.UP * side * 0.38 * (1.0 - scale_factor), side * scale_factor, secondary)
		elif mark == HarborLogic.WATER or logic.is_completed:
			_draw_water(center, side * scale_factor, logic.fixed(i))
		if logic.conflicts[i]:
			var corner := rect.position + Vector2(0.15, 0.16) * side
			draw_rect(rect.grow(-side * 0.06), _plate_color(), false, side * 0.09)
			draw_rect(rect.grow(-side * 0.06), error, false, side * 0.05)
			draw_circle(corner, side * 0.14, _plate_color(), true, -1.0, true)
			_draw_bang(corner, side, error)
		if hint == i:
			var cue := AppTheme.custom_color("text_secondary", Color("a4ffcf"))
			for radius in [0.41, 0.47]:
				draw_arc(rect.get_center(), side * radius, 0, TAU, 48, cue, side * 0.033, true)
	if has_focus() and _keyboard:
		_draw_focus_rect(_tile(_cursor).grow(-side * 0.045), primary, side)


func _focus_description() -> String:
	var n := logic.puzzle.size
	var row := _cursor.y - 1
	var col := _cursor.x - 1
	if row < 0 and col < 0:
		return "Compass. Move right for columns or down for rows."
	if row < 0 or col < 0:
		var line := n + col if row < 0 else row
		var label := "Column %d" % (col + 1) if row < 0 else "Row %d" % (row + 1)
		var target := logic.puzzle.targets[line]
		return "%s: %d of %d ship squares." % [label, logic.counts[line], target] + (
				" Press Space to fill water." if logic.can_fill_line(line) else "")
	var i := row * n + col
	var mark: String = ["empty", "ship", "water"][logic.cells[i]]
	if logic.puzzle.bows.has(i):
		var directions := {1: "right", -1: "left", n: "down", -n: "up"}
		mark = "bow pointing " + directions[logic.puzzle.bows[i]]
	if logic.fixed(i):
		mark += ", locked"
	if logic.conflicts[i]:
		mark += ", conflict"
	if hint == i:
		mark += ", hint"
	return "Row %d, column %d: %s." % [row + 1, col + 1, mark]


func _draw_focus_rect(rect: Rect2, color: Color, side: float) -> void:
	var corners := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end,
			Vector2(rect.position.x, rect.end.y)]
	for i in 4:
		draw_dashed_line(corners[i], corners[(i + 1) % 4], color, side * 0.035, side * 0.12)


func _plate_color() -> Color:
	return AppTheme.get_color("background") if AppTheme.palette.is_custom() else INK


func _draw_compass(center: Vector2, side: float, primary: Color, secondary: Color) -> void:
	var plate := _plate_color()
	draw_circle(center, side * 0.37, plate, true, -1.0, true)
	draw_arc(center, side * 0.34, 0, TAU, 48, secondary, side * 0.035, true)
	for dir in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		draw_line(center + dir * side * 0.25, center + dir * side * 0.31, primary, side * 0.035, true)
	var needle := Vector2(0.21, -0.21) * side
	var pivot := Vector2.ONE * side * 0.075
	draw_colored_polygon([center - pivot, center + needle, center + pivot], secondary)
	draw_colored_polygon([center - pivot, center - needle, center + pivot], primary)
	draw_circle(center, side * 0.045, plate, true, -1.0, true)


func _draw_number(line: int, primary: Color, error: Color) -> void:
	var rect := line_rect(line)
	var side := rect.size.x
	var center := rect.get_center()
	var target := logic.puzzle.targets[line]
	var count := logic.counts[line]
	var wrong := logic.wrong_lines[line] != 0
	var met := count == target and not wrong
	var accent := error if wrong else AppTheme.custom_color("text_secondary", Color("76ffd6"))
	var plate := _plate_color()
	if wrong or met:
		plate = plate.lerp(accent, 0.15 if AppTheme.palette.is_custom() or AppTheme.uses_glow() else 0.25)
	var rim := Color(accent, 0.85) if wrong or met else Color(primary, 0.32)
	var box := MenuStyle.panel(plate, roundi(side * 0.19), rim)
	box.shadow_color = Color(INK, 0.35)
	box.shadow_offset = Vector2(0, side * 0.04)
	box.shadow_size = 2
	draw_style_box(box, rect.grow(-side * 0.105))
	var label := "%d/%d" % [count, target] if show_counts else str(target)
	var font_size := maxi(1, roundi(side * (0.32 if show_counts else 0.48)))
	var baseline := (_font.get_ascent(font_size) - _font.get_descent(font_size)) * 0.5
	draw_string(_font, Vector2(rect.position.x, center.y + baseline), label,
			HORIZONTAL_ALIGNMENT_CENTER, side, font_size, primary)
	var corner := center + Vector2(0.29, -0.29) * side
	if wrong or met:
		draw_circle(corner, side * 0.14, _plate_color(), true, -1.0, true)
	if wrong:
		_draw_bang(corner, side, error)
	elif met:
		var t := _motion.progress(-1 - line)
		var start := corner + Vector2(-0.095, 0.0) * side
		var elbow := corner + Vector2(-0.03, 0.065) * side
		var end := corner + Vector2(0.1, -0.09) * side
		if t < 0.32:
			draw_line(start, start.lerp(elbow, t / 0.32), accent, side * 0.05, true)
		else:
			draw_polyline([start, elbow, elbow.lerp(end, (t - 0.32) / 0.68)], accent, side * 0.05, true)


func _draw_bang(point: Vector2, side: float, color: Color) -> void:
	draw_line(point - Vector2.DOWN * side * 0.105, point + Vector2.DOWN * side * 0.025,
			color, side * 0.055, true)
	draw_circle(point + Vector2.DOWN * side * 0.088, side * 0.032, color)


func _draw_water(center: Vector2, side: float, fixed: bool) -> void:
	var color := AppTheme.custom_color("text_secondary", SEA)
	var plate := _plate_color()
	if fixed:
		# A brass porthole distinguishes printed clues from the player's waves.
		var rim := AppTheme.custom_color("text_primary", HULL)
		draw_circle(center + Vector2.DOWN * side * 0.04, side * 0.425, Color(INK, 0.68), true, -1.0, true)
		draw_circle(center, side * 0.405, rim, true, -1.0, true)
		draw_arc(center, side * 0.375, PI, TAU * 0.94, 24, rim.lightened(0.68), side * 0.039, true)
		draw_circle(center, side * 0.337, plate, true, -1.0, true)
		draw_circle(center, side * 0.287, plate.lerp(color, 0.20), true, -1.0, true)
		side *= 0.78
	else:
		var patch := MenuStyle.panel(Color(plate, 0.48), roundi(side * 0.16))
		draw_style_box(patch, Rect2(center - Vector2.ONE * side * 0.42, Vector2.ONE * side * 0.84))
	for y in [-0.09, 0.09]:
		var points := PackedVector2Array()
		for k in 33:
			points.append(center + Vector2((k - 16) * 0.018, y - 0.044 * sin(k * PI / 8)) * side)
		draw_polyline(points, color, side * 0.064, true)
		for end in [points[0], points[-1]]:
			draw_circle(end, side * 0.032, color, true, -1.0, true)


func _joined(i: int, step: int) -> bool:
	return logic.puzzle.neighbor(i, step) and logic.cells[i + step] == HarborLogic.SHIP


func _draw_hull(i: int, center: Vector2, side: float, color: Color) -> void:
	var n := logic.puzzle.size
	var bow := logic.puzzle.bows.has(i)
	var step := n if _joined(i, n) or _joined(i, -n) else 1
	if bow:
		step = logic.puzzle.bows[i]
	else:
		# A bow at the far end reverses the whole hull, not just the arrow tile.
		var end := i
		while _joined(end, step):
			end += step
		if logic.puzzle.bows.get(end, 0) == -step:
			step = -step
	var head := bow or not _joined(i, -step)
	var tail := not _joined(i, step)
	var angle := (0.0 if absi(step) == 1 else PI / 2) + (PI if step < 0 else 0.0)
	var hull := hull_outline(head, tail)
	if bow:
		color = AppTheme.custom_color("text_primary", Color("ffae42"))
	var deck := PackedColorArray()
	for k in hull.size():
		var light := clampf(0.5 - hull[k].rotated(angle).dot(Vector2(0.6, 1.0)), 0.0, 1.0)
		deck.append(color.darkened(0.24).lerp(color.lightened(0.42), light))
		hull[k] *= side
	draw_set_transform(center + Vector2.DOWN * side * 0.065, angle)
	draw_colored_polygon(hull, Color(INK, 0.80))
	draw_set_transform(center, angle)
	draw_polygon(hull, deck)
	hull.append(hull[0])
	draw_polyline(hull, color.darkened(0.68), side * 0.062, true)
	draw_polyline(hull, color.lightened(0.62), side * 0.022, true)
	var detail := MenuStyle.on_accent(color) if AppTheme.palette.is_custom() else Color("422838")
	if head and _finish_motion.progress() < 1.0:
		var length := 1
		while _joined(i + (length - 1) * step, step):
			length += 1
		var t := _finish_motion.progress()
		var foam := Color(SEA.lightened(0.62), sin(PI * t))
		for flank in [-1.0, 1.0]:
			var wake := PackedVector2Array()
			for point in [Vector2(-0.42, 0.12), Vector2(-0.19, 0.36),
					Vector2(length - 0.65, 0.36), Vector2(length - 0.52, 0.46)]:
				wake.append(point * Vector2(1.0, flank) * side)
			BoardMotion.trace_line(self, wake, t * 1.35 - 0.35, t * 1.35, foam, side * 0.046)
	if bow:
		draw_line(Vector2(-0.18, 0) * side, Vector2(0.22, 0) * side, detail, side * 0.085, true)
		draw_polyline([Vector2(0.065, -0.15) * side, Vector2(0.22, 0) * side,
				Vector2(0.065, 0.15) * side], detail, side * 0.085, true)
	else:
		var cabin := MenuStyle.panel(detail, roundi(side * 0.06), color.lightened(0.66))
		var extent := Vector2(0.43, 0.33) * side
		draw_style_box(cabin, Rect2(-extent * 0.5, extent))
		for x in [-0.075, 0.075]:
			draw_line(Vector2(x, -0.08) * side, Vector2(x, 0.08) * side, color, side * 0.075, true)
	draw_set_transform(Vector2.ZERO)


static func hull_outline(head: bool, tail: bool) -> PackedVector2Array:
	var hull := PackedVector2Array([Vector2(-0.5, -0.29), Vector2(-0.5, 0.29)])
	if head:
		hull = PackedVector2Array([Vector2(-0.06, -0.29), Vector2(-0.23, -0.25),
				Vector2(-0.36, -0.15), Vector2(-0.45, 0), Vector2(-0.36, 0.15),
				Vector2(-0.23, 0.25), Vector2(-0.06, 0.29)])
	if tail:
		hull.append_array([Vector2(0.28, 0.29), Vector2(0.39, 0.24), Vector2(0.43, 0.12),
				Vector2(0.43, -0.12), Vector2(0.39, -0.24), Vector2(0.28, -0.29)])
	else:
		hull.append_array([Vector2(0.5, 0.29), Vector2(0.5, -0.29)])
	return hull
