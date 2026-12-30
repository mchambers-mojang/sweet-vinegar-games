class_name PuzzleCodeDialog
extends GameDialog

const COPY_ICON := preload("res://assets/icons/copy.svg")
const GameCard := preload("res://scripts/menu/game_card.gd")

var _field := LineEdit.new()
var _feedback := Label.new()
var _preview := HBoxContainer.new()
var _suggestion := VBoxContainer.new()
var _origin: String


static func open(host: Control, origin: String, current: PuzzleCode = null, example: PuzzleCode = null) -> void:
	var dialog := PuzzleCodeDialog.new()
	dialog._origin = origin
	dialog.setup(host, "", "Enter puzzle code", "Play this puzzle")
	_limit_button_glow(dialog)
	if not current and not example:
		example = PuzzleCode.parse("PIPES-4C-1403")
	dialog._build(current, example.text() if example else "")
	dialog.present()
	if not current:
		dialog._field.grab_focus()


func _build(current: PuzzleCode, example: String) -> void:
	add_section("", "The code selects the game, size and mode. Practice is unranked and won't replace your saved game.")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_field.name = "PuzzleCodeInput"
	_field.accessibility_name = "Puzzle code"
	_field.placeholder_text = "Puzzle code"
	_field.max_length = 64
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.custom_minimum_size.y = 46
	_field.add_theme_color_override("font_color", MenuStyle.ink())
	_field.add_theme_color_override("font_placeholder_color", MenuStyle.muted())
	_field.add_theme_color_override("caret_color", MenuStyle.ink())
	for state in ["normal", "focus"]:
		var border := MenuStyle.accent() if state == "focus" else Color(MenuStyle.ink(), 0.4)
		var box := MenuStyle.panel(MenuStyle.background(), 12, border)
		box.content_margin_left = 10
		box.content_margin_right = 10
		_field.add_theme_stylebox_override(state, box)
	_field.text_changed.connect(_update_preview)
	_field.text_submitted.connect(func(_text: String) -> void: _play())
	row.add_child(_field)
	var paste := Button.new()
	paste.text = "Paste"
	MenuStyle.button(paste, MenuStyle.accent(), Color(MenuStyle.accent(), 0.09))
	MenuStyle.pad_button(paste, 14)
	paste.pressed.connect(_paste)
	row.add_child(paste)
	add_custom_content(row)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.add_theme_color_override("font_color", MenuStyle.warning())
	add_custom_content(_feedback)
	_preview.add_theme_constant_override("separation", 14)
	add_custom_content(_preview)
	if current:
		_suggestion.add_child(MenuStyle.section("Current game · " + current.entry.title))
		_suggestion.add_child(_copy_button(current))
	elif not example.is_empty():
		var sample := Button.new()
		sample.text = "Try " + example
		sample.custom_minimum_size.y = 44
		MenuStyle.button(sample, MenuStyle.accent())
		sample.pressed.connect(_fill.bind(example))
		_suggestion.add_child(sample)
	add_custom_content(_suggestion)
	add_action("Cancel", &"cancel")
	custom_action.connect(func(_action: StringName) -> void: queue_free())
	dialog_hide_on_ok = false
	confirmed.connect(_play)
	_update_preview("")


func _paste() -> void:
	var pasted := DisplayServer.clipboard_get().strip_edges()
	if pasted.is_empty():
		_feedback.text = "No puzzle code on the clipboard."
		_feedback.show()
		return
	_fill(pasted)


func _fill(value: String) -> void:
	_field.text = value
	_field.caret_column = _field.text.length()
	_update_preview(_field.text)


func _update_preview(input: String) -> void:
	var code := PuzzleCode.parse(input)
	get_ok_button().disabled = code == null
	var empty := input.strip_edges().is_empty()
	_suggestion.visible = empty and _suggestion.get_child_count() > 0
	_feedback.visible = not empty and not code
	_feedback.text = "Enter a valid code for a game shown on the Hub."
	_preview.visible = code != null
	for child in _preview.get_children():
		_preview.remove_child(child)
		child.queue_free()
	if not code:
		return
	if code.entry.id == "pipes":
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(72, 72)
		_preview.add_child(holder)
		var puzzle := PipesGenerator.generate(code.option, code.seed_value, Callable(), code.rules)
		var board := GameCard.add_preview(holder, code.entry, PipesLogic.new(puzzle).board_state())
		board.scale = Vector2.ONE * (72.0 / GameCard.PREVIEW_SIZE)
	else:
		_preview.add_child(MenuStyle.game_cover(code.entry, 72))
	var label := Label.new()
	label.text = code.entry.title + "\n" + code.description()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_color_override("font_color", MenuStyle.ink())
	_preview.add_child(label)


func _play() -> void:
	var code := PuzzleCode.parse(_field.text)
	if not code or SceneTransition.is_transitioning or is_queued_for_deletion():
		return
	queue_free()
	code.play(_origin)


static func details_button(host: Control, code: PuzzleCode) -> Button:
	var button := Button.new()
	button.name = "PuzzleCodeButton"
	button.text = "#"
	button.add_theme_font_size_override("font_size", 22)
	button.accessibility_name = "Show puzzle code " + code.text()
	button.tooltip_text = "Show puzzle code"
	AppTheme.bind_theme_changed(button, func() -> void: MenuStyle.circle(button))
	button.pressed.connect(func() -> void:
		var dialog := GameDialog.new()
		dialog.setup(host, code.entry.id, "Starting puzzle", "Done")
		dialog.add_section("", "Tap the code to copy it. Paste it under # on the Hub to play from the start.")
		add_copy_action(dialog, code)
		dialog.confirmed.connect(dialog.queue_free)
		dialog.present()
	)
	return button


static func _copy_button(code: PuzzleCode) -> Button:
	var button := Button.new()
	button.name = "CopyPuzzleCode"
	button.icon = COPY_ICON
	button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 19)
	button.custom_minimum_size.y = 50
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.add_theme_font_size_override("font_size", 14)
	var value := code.text()
	button.text = "Puzzle code   " + value
	button.accessibility_name = "Copy puzzle code " + value
	button.tooltip_text = "Copy puzzle code"
	AppTheme.bind_theme_changed(button, func() -> void:
		MenuStyle.button(button, MenuStyle.ink(), MenuStyle.background(), Color(MenuStyle.accent(), 0.55))
		MenuStyle.pad_button(button, 10)
	)
	button.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(value)
		button.text = "Copied!   " + value
	)
	return button


static func add_copy_action(dialog: GameDialog, code: PuzzleCode) -> void:
	if code:
		_limit_button_glow(dialog)
		dialog.add_custom_content(_copy_button(code))


static func _limit_button_glow(dialog: GameDialog) -> void:
	if AppTheme.palette.is_custom() and AppTheme.uses_glow():
		dialog.get_ok_button().self_modulate = Color(0.8, 0.8, 0.8)


static func show_paused_code(paused: Label, code: PuzzleCode, restart_action: Callable, from_replay := false) -> void:
	var previous := paused.get_node_or_null("PuzzleActions")
	if previous:
		# Re-entering the tree after Settings also changes the pause label's visibility.
		if previous.get_meta("code") == code.text():
			var copy := previous.get_node("CopyPuzzleCode") as Button
			copy.text = "Puzzle code   " + code.text()
			return
		paused.remove_child(previous)
		previous.queue_free()
	var actions := VBoxContainer.new()
	actions.name = "PuzzleActions"
	actions.set_meta("code", code.text())
	paused.add_child(actions)
	actions.anchor_left = 0.05
	actions.anchor_right = 0.95
	actions.anchor_top = 0.5
	actions.anchor_bottom = 0.5
	actions.offset_top = 22
	actions.add_theme_constant_override("separation", 10)
	actions.add_child(_copy_button(code))
	if restart_action.is_valid():
		var restart := Button.new()
		restart.text = "Retry from here" if from_replay else "Restart puzzle"
		restart.custom_minimum_size.y = 44
		actions.add_child(restart)
		AppTheme.bind_theme_changed(restart, func() -> void:
			MenuStyle.button(restart, MenuStyle.accent(), MenuStyle.background(), Color(MenuStyle.accent(), 0.3))
		)
		restart.pressed.connect(func() -> void:
			var confirm := ConfirmationDialog.new()
			confirm.title = "Retry from the replay position?" if from_replay else "Restart puzzle?"
			confirm.dialog_text = confirm.title + " Your practice moves will be lost."
			confirm.ok_button_text = "Restart"
			MenuStyle.destructive_confirmation(paused, confirm, restart_action)
		)
	AppTheme.bind_theme_changed(actions, func() -> void: actions.modulate = MenuStyle.content_tint())


static func mark_practice(host: Control, from_replay := false) -> void:
	var back := host.get_node("%BackButton") as Button
	back.accessibility_name = "Back to replay" if from_replay else "Leave practice"
	back.tooltip_text = back.accessibility_name
	var header := host.get_node("%Header") as VBoxContainer
	var label := MenuStyle.section("Replay practice · Not saved" if from_replay else "Practice · Not saved")
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	header.add_child(label)
	header.move_child(label, 1)
	AppTheme.bind_theme_changed(label, func() -> void:
		label.add_theme_color_override("font_color", MenuStyle.ink())
		var box := MenuStyle.panel(MenuStyle.background(), 10, Color(MenuStyle.ink(), 0.20))
		box.content_margin_left = 10
		box.content_margin_right = 10
		box.content_margin_top = 2
		box.content_margin_bottom = 2
		label.add_theme_stylebox_override("normal", box)
	)


static func confirm_leave(host: Control, code: PuzzleCode, leave: Callable) -> void:
	var dialog := GameDialog.new()
	dialog.setup(host, code.entry.id, "Leave practice?", "Keep playing")
	dialog.set_result("Practice moves aren't saved. The puzzle code opens the starting board.")
	add_copy_action(dialog, code)
	dialog.add_action("Leave practice", &"leave")
	dialog.confirmed.connect(dialog.queue_free)
	dialog.custom_action.connect(func(_action: StringName) -> void:
		dialog.queue_free()
		leave.call()
	)
	dialog.present()
