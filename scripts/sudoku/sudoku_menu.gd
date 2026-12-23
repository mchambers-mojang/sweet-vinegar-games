extends GameMenu

## Sudoku main menu — config-driven via assets/menu/sudoku_menu.tres
##
## The base rule and optional extra rules travel together in LaunchParams.rule_set.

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

var _rule_set_index: int = RULE_SET_STANDARD
var _rule_set_button: OptionButton = null
var _extra_rules: HBoxContainer


func _init() -> void:
	config = preload("res://assets/menu/sudoku_menu.tres")


func _get_help_topic() -> String:
	return SudokuVariants.help_topic(_rule_set_index)


func _on_menu_ready() -> void:
	super._on_menu_ready()
	_inject_rule_set_row()


## Place the base selection and compatible extra rules below DifficultyRow.
func _inject_rule_set_row() -> void:
	var diff_btn := get_node_or_null("%DifficultyButton") as OptionButton
	if diff_btn == null:
		return
	var diff_row: Node = diff_btn.get_parent()
	var vbox := diff_row.get_parent() as VBoxContainer
	if vbox == null:
		return

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER

	var lbl := Label.new()
	lbl.text = "Base rules: "
	row.add_child(lbl)

	_rule_set_button = OptionButton.new()
	_rule_set_button.add_item("Standard")
	_rule_set_button.add_item("Anti-Knight")
	_rule_set_button.add_item("Anti-King")
	_rule_set_button.add_item("Killer")
	_rule_set_button.add_item("Mini 6×6")
	_rule_set_button.selected = _rule_set_index
	_rule_set_button.item_selected.connect(_on_rule_set_changed)
	row.add_child(_rule_set_button)

	vbox.add_child(row)
	vbox.move_child(row, diff_row.get_index() + 1)

	_extra_rules = HBoxContainer.new()
	_extra_rules.alignment = BoxContainer.ALIGNMENT_CENTER
	for flag in SudokuVariants.EXTRAS:
		var toggle := CheckBox.new()
		toggle.text = SudokuVariants.LABELS[flag]
		toggle.custom_minimum_size.y = 44
		toggle.toggled.connect(func(_enabled: bool) -> void:
			_on_rule_set_changed(_rule_set_button.selected)
		)
		_extra_rules.add_child(toggle)
	vbox.add_child(_extra_rules)
	vbox.move_child(_extra_rules, row.get_index() + 1)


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

func _on_rule_set_changed(index: int) -> void:
	_rule_set_index = index
	_extra_rules.visible = index <= RULE_SET_ANTI_KING
	if _extra_rules.visible:
		for i in SudokuVariants.EXTRAS.size():
			if (_extra_rules.get_child(i) as CheckBox).button_pressed:
				_rule_set_index |= SudokuVariants.EXTRAS[i]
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
