extends GameDialog

signal saved

const SettingsPage := preload("res://scripts/menu/settings_page.gd")


class GameRow extends HBoxContainer:
	var entry: GameEntry
	var up := Button.new()
	var down := Button.new()
	var show_on_hub := CheckButton.new()


var _list := VBoxContainer.new()
var _rows: Dictionary[String, GameRow] = {}


func open(host: Node) -> void:
	setup(host, "", "Game order", "Save changes")
	height_limit = 780
	dialog_hide_on_ok = false
	add_section("", "Switch games off to hide them without losing progress. Tap a name to move it to the top, or use the arrows.")
	_list.theme = Theme.new()
	SettingsPage.style_switches(_list.theme)
	_list.add_theme_constant_override("separation", 6)
	_content.add_child(_list)
	var hidden := GameRegistry.hidden_hub_games()
	for id in GameRegistry.hub_order():
		_add_game(GameRegistry.get_entry(id), id not in hidden)
	_update_arrows()
	add_action("Reset", "reset")
	add_action("Cancel", "cancel")
	custom_action.connect(_on_action)
	confirmed.connect(_save)
	present()


func _add_game(entry: GameEntry, shown: bool) -> void:
	var row := GameRow.new()
	row.entry = entry
	row.add_theme_constant_override("separation", 4)
	_rows[entry.id] = row
	_list.add_child(row)
	var first := Button.new()
	first.text = entry.title
	first.accessibility_name = "Move %s to top" % entry.title
	first.tooltip_text = first.accessibility_name
	first.alignment = HORIZONTAL_ALIGNMENT_LEFT
	first.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	first.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	first.resized.connect(func() -> void:
		first.icon = entry.cover if first.size.x >= 160 else null
		first.add_theme_font_size_override("font_size", 13 if first.size.x < 112 else 15)
	)
	first.expand_icon = true
	first.add_theme_constant_override("icon_max_width", 36)
	first.add_theme_constant_override("h_separation", 8)
	MenuStyle.button(first, MenuStyle.ink(), Color(MenuStyle.ink(), 0.06))
	MenuStyle.pad_button(first, 4, 4)
	for state in ["normal", "hover", "pressed", "focus"]:
		first.add_theme_color_override("icon_%s_color" % state, Color.WHITE)
	first.pressed.connect(func() -> void: _move(row, 0))
	row.add_child(first)
	_add_arrow(row, row.up, -1)
	_add_arrow(row, row.down, 1)
	var toggle := row.show_on_hub
	toggle.accessibility_name = "Show %s on Hub" % entry.title
	toggle.tooltip_text = toggle.accessibility_name
	toggle.custom_minimum_size = Vector2(44, 44)
	toggle.button_pressed = shown
	MenuStyle.button(toggle, MenuStyle.ink())
	toggle.add_theme_stylebox_override("pressed", toggle.get_theme_stylebox("normal"))
	toggle.add_theme_stylebox_override("hover_pressed", toggle.get_theme_stylebox("hover"))
	row.add_child(toggle)


func _add_arrow(row: GameRow, button: Button, direction: int) -> void:
	button.accessibility_name = "Move %s %s" % [row.entry.title, "up" if direction < 0 else "down"]
	MenuStyle.circle(button)
	button.draw.connect(func() -> void:
		var center := button.size * 0.5
		var color := Color(MenuStyle.ink(), 0.25) if button.disabled else MenuStyle.accent()
		button.draw_polyline([center + Vector2(-6, -3 * direction), center + Vector2(0, 3 * direction),
				center + Vector2(6, -3 * direction)], color, 2.0, true)
	)
	button.pressed.connect(func() -> void: _move(row, row.get_index() + direction))
	row.add_child(button)


func _move(row: GameRow, index: int) -> void:
	if index == row.get_index():
		return
	_list.move_child(row, index)
	_update_arrows()
	await _list.sort_children
	if index == 0:
		_scroll.scroll_vertical = 0
	else:
		_scroll.ensure_control_visible(row)


func _update_arrows() -> void:
	for row: GameRow in _list.get_children():
		row.up.disabled = row.get_index() == 0
		row.down.disabled = row.get_index() == _list.get_child_count() - 1


func _on_action(action: StringName) -> void:
	if action == &"cancel":
		queue_free()
	elif action == &"reset":
		var order := GameRegistry.default_hub_order()
		for i in order.size():
			_list.move_child(_rows[order[i]], i)
			_rows[order[i]].show_on_hub.button_pressed = true
		_update_arrows()
		_scroll.scroll_vertical = 0


func _save() -> void:
	var order: Array[String] = []
	var hidden: Array[String] = []
	for row: GameRow in _list.get_children():
		order.append(row.entry.id)
		if not row.show_on_hub.button_pressed:
			hidden.append(row.entry.id)
	if GameRegistry.save_hub_order(order, hidden) == OK:
		saved.emit()
		queue_free()
	else:
		set_result("Could not save your game order and visibility. Try again.")
		_content.move_child(_message, 0)
		_scroll.scroll_vertical = 0
