class_name MenuStyle
extends RefCounted

## The illustrated menus use the Hub's quieter colors in Neon mode. Other
## palettes (including custom themes with glow) keep their selected colors.
static func neon() -> bool:
	return AppTheme.palette.get_mode() == "neon"


static func background() -> Color:
	return Color("090f21") if neon() else AppTheme.get_color("background")


static func ink() -> Color:
	return Color("f6f9ff") if neon() else AppTheme.get_color("label_text")


static func muted() -> Color:
	return Color("b9c9e0") if neon() else ink().lerp(background(), 0.2)


static func accent() -> Color:
	return Color("83e9ee") if neon() else AppTheme.get_color("text_secondary")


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


static func circle(btn: Button) -> void:
	btn.custom_minimum_size = Vector2(44, 44)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.expand_icon = true
	btn.add_theme_constant_override("icon_max_width", 21)
	button(btn, ink(), Color(ink(), 0.05), Color(ink(), 0.16), 22)


static func section(text: String) -> Label:
	var label := Label.new()
	label.text = text.to_upper()
	label.add_theme_font_override("font", bold())
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", muted())
	return label
