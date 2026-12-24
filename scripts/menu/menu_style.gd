class_name MenuStyle
extends RefCounted

## The illustrated menus use the Hub's quieter colors in Neon mode. Other
## palettes (including custom themes with glow) keep their selected colors.
static func neon() -> bool:
	return AppTheme.palette.get_mode() == "neon"


static func background() -> Color:
	return Color("090f21") if neon() else AppTheme.get_color("background")


static func ink() -> Color:
	return Color("f6f9ff") if neon() else AppTheme.get_color("label_text").clamp()


static func muted() -> Color:
	return Color("b9c9e0") if neon() else ink().lerp(background(), 0.2)


static func accent() -> Color:
	return Color("83e9ee") if neon() else AppTheme.get_color("text_secondary").clamp()


## Keep text and solid buttons legible with the gameplay bloom still active.
static func content_tint() -> Color:
	return Color(0.7, 0.7, 0.7) if AppTheme.is_neon else Color.WHITE


static func on_accent(fill: Color) -> Color:
	if fill.srgb_to_linear().get_luminance() <= 0.2:
		return Color.WHITE
	return Color.BLACK if AppTheme.is_neon else Color("05182c")


static func bold() -> FontVariation:
	var font := FontVariation.new()
	font.variation_embolden = 0.7
	return font


static func panel(fill: Color, radius: int = 18, border: Color = Color.TRANSPARENT) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(0)
	if border.a > 0:
		box.set_border_width_all(1)
		box.border_color = border
	return box


static func card() -> StyleBoxFlat:
	return panel(Color(ink(), 0.05), 18, Color(ink(), 0.14))


static func button(btn: Button, color: Color, fill: Color = Color.TRANSPARENT,
		border: Color = Color.TRANSPARENT, radius: int = 14) -> void:
	btn.mouse_filter = Control.MOUSE_FILTER_PASS
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var bg := fill
		if state == "hover":
			bg = fill.blend(Color(color, 0.08))
		elif state in ["pressed", "hover_pressed"]:
			bg = fill.blend(Color(color, 0.16))
		var box := panel(bg, radius, border)
		if state == "focus":
			box.draw_center = false
			box.set_border_width_all(2)
			box.border_color = color
		btn.add_theme_stylebox_override(state, box)
		var tint := Color(color, 0.46) if state == "disabled" else color
		btn.add_theme_color_override("icon_%s_color" % state, tint)
		btn.add_theme_color_override("font_color" if state == "normal" else "font_%s_color" % state, tint)


static func primary(btn: Button, fill: Color, radius := 14) -> void:
	button(btn, on_accent(fill), fill, Color.TRANSPARENT, radius)
	# Solid fills contribute more bloom behind their text than outlined tiles.
	btn.self_modulate = Color(0.8, 0.8, 0.8) if neon() else Color.WHITE
	btn.add_theme_font_override("font", bold())


static func pad_button(btn: Button, horizontal: int, vertical := 0) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var box := btn.get_theme_stylebox(state) as StyleBoxFlat
		box.content_margin_left = horizontal
		box.content_margin_right = horizontal
		box.content_margin_top = vertical
		box.content_margin_bottom = vertical


static func size_circle(btn: Button) -> void:
	btn.custom_minimum_size = Vector2(44, 44)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.expand_icon = true
	btn.add_theme_constant_override("icon_max_width", 21)


static func circle(btn: Button, over_art := false) -> void:
	size_circle(btn)
	if over_art:
		button(btn, Color.WHITE, Color("08163599"), Color("ffffff42"), 21)
	else:
		button(btn, ink(), Color(ink(), 0.05), Color(ink(), 0.16), 21)


static func choice(btn: Button, key: Color) -> void:
	button(btn, ink(), Color(ink(), 0.045), Color(ink(), 0.16), 13)
	for state in ["pressed", "hover_pressed"]:
		var selected := panel(Color(key, 0.14), 13, Color(key, 0.85))
		selected.set_border_width_all(2)
		btn.add_theme_stylebox_override(state, selected)
		btn.add_theme_color_override("font_%s_color" % state, key)
		btn.add_theme_color_override("icon_%s_color" % state, key)


static func section(text: String) -> Label:
	var label := Label.new()
	label.text = text.to_upper()
	label.add_theme_font_override("font", bold())
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", muted())
	return label
