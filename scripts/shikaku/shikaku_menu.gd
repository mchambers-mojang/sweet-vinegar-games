extends GameMenu

## Shikaku main menu — config-driven via assets/menu/shikaku_menu.tres
##
## Extends GameMenu with a Mode dropdown (Standard / Shapes) injected dynamically
## below the existing SizeButton row, following the Sudoku rule-set-row pattern.
## The selected mode is forwarded to the game screen via LaunchParams.rule_set.

const MODE_STANDARD := ShikakuLogic.RULE_SET_STANDARD
const MODE_SHAPES := ShikakuLogic.RULE_SET_SHAPES

## Leaderboard mode strings for the Shapes variant (indexed to match size option order).
static var SHAPES_LEADERBOARD_MODES := PackedStringArray([
	"shapes_5", "shapes_7", "shapes_8", "shapes_10", "shapes_12", "shapes_15"
])
static var SHAPES_LEADERBOARD_LABELS := PackedStringArray([
	"Shapes 5×5", "Shapes 7×7", "Shapes 8×8", "Shapes 10×10", "Shapes 12×12", "Shapes 15×15"
])

var _mode_index: int = MODE_STANDARD
var _mode_button: OptionButton = null


func _init() -> void:
	config = preload("res://assets/menu/shikaku_menu.tres")


func _get_help_topic() -> String:
	return "shikaku_shapes" if _mode_index == MODE_SHAPES else "shikaku"


func _on_menu_ready() -> void:
	super._on_menu_ready()
	_inject_mode_row()


## Injects an HBoxContainer with a "Mode:" label and OptionButton
## (Standard / Shapes) directly below the SizeButton row.
func _inject_mode_row() -> void:
	var size_btn := get_node_or_null("%SizeButton") as OptionButton
	if size_btn == null:
		return
	var size_row: Node = size_btn.get_parent()
	var vbox := size_row.get_parent() as VBoxContainer
	if vbox == null:
		return

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER

	var lbl := Label.new()
	lbl.text = "Mode: "
	row.add_child(lbl)

	_mode_button = OptionButton.new()
	_mode_button.add_item("Standard")
	_mode_button.add_item("Shapes")
	_mode_button.selected = _mode_index
	_mode_button.item_selected.connect(_on_mode_changed)
	row.add_child(_mode_button)

	vbox.add_child(row)
	vbox.move_child(row, size_row.get_index() + 1)


func _build_launch_params(option_value: int) -> LaunchParams:
	var params := super._build_launch_params(option_value)
	params.rule_set = _mode_index
	return params


func _get_leaderboard_entries() -> Dictionary:
	var entries := super._get_leaderboard_entries()
	var modes: PackedStringArray = entries["modes"]
	var labels: PackedStringArray = entries["labels"]
	if modes.is_empty():
		return entries

	var std_count := modes.size()
	for i in range(SHAPES_LEADERBOARD_MODES.size()):
		modes.append(SHAPES_LEADERBOARD_MODES[i])
		labels.append(SHAPES_LEADERBOARD_LABELS[i])

	var size_idx := _get_current_option_index()
	var selected_lb_idx: int = entries["selected_index"]
	if _mode_index == MODE_SHAPES:
		selected_lb_idx = std_count + clampi(size_idx, 0, SHAPES_LEADERBOARD_MODES.size() - 1)
	return {
		"modes": modes,
		"labels": labels,
		"selected_index": selected_lb_idx,
	}


func _on_mode_changed(index: int) -> void:
	_mode_index = index


## Override to use mode-aware abandon counter key.
## Standard games use "abandoned_s{width}"; Shapes games use "abandoned_shapes_s{width}".
func _on_abandon_confirmed() -> void:
	if not config or config.abandon_stat_prefix.is_empty():
		super._on_abandon_confirmed()
		return
	var save_data: Dictionary = _save_adapter.restore() if _save_adapter != null else GameSaveManager.load_game(config.game_id)
	var stat_val: int = save_data.get(config.abandon_stat_save_key, config.abandon_stat_default)
	var saved_mode: int = save_data.get("mode", ShikakuLogic.RULE_SET_STANDARD)
	var prefix: String
	if saved_mode == ShikakuLogic.RULE_SET_SHAPES:
		prefix = "abandoned_shapes_s"
	else:
		prefix = config.abandon_stat_prefix
	GameStatsManager.increment_counter(config.game_id, prefix + str(stat_val))
	GameStatsManager.set_counter(config.game_id, "current_streak", 0)
	GameStatsManager.set_counter("general", "current_win_streak", 0)
