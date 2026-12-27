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
	var rules := _load_last_rule_set()
	if not SudokuVariants.supported(rules):
		rules = RULE_SET_STANDARD
	var base := rules & SudokuVariants.BASE_MASK
	var board := base if base in BOARDS else RULE_SET_STANDARD
	var chess := base if base in CHESS else RULE_SET_STANDARD
	_board_rules = _add_rule_row("Board", BOARDS, board, _board_group)
	_chess_rules = _add_rule_row("Chess rule", CHESS, chess, _chess_group)
	_extra_rules = _add_rule_row("Extra rules", SudokuVariants.EXTRAS, rules)
	_update_rules()


func _add_rule_row(title: String, rules: Array, selected: int, group: ButtonGroup = null) -> HBoxContainer:
	var section := VBoxContainer.new()
	%RuleMatrix.add_child(section)
	var header := HBoxContainer.new()
	section.add_child(header)
	var label := MenuStyle.section(title)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(label)
	var hint := Label.new()
	hint.add_theme_font_size_override("font_size", 12)
	header.add_child(hint)
	_row_hints.append(hint)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	section.add_child(row)
	for rule: int in rules:
		var button := Button.new()
		if rule == RULE_SET_STANDARD:
			button.text = "Standard" if group == _board_group else "None"
		elif rule == RULE_SET_MINI:
			button.text = "Mini"
		else:
			button.text = SudokuHelp.content(rule).title
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = rule == selected if group else bool(rule & selected)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 44
		button.add_theme_font_size_override("font_size", 13)
		button.add_theme_font_override("font", MenuStyle.bold())
		button.toggled.connect(func(enabled: bool) -> void:
			if enabled or not group:
				_on_rule_selected(rule if enabled else RULE_SET_STANDARD)
		)
		row.add_child(button)
	return row


func _apply_game_theme() -> void:
	super._apply_game_theme()
	for row: HBoxContainer in [_board_rules, _chess_rules, _extra_rules]:
		for button: Button in row.get_children():
			MenuStyle.choice(button, _accent)
	for label: Label in %RuleMatrix.find_children("*", "Label", true, false):
		label.add_theme_color_override("font_color", MenuStyle.muted())
	%RuleHint.add_theme_color_override("font_color", MenuStyle.muted())
	%MiniDifficulty.add_theme_color_override("font_color", _accent)


func _build_launch_params(option_value: int) -> LaunchParams:
	var params := super._build_launch_params(option_value)
	params.rule_set = _rule_set_index
	if _rule_set_index == RULE_SET_MINI:
		params.option_value = 0
	return params


func _get_prefetch_spec() -> Dictionary:
	var rules := _rule_set_index
	var diff := 0 if rules == RULE_SET_MINI else _get_current_option_value()
	if rules == RULE_SET_KILLER or rules >= SudokuVariants.X:
		diff = mini(diff, SudokuSolver.Difficulty.EXPERT)
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": SudokuVariants.prefetch_key(diff, rules),
		"seed": puzzle_seed,
		"work": func(is_cancelled: Callable) -> Dictionary:
			return SudokuVariants.generate_for_mode(diff, rules, puzzle_seed, is_cancelled),
	}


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

func _on_rule_selected(rule: int) -> void:
	var previous := _choices.selected
	_update_rules(rule)
	# Clamping Evil to Expert selects a tile without emitting item_selected.
	if _choices.selected != previous:
		_save_last_option_index(_choices.selected)
	_on_rule_set_changed(_rule_set_index)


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
	_row_hints[1].text = "Choose one" if can_mix else "Standard only"
	_row_hints[2].text = "Combine freely" if can_mix else "Standard only"
	var explain := changed_rule if changed_rule != RULE_SET_STANDARD else _rule_set_index
	%RuleHint.text = "Mix one chess rule with any extra rules." if explain == RULE_SET_STANDARD \
			else SudokuHelp.content(explain).body
	_update_difficulty_options(_rule_set_index)


## Mini uses a fixed level without changing the player's 9x9 selection.
func _update_difficulty_options(rule_idx: int) -> void:
	var diff_btn := %DifficultyButton as MenuChoices
	var is_mini := rule_idx == RULE_SET_MINI
	diff_btn.visible = not is_mini
	%MiniDifficulty.visible = is_mini
	if is_mini:
		return

	var disable_evil := rule_idx == RULE_SET_KILLER or rule_idx >= SudokuVariants.X
	(diff_btn.get_child(4) as Button).disabled = disable_evil
	if disable_evil and diff_btn.selected == 4:
		diff_btn.selected = 3  # Clamp to Expert
