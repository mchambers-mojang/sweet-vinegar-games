extends Button

## Each theme is one focusable button, including the illustration and caption.
const LANDSCAPES := {
	"system": [Color("252958"), Color("d1f4ff"), Color("8c88e7")],
	"light": [Color("dcf8ff"), Color("fff5ad"), Color("76b0de")],
	"dark": [Color("0b1221"), Color("c8e0fd"), Color("394269")],
	"neon": [Color("181750"), Color("fb85ff"), Color("11cfdc")],
	"custom": [Color("38235b"), Color("ffd594"), Color("aebaff")],
}
const CAPTION_HEIGHT := 24

var mode: String


func _init(theme_mode: String, group: ButtonGroup) -> void:
	mode = theme_mode
	accessibility_name = mode.capitalize()
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_filter = MOUSE_FILTER_PASS
	toggle_mode = true
	button_group = group
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		add_theme_stylebox_override(state, empty)
	resized.connect(func() -> void: custom_minimum_size.y = roundf(size.x * 1.25) + CAPTION_HEIGHT)
	pressed.connect(func() -> void:
		if mode == "custom":
			AppTheme.palette.ensure_default_palette()
		AppTheme.set_theme_mode(mode)
	)


func _ready() -> void:
	AppTheme.bind_theme_changed(self, _refresh)


func _refresh() -> void:
	set_pressed_no_signal(AppTheme.palette.get_mode() == mode)
	queue_redraw()


func _draw() -> void:
	var art := Vector2(size.x, size.y - CAPTION_HEIGHT)
	if art.y <= 0:
		return
	var base: Color = LANDSCAPES[mode][0]
	var sun: Color = LANDSCAPES[mode][1]
	var sky: Color = LANDSCAPES[mode][2]
	if mode == "custom":
		var colors := AppTheme.palette.get_active_custom_palette()
		if not colors.is_empty():
			base = colors.bg.clamp()
			sky = colors.accent.clamp()
			sun = colors.secondary.clamp()
	var bounds := Rect2(Vector2.ZERO, art)
	draw_style_box(MenuStyle.panel(base, 12), bounds)
	# Leave the rounded top and bottom of the base visible behind the ridges.
	var top := minf(12, art.y * 0.16)
	var horizon := art.y * 0.83
	draw_polygon([Vector2(0, top), Vector2(art.x, top), Vector2(art.x, horizon), Vector2(0, horizon)],
			[base, base, sky, sky])
	var disc := MenuStyle.panel(sun, ceili(art.x * 0.15))
	disc.shadow_size = 14
	disc.shadow_color = Color(sun, 0.65)
	draw_style_box(disc, Rect2(art * Vector2(0.55, 0.17), Vector2.ONE * art.x * 0.30))
	_draw_ridge([art * Vector2(0, 0.65), art * Vector2(0.28, 0.41),
			art * Vector2(0.65, 0.76), art * Vector2(1, 0.47),
			Vector2(art.x, horizon), Vector2(0, horizon)], base.lerp(sky, 0.38))
	_draw_ridge([art * Vector2(0, 0.65), art * Vector2(0.44, 0.77),
			art * Vector2(0.71, 0.58), Vector2(art.x, horizon), Vector2(0, horizon)], base)
	draw_style_box(MenuStyle.panel(Color.TRANSPARENT, 12, Color("afc8ff52")), bounds)
	if button_pressed or has_focus() or is_hovered():
		var ring := MenuStyle.panel(Color.TRANSPARENT, 16, MenuStyle.accent() if button_pressed else MenuStyle.muted())
		ring.set_border_width_all(2 if button_pressed or has_focus() else 1)
		draw_style_box(ring, bounds.grow(4))
	if button_pressed:
		var center := art * Vector2(0.93, 0.94) - Vector2(10, 10)
		draw_circle(center, 10.5, Color("0c233b"), true, -1, true)
		draw_polyline([center + Vector2(-5, 0), center + Vector2(-2, 3), center + Vector2(5, -4)],
				Color.WHITE, 2, true)
	var tint := MenuStyle.accent() if button_pressed else MenuStyle.muted()
	draw_string(get_theme_font("font"), Vector2(0, art.y + 20), accessibility_name,
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 13 if size.x > 60 else 12, tint)


func _draw_ridge(points: PackedVector2Array, color: Color) -> void:
	draw_colored_polygon(points, color)
	draw_polyline(points.slice(0, 4), color, 1.0, true)
