extends "res://scripts/menu/settings_page.gd"

## The pickers hold the draft. Only Apply changes the running theme.
const ROLES := {
	"bg": ["Background", "Pages and cells"],
	"accent": ["Primary", "Text, controls and clues"],
	"secondary": ["Secondary", "Moves, hints and timer"],
	"error": ["Error", "Mistakes and conflicts"],
}

var _palette_option := OptionButton.new()
var _actions := HBoxContainer.new()
var _pickers: Dictionary[String, ColorPickerButton] = {}
var _values: Dictionary[String, Label] = {}
var _preview := _Preview.new()
var _status := Label.new()
var _warning := Label.new()
var _editing_index := -1
var _unsaved := false


func _ready() -> void:
	setup_settings("Color palettes")
	back_button.pressed.connect(_on_back)
	var first := _add_stack()
	_build_library(first)
	_build_colors(first)
	_build_preview(_add_stack())
	if AppTheme.palette.ensure_default_palette():
		AppTheme.palette.save()
	_reload_palette_list()
	CrashCollector.register_state_provider(_get_crash_state)


func _exit_tree() -> void:
	CrashCollector.unregister_state_provider(_get_crash_state)


func _get_crash_state() -> Dictionary:
	return {
		"screen": "theme_editor",
		"editing_palette_index": _editing_index,
		"editing_palette_name": _palette_option.text,
		"unsaved_changes": _unsaved,
		"total_palettes": AppTheme.palette.custom_palettes.size(),
		"active_palette_index": AppTheme.palette.active_custom_palette_index,
	}


func _build_library(stack: VBoxContainer) -> void:
	var card := _add_section(stack, "Saved palettes")
	var row := _padded_row(card)
	_palette_option.accessibility_name = "Saved palette"
	_palette_option.size_flags_horizontal = SIZE_EXPAND_FILL
	_palette_option.custom_minimum_size.y = 40
	_palette_option.size_flags_vertical = SIZE_SHRINK_CENTER
	_palette_option.mouse_filter = MOUSE_FILTER_PASS
	_palette_option.fit_to_longest_item = false
	_palette_option.clip_text = true
	_palette_option.item_selected.connect(_on_palette_selected)
	row.add_child(_palette_option)
	var create := _button(row, "New", _on_new_palette)
	create.size_flags_horizontal = SIZE_SHRINK_CENTER
	create.custom_minimum_size.x = 64
	_add_row(card, _actions)
	_button(_actions, "Rename", _on_rename_palette)
	_button(_actions, "Duplicate", _on_duplicate_palette)
	var remove := _button(_actions, "Delete", _on_delete_palette)
	AppTheme.bind_theme_changed(remove, func() -> void:
		MenuStyle.button(remove, MenuStyle.warning(Color("ffacac")))
	)


func _build_colors(stack: VBoxContainer) -> void:
	var card := _add_section(stack, "Colors")
	for key: String in ROLES:
		var row := _padded_row(card)
		var labels := VBoxContainer.new()
		labels.size_flags_horizontal = SIZE_EXPAND_FILL
		labels.size_flags_vertical = SIZE_SHRINK_CENTER
		labels.add_theme_constant_override("separation", 1)
		row.add_child(labels)
		var title := Label.new()
		title.text = ROLES[key][0]
		labels.add_child(title)
		var detail := _caption(labels, ROLES[key][1])
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_values[key] = _caption(row, "")
		var picker := ColorPickerButton.new()
		picker.accessibility_name = title.text
		picker.edit_alpha = false
		picker.custom_minimum_size = Vector2(60, 44)
		picker.size_flags_vertical = SIZE_SHRINK_CENTER
		picker.color_changed.connect(_on_color_changed)
		row.add_child(picker)
		AppTheme.bind_theme_changed(picker, func() -> void:
			MenuStyle.button(picker, MenuStyle.ink(), Color(MenuStyle.ink(), 0.05), Color(MenuStyle.ink(), 0.25), 10)
			MenuStyle.pad_button(picker, 6, 6)
		)
		_pickers[key] = picker
	var presets := HBoxContainer.new()
	_add_row(card, presets)
	_button(presets, "Blue & gold", _set_colors.bind(ThemePalette.blue_and_gold_colors()))
	_button(presets, "Reset to Neon", _set_colors.bind(ThemePalette.default_palette_colors()))


func _build_preview(stack: VBoxContainer) -> void:
	var card := _add_section(stack, "Preview")
	_preview.mouse_filter = MOUSE_FILTER_IGNORE
	_preview.custom_minimum_size.y = 104
	card.add_child(_preview)
	var footer := VBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	stack.add_child(footer)
	for label: Label in [_warning, _status]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", 14)
		footer.add_child(label)
	var apply := _button(footer, "Apply & save", _on_apply_and_save)
	apply.custom_minimum_size.y = 50
	AppTheme.bind_theme_changed(apply, func() -> void:
		MenuStyle.primary(apply, MenuStyle.accent())
		_status.add_theme_color_override("font_color", MenuStyle.muted())
		_preview.queue_redraw()
	)


func _padded_row(card: VBoxContainer) -> HBoxContainer:
	var padding := MarginContainer.new()
	padding.add_theme_constant_override("margin_left", 14)
	padding.add_theme_constant_override("margin_right", 14)
	_add_row(card, padding)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	padding.add_child(row)
	return row


func _button(parent: Container, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 44
	button.pressed.connect(callback)
	parent.add_child(button)
	AppTheme.bind_theme_changed(button, func() -> void: MenuStyle.button(button, MenuStyle.accent()))
	return button


func _caption(parent: Container, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	parent.add_child(label)
	AppTheme.bind_theme_changed(label, func() -> void: label.add_theme_color_override("font_color", MenuStyle.muted()))
	return label


func _reload_palette_list(index := AppTheme.palette.active_custom_palette_index) -> void:
	_palette_option.clear()
	for palette in AppTheme.palette.custom_palettes:
		_palette_option.add_item(palette.name)
	var empty := _palette_option.item_count == 0
	_palette_option.disabled = empty
	for button: Button in _actions.get_children():
		button.disabled = empty
	_select(-1 if empty else clampi(index, 0, _palette_option.item_count - 1))


func _select(index: int) -> void:
	_editing_index = index
	_palette_option.selected = index
	_set_colors(ThemePalette.default_palette_colors() if index < 0 else AppTheme.palette.get_custom_palette(index))


func _set_colors(colors: Dictionary) -> void:
	for key: String in ROLES:
		_pickers[key].color = Color(colors[key], 1.0)
	_update_preview()


func _on_color_changed(_color: Color) -> void:
	_update_preview()


func _update_preview() -> void:
	var saved := AppTheme.palette.get_custom_palette(_editing_index)
	if saved.is_empty():
		saved = ThemePalette.default_palette_colors()
	_unsaved = false
	var low_contrast := PackedStringArray()
	var bg := _pickers.bg.color
	for key: String in ROLES:
		var color := _pickers[key].color
		var hex := "#" + color.to_html(false).to_upper()
		_values[key].text = hex
		_pickers[key].accessibility_description = "%s, %s" % [ROLES[key][1], hex]
		if not color.is_equal_approx(saved[key]):
			_unsaved = true
		if key != "bg" and ThemePalette.contrast_ratio(color, bg) < 4.5:
			low_contrast.append(ROLES[key][0])
	_warning.visible = not low_contrast.is_empty()
	_warning.text = "Low contrast against background: %s" % ", ".join(low_contrast)
	var active := AppTheme.palette.is_custom() and _editing_index == AppTheme.palette.active_custom_palette_index
	_status.text = "Unsaved changes" if _unsaved else ("In use" if active else "Preview only")
	_preview.colors = ThemePalette.build_custom(bg, _pickers.accent.color, _pickers.secondary.color, _pickers.error.color)
	_preview.queue_redraw()


func _on_back() -> void:
	_after_discard(SceneTransition.pop)


func _on_palette_selected(index: int) -> void:
	_palette_option.selected = _editing_index
	if index != _editing_index:
		_after_discard(_select.bind(index))


func _after_discard(action: Callable) -> void:
	if not _unsaved:
		action.call()
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = "Unsaved changes"
	dialog.dialog_text = "Discard your unsaved color changes?"
	dialog.ok_button_text = "Discard"
	MenuStyle.destructive_confirmation(self, dialog, func() -> void:
		_select(_editing_index)
		action.call()
	)


func _on_new_palette() -> void:
	_after_discard(_show_name_dialog.bind("New palette", "My Palette", _create_palette))


func _create_palette(palette_name: String) -> void:
	var colors := ThemePalette.default_palette_colors()
	var index := AppTheme.palette.add_custom_palette(palette_name, colors.bg, colors.accent, colors.secondary, colors.error)
	AppTheme.palette.save()
	_reload_palette_list(index)


func _on_rename_palette() -> void:
	_show_name_dialog("Rename palette", _palette_option.text, func(new_name: String) -> void:
		var saved := AppTheme.palette.get_custom_palette(_editing_index)
		AppTheme.palette.update_custom_palette(_editing_index, new_name, saved.bg, saved.accent, saved.secondary, saved.error)
		AppTheme.palette.save()
		_palette_option.set_item_text(_editing_index, new_name)
	)


func _on_duplicate_palette() -> void:
	_after_discard(func() -> void:
		var index := AppTheme.palette.duplicate_custom_palette(_editing_index)
		AppTheme.palette.save()
		_reload_palette_list(index)
	)


func _on_delete_palette() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Delete palette"
	dialog.dialog_text = "Delete \"%s\"? This cannot be undone." % _palette_option.text
	dialog.ok_button_text = "Delete"
	MenuStyle.destructive_confirmation(self, dialog, func() -> void:
		var palette := AppTheme.palette
		var active := palette.is_custom() and palette.active_custom_palette_index == _editing_index
		palette.remove_custom_palette(_editing_index)
		if active:
			AppTheme.set_theme_mode("neon")
		else:
			palette.save()
		_reload_palette_list()
	)


func _on_apply_and_save() -> void:
	if _editing_index < 0:
		_show_name_dialog("Save palette", "My Palette", _save_palette)
	else:
		_save_palette(_palette_option.text)


func _save_palette(palette_name: String) -> void:
	var palette := AppTheme.palette
	if _editing_index < 0:
		_editing_index = palette.add_custom_palette(palette_name, _pickers.bg.color,
				_pickers.accent.color, _pickers.secondary.color, _pickers.error.color)
	else:
		palette.update_custom_palette(_editing_index, palette_name, _pickers.bg.color,
				_pickers.accent.color, _pickers.secondary.color, _pickers.error.color)
	palette.active_custom_palette_index = _editing_index
	AppTheme.set_theme_mode("custom")
	_reload_palette_list()


func _show_name_dialog(title: String, initial: String, on_confirmed: Callable) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = title
	dialog.borderless = true
	dialog.ok_button_text = "Save"
	var box := MenuStyle.panel(MenuStyle.background(), 0, Color(MenuStyle.ink(), 0.2))
	box.set_content_margin_all(18)
	dialog.add_theme_stylebox_override("panel", box)
	dialog.add_theme_constant_override("buttons_min_height", 44)
	dialog.add_theme_constant_override("buttons_min_width", 110)
	MenuStyle.primary(dialog.get_ok_button(), MenuStyle.accent())
	MenuStyle.button(dialog.get_cancel_button(), MenuStyle.ink(), Color(MenuStyle.ink(), 0.1))
	var content := VBoxContainer.new()
	content.theme = columns.theme
	content.add_theme_constant_override("separation", 12)
	content.add_child(MenuStyle.section(title))
	var line := LineEdit.new()
	line.accessibility_name = "Palette name"
	line.text = initial
	line.select_all_on_focus = true
	line.custom_minimum_size.y = 44
	content.add_child(line)
	dialog.add_child(content)
	dialog.register_text_enter(line)
	dialog.confirmed.connect(func() -> void:
		var entered := line.text.strip_edges()
		on_confirmed.call(initial if entered.is_empty() else entered)
		dialog.queue_free()
	)
	MenuStyle.attach_modal(self, dialog)
	dialog.popup_centered(Vector2i(320, 0))
	line.grab_focus()


class _Preview extends Control:
	const HINT := preload("res://assets/icons/hint.svg")
	var colors: Dictionary

	func _draw() -> void:
		var width := size.x / 4.0
		var side := minf(width - 12, 52)
		var font := get_theme_default_font()
		var labels := ["Clue", "Your move", "Hint", "Error"]
		var text := ["5", "2", "", "7"]
		var error_fill: Color = colors.cell_error.lerp(colors.text_error.clamp(), 0.35)
		var fills := [colors.cell_background, colors.cell_background.lerp(colors.text_placed.clamp(), 0.18),
				colors.button_bg, error_fill]
		var error_ink := Color.WHITE if ThemePalette.is_dark_color(error_fill) else Color.BLACK
		var inks := [colors.text_given, colors.text_placed, colors.text_secondary, error_ink]
		draw_style_box(MenuStyle.panel(colors.background, 12), Rect2(6, 6, size.x - 12, 66))
		for i in 4:
			var center := Vector2(width * (i + 0.5), 39)
			var rect := Rect2(center - Vector2.ONE * side * 0.5, Vector2.ONE * side)
			var border: Color = inks[i] if i == 3 else Color(colors.grid_line_thick, 0.5)
			draw_style_box(MenuStyle.panel(fills[i], 9, border), rect)
			if i == 2:
				draw_texture_rect(HINT, rect.grow(-side * 0.22), false, inks[i])
			else:
				draw_string(font, rect.position + Vector2.DOWN * (side * 0.5 + 9),
						text[i], HORIZONTAL_ALIGNMENT_CENTER, side, 26, inks[i])
			if i == 3:
				draw_line(center + Vector2(-8, 15), center + Vector2(8, 15), inks[i], 2)
			draw_string(font, Vector2(i * width, 92), labels[i], HORIZONTAL_ALIGNMENT_CENTER, width, 12, MenuStyle.ink())
