extends GameMenu

## Sudoku main menu — config-driven via assets/menu/sudoku_menu.tres
##
## Board, chess rule and extras travel together in LaunchParams.rule_set.

const RULE_SET_STANDARD := SudokuVariants.STANDARD
const RULE_SET_ANTI_KNIGHT := SudokuVariants.ANTI_KNIGHT
const RULE_SET_ANTI_KING := SudokuVariants.ANTI_KING
const RULE_SET_KILLER := SudokuVariants.KILLER
const RULE_SET_MINI := SudokuVariants.MINI

const ANTI_KNIGHT_MODES := ["antiknight_easy", "antiknight_medium", "antiknight_hard", "antiknight_expert"]
const ANTI_KNIGHT_LABELS := ["Anti-Knight Easy", "Anti-Knight Medium", "Anti-Knight Hard", "Anti-Knight Expert"]
const ANTI_KING_MODES := ["antiking_easy", "antiking_medium", "antiking_hard", "antiking_expert"]
const ANTI_KING_LABELS := ["Anti-King Easy", "Anti-King Medium", "Anti-King Hard", "Anti-King Expert"]
const KILLER_MODES := ["killer_easy", "killer_medium", "killer_hard", "killer_expert"]
const KILLER_LABELS := ["Killer Easy", "Killer Medium", "Killer Hard", "Killer Expert"]
const MINI_MODES := ["mini"]
const MINI_LABELS := ["Mini 6×6"]

const BOARDS := [RULE_SET_STANDARD, RULE_SET_KILLER, RULE_SET_MINI]
const CHESS := [RULE_SET_STANDARD, RULE_SET_ANTI_KNIGHT, RULE_SET_ANTI_KING]
const CHECK := preload("res://assets/icons/rule_check.svg")

var _rule_set_index: int = RULE_SET_STANDARD
var _board_rules: HBoxContainer
var _chess_rules: HBoxContainer
var _extra_rules: HBoxContainer
var _board_group := ButtonGroup.new()
var _chess_group := ButtonGroup.new()
var _row_hints: Array[Label] = []


func _init() -> void:
	config = preload("res://assets/menu/sudoku_menu.tres")


func _get_help_topic() -> String:
	return SudokuVariants.help_topic(_rule_set_index)


func _show_help() -> void:
	SudokuHelp.show_for(self, _rule_set_index, true)


func _on_menu_ready() -> void:
	super._on_menu_ready()
	_board_rules = _add_rule_row("Board", BOARDS, _board_group)
	_chess_rules = _add_rule_row("Chess rule", CHESS, _chess_group)
	_extra_rules = _add_rule_row("Extra rules", SudokuVariants.EXTRAS)
	_update_rules()
	AppTheme.bind_theme_changed(self, _style_matrix)


func _add_rule_row(title: String, rules: Array, group: ButtonGroup = null) -> HBoxContainer:
	var section := VBoxContainer.new()
	%RuleMatrix.add_child(section)
	var header := HBoxContainer.new()
	section.add_child(header)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(label)
	var hint := Label.new()
	hint.text = "Choose one" if group else "Choose any"
	hint.add_theme_font_size_override("font_size", 13)
	header.add_child(hint)
	_row_hints.append(hint)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	section.add_child(row)
	for rule: int in rules:
		var button := Button.new()
		if rule == RULE_SET_STANDARD:
			button.text = "Standard" if group == _board_group else "None"
		else:
			button.text = SudokuHelp.content(rule).title
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = group != null and rule == RULE_SET_STANDARD
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 46
		button.add_theme_font_size_override("font_size", 14)
		button.toggled.connect(func(enabled: bool) -> void:
			if enabled or not group:
				_update_rules(rule if enabled else RULE_SET_STANDARD)
		)
		row.add_child(button)
	return row


func _style_matrix() -> void:
	var matrix_theme := Theme.new()
	var accent := AppTheme.get_color("text_secondary")
	var text := AppTheme.get_color("button_text")
	var background := AppTheme.get_color("background")
	var normal := StyleBoxFlat.new()
	normal.set_corner_radius_all(8)
	normal.set_content_margin_all(8)
	normal.bg_color = AppTheme.get_color("button_bg")
	normal.set_border_width_all(1)
	normal.border_color = normal.bg_color.lerp(text, 0.5)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = AppTheme.get_color("button_bg_hover")
	hover.border_color = text
	var selected := normal.duplicate() as StyleBoxFlat
	selected.bg_color = background.lerp(accent, 0.1)
	selected.set_border_width_all(2)
	selected.border_color = accent
	var inactive := normal.duplicate() as StyleBoxFlat
	inactive.bg_color = background
	inactive.border_color = AppTheme.get_color("grid_line_thin")
	var focus := hover.duplicate() as StyleBoxFlat
	focus.draw_center = false
	focus.set_expand_margin_all(3)
	matrix_theme.set_stylebox("normal", "Button", normal)
	matrix_theme.set_stylebox("hover", "Button", hover)
	matrix_theme.set_stylebox("pressed", "Button", selected)
	matrix_theme.set_stylebox("hover_pressed", "Button", selected)
	matrix_theme.set_stylebox("disabled", "Button", inactive)
	matrix_theme.set_stylebox("focus", "Button", focus)
	matrix_theme.set_color("font_focus_color", "Button", text)
	matrix_theme.set_color("font_hover_pressed_color", "Button", text)
	matrix_theme.set_color("font_disabled_color", "Button", background.lerp(text, 0.52))
	matrix_theme.set_color("icon_pressed_color", "Button", accent)
	matrix_theme.set_color("icon_hover_pressed_color", "Button", accent)
	%RuleMatrix.theme = matrix_theme
	for hint in _row_hints:
		hint.add_theme_color_override("font_color", background.lerp(text, 0.78))


func _build_launch_params(option_value: int) -> LaunchParams:
	var params := super._build_launch_params(option_value)
	params.rule_set = _rule_set_index
	if _rule_set_index == RULE_SET_MINI:
		params.option_value = 0
	return params


func _get_leaderboard_entries() -> Dictionary:
	var entries := super._get_leaderboard_entries()
	var modes: PackedStringArray = entries["modes"]
	var labels: PackedStringArray = entries["labels"]
	if modes.is_empty():
		return entries

	var standard_modes_count := modes.size()
	for i in range(ANTI_KNIGHT_MODES.size()):
		modes.append(ANTI_KNIGHT_MODES[i])
		labels.append(ANTI_KNIGHT_LABELS[i])
	for i in range(ANTI_KING_MODES.size()):
		modes.append(ANTI_KING_MODES[i])
		labels.append(ANTI_KING_LABELS[i])
	for i in range(KILLER_MODES.size()):
		modes.append(KILLER_MODES[i])
		labels.append(KILLER_LABELS[i])
	for i in range(MINI_MODES.size()):
		modes.append(MINI_MODES[i])
		labels.append(MINI_LABELS[i])

	var diff_idx := _get_current_option_index()
	var selected_lb_idx: int = entries["selected_index"]
	if _rule_set_index == RULE_SET_ANTI_KNIGHT:
		selected_lb_idx = standard_modes_count + clampi(diff_idx, 0, ANTI_KNIGHT_MODES.size() - 1)
	elif _rule_set_index == RULE_SET_ANTI_KING:
		selected_lb_idx = standard_modes_count + ANTI_KNIGHT_MODES.size() + clampi(diff_idx, 0, ANTI_KING_MODES.size() - 1)
	elif _rule_set_index == RULE_SET_KILLER:
		selected_lb_idx = standard_modes_count + ANTI_KNIGHT_MODES.size() + ANTI_KING_MODES.size() + clampi(diff_idx, 0, KILLER_MODES.size() - 1)
	elif _rule_set_index == RULE_SET_MINI:
		selected_lb_idx = standard_modes_count + ANTI_KNIGHT_MODES.size() + ANTI_KING_MODES.size() + KILLER_MODES.size()
	elif _rule_set_index >= SudokuVariants.X:
		# Show the selected combination, not 84 extra rows in the picker.
		selected_lb_idx = modes.size() + clampi(diff_idx, 0, 3)
		var compact := SudokuVariants.label(_rule_set_index).replace(" + ", "+").trim_prefix("Anti-")
		for d in 4:
			modes.append(SudokuVariants.mode_prefix(_rule_set_index) + "_" + config.leaderboard_modes[d])
			labels.append(compact + " " + config.leaderboard_modes[d].capitalize())
	return {
		"modes": modes,
		"labels": labels,
		"selected_index": selected_lb_idx,
	}


# ---------------------------------------------------------------------------
# Private helpers
# ---------------------------------------------------------------------------

func _update_rules(changed_rule: int = RULE_SET_STANDARD) -> void:
	var board: int = BOARDS[_board_group.get_pressed_button().get_index()]
	var can_mix := board == RULE_SET_STANDARD
	_rule_set_index = board
	if can_mix:
		_rule_set_index = CHESS[_chess_group.get_pressed_button().get_index()]
		for i in SudokuVariants.EXTRAS.size():
			if (_extra_rules.get_child(i) as Button).button_pressed:
				_rule_set_index |= SudokuVariants.EXTRAS[i]
	for row: HBoxContainer in [_board_rules, _chess_rules, _extra_rules]:
		for button: Button in row.get_children():
			button.disabled = row != _board_rules and not can_mix
			button.icon = CHECK if button.button_pressed and not button.disabled else null
	_row_hints[1].text = "Choose one" if can_mix else "Standard only"
	_row_hints[2].text = "Choose any" if can_mix else "Standard only"
	var explain := changed_rule if changed_rule != RULE_SET_STANDARD else _rule_set_index
	%RuleHint.text = SudokuHelp.content(explain).body
	_update_difficulty_options(_rule_set_index)


## Update the difficulty selector based on the active rule set.
## Mini hides the difficulty row entirely (one quick-play level only).
## Killer and combined rules have four difficulties.
func _update_difficulty_options(rule_idx: int) -> void:
	var diff_btn := get_node_or_null("%DifficultyButton") as OptionButton
	if not diff_btn:
		return
	var diff_row: Node = diff_btn.get_parent()

	var is_mini := rule_idx == RULE_SET_MINI
	var disable_evil := rule_idx == RULE_SET_KILLER or is_mini or rule_idx >= SudokuVariants.X

	# Hide the whole difficulty row for Mini (single quick-play level)
	if diff_row:
		diff_row.visible = not is_mini

	diff_btn.set_item_disabled(4, disable_evil)
	if disable_evil and diff_btn.selected == 4:
		diff_btn.selected = 3  # Clamp to Expert
