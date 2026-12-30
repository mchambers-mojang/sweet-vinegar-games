extends "res://scripts/menu/settings_page.gd"

## Settings screen.
## Navigation back is handled by SceneTransition.pop() — the back button
## restores whatever scene pushed into settings.
## return_scene is set by the caller purely for context detection (which
## game-specific settings sections to show); it is not used for navigation.

const Swatch := preload("res://scripts/menu/settings_swatch.gd")
const GameOrderDialog := preload("res://scripts/menu/game_order_dialog.gd")
const SLIDER_THUMB := preload("res://assets/icons/replays/thumb.svg")
enum Icon { PALETTE, TIMER, SOUND, HAPTIC, SHAKE, PULSE, PARTICLES, PERSON, EYE, SEND, DELETE, RULE, RIPPLE, ORDER, PAUSE, LENS, MIRROR, QUIET }

static var return_scene: String = Scenes.SUDOKU_MENU

var _submission: CheckButton
var _recover_scores: Button
var _score_status: Label
var _game_section: VBoxContainer
var _game_id: String
var _volume_slider: HSlider
var _volume_value_label: Label
var _dragging_volume := false
var _reduce_motion_toggle: CheckButton
var _screen_shake_toggle: CheckButton
var _shockwave_toggle: CheckButton
var _particles_toggle: CheckButton
var _touch_ripples_toggle: CheckButton


func _exit_tree() -> void:
	if _dragging_volume:
		_dragging_volume = false
		PlatformSettings.save_settings()


func _ready() -> void:
	setup_settings("Settings")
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
	order.accessibility_description = "Show, hide or reorder games on the Hub."
	order.tooltip_text = order.accessibility_description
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
	var pause := _add_toggle(card, "Pause when switching apps", Icon.PAUSE, PlatformSettings.pause_on_app_switch,
		func(value: bool) -> void:
			PlatformSettings.pause_on_app_switch = value
			PlatformSettings.save_settings()
	)
	pause.accessibility_description = "Stop the puzzle clock and cover the board until you tap Resume."
	pause.tooltip_text = pause.accessibility_description
	var lens := _add_toggle(card, "Precision lens", Icon.LENS, PlatformSettings.precision_lens_enabled,
		func(value: bool) -> void:
			PlatformSettings.precision_lens_enabled = value
			PlatformSettings.save_settings()
	)
	lens.accessibility_description = "Magnify cells while pressing or dragging on Shikaku 15 by 15 and Minesweeper 12 by 12."
	lens.tooltip_text = lens.accessibility_description
	var mirror := _add_toggle(card, "Mirror puzzle controls", Icon.MIRROR, PlatformSettings.mirror_controls,
		func(value: bool) -> void:
			PlatformSettings.mirror_controls = value
			PlatformSettings.save_settings()
	)
	mirror.accessibility_description = "Move Undo and the first tool to the right. Keep the board and number keys in their usual order."
	mirror.tooltip_text = mirror.accessibility_description
	_add_toggle(card, "Sound effects", Icon.SOUND, PlatformSettings.sound_enabled,
		func(value: bool) -> void:
			PlatformSettings.sound_enabled = value
			_style_volume_row()
			PlatformSettings.save_settings()
	)
	_add_volume_row(card)
	var quiet := _add_toggle(card, "Quiet sound mode", Icon.QUIET, PlatformSettings.quiet_sounds,
		func(value: bool) -> void:
			PlatformSettings.quiet_sounds = value
			PlatformSettings.save_settings()
	)
	quiet.accessibility_description = "Skip taps and placements. Keep hints, errors, completions and game results when sound effects are on."
	quiet.tooltip_text = quiet.accessibility_description
	_add_toggle(card, "Haptic feedback", Icon.HAPTIC, PlatformSettings.haptic_enabled,
		func(value: bool) -> void:
			PlatformSettings.haptic_enabled = value
			PlatformSettings.save_settings()
	)


func _add_volume_row(card: VBoxContainer) -> void:
	var padding := MarginContainer.new()
	padding.mouse_filter = MOUSE_FILTER_PASS
	padding.add_theme_constant_override("margin_left", 15)
	padding.add_theme_constant_override("margin_right", 15)
	padding.add_theme_constant_override("margin_top", 8)
	padding.add_theme_constant_override("margin_bottom", 8)
	_add_row(card, padding)

	var layout := VBoxContainer.new()
	layout.mouse_filter = MOUSE_FILTER_PASS
	layout.add_theme_constant_override("separation", 4)
	padding.add_child(layout)

	var header := HBoxContainer.new()
	header.mouse_filter = MOUSE_FILTER_PASS
	header.add_theme_constant_override("separation", 8)
	layout.add_child(header)

	var label := Label.new()
	label.text = "Sound volume"
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(label)

	var pct := roundi(PlatformSettings.sfx_volume * 100.0)
	_volume_value_label = Label.new()
	_volume_value_label.name = "SoundVolumeValue"
	_volume_value_label.text = "%d%%" % pct
	_volume_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_volume_value_label.custom_minimum_size.x = 40
	header.add_child(_volume_value_label)

	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 100.0
	_volume_slider.step = 1.0
	_volume_slider.rounded = true
	_volume_slider.scrollable = false
	_volume_slider.mouse_filter = MOUSE_FILTER_PASS
	_volume_slider.accessibility_name = "Sound volume"
	_volume_slider.custom_minimum_size.y = 28
	_volume_slider.size_flags_horizontal = SIZE_EXPAND_FILL
	_volume_slider.add_theme_constant_override("center_grabber", 1)
	for icon_name in ["grabber", "grabber_highlight", "grabber_disabled"]:
		_volume_slider.add_theme_icon_override(icon_name, SLIDER_THUMB)
	_volume_slider.set_value_no_signal(float(pct))
	_volume_slider.drag_started.connect(func() -> void: _dragging_volume = true)
	_volume_slider.drag_ended.connect(_on_volume_drag_ended)
	_volume_slider.value_changed.connect(_on_volume_changed)
	layout.add_child(_volume_slider)

	AppTheme.bind_theme_changed(_volume_slider, _style_volume_row)


func _on_volume_changed(value: float) -> void:
	var pct := clampi(roundi(value), 0, 100)
	_volume_value_label.text = "%d%%" % pct
	PlatformSettings.sfx_volume = float(pct) / 100.0
	_style_volume_row()
	if _dragging_volume:
		FeedbackManager.apply_sfx_bus_volume()
	else:
		PlatformSettings.save_settings()


func _on_volume_drag_ended(_changed: bool) -> void:
	_dragging_volume = false
	PlatformSettings.save_settings()


func _style_volume_row() -> void:
	if not is_instance_valid(_volume_slider) or not is_instance_valid(_volume_value_label):
		return
	var active := PlatformSettings.sound_enabled and _volume_slider.value > 0.0
	var tint := MenuStyle.accent() if active else MenuStyle.muted()
	_volume_value_label.add_theme_color_override("font_color",
			MenuStyle.ink() if PlatformSettings.sound_enabled else MenuStyle.muted())
	_volume_slider.self_modulate = tint
	for state in ["slider", "grabber_area", "grabber_area_highlight"]:
		var track := MenuStyle.panel(Color.WHITE if state != "slider" else Color(1, 1, 1, 0.24), 3)
		track.content_margin_top = 5
		_volume_slider.add_theme_stylebox_override(state, track)


func _build_effects(stack: VBoxContainer) -> void:
	var card := _add_section(stack, "Effects")
	_reduce_motion_toggle = _add_toggle(card, "Reduce motion", Icon.PAUSE, PlatformSettings.reduce_motion,
		func(value: bool) -> void:
			PlatformSettings.reduce_motion = value
			_sync_effect_toggles()
			PlatformSettings.save_settings()
	)
	_screen_shake_toggle = _add_toggle(card, "Screen shake", Icon.SHAKE, PlatformSettings.screen_shake_enabled,
		func(value: bool) -> void:
			PlatformSettings.screen_shake_enabled = value
			_sync_effect_toggles()
			PlatformSettings.save_settings()
	)
	_shockwave_toggle = _add_toggle(card, "Shockwave distortion", Icon.PULSE, PlatformSettings.shockwave_enabled,
		func(value: bool) -> void:
			PlatformSettings.shockwave_enabled = value
			_sync_effect_toggles()
			PlatformSettings.save_settings()
	)
	_particles_toggle = _add_toggle(card, "Particle effects", Icon.PARTICLES, PlatformSettings.particle_effects_enabled,
		func(value: bool) -> void:
			PlatformSettings.particle_effects_enabled = value
			_sync_effect_toggles()
			PlatformSettings.save_settings()
	)
	_touch_ripples_toggle = _add_toggle(card, "Touch ripples", Icon.RIPPLE, PlatformSettings.touch_ripples_enabled,
		func(value: bool) -> void:
			PlatformSettings.touch_ripples_enabled = value
			_sync_effect_toggles()
			PlatformSettings.save_settings()
	)


func _sync_effect_toggles() -> void:
	_reduce_motion_toggle.set_pressed_no_signal(PlatformSettings.reduce_motion)
	_screen_shake_toggle.set_pressed_no_signal(PlatformSettings.screen_shake_enabled)
	_shockwave_toggle.set_pressed_no_signal(PlatformSettings.shockwave_enabled)
	_particles_toggle.set_pressed_no_signal(PlatformSettings.particle_effects_enabled)
	_touch_ripples_toggle.set_pressed_no_signal(PlatformSettings.touch_ripples_enabled)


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
	_submission = _add_toggle(card, "Submit scores and puzzle codes", Icon.SEND, PlayerIdentity.leaderboard_data_enabled,
		func(value: bool) -> void:
			PlayerIdentity.leaderboard_data_enabled = value
			PlayerIdentity.save_local()
	)
	_recover_scores = Button.new()
	_add_action(card, _recover_scores, "Resubmit local scores", Icon.SEND)
	_recover_scores.pressed.connect(_confirm_score_recovery)
	_score_status = Label.new()
	_score_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_score_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score_status.accessibility_live = DisplayServer.LIVE_POLITE
	_score_status.add_theme_font_size_override("font_size", 14)
	card.add_child(_score_status)
	LeaderboardManager.queue_changed.connect(_refresh_score_status)
	_refresh_score_status()
	var delete := Button.new()
	_add_action(card, delete, "Delete leaderboard data", Icon.DELETE)
	delete.pressed.connect(_show_delete_confirm_dialog)


func _refresh_score_status() -> void:
	_recover_scores.disabled = not PlayerIdentity.can_submit_scores()
	_score_status.visible = not _recover_scores.disabled
	_score_status.text = LeaderboardManager.status_text()


func _confirm_score_recovery() -> void:
	var dialog := GameDialog.new()
	dialog.setup(self, "", "Resubmit local scores?", "Resubmit local scores")
	dialog.add_section("", "Send ranked results from recent stats and saved replays, including games played with uploads off. This can restore scores you deleted from the leaderboard.")
	dialog.add_section("", "Scores include available puzzle codes, never your moves. The server keeps your best valid result per mode.")
	if LeaderboardManager.has_pending_scores():
		dialog.add_action("Retry pending", &"retry")
	dialog.add_action("Cancel", &"cancel")
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		LeaderboardManager.recover_local_scores()
	)
	dialog.custom_action.connect(func(action: StringName) -> void:
		dialog.queue_free()
		if action == &"retry":
			LeaderboardManager.retry_now()
	)
	dialog.present()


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

	_game_id = game_id
	_game_section = VBoxContainer.new()
	var card := _add_section(stack, str(schema.get("section_title", "")), _game_section)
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


func _add_toggle(card: VBoxContainer, label: String, icon: Icon, initial: bool, callback: Callable) -> CheckButton:
	var toggle := CheckButton.new()
	toggle.accessibility_name = label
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
		color = MenuStyle.warning(Color("ffacac"))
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
	dialog.dialog_text = "Delete your leaderboard scores\nand pending uploads?\n\nLocal stats and replays will stay."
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
