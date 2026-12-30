extends PanelContainer

signal dismissed

const Medal := preload("res://scripts/achievements/achievement_medal.gd")

var _definition: Dictionary
var _medal: Medal
var _eyebrow: Label
var _title: Label
var _subtitle: Label
var _close: Button


func _init(definition: Dictionary) -> void:
	_definition = definition
	name = "AchievementToast"
	mouse_filter = MOUSE_FILTER_STOP
	accessibility_live = DisplayServer.LIVE_POLITE
	accessibility_name = "Achievement unlocked: %s, %s, %s" % [
		definition.title, definition.tier, definition.get("category", "General")]
	size_flags_horizontal = SIZE_SHRINK_CENTER


func _ready() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(row)
	_medal = Medal.new({"tier": _definition.tier, "unlocked": true, "is_visible": true})
	_medal.custom_minimum_size = Vector2(59, 67)
	row.add_child(_medal)
	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = SIZE_EXPAND_FILL
	copy.size_flags_vertical = SIZE_SHRINK_CENTER
	copy.mouse_filter = MOUSE_FILTER_IGNORE
	copy.add_theme_constant_override("separation", 3)
	row.add_child(copy)
	_eyebrow = _label("ACHIEVEMENT UNLOCKED", 11)
	_eyebrow.add_theme_font_override("font", MenuStyle.bold())
	copy.add_child(_eyebrow)
	_title = _label(_definition.title, 18)
	_title.name = "AchievementTitle"
	_title.add_theme_font_override("font", MenuStyle.bold())
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_child(_title)
	_subtitle = _label("%s / %s" % [_definition.get("category", "General"), _definition.tier], 12)
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_child(_subtitle)
	_close = Button.new()
	_close.name = "DismissButton"
	_close.text = "×"
	_close.accessibility_name = "Dismiss achievement notification"
	_close.tooltip_text = "Dismiss notification"
	_close.custom_minimum_size = Vector2(44, 44)
	_close.size_flags_vertical = SIZE_SHRINK_CENTER
	_close.pressed.connect(func() -> void: dismissed.emit())
	row.add_child(_close)
	get_window().window_input.connect(_on_window_input)
	AppTheme.bind_theme_changed(self, _apply_theme)
	_medal.celebrate()


func _apply_theme() -> void:
	var metal: Color = Medal.METAL[_definition.tier]
	var base := MenuStyle.background().lerp(MenuStyle.ink(), 0.06)
	var panel := MenuStyle.panel(base, 22, Color(MenuStyle.ink(), 0.24))
	panel.set_content_margin_all(12)
	panel.border_color = metal.lerp(MenuStyle.ink(), 0.4)
	panel.shadow_color = Color(0, 0, 0, 0.24)
	panel.shadow_size = 14
	panel.shadow_offset = Vector2(0, 5)
	add_theme_stylebox_override("panel", panel)
	var opacity := modulate.a
	modulate = MenuStyle.content_tint()
	modulate.a = opacity
	_eyebrow.add_theme_color_override("font_color", MenuStyle.ink())
	_title.add_theme_color_override("font_color", MenuStyle.ink())
	_subtitle.add_theme_color_override("font_color", MenuStyle.ink().lerp(MenuStyle.muted(), 0.4))
	MenuStyle.button(_close, MenuStyle.ink(), Color(MenuStyle.ink(), 0.06), Color.TRANSPARENT, 14)


func _is_dismiss_press(event: InputEvent) -> bool:
	return (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed) \
			or (event is InputEventScreenTouch and event.pressed and not event.canceled)


func _gui_input(event: InputEvent) -> void:
	if _is_dismiss_press(event):
		accept_event()
		dismissed.emit()


func _on_window_input(event: InputEvent) -> void:
	# An exclusive win dialog blocks GUI input even on the visible toast outside it.
	if not _is_dismiss_press(event) or not is_visible_in_tree():
		return
	var window := get_window()
	if window.get_last_exclusive_window() == window:
		return
	var point: Vector2 = window.get_final_transform().affine_inverse() * event.position
	if not get_global_rect().has_point(point):
		return
	for popup in window.get_embedded_subwindows():
		if Rect2(popup.position, popup.size).has_point(point):
			return
	dismissed.emit()


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	return label
