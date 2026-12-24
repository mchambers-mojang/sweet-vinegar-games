extends CollectionPage

## Settings screen.
## Navigation back is handled by SceneTransition.pop() — the back button
## restores whatever scene pushed into settings.
## return_scene is set by the caller purely for context detection (which
## game-specific settings sections to show); it is not used for navigation.

const Swatch := preload("res://scripts/menu/settings_swatch.gd")
const GameOrderDialog := preload("res://scripts/menu/game_order_dialog.gd")
const ICONS := preload("res://assets/icons/settings_rows.svg")
enum Icon { PALETTE, TIMER, SOUND, HAPTIC, SHAKE, PULSE, PARTICLES, PERSON, EYE, SEND, DELETE, RULE, RIPPLE, ORDER }

static var return_scene: String = Scenes.SUDOKU_MENU

var _submission: CheckButton
var _game_section: VBoxContainer
var _game_id: String


func _ready() -> void:
	setup_page("Settings")
	back_button.pressed.connect(SceneTransition.pop)
	var first := _add_stack()
	var second := _add_stack()
	_build_appearance(first)
	var game_id := GameRulesRegistry.resolve_game_id_for_scene(return_scene)
	if not game_id.is_empty():
		_build_game_rules_section(first, game_id)
	_build_general(first)
	_build_effects(second)
	_build_leaderboards(second)
	AppTheme.bind_theme_changed(self, _apply_theme)


## Menu shortcuts run immediately after ready, before the swatches and scroll
## range have their final sizes. Align the heading even for very tall groups.
func open_game_options(game_id: String) -> void:
	if not _game_section or game_id != _game_id:
		push_warning("SettingsScreen: no options for '%s' in this context" % game_id)
		return
	await get_tree().process_frame
	await get_tree().process_frame
	scroll.scroll_vertical += roundi(_game_section.global_position.y - scroll.global_position.y)


func _build_appearance(stack: VBoxContainer) -> void:
	var card := _add_section(stack, "Appearance")
	var padding := MarginContainer.new()
	padding.add_theme_constant_override("margin_left", 13)
	padding.add_theme_constant_override("margin_right", 13)
	padding.add_theme_constant_override("margin_top", 16)
	padding.add_theme_constant_override("margin_bottom", 12)
	card.add_child(padding)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 8)
	padding.add_child(choices)
	var group := ButtonGroup.new()
	for mode in Swatch.LANDSCAPES:
		choices.add_child(Swatch.new(mode, group))

	var button := Button.new()
	_add_action(card, button, "Customize palette", Icon.PALETTE)
	button.pressed.connect(SceneTransition.push.bind(Scenes.THEME_EDITOR))
	button.draw.connect(_draw_palette_preview.bind(button))

	var order := Button.new()
	_add_action(card, order, "Game order", Icon.ORDER)
	order.pressed.connect(func() -> void: GameOrderDialog.new().open(self))


func _draw_palette_preview(button: Button) -> void:
	var colors := AppTheme.palette.get_active_custom_palette()
	var end := Vector2(button.size.x - 20, button.size.y * 0.5)
	button.draw_circle(end - Vector2(52, 0), 7, colors.get("error", Color("ffa2be")), true, -1, true)
	button.draw_circle(end - Vector2(41, 0), 7, colors.get("accent", Color("aebaff")), true, -1, true)
	button.draw_circle(end - Vector2(30, 0), 7, colors.get("secondary", Color("6bebdf")), true, -1, true)
	button.draw_polyline([end + Vector2(-5, -5), end, end + Vector2(-5, 5)], MenuStyle.muted(), 1.5, true)


func _build_general(stack: VBoxContainer) -> void:
	var card := _add_section(stack, "General")
	_add_toggle(card, "Show timer", Icon.TIMER, PlatformSettings.show_timer,
		func(value: bool) -> void:
			PlatformSettings.show_timer = value
			PlatformSettings.save_settings()
	)
	_add_toggle(card, "Sound effects", Icon.SOUND, PlatformSettings.sound_enabled,
		func(value: bool) -> void:
			PlatformSettings.sound_enabled = value
			PlatformSettings.save_settings()
	)
	_add_toggle(card, "Haptic feedback", Icon.HAPTIC, PlatformSettings.haptic_enabled,
		func(value: bool) -> void:
			PlatformSettings.haptic_enabled = value
			PlatformSettings.save_settings()
	)


func _build_effects(stack: VBoxContainer) -> void:
	var card := _add_section(stack, "Effects")
	_add_toggle(card, "Screen shake", Icon.SHAKE, PlatformSettings.screen_shake_enabled,
		func(value: bool) -> void:
			PlatformSettings.screen_shake_enabled = value
			PlatformSettings.save_settings()
	)
	_add_toggle(card, "Shockwave distortion", Icon.PULSE, PlatformSettings.shockwave_enabled,
		func(value: bool) -> void:
			PlatformSettings.shockwave_enabled = value
			PlatformSettings.save_settings()
	)
	_add_toggle(card, "Particle effects", Icon.PARTICLES, PlatformSettings.particle_effects_enabled,
		func(value: bool) -> void:
			PlatformSettings.particle_effects_enabled = value
			PlatformSettings.save_settings()
	)
	_add_toggle(card, "Touch ripples", Icon.RIPPLE, PlatformSettings.touch_ripples_enabled,
		func(value: bool) -> void:
			PlatformSettings.touch_ripples_enabled = value
			PlatformSettings.save_settings()
	)


func _build_leaderboards(stack: VBoxContainer) -> void:
	var card := _add_section(stack, "Leaderboards")
	var field := LineEdit.new()
	field.text = PlayerIdentity.display_name
	field.max_length = PlayerIdentity.MAX_DISPLAY_NAME_LENGTH
	field.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	field.text_submitted.connect(_save_display_name)
	field.focus_exited.connect(func() -> void: _save_display_name(field.text))
	_add_field(card, "Display name", field)
	_add_toggle(card, "Show on leaderboards", Icon.EYE, PlayerIdentity.leaderboard_visible,
		func(value: bool) -> void:
			PlayerIdentity.leaderboard_visible = value
			PlayerIdentity.sync_profile()
	)

	# Data transmission kill switch — local-only, never synced to server
	_submission = _add_toggle(card, "Submit scores to server", Icon.SEND, PlayerIdentity.leaderboard_data_enabled,
		func(value: bool) -> void:
			PlayerIdentity.leaderboard_data_enabled = value
			PlayerIdentity.save_local()
	)
	var delete := Button.new()
	_add_action(card, delete, "Delete leaderboard data", Icon.DELETE)
	delete.pressed.connect(_show_delete_confirm_dialog)


func _save_display_name(value: String) -> void:
	var trimmed := value.strip_edges().substr(0, PlayerIdentity.MAX_DISPLAY_NAME_LENGTH)
	if trimmed.is_empty() or trimmed == PlayerIdentity.display_name:
		return
	PlayerIdentity.display_name = trimmed
	PlayerIdentity.sync_profile()


func _build_game_rules_section(stack: VBoxContainer, game_id: String) -> void:
	var schema: Dictionary = GameRulesRegistry.get_rule_schema(game_id)
	if schema.is_empty():
		return

	var descriptors: Array = schema.get("descriptors", [])
	if descriptors.is_empty():
		return

	var card := _add_section(stack, str(schema.get("section_title", "")), game_id)
	for desc in descriptors:
		if not (desc is Dictionary):
			continue
		var key: String = str(desc.get("key", ""))
		var label: String = str(desc.get("label", ""))
		var rule_type: String = str(desc.get("type", ""))
		var default_value: Variant = desc.get("default")
		if key.is_empty():
			continue

		match rule_type:
			"bool":
				var current_bool := bool(GameRulesRegistry.get_rule(game_id, key, default_value))
				_add_toggle(card, label, Icon.RULE, current_bool,
					func(value: bool) -> void:
						GameRulesRegistry.set_rule(game_id, key, value)
						GameRulesRegistry.save()
				)
			"enum":
				var raw_options: Variant = desc.get("options", [])
				var options: Array = Array(raw_options) if (raw_options is Array or raw_options is PackedStringArray) else []
				if options.is_empty():
					continue
				var values: Array = _resolve_enum_values(desc, options)
				var current_value: Variant = GameRulesRegistry.get_rule(game_id, key, default_value)
				var selected_idx := _find_enum_index(values, current_value, options.size())
				var option := OptionButton.new()
				for item in options:
					option.add_item(item)
				option.selected = selected_idx
				option.item_selected.connect(func(idx: int) -> void:
					var clamped := clampi(idx, 0, values.size() - 1)
					GameRulesRegistry.set_rule(game_id, key, values[clamped])
					GameRulesRegistry.save()
				)
				_add_field(card, label, option)
			_:
				push_warning("SettingsScreen: unsupported rule descriptor type '%s' for %s.%s" % [rule_type, game_id, key])


func _resolve_enum_values(desc: Dictionary, options: Array) -> Array:
	var raw_values: Variant = desc.get("values")
	if raw_values is Array and not (raw_values as Array).is_empty():
		return (raw_values as Array).duplicate()
	if raw_values is PackedStringArray and not (raw_values as PackedStringArray).is_empty():
		return Array(raw_values)
	var indices: Array = []
	for i in range(options.size()):
		indices.append(i)
	return indices


func _find_enum_index(values: Array, current_value: Variant, option_count: int) -> int:
	var idx := values.find(current_value)
	return clampi(maxi(0, idx), 0, maxi(0, option_count - 1))


func _add_stack() -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = SIZE_EXPAND_FILL
	stack.size_flags_vertical = SIZE_SHRINK_BEGIN
	stack.add_theme_constant_override("separation", 24)
	columns.add_child(stack)
	return stack


func _add_section(stack: VBoxContainer, title: String, game_id: String = "") -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 10)
	stack.add_child(section)
	if not game_id.is_empty():
		_game_section = section
		_game_id = game_id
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


func _icon(region: Rect2) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = ICONS
	texture.region = region
	texture.filter_clip = true
	return texture


func _add_toggle(card: VBoxContainer, label: String, icon: Icon, initial: bool, callback: Callable) -> CheckButton:
	var toggle := CheckButton.new()
	toggle.button_pressed = initial
	toggle.toggled.connect(callback)
	_add_action(card, toggle, label, icon)
	return toggle


func _add_action(card: VBoxContainer, button: Button, label: String, icon: Icon) -> void:
	button.text = label
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.icon = _icon(Rect2(icon * 19, 0, 19, 19))
	button.add_theme_constant_override("h_separation", 12)
	_add_row(card, button)
	AppTheme.bind_theme_changed(button, _style_action.bind(button, icon))


func _style_action(button: Button, icon: Icon) -> void:
	var color := MenuStyle.ink()
	if icon == Icon.DELETE:
		color = Color("ffacac") if MenuStyle.neon() else AppTheme.get_color("text_error")
	MenuStyle.button(button, color)
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var box := button.get_theme_stylebox(state) as StyleBoxFlat
		box.content_margin_left = 15
		box.content_margin_right = 88 if icon == Icon.PALETTE else 15
		box.content_margin_top = 6
		box.content_margin_bottom = 6
		button.add_theme_color_override("icon_%s_color" % state,
				MenuStyle.muted() if icon == Icon.DELETE else MenuStyle.accent())
	if button is CheckButton:
		button.add_theme_stylebox_override("pressed", button.get_theme_stylebox("normal"))
		button.add_theme_stylebox_override("hover_pressed", button.get_theme_stylebox("hover"))


func _add_field(card: VBoxContainer, label_text: String, field: Control) -> void:
	var padding := MarginContainer.new()
	padding.add_theme_constant_override("margin_left", 15)
	padding.add_theme_constant_override("margin_right", 15)
	_add_row(card, padding)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	padding.add_child(row)
	if field is LineEdit:
		var icon := TextureRect.new()
		icon.texture = _icon(Rect2(Icon.PERSON * 19, 0, 19, 19))
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_child(icon)
		AppTheme.bind_theme_changed(icon, func() -> void: icon.modulate = MenuStyle.accent())
		row.resized.connect(func() -> void: field.custom_minimum_size.x = minf(row.size.x * 0.48, 176))

	var label := Label.new()
	label.text = label_text
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(label)
	field.accessibility_name = label_text
	field.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(field)


func _show_delete_confirm_dialog() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Delete Leaderboard Data"
	dialog.dialog_text = "Permanently delete all your scores\nfrom the server?\n\nThis cannot be undone."
	dialog.ok_button_text = "Delete"
	dialog.cancel_button_text = "Cancel"
	dialog.min_size = Vector2i(280, 0)
	add_child(dialog)
	dialog.get_label().horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		_show_delete_mode_dialog()
	)
	dialog.canceled.connect(func() -> void: dialog.queue_free())
	dialog.popup_centered()


func _show_delete_mode_dialog() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Continue tracking?"
	dialog.dialog_text = "Stop Tracking\nDelete scores and stop submitting.\n\nClean Slate\nDelete scores but keep submitting."
	dialog.ok_button_text = "Stop Tracking"
	dialog.add_button("Clean Slate", true, "clean_slate")
	dialog.add_button("Cancel", true, "cancel")
	dialog.min_size = Vector2i(280, 0)
	add_child(dialog)
	dialog.get_label().horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		_perform_delete(true)
	)
	dialog.custom_action.connect(func(action: StringName) -> void:
		if action == "clean_slate":
			dialog.queue_free()
			_perform_delete(false)
		elif action == "cancel":
			dialog.queue_free()
	)
	dialog.canceled.connect(func() -> void: dialog.queue_free())
	dialog.popup_centered()


func _perform_delete(stop_tracking: bool) -> void:
	PlayerIdentity.delete_all_scores(stop_tracking, func(success: bool) -> void:
		_show_delete_result_dialog(success, stop_tracking)
	)


func _show_delete_result_dialog(success: bool, stop_tracking: bool) -> void:
	var dialog := AcceptDialog.new()
	if success:
		_submission.set_pressed_no_signal(PlayerIdentity.leaderboard_data_enabled)
		dialog.title = "Done"
		if stop_tracking:
			dialog.dialog_text = "Scores deleted.\nSubmission disabled."
		else:
			dialog.dialog_text = "Scores deleted.\nSubmission remains active."
	else:
		dialog.title = "Failed"
		dialog.dialog_text = "Could not delete your data.\nCheck your connection and try again."
	dialog.ok_button_text = "OK"
	dialog.min_size = Vector2i(280, 0)
	add_child(dialog)
	dialog.get_label().horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()


func _apply_theme() -> void:
	var styles := Theme.new()
	styles.default_font_size = 15
	styles.set_stylebox("panel", "PanelContainer", MenuStyle.card())
	styles.set_color("font_color", "Label", MenuStyle.ink())
	styles.set_color("button_checked_color", "CheckButton", MenuStyle.accent())
	styles.set_icon("checked", "CheckButton", _icon(Rect2(0, 20, 43, 25)))
	styles.set_icon("unchecked", "CheckButton", _icon(Rect2(44, 20, 43, 25)))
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
	styles.set_constant("modulate_arrow", "OptionButton", 1)
	columns.theme = styles
