class_name AquariumBoard
extends Control

signal cell_tapped(index: int)

const TANK_SHADER := preload("res://scripts/aquarium/aquarium_tanks.gdshader")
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
var _glass := ColorRect.new()
var _surface := ShaderMaterial.new()
var _levels := PackedFloat32Array()
var _tweens: Array[Tween] = []


func _init() -> void:
	_surface.shader = TANK_SHADER
	_surface.set_shader_parameter("tints", PackedColorArray(TINTS))
	_glass.material = _surface
	_glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glass.hide()
	add_child(_glass)
	resized.connect(_layout_grid)


func _ready() -> void:
	AppTheme.bind_theme_changed(self, _apply_theme)
	PlatformSettings.settings_changed.connect(_apply_theme)


func _apply_theme() -> void:
	_surface.set_shader_parameter("neon", AppTheme.is_neon)
	_surface.set_shader_parameter("bubbles", PlatformSettings.particle_effects_enabled)
	queue_redraw()


func setup(model: AquariumLogic) -> void:
	for tween in _tweens:
		if tween:
			tween.kill()
	logic = model
	_tweens.clear()
	_tweens.resize(logic.levels.size())
	_levels = PackedFloat32Array(logic.levels)
	var ids := PackedInt32Array(logic.tanks)
	# Match the fixed uniform capacities in aquarium_tanks.gdshader.
	ids.resize(121)
	_levels.resize(TINTS.size())
	_surface.set_shader_parameter("side", logic.size)
	_surface.set_shader_parameter("tank_ids", ids)
	_surface.set_shader_parameter("levels", _levels)
	_layout_grid()
	queue_redraw()


func _layout_grid() -> void:
	if logic:
		var grid := grid_rect()
		_glass.position = grid.position
		_glass.size = grid.size
		_glass.visible = grid.has_area()


func update_level(tank: int, animate: bool = true) -> void:
	if _tweens[tank]:
		_tweens[tank].kill()
	var target := float(logic.levels[tank])
	if animate and is_inside_tree():
		var duration := minf(0.45, 0.2 + 0.08 * absf(target - _levels[tank]))
		var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_method(_set_surface.bind(tank), _levels[tank], target, duration)
		_tweens[tank] = tween
	else:
		_set_surface(target, tank)
	queue_redraw()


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


func _draw() -> void:
	if not logic or _get_cell_size() <= 0:
		return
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
		if AppTheme.is_neon:
			badge.bg_color = badge.bg_color.darkened(0.24)
		ink = WALL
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
