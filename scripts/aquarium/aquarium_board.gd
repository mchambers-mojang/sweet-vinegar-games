class_name AquariumBoard
extends Control

signal cell_tapped(index: int)

const TANK_SHADER := preload("res://scripts/aquarium/aquarium_tanks.gdshader")
const FISH_ATLAS := preload("res://assets/aquarium/fish.svg")
const TINTS: Array[Color] = [
	Color("ffad76"), Color("73edb4"), Color("b29afe"),
	Color("ffdf66"), Color("86c4ff"), Color("ff8fa6"),
	Color("c7e96c"), Color("60e1e1"), Color("eb99ed"),
	Color("ff846b"), Color("8fc9aa"), Color("aebcff"),
	Color("e2ba77"), Color("59bef6"), Color("faafcc"),
	Color("90db78"), Color("b0ebe2"), Color("ce96cc"),
	Color("fff699"), Color("ef91ac"),
]
const WALL := Color("08192d")

var logic: AquariumLogic
var highlight_tank := -1:
	set(value):
		highlight_tank = value
		_overlay.queue_redraw()
var _glass := ColorRect.new()
var _overlay := Control.new()
var _surface := ShaderMaterial.new()
var _levels := PackedFloat32Array()
var _laps := PackedFloat32Array()
var _impacts := PackedVector4Array()
var _tap_rows := PackedFloat32Array()
var _finish_motion := BoardMotion.new(self)
var _tweens: Array[Tween] = []


func _init() -> void:
	_surface.shader = TANK_SHADER
	_surface.set_shader_parameter("tints", PackedColorArray(TINTS))
	_surface.set_shader_parameter("fish_atlas", FISH_ATLAS)
	_glass.material = _surface
	_glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glass.hide()
	add_child(_glass)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_overlay.draw.connect(_draw_highlight)
	add_child(_overlay)
	resized.connect(_layout_grid)


func _ready() -> void:
	AppTheme.bind_theme_changed(self, _apply_theme)
	PlatformSettings.settings_changed.connect(_apply_theme)
	hidden.connect(_settle_water)
	tree_exiting.connect(_settle_water)
	_apply_theme()


func _apply_theme() -> void:
	_surface.set_shader_parameter("neon", AppTheme.is_neon)
	_surface.set_shader_parameter("fish_tint", MenuStyle.content_tint())
	_surface.set_shader_parameter("particles", PlatformSettings.particle_effects_enabled)
	_surface.set_shader_parameter("still", PlatformSettings.reduce_motion)
	if PlatformSettings.reduce_motion:
		_settle_water()
	queue_redraw()
	_overlay.queue_redraw()


func _settle_water() -> void:
	for i in _tweens.size():
		if _tweens[i]:
			_tweens[i].kill()
			_tweens[i] = null
			_set_surface(logic.levels[i], i)
			_set_lap(0.0, i)


func setup(model: AquariumLogic) -> void:
	_settle_water()
	_finish_motion.clear()
	logic = model
	highlight_tank = -1
	_tweens.clear()
	_tweens.resize(logic.levels.size())
	_levels = PackedFloat32Array(logic.levels)
	var ids := PackedInt32Array(logic.tanks)
	# Match the fixed uniform capacities in aquarium_tanks.gdshader.
	ids.resize(121)
	_levels.resize(TINTS.size())
	_laps.resize(TINTS.size())
	_laps.fill(0.0)
	_impacts.resize(TINTS.size())
	_impacts.fill(Vector4.ZERO)
	_tap_rows.resize(TINTS.size())
	_tap_rows.fill(-1.0)
	_surface.set_shader_parameter("tap_rows", _tap_rows)
	_surface.set_shader_parameter("impacts", _impacts)
	_surface.set_shader_parameter("laps", _laps)
	_surface.set_shader_parameter("side", logic.size)
	_surface.set_shader_parameter("tank_ids", ids)
	_surface.set_shader_parameter("levels", _levels)
	_setup_swim_lanes()
	_layout_grid()
	queue_redraw()
	_overlay.queue_redraw()


func _setup_swim_lanes() -> void:
	var reef := PackedVector3Array()
	var schools := PackedVector3Array()
	reef.resize(TINTS.size())
	schools.resize(TINTS.size())
	var n := logic.size
	# Scan bottom up. A shelf can split one row into separate swimming lanes.
	for y in range(n - 1, -1, -1):
		var x := 0
		while x < n:
			var tank := logic.tanks[y * n + x]
			var left := x
			while x < n and logic.tanks[y * n + x] == tank:
				x += 1
			var width := x - left
			if reef[tank].z == 0 or reef[tank].y == y:
				if width > reef[tank].z:
					reef[tank] = Vector3(left, y, width)
			elif width > schools[tank].z and (width >= 3 or (width == 2 and y == logic.tanks.find(tank) / n)):
				# Reserve narrow inner shelves for the reef fish. Pairs fit along the top.
				schools[tank] = Vector3(left, y, width)
	_surface.set_shader_parameter("reef_lanes", reef)
	_surface.set_shader_parameter("school_lanes", schools)


func _layout_grid() -> void:
	if logic:
		var grid := grid_rect()
		_glass.position = grid.position
		_glass.size = grid.size
		_glass.visible = grid.has_area()
		_overlay.queue_redraw()


func update_level(tank: int, animate: bool = true, tapped_cell := -1) -> void:
	if _tweens[tank]:
		_tweens[tank].kill()
		_tweens[tank] = null
	_set_lap(0.0, tank)
	var target := float(logic.levels[tank])
	var travel := _levels[tank] - target
	if animate and is_visible_in_tree() and not PlatformSettings.reduce_motion and not is_zero_approx(travel):
		_impacts[tank] = _splash_origin(tank, tapped_cell, travel)
		_surface.set_shader_parameter("impacts", _impacts)
		_tap_rows[tank] = tapped_cell / logic.size + 0.5 if tapped_cell >= 0 else -1.0
		_surface.set_shader_parameter("tap_rows", _tap_rows)
		var duration := minf(0.45, 0.2 + 0.08 * absf(travel))
		var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_method(_set_surface.bind(tank), _levels[tank], target, duration)
		# Break the surface during the rise, while even a full tank has headroom.
		var delay := maxf(0.0, duration - 0.26) if travel > 0.0 else 0.0
		tween.parallel().tween_method(_set_lap.bind(tank), 0.0, 1.0, 0.60) \
				.set_delay(delay).set_trans(Tween.TRANS_LINEAR)
		tween.finished.connect(func() -> void:
			_set_lap(0.0, tank)
			_tweens[tank] = null
		)
		_tweens[tank] = tween
	else:
		_set_surface(target, tank)
	queue_redraw()


func _splash_origin(tank: int, cell: int, travel: float) -> Vector4:
	var n := logic.size
	var left := n
	var right := 0
	for i in logic.tanks.size():
		if logic.tanks[i] == tank:
			left = mini(left, i % n)
			right = maxi(right, i % n + 1)
	# One wave spans the whole tank, even where a shelf splits the visible surface.
	var origin := cell % n + 0.5 if cell >= 0 else (left + right) * 0.5
	var strength := minf(1.12, 0.78 + 0.22 * absf(travel))
	return Vector4(origin, strength if travel > 0.0 else -0.72 * strength, left, right)


func _set_lap(phase: float, tank: int) -> void:
	_laps[tank] = phase
	_surface.set_shader_parameter("laps", _laps)


func _set_surface(level: float, tank: int) -> void:
	_levels[tank] = level
	_surface.set_shader_parameter("levels", _levels)


func _get_cell_size() -> float:
	# Reserve a header cell along the top and left for current / target.
	return maxf(0.0, floorf((minf(size.x, size.y) - 6.0) / (logic.size + 1)))


func grid_rect() -> Rect2:
	var cs := _get_cell_size()
	var extent := Vector2.ONE * cs * logic.size
	return Rect2(((size - extent + Vector2.ONE * cs) * 0.5).floor(), extent)


func _gui_input(event: InputEvent) -> void:
	if not logic or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
			return
	elif event is InputEventScreenTouch:
		if not event.pressed or event.canceled:
			return
	else:
		return
	var grid := grid_rect()
	if grid.has_point(event.position):
		var cell := Vector2i((event.position - grid.position) / _get_cell_size())
		cell_tapped.emit(cell.y * logic.size + cell.x)
		accept_event()


func play_solution() -> void:
	_finish_motion.play(0.46)


func _draw() -> void:
	if not logic or _get_cell_size() <= 0:
		return
	_surface.set_shader_parameter("finish", _finish_motion.progress())
	var cs := _get_cell_size()
	var grid := grid_rect()
	var n := logic.size
	var tray := StyleBoxFlat.new()
	tray.bg_color = WALL
	tray.set_corner_radius_all(roundi(cs * 0.21))
	tray.set_border_width_all(1)
	tray.border_color = AppTheme.get_color("grid_line_thick") if AppTheme.is_neon else Color("45677d")
	tray.shadow_color = Color(0.0, 0.05, 0.13, 0.23)
	tray.shadow_size = 9
	tray.shadow_offset = Vector2(0, 4)
	draw_style_box(tray, grid.grow(3.0))
	for i in n:
		_draw_count(grid.position + Vector2(-0.60, i + 0.5) * cs, cs,
				logic.row_counts[i], logic.row_targets[i])
		_draw_count(grid.position + Vector2(i + 0.5, -0.5) * cs, cs,
				logic.column_counts[i], logic.column_targets[i])


func _draw_count(center: Vector2, cs: float, current: int, target: int) -> void:
	var ink := Color("c6def0") if AppTheme.is_dark else Color("263e55")
	var badge := StyleBoxFlat.new()
	badge.bg_color = Color("102940") if AppTheme.is_dark else Color("d8e9f2")
	if AppTheme.palette.is_custom():
		badge.bg_color = AppTheme.get_color("button_bg")
		ink = AppTheme.get_color("text_primary").clamp()
		if current >= target:
			badge.bg_color = AppTheme.get_color("text_secondary" if current == target else "text_error").clamp()
			ink = MenuStyle.on_accent(badge.bg_color)
	elif current >= target:
		badge.bg_color = Color("65e6bd") if current == target else Color("ff9b86")
		ink = WALL
	if current >= target and AppTheme.uses_glow():
		# Bloom from a solid bright face fills the counters of the small digits.
		var accent := badge.bg_color
		badge.bg_color = WALL.lerp(accent, 0.09)
		badge.border_color = accent
		badge.set_border_width_all(maxi(1, roundi(cs * 0.045)))
		ink = accent.lerp(Color.WHITE, 0.65)
	badge.set_corner_radius_all(roundi(cs * 0.18))
	var extent := Vector2(cs * 0.86, cs * 0.65)
	draw_style_box(badge, Rect2(center - extent * 0.5, extent))
	var font := ThemeDB.fallback_font
	var font_size := mini(26, roundi(cs * 0.44) if logic.size >= 9 else floori(cs * 0.37))
	var text := "%d/%d" % [current, target]
	if current > target:
		text += "!"
	var baseline := (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	# Fit double-digit counts (including the overflow mark) without shrinking every clue.
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if width > extent.x - 2.0:
		draw_set_transform(center.round(), 0.0, Vector2((extent.x - 2.0) / width, 1.0))
		draw_string(font, Vector2(-width * 0.5, roundf(baseline)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
		draw_set_transform(Vector2.ZERO)
		return
	draw_string(font, (center + Vector2(-cs * 0.5, baseline)).round(), text,
			HORIZONTAL_ALIGNMENT_CENTER, cs, font_size, ink)


func _draw_highlight() -> void:
	if not logic or highlight_tank < 0 or highlight_tank >= logic.levels.size():
		return
	var cs := _get_cell_size()
	if cs <= 0.0:
		return
	var grid := grid_rect()
	var n := logic.size
	var segments := PackedVector2Array()
	for i in logic.tanks.size():
		if logic.tanks[i] != highlight_tank:
			continue
		var r := i / n
		var c := i % n
		var top_left := grid.position + Vector2(c, r) * cs
		var top_right := top_left + Vector2(cs, 0.0)
		var bottom_left := top_left + Vector2(0.0, cs)
		var bottom_right := top_left + Vector2(cs, cs)
		if r == 0 or logic.tanks[i - n] != highlight_tank:
			segments.append(top_left)
			segments.append(top_right)
		if r == n - 1 or logic.tanks[i + n] != highlight_tank:
			segments.append(bottom_left)
			segments.append(bottom_right)
		if c == 0 or logic.tanks[i - 1] != highlight_tank:
			segments.append(top_left)
			segments.append(bottom_left)
		if c == n - 1 or logic.tanks[i + 1] != highlight_tank:
			segments.append(top_right)
			segments.append(bottom_right)
	if segments.is_empty():
		return
	var hint := AppTheme.custom_color("text_secondary", Color.WHITE)
	var outline := MenuStyle.on_accent(hint) if AppTheme.palette.is_custom() else WALL
	var outer_w := maxf(4.0, cs * 0.13)
	var inner_w := maxf(2.0, cs * 0.07)
	_overlay.draw_multiline(segments, outline, outer_w, true)
	for p in segments:
		_overlay.draw_circle(p, outer_w * 0.5, outline, true, -1, true)
	_overlay.draw_multiline(segments, hint, inner_w, true)
	for p in segments:
		_overlay.draw_circle(p, inner_w * 0.5, hint, true, -1, true)
