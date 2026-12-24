class_name GlassBoard
extends Control

## The glass sits behind the pieces. Drawing, hit testing and replay previews
## all use the same square, even when the host control isn't square.
var _surface := ShaderMaterial.new()
var _tray := Panel.new()


func _init(shader: Shader) -> void:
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


func _apply_glass_theme() -> void:
	var frame := MenuStyle.panel(Color("0b0a20"), 14, Color("95816d"))
	frame.set_expand_margin_all(5)
	frame.shadow_color = Color("07031766")
	frame.shadow_size = 12
	frame.shadow_offset = Vector2(0, 5)
	_tray.add_theme_stylebox_override("panel", frame)
	_surface.set_shader_parameter("neon", AppTheme.is_neon)
	self_modulate = MenuStyle.content_tint()
	queue_redraw()


func grid_rect() -> Rect2:
	var extent := Vector2.ONE * maxf(0.0, minf(size.x, size.y) - 6.0)
	return Rect2((size - extent) * 0.5, extent)


func _layout_glass() -> void:
	var grid := grid_rect()
	_tray.position = grid.position
	_tray.size = grid.size


func _draw_mark(center: Vector2, side: float, ink: Color, outline := false) -> void:
	var a := Vector2(1, 1) * side * 0.15
	var b := a.orthogonal()
	var strokes := PackedVector2Array([center - a, center + a, center - b, center + b])
	if outline:
		draw_multiline(strokes, Color("ffffff80"), side * 0.095, true)
	draw_multiline(strokes, ink, side * 0.056, true)
