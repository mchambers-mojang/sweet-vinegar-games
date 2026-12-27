extends CollectionPage

## Shared cards and fields for Settings and the palette editor.
static func _icon(region: Rect2) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = preload("res://assets/icons/settings_rows.svg")
	texture.region = region
	texture.filter_clip = true
	return texture


static func style_switches(styles: Theme) -> void:
	styles.set_color("button_checked_color", "CheckButton", MenuStyle.accent())
	styles.set_icon("checked", "CheckButton", _icon(Rect2(0, 20, 43, 25)))
	styles.set_icon("unchecked", "CheckButton", _icon(Rect2(44, 20, 43, 25)))


func setup_settings(title: String) -> void:
	setup_page(title)
	AppTheme.bind_theme_changed(self, _style_settings)


func _add_stack() -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = SIZE_EXPAND_FILL
	stack.size_flags_vertical = SIZE_SHRINK_BEGIN
	stack.add_theme_constant_override("separation", 24)
	columns.add_child(stack)
	return stack


func _add_section(stack: VBoxContainer, title: String, section := VBoxContainer.new()) -> VBoxContainer:
	section.add_theme_constant_override("separation", 10)
	stack.add_child(section)
	if not title.is_empty():
		var header := MenuStyle.section(title)
		header.name = "Heading"
		section.add_child(header)
		AppTheme.bind_theme_changed(header, func() -> void:
			header.add_theme_color_override("font_color", MenuStyle.muted())
		)
	var panel := PanelContainer.new()
	panel.mouse_filter = MOUSE_FILTER_PASS
	section.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 0)
	panel.add_child(rows)
	return rows


func _add_row(card: VBoxContainer, row: Control) -> void:
	if card.get_child_count() > 0:
		card.add_child(HSeparator.new())
	row.custom_minimum_size.y = 54
	card.add_child(row)


func _style_settings() -> void:
	var styles := Theme.new()
	styles.default_font_size = 15
	style_switches(styles)
	styles.set_stylebox("panel", "PanelContainer", MenuStyle.card())
	styles.set_color("font_color", "Label", MenuStyle.ink())
	var line := Color(MenuStyle.ink(), 0.14)
	var divider := MenuStyle.panel(line, 0)
	divider.content_margin_top = 1
	styles.set_constant("separation", "HSeparator", 1)
	styles.set_stylebox("separator", "HSeparator", divider)
	for control in ["LineEdit", "OptionButton"]:
		styles.set_font_size("font_size", control, 14)
		for state in ["normal", "focus", "hover", "pressed"]:
			var box := MenuStyle.panel(Color(MenuStyle.ink(), 0.05), 9, MenuStyle.accent() if state == "focus" else line)
			box.set_content_margin_all(6)
			box.content_margin_left = 9
			box.content_margin_right = 9
			styles.set_stylebox(state, control, box)
			styles.set_color("font_color" if state == "normal" else "font_%s_color" % state, control, MenuStyle.ink())
	styles.set_color("caret_color", "LineEdit", MenuStyle.ink())
	styles.set_color("font_color", "PopupMenu", MenuStyle.ink())
	styles.set_color("font_hover_color", "PopupMenu", MenuStyle.ink())
	styles.set_constant("modulate_arrow", "OptionButton", 1)
	columns.theme = styles
