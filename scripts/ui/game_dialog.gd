class_name GameDialog
extends AcceptDialog

## Keep the native modal's focus and keyboard handling, with the same artwork,
## scroll behavior and action styles as the game menus.
const MenuScroll := preload("res://scripts/menu/menu_scroll.gd")
const Medal := preload("res://scripts/achievements/achievement_medal.gd")
const INSET := 18
const PRIMARY_HEIGHT := 48
const BUTTON_GAP := 12

var height_limit := 660
var _layout := VBoxContainer.new()
var _scroll := MenuScroll.new()
var _content := VBoxContainer.new()
var _actions := HBoxContainer.new()
var _message: Label
var _accent: Color


func setup(host: Node, game_id: String, heading: String, primary: String, caption := "") -> void:
	var entry := GameRegistry.get_entry(game_id)
	_accent = MenuStyle.game_accent(entry)
	title = heading
	borderless = true
	transparent_bg = not AppTheme.uses_glow()
	dialog_autowrap = true
	ok_button_text = primary
	var panel := MenuStyle.panel(MenuStyle.background(), 20, Color(_accent, 0.4))
	panel.set_content_margin_all(INSET)
	add_theme_stylebox_override("panel", panel)
	add_theme_constant_override("buttons_separation", BUTTON_GAP)
	add_theme_constant_override("buttons_min_height", PRIMARY_HEIGHT)
	MenuStyle.attach_modal(host, self)

	_layout.modulate = MenuStyle.content_tint()
	_layout.add_theme_constant_override("separation", 14)
	add_child(_layout)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	_layout.add_child(header)
	if entry and entry.cover:
		header.add_child(MenuStyle.game_cover(entry, 64))
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	titles.add_theme_constant_override("separation", 2)
	header.add_child(titles)
	var tag := caption if not caption.is_empty() else (entry.title if entry else "")
	if not tag.is_empty():
		_label(titles, tag.to_upper(), 12, _accent, true)
	_label(titles, heading, 22, MenuStyle.ink(), true)

	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_layout.add_child(_scroll)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_right", 6)
	_scroll.add_child(inset)
	_content.add_theme_constant_override("separation", 12)
	inset.add_child(_content)
	_actions.add_theme_constant_override("separation", 10)
	_actions.hide()
	_layout.add_child(_actions)
	MenuStyle.primary(get_ok_button(), _accent)
	get_ok_button().modulate = MenuStyle.content_tint()


func add_section(heading: String, body: String) -> void:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 6)
	_content.add_child(section)
	if not heading.is_empty():
		_label(section, heading, 17, _accent, true)
	for paragraph in body.split("\n\n", false):
		_label(section, paragraph, 15, MenuStyle.ink())


func set_result(text: String) -> void:
	dialog_text = text
	get_label().hide()
	if not _message:
		_message = _label(_content, text, 17, MenuStyle.ink())
		_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		_message.text = text


func add_rewards(new_best: bool, awards: Array[Dictionary]) -> void:
	if new_best:
		var badge := _label(_content, "New best", 15, MenuStyle.on_accent(_accent), true)
		badge.name = "NewBest"
		badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		badge.autowrap_mode = TextServer.AUTOWRAP_OFF
		var pill := MenuStyle.panel(_accent, 14)
		pill.set_content_margin_all(5)
		pill.content_margin_left = 16
		pill.content_margin_right = 16
		badge.add_theme_stylebox_override("normal", pill)
	if awards.is_empty():
		return
	_label(_content, "ACHIEVEMENTS UNLOCKED" if awards.size() > 1 else "ACHIEVEMENT UNLOCKED", 12, _accent, true)
	for award in awards:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_content.add_child(row)
		var medal := Medal.new({"tier": award.tier, "unlocked": true, "is_visible": true})
		row.add_child(medal)
		var copy := VBoxContainer.new()
		copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(copy)
		_label(copy, award.title, 16, MenuStyle.ink(), true)
		_label(copy, "%s / %s" % [award.category, award.tier], 13, MenuStyle.muted())
		medal.celebrate()


func add_custom_content(control: Control, at_top := false) -> void:
	_content.add_child(control)
	if at_top:
		_content.move_child(control, 0)


func add_action(text: String, action: StringName) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 44
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MenuStyle.button(button, MenuStyle.ink(), Color(_accent, 0.08), Color(_accent, 0.28))
	button.pressed.connect(func() -> void: custom_action.emit(action))
	_actions.add_child(button)
	_actions.show()


func present() -> void:
	if not is_inside_tree():
		return
	get_parent().get_viewport().size_changed.connect(_fit)
	_content.minimum_size_changed.connect(_fit)
	popup_centered(_target_size())
	_fit.call_deferred()


func _target_size() -> Vector2i:
	var insets := SafeAreaManager.get_insets()
	var margin := Vector2i(maxi(insets.left, insets.right), maxi(insets.top, insets.bottom))
	var available := Vector2i(get_parent().get_viewport().get_visible_rect().size) - 2 * margin
	var width := mini(420 if _message else 480, available.x)
	# AcceptDialog resets its button minimums from the theme on every layout.
	var gap := get_theme_constant("separation", "HBoxContainer")
	var button_width := width - 2 * (INSET + gap)
	if get_theme_constant("buttons_min_width") != button_width:
		add_theme_constant_override("buttons_min_width", button_width)
	var height := ceili(_layout.get_combined_minimum_size().y + _content.get_combined_minimum_size().y)
	height += 2 * INSET + BUTTON_GAP + PRIMARY_HEIGHT
	return Vector2i(width, mini(height, mini(height_limit, available.y)))


func _fit() -> void:
	if not visible or not is_inside_tree():
		return
	size = _target_size()
	move_to_center()


func _label(parent: Control, text: String, font_size: int, color: Color, bold := false) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if bold:
		label.add_theme_font_override("font", MenuStyle.bold())
	parent.add_child(label)
	return label
