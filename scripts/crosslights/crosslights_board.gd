class_name CrosslightsBoard
extends DeductionBoard

const BEAMS: Array[Color] = [
	Color("55eee7"), Color("ffb65f"), Color("eea0ff"), Color("afceff"), Color("b7fa7e"), Color("ffadb6"), Color("ffed73"),
]
const DASH_LENGTHS := [0.0, 0.22, 0.09, 0.43, 0.15, 0.31, 0.56]
const INK := Color("061225")
const GUTTER := 0.73

var logic: CrosslightsLogic
var _font := MenuStyle.bold()
var _keyboard := false
var _motion := BoardMotion.new(self)
var _values: Array[int] = []
var _mirror_starts := PackedVector2Array()
var _rays: Array[PackedVector2Array] = []
var _exits: Array[int] = []
var _pulse_from := PackedFloat32Array()
var _new_links := PackedByteArray()


func _init() -> void:
	super(preload("res://scripts/crosslights/crosslights_glass.gdshader"))


func _ready() -> void:
	super()
	focus_entered.connect(func() -> void:
		_keyboard = true
		_describe()
	)


func setup(model: DeductionPuzzle) -> void:
	_motion.clear()
	_values.clear()
	_rays.clear()
	_exits.clear()
	logic = model as CrosslightsLogic
	_keyboard = false
	if logic:
		_values = logic.values.duplicate()
		_mirror_starts.resize(_values.size())
		_pulse_from.resize(logic.beam_count)
		_new_links.resize(logic.beam_count)
		_cache_rays(-1)
		_font.variation_embolden = 0.95 if logic.tier >= CrosslightsLogic.EXPERT else 0.7
		_setup_tiles(logic.side, logic.side, Color("16334f"))
	else:
		_tray.hide()
	super(model)


func refresh(highlight_index := -1, hint_reason := "") -> void:
	if logic and _values != logic.values:
		_sync_mirrors()
	_describe()
	super(highlight_index, hint_reason)


func _sync_mirrors() -> void:
	var changed := -1
	for i in _values.size():
		if _values[i] == logic.values[i]:
			continue
		if changed >= 0:
			# A reset or checkpoint revert replaces the board as a unit.
			_motion.clear()
			changed = -1
			break
		changed = i
	if changed >= 0:
		var pose := _mirror_pose(changed)
		var target := logic.values[changed]
		if pose.y <= 0.0 and target != CrosslightsLogic.EMPTY:
			pose = Vector2(_angle(target) - 0.24, 0.32)
		_mirror_starts[changed] = pose
		_motion.play(0.075 if target == CrosslightsLogic.EMPTY else 0.11, changed)
	_values = logic.values.duplicate()
	_cache_rays(changed)


static func _angle(shape: int) -> float:
	return -PI / 4.0 if shape == CrosslightsLogic.SLASH else PI / 4.0


# Angle and scale, sampled before retargeting even on a second tap mid-turn.
func _mirror_pose(index: int) -> Vector2:
	var t := _motion.progress(index)
	var start := _mirror_starts[index]
	if _values[index] == CrosslightsLogic.EMPTY:
		return Vector2(start.x, start.y * (1.0 - t * t))
	return Vector2(lerpf(start.x, _angle(_values[index]), BoardMotion.ease_out(t)),
			lerpf(start.y, 1.0, BoardMotion.settle(t)))


# Cache in cell units so a redraw, resize or keyboard move never retraces rays.
func _cache_rays(changed: int) -> void:
	for i in logic.beam_count:
		var bends: Array[Vector2i] = []
		var path: Array[int] = []
		var exit := logic.trace(logic.ports[i], logic.values, bends, path)
		var points := PackedVector2Array([_edge_point(logic.ports[i])])
		for bend in bends:
			points.append(Vector2(bend) + Vector2.ONE * 0.5)
		if exit == CrosslightsLogic.BLOCKED:
			points[-1] += points[-1].direction_to(points[-2]) * 0.45
		else:
			points.append(_edge_point(exit))
		if i == _rays.size():
			_rays.append(points)
			_exits.append(exit)
			continue
		var step := path.find(changed)
		if changed >= 0 and step >= 0:
			_pulse_from[i] = step + 0.5 + GUTTER * 0.5
			_new_links[i] = int(exit == logic.ends[i] and _exits[i] != exit)
			_motion.play(0.19, -1 - i)
		_rays[i] = points
		_exits[i] = exit


func play_solution() -> void:
	for i in _rays.size():
		_pulse_from[i] = 0.0
		_new_links[i] = 1
		_motion.play(0.46, -1 - i)


func _describe() -> void:
	if not logic:
		return
	var cell := keyboard_link
	var shapes := ["empty", "slash mirror", "backslash mirror"]
	accessibility_name = "Row %d, column %d: %s." % [
			cell / logic.side + 1, cell % logic.side + 1,
			"wall" if cell in logic.walls else shapes[logic.values[cell]]]
	var routes := PackedStringArray()
	for i in logic.beam_count:
		var exit := _exits[i]
		var result := "Linked."
		if exit == CrosslightsLogic.BLOCKED:
			result = "Blocked by a wall."
		elif exit != logic.ends[i]:
			result = "Exits " + _edge_name(exit) + "."
		routes.append("%s from %s to ring at %s. %s" % [logic.LETTERS[i], _edge_name(logic.ports[i]),
				_edge_name(logic.ends[i]), result])
	accessibility_description = "%s %d mirrors left. Arrows move. Space cycles, Shift reverses." % [
			" ".join(routes), logic.mirrors_left()]


func _edge_name(edge: int) -> String:
	return "%s %d" % [["left row", "top column", "right row", "bottom column"][edge / logic.side],
			edge % logic.side + 1]


func _layout_glass() -> void:
	if logic:
		var rect := tiles_rect()
		_tray.position = rect.position
		_tray.size = rect.size


func tiles_rect() -> Rect2:
	var grid := grid_rect()
	return grid.grow(-GUTTER * grid.size.x / (logic.side + GUTTER * 2.0))


func cell_rect(index: int) -> Rect2:
	var tiles := tiles_rect()
	var unit := tiles.size.x / logic.side
	return Rect2(tiles.position + Vector2(index % logic.side, index / logic.side) * unit, Vector2.ONE * unit)


func edge_center(edge: int) -> Vector2:
	var tiles := tiles_rect()
	return tiles.position + _edge_point(edge) * (tiles.size.x / logic.side)


func _edge_point(edge: int) -> Vector2:
	var direction := logic.STEPS[edge / logic.side]
	return Vector2(logic.edge_position(edge)) + Vector2.ONE * 0.5 + Vector2(direction) * (0.5 - GUTTER * 0.5)


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventKey:
		if not has_focus() or not event.pressed or event.alt_pressed or event.ctrl_pressed or event.meta_pressed:
			return
		var n := logic.side
		match event.keycode:
			KEY_LEFT: keyboard_link = maxi(keyboard_link - 1, keyboard_link / n * n)
			KEY_RIGHT: keyboard_link = mini(keyboard_link + 1, keyboard_link / n * n + n - 1)
			KEY_UP: keyboard_link = maxi(keyboard_link - n, keyboard_link % n)
			KEY_DOWN: keyboard_link = mini(keyboard_link + n, n * (n - 1) + keyboard_link % n)
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
				if not event.echo:
					_cycle(event.shift_pressed)
			_: return
		_keyboard = true
		_describe()
		queue_redraw()
		accept_event()
		return
	var point: Vector2
	var reverse := false
	if event is InputEventScreenTouch and event.pressed and not event.canceled and event.index == 0:
		point = event.position
	elif event is InputEventMouseButton and event.pressed and not event.canceled \
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		point = event.position
		reverse = event.button_index == MOUSE_BUTTON_RIGHT
	else:
		return
	var tiles := tiles_rect()
	if tiles.has_point(point):
		var pos := Vector2i((point - tiles.position) * logic.side / tiles.size.x)
		keyboard_link = pos.y * logic.side + pos.x
		_keyboard = false
		_cycle(reverse)
		accept_event()


func _cycle(reverse: bool) -> void:
	if keyboard_link in logic.walls:
		_describe()
		highlight = -1
		set_notice("Striped walls stop light. Place a mirror on an open tile.", "text_error")
		return
	var value := posmod(logic.values[keyboard_link] + (-1 if reverse else 1), 3)
	if not logic.can_set(keyboard_link, value):
		highlight = -1
		set_notice("No spare mirrors. Turn a mirror already on the board, or tap it until it clears.", "text_error")
		return
	move_requested.emit(keyboard_link, value)


func _draw() -> void:
	if not logic or grid_rect().size.x < 1.0:
		return
	var tiles := tiles_rect()
	var unit := tiles.size.x / logic.side
	var primary := AppTheme.custom_color("text_primary", Color("cadeff"))
	var secondary := AppTheme.custom_color("text_secondary", Color("ffe795"))
	var error := AppTheme.custom_color("text_error", Color("ff808c"))
	for i in logic.values.size():
		var center := cell_rect(i).get_center()
		if i in logic.walls:
			_draw_wall(center, unit, primary)
			continue
		draw_circle(center, unit * 0.055, Color(primary, 0.26), true, -1.0, true)
		draw_circle(center, unit * 0.036, INK, true, -1.0, true)
	var to_board := Transform2D(0.0, Vector2.ONE * unit, 0.0, tiles.position)
	for i in logic.beam_count:
		var exit := _exits[i]
		var points := to_board * _rays[i]
		_draw_beam(points, unit, i, exit in logic.ports)
		var pulse := _motion.progress(-1 - i)
		if pulse < 1.0:
			_draw_pulse(points, unit, i, pulse)
		if exit == CrosslightsLogic.BLOCKED:
			draw_circle(points[-1], unit * 0.092, BEAMS[i], true, -1.0, true)
			draw_circle(points[-1], unit * 0.05, Color.WHITE, true, -1.0, true)
	for i in _values.size():
		if _values[i] != CrosslightsLogic.EMPTY or _motion.progress(i) < 1.0:
			var pose := _mirror_pose(i)
			if pose.y > 0.01:
				_draw_mirror(cell_rect(i).get_center(), unit * pose.y, pose.x, primary)
	var badge_size := unit * 1.08 if logic.tier >= CrosslightsLogic.EXPERT else unit
	for i in logic.beam_count:
		_draw_source(i, badge_size)
		_draw_receiver(i, badge_size, _exits.find(logic.ends[i]), error)
	if highlight >= 0:
		var rect := cell_rect(highlight).grow(-unit * 0.035)
		var outline := Color.WHITE if ThemePalette.is_dark_color(secondary) else INK
		_draw_tile_ring(rect, unit, secondary, outline)
	if _keyboard and has_focus():
		_draw_tile_ring(cell_rect(keyboard_link).grow(-unit * 0.14), unit, Color.WHITE, INK)


func _draw_wall(center: Vector2, unit: float, trim: Color) -> void:
	var plate := Rect2(center - Vector2.ONE * unit * 0.41, Vector2.ONE * unit * 0.82)
	draw_rect(plate, Color("182337"))
	for i in range(-3, 4):
		var offset := i * 0.23
		var a := Vector2(-0.39 + maxf(offset, 0), 0.39 + minf(offset, 0))
		var b := Vector2(0.39 + minf(offset, 0), -0.39 + maxf(offset, 0))
		draw_line(center + a * unit, center + b * unit, Color("536782"), unit * 0.086, true)
	draw_rect(plate, INK, false, unit * 0.075)
	draw_rect(plate, Color(trim, 0.6), false, unit * 0.024)
	draw_circle(center, unit * 0.145, INK, true, -1.0, true)
	var dash := Vector2.RIGHT * unit * 0.075
	draw_line(center - dash, center + dash, Color("d6e1f4"), unit * 0.045, true)


func _draw_beam(points: PackedVector2Array, unit: float, i: int, opposed: bool) -> void:
	var color := BEAMS[i]
	# Two emitters pointing into each other share a path in opposite directions.
	# Split them into two tracks so the second never hides the first.
	if opposed:
		for j in points.size() - 1:
			var offset := (points[j + 1] - points[j]).normalized().orthogonal() * unit * 0.06
			_draw_beam([points[j] + offset, points[j + 1] + offset], unit * 0.68, i, false)
		return
	if AppTheme.uses_glow():
		draw_polyline(points, Color(color, 0.13), unit * 0.29, true)
	draw_polyline(points, Color(INK, 0.9), unit * 0.18, true)
	draw_polyline(points, color, unit * 0.11, true)
	draw_polyline(points, color.lightened(0.52), unit * 0.05, true)
	if i == 0:
		draw_polyline(points, Color.WHITE, unit * 0.033, true)
	else:
		for j in points.size() - 1:
			draw_dashed_line(points[j], points[j + 1], Color(INK, 0.85), unit * 0.035,
					unit * DASH_LENGTHS[i], true, true)


func _draw_pulse(points: PackedVector2Array, unit: float, beam: int, t: float) -> void:
	var length := 0.0
	for j in points.size() - 1:
		length += points[j].distance_to(points[j + 1])
	var start := _pulse_from[beam] * unit
	var head := lerpf(start, length, minf(1.0, t / 0.74))
	var tail := maxf(start, head - unit * 1.45)
	var distance := 0.0
	var alpha := clampf((1.0 - t) * 4.0, 0.0, 1.0)
	for j in points.size() - 1:
		var segment := points[j].distance_to(points[j + 1])
		if distance + segment > tail and distance < head:
			var dir := points[j].direction_to(points[j + 1])
			var a := points[j] + dir * maxf(0.0, tail - distance)
			var b := points[j] + dir * minf(segment, head - distance)
			draw_line(a, b, Color(BEAMS[beam], 0.38 * alpha), unit * 0.24, true)
			draw_line(a, b, Color(Color.WHITE, alpha), unit * 0.085, true)
		distance += segment
	if _new_links[beam] and t > 0.64:
		var arrival := (t - 0.64) / 0.36
		draw_arc(points[-1], unit * (0.34 + 0.19 * arrival), 0, TAU, 32,
				Color(BEAMS[beam], 1.0 - arrival), unit * 0.06, true)


func _draw_mirror(center: Vector2, unit: float, angle: float, trim: Color) -> void:
	draw_set_transform(center, angle, Vector2.ONE * unit)
	var frame := PackedVector2Array([Vector2(-0.49, -0.066), Vector2(-0.44, -0.12),
			Vector2(0.44, -0.12), Vector2(0.49, -0.066), Vector2(0.49, 0.066),
			Vector2(0.44, 0.12), Vector2(-0.44, 0.12), Vector2(-0.49, 0.066), Vector2(-0.49, -0.066)])
	draw_polyline(frame, INK, 0.067, true)
	draw_colored_polygon(frame, Color("344f76"))
	draw_polyline(frame, trim, 0.018, true)
	draw_rect(Rect2(-0.41, -0.081, 0.82, 0.166), Color("101b31"))
	var silver := [Color("6d99ca"), Color("f8ffff"), Color("a2c5ef"), Color("7595ca")]
	for j in 3:
		var x := -0.40 + j * 0.26
		draw_polygon([Vector2(x, -0.06), Vector2(x + 0.26, -0.06),
				Vector2(x + 0.28, 0.06), Vector2(x + 0.02, 0.06)],
				[silver[j], silver[j + 1], silver[j + 1], silver[j]])
	draw_line(Vector2(-0.39, -0.05), Vector2(0.38, -0.05), Color.WHITE, 0.022, true)
	for x in [-0.44, 0.44]:
		draw_circle(Vector2(x, 0), 0.022, Color("beeaff"), true, -1.0, true)
	var glint := Vector2(-0.13, -0.05)
	draw_line(glint - Vector2.UP * 0.095, glint + Vector2.UP * 0.095, Color.WHITE, 0.023, true)
	draw_set_transform(Vector2.ZERO)


func _draw_source(i: int, unit: float) -> void:
	var center := edge_center(logic.ports[i])
	draw_set_transform(center, (logic.ports[i] / logic.side) * PI / 2.0, Vector2.ONE * unit)
	var arrow := PackedVector2Array([Vector2(-0.3, -0.23), Vector2(-0.24, -0.30),
			Vector2(0.12, -0.30), Vector2(0.36, 0), Vector2(0.12, 0.30), Vector2(-0.24, 0.30),
			Vector2(-0.3, 0.23), Vector2(-0.3, -0.23)])
	draw_polyline(arrow, INK, 0.075, true)
	draw_colored_polygon(arrow, BEAMS[i])
	draw_polyline([arrow[0], arrow[1], arrow[2], arrow[3]], BEAMS[i].lightened(0.68), 0.028, true)
	draw_polyline([arrow[4], arrow[5], arrow[6]], BEAMS[i].darkened(0.33), 0.045, true)
	draw_set_transform(Vector2.ZERO)
	_letter(center, unit, i, INK)


func _draw_receiver(i: int, unit: float, hit: int, error: Color) -> void:
	var center := edge_center(logic.ends[i])
	var linked := i == hit
	var large := logic.side >= 7
	draw_circle(center, unit * 0.333, Color.BLACK if large else INK, true, -1.0, true)
	draw_arc(center, unit * 0.311, PI, TAU, 24, BEAMS[i].darkened(0.28), unit * 0.022, true)
	var radius := 0.285 if large and not linked else 0.26
	draw_circle(center, unit * radius, BEAMS[i], linked, -1.0 if linked else unit * 0.052, true)
	var letter := BEAMS[i].lightened(0.75) if large else BEAMS[i]
	# Leave a dark gap between the glyph and the bright ring on small cells.
	_letter(center, unit * 0.9 if large and not linked else unit, i, INK if linked else letter)
	if hit < 0:
		return
	var badge := center + Vector2(0.21, -0.21) * unit
	var fill := Color("dcfff6") if linked else error
	var ink := Color.WHITE if ThemePalette.is_dark_color(fill) else INK
	draw_circle(badge, unit * 0.14, INK, true, -1.0, true)
	draw_circle(badge, unit * 0.12, fill, true, -1.0, true)
	if linked:
		draw_polyline([badge + Vector2(-0.068, -0.01) * unit, badge + Vector2(-0.02, 0.046) * unit,
				badge + Vector2(0.071, -0.055) * unit], ink, unit * 0.04, true)
	else:
		_draw_mark(badge, unit * 0.41, ink)


func _letter(center: Vector2, unit: float, i: int, color: Color) -> void:
	var pixels := maxi(1, roundi(unit * (0.44 if logic.side >= 7 else 0.35)))
	if logic.side >= 7 and color == INK:
		color = Color.BLACK
	var baseline := (_font.get_ascent(pixels) - _font.get_descent(pixels)) * 0.5
	draw_string(_font, center + Vector2(-unit * 0.5, baseline), logic.LETTERS[i],
			HORIZONTAL_ALIGNMENT_CENTER, unit, pixels, color)
