class_name GlassBoard
extends Control

## The glass sits behind the pieces. Drawing, hit testing and replay previews
## all use the same grid, even when the host control isn't square.
var _surface := ShaderMaterial.new()
var _tray := Panel.new()
var _dimensions := Vector2.ONE
var _finish_motion := BoardMotion.new(self)


func _init(shader: Shader = preload("res://shaders/tile_grid.gdshader")) -> void:
	_surface.shader = shader
	_tray.show_behind_parent = true
	_tray.mouse_filter = MOUSE_FILTER_IGNORE
	_tray.hide()
	add_child(_tray)
	var glass := ColorRect.new()
	glass.material = _surface
	glass.mouse_filter = MOUSE_FILTER_IGNORE
	_tray.add_child(glass)
	glass.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	resized.connect(_layout_glass)


func _ready() -> void:
	AppTheme.bind_theme_changed(self, _apply_glass_theme)


## Even before the first move, a gesture may lose its release event.
static func _lost_input_focus(what: int) -> bool:
	return what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_PAUSED


func _apply_glass_theme() -> void:
	var neon := AppTheme.is_neon
	var rim := AppTheme.get_color("grid_line_thick")
	var frame := MenuStyle.panel(AppTheme.get_color("background") if neon else Color("0b0a20"),
			14, rim if neon else Color("95816d"))
	frame.set_expand_margin_all(5)
	frame.shadow_color = Color(rim.clamp(), 0.19) if neon else Color("07031766")
	frame.shadow_size = 12
	frame.shadow_offset = Vector2.ZERO if neon else Vector2(0, 5)
	_tray.add_theme_stylebox_override("panel", frame)
	_surface.set_shader_parameter("neon", neon)
	_surface.set_shader_parameter("custom_palette", AppTheme.palette.is_custom())
	_surface.set_shader_parameter("paper", AppTheme.get_color("cell_background"))
	_surface.set_shader_parameter("primary", rim.clamp())
	_surface.set_shader_parameter("secondary", AppTheme.get_color("timer_text").clamp())
	self_modulate = MenuStyle.content_tint()
	queue_redraw()


func grid_rect() -> Rect2:
	var available := (size - Vector2.ONE * 6.0) / _dimensions
	var extent := _dimensions * maxf(0.0, minf(available.x, available.y))
	return Rect2((size - extent) * 0.5, extent)


func _setup_tiles(columns: int, rows: int, tint: Color) -> void:
	_finish_motion.clear()
	_dimensions = Vector2(columns, rows)
	_surface.set_shader_parameter("dimensions", _dimensions)
	_surface.set_shader_parameter("tint", tint)
	_layout_glass()
	_tray.show()


func play_solution() -> void:
	_finish_motion.play(0.46)


## Delay each highlight by its position along the solved route, not by board size.
func _finish_wave(order: float) -> float:
	var t := _finish_motion.progress()
	if t >= 1.0:
		return 0.0
	var phase := (t - 0.60 * order) / 0.40
	return sin(PI * phase) if phase > 0.0 and phase < 1.0 else 0.0


func _layout_glass() -> void:
	var grid := grid_rect()
	_tray.position = grid.position
	_tray.size = grid.size


func _draw_tile_ring(tile: Rect2, side: float, color: Color, backing: Color) -> void:
	var radius := maxi(3, roundi(side * 0.11))
	var back_box := MenuStyle.panel(Color.TRANSPARENT, radius, Color(backing, 0.85))
	back_box.set_border_width_all(maxi(3, roundi(side * 0.08)))
	draw_style_box(back_box, tile)
	var ring_box := MenuStyle.panel(Color.TRANSPARENT, radius, color)
	ring_box.set_border_width_all(maxi(2, roundi(side * 0.045)))
	draw_style_box(ring_box, tile)


func _draw_mark(center: Vector2, side: float, ink: Color, outline := false) -> void:
	var a := Vector2(1, 1) * side * 0.15
	var b := a.orthogonal()
	var strokes := PackedVector2Array([center - a, center + a, center - b, center + b])
	if outline:
		draw_multiline(strokes, Color("ffffff80"), side * 0.095, true)
	draw_multiline(strokes, ink, side * 0.056, true)
