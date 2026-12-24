extends Control

## Full-bleed artwork behind the safe-area controls. The landscape can crop;
## the foreground motif always fits in the space above the title.
@export var scenery: Texture2D
@export var motif: Texture2D
@export var night := Color("090f21")


func _ready() -> void:
	%TitleLabel.item_rect_changed.connect(queue_redraw)
	%Hero.item_rect_changed.connect(queue_redraw)
	%MenuScroll.get_v_scroll_bar().value_changed.connect(func(_y: float) -> void: queue_redraw())
	AppTheme.bind_theme_changed(self, queue_redraw)


func _draw() -> void:
	if not motif:
		return
	var hero := %Hero as VBoxContainer
	var wide: bool = not %Spread.vertical
	var top := -float(%MenuScroll.scroll_vertical)
	var center := hero.get_global_rect().get_center().x - global_position.x
	var width := minf(size.x, hero.size.x + 100.0) if wide else size.x
	var bottom := hero.get_global_rect().end.y - global_position.y
	var title_y: float = %TitleLabel.global_position.y - global_position.y
	if title_y <= top + 32:
		return
	var area := Rect2(center - width * 0.5, top, width, bottom - top)
	var bg := night if MenuStyle.neon() else MenuStyle.background()
	var tint := Color(0.74, 0.74, 0.74) if AppTheme.is_neon else Color.WHITE
	if scenery:
		var source := scenery.get_size()
		var crop := area.size / maxf(area.size.x / source.x, area.size.y / source.y)
		draw_texture_rect_region(scenery, area, Rect2((source - crop) * 0.5, crop), tint)
	else:
		draw_rect(area, night)
	var space := Vector2(width, title_y - top - 36)
	var factor := minf(space.x / motif.get_width(), space.y / motif.get_height())
	var extent := motif.get_size() * factor
	var image := Rect2(Vector2(center, top + 48 + space.y * 0.5) - extent * 0.5, extent)
	draw_texture_rect(motif, image, false, tint)
	if not scenery:
		# A single opaque illustration needs to blend into the sky on all edges.
		var edge := Vector2(extent.x, extent.y * 0.12)
		_gradient(image.position, edge, night, Color(night, 0))
		_gradient(Vector2(image.position.x, image.end.y - edge.y), edge, Color(night, 0), night)
		if extent.x < width:
			_fade_sides(image, night, 0.12)
	_gradient(area.position, Vector2(width, 115), Color("06101fa8"), Color("06101f00"))
	var blend := minf(area.size.y * 0.52, 290.0)
	var fade_y := minf(title_y - blend * 0.65, bottom - blend)
	_gradient(Vector2(area.position.x, fade_y), Vector2(width, blend), Color(bg, 0), bg)
	if fade_y + blend < bottom:
		draw_rect(Rect2(area.position.x, fade_y + blend, width, bottom - fade_y - blend), bg)
	if wide:
		_fade_sides(area, bg, 0.28)


func _fade_sides(rect: Rect2, bg: Color, portion: float) -> void:
	var edge := Vector2(rect.size.x * portion, rect.size.y)
	if rect.position.x > 0:
		_gradient(rect.position, edge, bg, Color(bg, 0), true)
	_gradient(rect.position + Vector2(rect.size.x - edge.x, 0), edge, Color(bg, 0), bg, true)


func _gradient(at: Vector2, extent: Vector2, from: Color, to: Color, horizontal := false) -> void:
	var points := PackedVector2Array([at, at + Vector2(extent.x, 0), at + extent, at + Vector2(0, extent.y)])
	var colors := [from, to, to, from] if horizontal else [from, from, to, to]
	draw_polygon(points, PackedColorArray(colors))
