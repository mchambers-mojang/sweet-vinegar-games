class_name HubResumeDrawer
extends VBoxContainer

## Collapsible multi-game resume tray displayed beneath the Hub's hero resume card
## when two or more games have valid paused saves.

const GameCard := preload("res://scripts/menu/game_card.gd")
const PLAY_ICON := preload("res://assets/icons/play.svg")

signal resume_requested(entry: GameEntry, data: Dictionary)
signal quit_requested(entry: GameEntry, data: Dictionary)
signal layout_changed()

var toggle_button: Button
var drawer_panel: PanelContainer
var is_expanded: bool = false

var _toggle_dots: _DotCluster
var _toggle_label: Label
var _toggle_chevron: _Chevron
var _rows_list: VBoxContainer
var _rows: Array[Dictionary] = []
var _dividers: Array[ColorRect] = []
var _expand_tween: Tween


func _init() -> void:
	name = "ResumeDrawer"
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_filter = MOUSE_FILTER_PASS
	add_theme_constant_override("separation", 8)
	_build_toggle()
	_build_drawer()


func _enter_tree() -> void:
	if not PlatformSettings.settings_changed.is_connected(_refresh_all_details):
		PlatformSettings.settings_changed.connect(_refresh_all_details)
	_refresh_all_details()


func _exit_tree() -> void:
	if PlatformSettings.settings_changed.is_connected(_refresh_all_details):
		PlatformSettings.settings_changed.disconnect(_refresh_all_details)
	if _expand_tween and _expand_tween.is_valid():
		_expand_tween.kill()
		_expand_tween = null


func _build_toggle() -> void:
	toggle_button = Button.new()
	toggle_button.name = "MorePausedToggle"
	toggle_button.toggle_mode = true
	toggle_button.custom_minimum_size = Vector2(0, 44)
	toggle_button.size_flags_horizontal = SIZE_EXPAND_FILL
	toggle_button.mouse_filter = MOUSE_FILTER_PASS
	toggle_button.pressed.connect(func() -> void:
		set_expanded(not is_expanded, true)
	)
	add_child(toggle_button)

	var content := HBoxContainer.new()
	content.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	content.offset_left = 14
	content.offset_right = -14
	content.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	content.add_theme_constant_override("separation", 10)
	toggle_button.add_child(content)

	_toggle_dots = _DotCluster.new()
	content.add_child(_toggle_dots)

	_toggle_label = Label.new()
	_toggle_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_toggle_label.size_flags_vertical = SIZE_SHRINK_CENTER
	_toggle_label.add_theme_font_override("font", MenuStyle.bold())
	_toggle_label.add_theme_font_size_override("font_size", 14)
	content.add_child(_toggle_label)

	_toggle_chevron = _Chevron.new()
	content.add_child(_toggle_chevron)


func _build_drawer() -> void:
	drawer_panel = PanelContainer.new()
	drawer_panel.name = "PausedGamesDrawer"
	drawer_panel.visible = false
	drawer_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	drawer_panel.mouse_filter = MOUSE_FILTER_PASS
	add_child(drawer_panel)

	_rows_list = VBoxContainer.new()
	_rows_list.name = "PausedGamesList"
	_rows_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows_list.mouse_filter = MOUSE_FILTER_PASS
	_rows_list.add_theme_constant_override("separation", 4)
	drawer_panel.add_child(_rows_list)


func set_entries(items: Array[Dictionary]) -> void:
	for child in _rows_list.get_children():
		_rows_list.remove_child(child)
		child.queue_free()
	_rows.clear()
	_dividers.clear()

	if items.is_empty():
		visible = false
		is_expanded = false
		drawer_panel.visible = false
		toggle_button.set_pressed_no_signal(false)
		layout_changed.emit()
		return

	visible = true
	for i in items.size():
		if i > 0:
			var divider_wrap := MarginContainer.new()
			divider_wrap.mouse_filter = MOUSE_FILTER_IGNORE
			divider_wrap.add_theme_constant_override("margin_left", 8)
			divider_wrap.add_theme_constant_override("margin_right", 8)
			var line := ColorRect.new()
			line.custom_minimum_size.y = 1
			line.mouse_filter = MOUSE_FILTER_IGNORE
			divider_wrap.add_child(line)
			_rows_list.add_child(divider_wrap)
			_dividers.append(line)
		var item := items[i]
		var row_info := _create_row(item["entry"] as GameEntry, item["data"] as Dictionary)
		_rows_list.add_child(row_info["row"])
		_rows.append(row_info)

	if is_expanded:
		_ensure_row_previews()
	_update_toggle_copy()
	apply_theme()
	layout_changed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if is_expanded and is_visible_in_tree() and event.is_action_pressed("ui_cancel", false, true):
		get_viewport().set_input_as_handled()
		set_expanded(false)
		toggle_button.grab_focus()


func set_expanded(expanded: bool, animate: bool = true) -> void:
	if _rows.is_empty():
		expanded = false
	if is_expanded == expanded and drawer_panel.visible == expanded:
		return
	is_expanded = expanded
	if is_expanded:
		_ensure_row_previews()
	toggle_button.set_pressed_no_signal(is_expanded)
	_toggle_chevron.expanded = is_expanded
	_toggle_chevron.queue_redraw()
	_update_toggle_copy()

	if _expand_tween and _expand_tween.is_valid():
		_expand_tween.kill()
		_expand_tween = null

	drawer_panel.visible = is_expanded
	if is_expanded and animate and is_inside_tree():
		drawer_panel.modulate.a = 0.0
		_expand_tween = create_tween()
		_expand_tween.tween_property(drawer_panel, "modulate:a", 1.0, 0.16) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		drawer_panel.modulate.a = 1.0

	_style_toggle()
	layout_changed.emit()


func row_count() -> int:
	return _rows.size()


func get_row(game_id: String) -> Dictionary:
	for row_info in _rows:
		if (row_info["entry"] as GameEntry).id == game_id:
			return row_info
	return {}


func apply_theme() -> void:
	var ink := MenuStyle.ink()
	var muted := MenuStyle.muted()
	var bg := Color("080d1d") if MenuStyle.neon() else AppTheme.get_color("background")

	_style_toggle()

	var drawer_box := MenuStyle.panel(Color(ink, 0.045), 18, Color(ink, 0.16))
	drawer_box.content_margin_left = 8
	drawer_box.content_margin_right = 8
	drawer_box.content_margin_top = 6
	drawer_box.content_margin_bottom = 6
	drawer_panel.add_theme_stylebox_override("panel", drawer_box)

	var dot_colors: Array[Color] = []
	for i in mini(3, _rows.size()):
		var entry := _rows[i]["entry"] as GameEntry
		dot_colors.append(_readable_accent(entry, bg))
	_toggle_dots.colors = dot_colors
	_toggle_dots.ring_color = Color(ink, 0.35)
	_toggle_dots.custom_minimum_size = Vector2(maxf(12.0, dot_colors.size() * 11.0 + 2.0), 16.0)
	_toggle_dots.queue_redraw()

	var drawer_surface := bg.blend(Color(ink, 0.045))
	var row_title_color := ink if ThemePalette.contrast_ratio(ink, drawer_surface) >= 4.5 else MenuStyle.on_accent(drawer_surface)
	var row_details_color := muted if ThemePalette.contrast_ratio(muted, drawer_surface) >= 4.5 else row_title_color

	for line in _dividers:
		line.color = Color(ink, 0.12)

	var chip_fill := MenuStyle.accent().clamp()
	var chip_ink := MenuStyle.on_accent(chip_fill)
	for row_info in _rows:
		var resume_btn := row_info["resume_button"] as Button
		var quit_btn := row_info["quit_button"] as Button
		var title_lbl := row_info["title_label"] as Label
		var details_lbl := row_info["details_label"] as Label
		var chip := row_info["chip"] as PanelContainer
		var chip_icon := row_info["chip_icon"] as TextureRect
		var chip_lbl := row_info["chip_label"] as Label
		var quit_glyph := row_info["quit_glyph"] as _CloseGlyph

		MenuStyle.button(resume_btn, row_title_color, Color.TRANSPARENT, Color.TRANSPARENT, 12)
		title_lbl.add_theme_color_override("font_color", row_title_color)
		details_lbl.add_theme_color_override("font_color", row_details_color)

		var chip_box := MenuStyle.panel(chip_fill, 15)
		chip_box.content_margin_left = 10
		chip_box.content_margin_right = 11
		chip_box.content_margin_top = 6
		chip_box.content_margin_bottom = 6
		chip.add_theme_stylebox_override("panel", chip_box)
		chip_icon.modulate = chip_ink
		chip_lbl.add_theme_color_override("font_color", chip_ink)

		var quit_fill := Color(ink, 0.05)
		var quit_surface := bg.blend(quit_fill)
		var quit_color := muted if ThemePalette.contrast_ratio(muted, quit_surface) >= 3.5 else MenuStyle.on_accent(quit_surface)
		MenuStyle.button(quit_btn, quit_color, quit_fill, Color(ink, 0.15), 12)
		var warn := MenuStyle.warning()
		for state in ["hover", "pressed", "hover_pressed"]:
			var box := quit_btn.get_theme_stylebox(state) as StyleBoxFlat
			box.border_color = Color(warn, 0.65)
			box.bg_color = Color(warn, 0.16 if state != "hover" else 0.10)
		quit_glyph.color = quit_color
		quit_glyph.queue_redraw()


func _style_toggle() -> void:
	var ink := MenuStyle.ink()
	var muted := MenuStyle.muted()
	var accent := MenuStyle.accent()
	var bg := Color("080d1d") if MenuStyle.neon() else AppTheme.get_color("background")

	var fill := Color(accent, 0.11) if is_expanded else Color(ink, 0.06)
	var border := Color(accent, 0.42) if is_expanded else Color(ink, 0.20)
	var surface := bg.blend(fill)
	var label_color := ink if ThemePalette.contrast_ratio(ink, surface) >= 4.5 else MenuStyle.on_accent(surface)
	var chevron_color := accent if is_expanded else muted
	if ThemePalette.contrast_ratio(chevron_color, surface) < 3.0:
		chevron_color = label_color

	MenuStyle.button(toggle_button, label_color, fill, border, 14)
	toggle_button.add_theme_stylebox_override("pressed", toggle_button.get_theme_stylebox("normal"))
	toggle_button.add_theme_stylebox_override("hover_pressed", toggle_button.get_theme_stylebox("hover"))
	_toggle_label.add_theme_color_override("font_color", label_color)
	_toggle_chevron.color = chevron_color
	_toggle_chevron.queue_redraw()


func _readable_accent(entry: GameEntry, bg: Color) -> Color:
	var color := MenuStyle.game_accent(entry).clamp()
	if ThemePalette.contrast_ratio(color, bg) < 3.0:
		return MenuStyle.ink()
	return color


func _update_toggle_copy() -> void:
	var count := _rows.size()
	_toggle_label.text = "+%d more paused" % count
	var noun := "game" if count == 1 else "games"
	toggle_button.accessibility_name = ("%s %d more paused %s" % [
		"Hide" if is_expanded else "Show", count, noun
	])


func _create_row(entry: GameEntry, data: Dictionary) -> Dictionary:
	var row := HBoxContainer.new()
	row.name = "PausedRow_" + entry.id
	row.size_flags_horizontal = SIZE_EXPAND_FILL
	row.mouse_filter = MOUSE_FILTER_PASS
	row.add_theme_constant_override("separation", 6)

	var resume_btn := Button.new()
	resume_btn.name = "Resume_" + entry.id
	resume_btn.custom_minimum_size = Vector2(0, 68)
	resume_btn.size_flags_horizontal = SIZE_EXPAND_FILL
	resume_btn.mouse_filter = MOUSE_FILTER_PASS
	resume_btn.pressed.connect(func() -> void:
		resume_requested.emit(entry, data)
	)
	row.add_child(resume_btn)

	var content := HBoxContainer.new()
	content.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	content.offset_left = 6
	content.offset_right = -6
	content.offset_top = 8
	content.offset_bottom = -8
	content.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	content.add_theme_constant_override("separation", 10)
	resume_btn.add_child(content)

	var preview_slot := Control.new()
	preview_slot.name = "PreviewSlot"
	preview_slot.custom_minimum_size = Vector2(48, 48)
	preview_slot.size_flags_vertical = SIZE_SHRINK_CENTER
	preview_slot.mouse_filter = MOUSE_FILTER_IGNORE
	content.add_child(preview_slot)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = SIZE_EXPAND_FILL
	info.size_flags_vertical = SIZE_SHRINK_CENTER
	info.add_theme_constant_override("separation", 2)
	content.add_child(info)

	var title_lbl := Label.new()
	title_lbl.name = "Title"
	title_lbl.text = entry.title
	title_lbl.clip_text = true
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_lbl.add_theme_font_override("font", MenuStyle.bold())
	title_lbl.add_theme_font_size_override("font_size", 15)
	info.add_child(title_lbl)

	var details_lbl := Label.new()
	details_lbl.name = "Details"
	details_lbl.clip_text = true
	details_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	details_lbl.add_theme_font_size_override("font_size", 12)
	info.add_child(details_lbl)

	var chip := PanelContainer.new()
	chip.name = "ResumeChip"
	chip.size_flags_vertical = SIZE_SHRINK_CENTER
	chip.mouse_filter = MOUSE_FILTER_IGNORE
	content.add_child(chip)

	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 5)
	chip_row.mouse_filter = MOUSE_FILTER_IGNORE
	chip.add_child(chip_row)

	var chip_icon := TextureRect.new()
	chip_icon.texture = PLAY_ICON
	chip_icon.custom_minimum_size = Vector2(13, 13)
	chip_icon.size_flags_vertical = SIZE_SHRINK_CENTER
	chip_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	chip_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	chip_icon.mouse_filter = MOUSE_FILTER_IGNORE
	chip_row.add_child(chip_icon)

	var chip_lbl := Label.new()
	chip_lbl.text = "Resume"
	chip_lbl.add_theme_font_override("font", MenuStyle.bold())
	chip_lbl.add_theme_font_size_override("font_size", 12)
	chip_lbl.mouse_filter = MOUSE_FILTER_IGNORE
	chip_row.add_child(chip_lbl)

	var quit_btn := Button.new()
	quit_btn.name = "Quit_" + entry.id
	quit_btn.custom_minimum_size = Vector2(44, 44)
	quit_btn.size_flags_vertical = SIZE_SHRINK_CENTER
	quit_btn.mouse_filter = MOUSE_FILTER_PASS
	quit_btn.accessibility_name = "Quit " + entry.title
	quit_btn.tooltip_text = "Quit " + entry.title
	quit_btn.pressed.connect(func() -> void:
		quit_requested.emit(entry, data)
	)
	row.add_child(quit_btn)

	var quit_glyph := _CloseGlyph.new()
	quit_glyph.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	quit_btn.add_child(quit_glyph)

	var row_info := {
		"row": row,
		"entry": entry,
		"data": data,
		"resume_button": resume_btn,
		"quit_button": quit_btn,
		"preview_slot": preview_slot,
		"preview": null,
		"preview_built": false,
		"title_label": title_lbl,
		"details_label": details_lbl,
		"chip": chip,
		"chip_icon": chip_icon,
		"chip_label": chip_lbl,
		"quit_glyph": quit_glyph,
	}
	_update_row_details(row_info)
	return row_info


func _ensure_row_previews() -> void:
	for row_info in _rows:
		if bool(row_info.get("preview_built", false)):
			continue
		row_info["preview_built"] = true
		var preview_slot := row_info["preview_slot"] as Control
		var entry := row_info["entry"] as GameEntry
		var data := row_info["data"] as Dictionary
		var preview := GameCard.add_preview(preview_slot, entry, data)
		if preview:
			preview.scale = Vector2.ONE * (48.0 / GameCard.PREVIEW_SIZE)
			row_info["preview"] = preview
		else:
			preview_slot.add_child(MenuStyle.game_cover(entry, 48))


func _refresh_all_details() -> void:
	for row_info in _rows:
		_update_row_details(row_info)


func _update_row_details(row_info: Dictionary) -> void:
	var entry := row_info["entry"] as GameEntry
	var data := row_info["data"] as Dictionary
	var details := GameCard.save_details(data, entry.menu_config)
	(row_info["details_label"] as Label).text = details
	(row_info["resume_button"] as Button).accessibility_name = (
		"Resume %s, %s" % [entry.title, details] if not details.is_empty() else "Resume " + entry.title
	)


class _Chevron extends Control:
	var expanded: bool = false
	var color: Color = Color.WHITE

	func _init() -> void:
		custom_minimum_size = Vector2(18, 18)
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE
		focus_mode = FOCUS_NONE

	func _draw() -> void:
		var c := size * 0.5
		var dy := -2.5 if expanded else 2.5
		draw_polyline([
			Vector2(c.x - 5.0, c.y - dy),
			Vector2(c.x, c.y + dy),
			Vector2(c.x + 5.0, c.y - dy),
		], color, 2.0, true)


class _CloseGlyph extends Control:
	var color: Color = Color.WHITE

	func _init() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		focus_mode = FOCUS_NONE

	func _draw() -> void:
		var c := size * 0.5
		var r := 5.5
		draw_line(c + Vector2(-r, -r), c + Vector2(r, r), color, 1.9, true)
		draw_line(c + Vector2(r, -r), c + Vector2(-r, r), color, 1.9, true)


class _DotCluster extends Control:
	var colors: Array[Color] = []
	var ring_color: Color = Color(1, 1, 1, 0.35)

	func _init() -> void:
		custom_minimum_size = Vector2(24, 16)
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE
		focus_mode = FOCUS_NONE

	func _draw() -> void:
		var y := size.y * 0.5
		var radius := 3.4
		for i in colors.size():
			var center := Vector2(radius + 1.5 + i * 11.0, y)
			draw_circle(center, radius, colors[i], true, -1.0, true)
			draw_arc(center, radius, 0.0, TAU, 16, ring_color, 1.0, true)
