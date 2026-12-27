extends GameMenu

## Shikaku main menu — config-driven via assets/menu/shikaku_menu.tres
##
## The selected mode is forwarded to the game screen via LaunchParams.rule_set.

const MODE_STANDARD := ShikakuLogic.RULE_SET_STANDARD
const MODE_SHAPES := ShikakuLogic.RULE_SET_SHAPES
const MODE_PERIMETERS := ShikakuLogic.RULE_SET_PERIMETERS

## Leaderboard mode strings for the Shapes variant (indexed to match size option order).
static var SHAPES_LEADERBOARD_MODES := PackedStringArray([
	"shapes_5", "shapes_7", "shapes_8", "shapes_10", "shapes_12", "shapes_15"
])
static var SHAPES_LEADERBOARD_LABELS := PackedStringArray([
	"Shapes 5×5", "Shapes 7×7", "Shapes 8×8", "Shapes 10×10", "Shapes 12×12", "Shapes 15×15"
])

var _mode_index: int = MODE_STANDARD


func _init() -> void:
	config = preload("res://assets/menu/shikaku_menu.tres")


func _get_help_topic() -> String:
	return ShikakuLogic.HELP_TOPICS[_mode_index]


func _on_menu_ready() -> void:
	super._on_menu_ready()
	var saved := _load_last_option_index("shikaku_perimeters")
	if saved >= 0 and saved < ShikakuLogic.PERIMETER_SIZES.size():
		%PerimeterSizeButton.selected = saved
	%PerimeterSizeButton.item_selected.connect(func(index: int) -> void:
		_save_last_option_index(index, "shikaku_perimeters")
		_warm_prefetch()
	)
	_bind_rule_choices(%ModeButton, _on_mode_changed)


func _get_current_option_index() -> int:
	if _mode_index == MODE_PERIMETERS:
		return %PerimeterSizeButton.selected
	return super._get_current_option_index()


func _get_prefetch_spec() -> Dictionary:
	var sz := _get_current_option_value()
	var mode := _mode_index
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), sz, mode),
		"seed": puzzle_seed,
		"work": func(is_cancelled: Callable) -> Dictionary:
			return ShikakuGenerator.generate(sz, sz, puzzle_seed, mode, is_cancelled),
	}


func _apply_game_theme() -> void:
	%ModeLabel.add_theme_font_override("font", MenuStyle.bold())
	%ModeLabel.add_theme_color_override("font_color", MenuStyle.muted())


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
	elif _mode_index == MODE_PERIMETERS:
		selected_lb_idx = modes.size() + size_idx
	for size_value in ShikakuLogic.PERIMETER_SIZES:
		modes.append("perimeter_%d" % size_value)
		labels.append("Perimeters %d×%d" % [size_value, size_value])
	return {
		"modes": modes,
		"labels": labels,
		"selected_index": selected_lb_idx,
	}


func _on_mode_changed(index: int) -> void:
	_mode_index = index
	%SizeButton.visible = index != MODE_PERIMETERS
	%PerimeterSizeButton.visible = index == MODE_PERIMETERS
	match index:
		MODE_PERIMETERS: %Description.text = "Count the edges around each rectangle."
		MODE_SHAPES: %Description.text = "Match each rectangle to its shape clue."
		MODE_STANDARD: %Description.text = "Divide the grid into rectangles."


func _on_abandon_confirmed() -> void:
	var save_data: Dictionary = _save_adapter.restore() if _save_adapter != null else GameSaveManager.load_game(config.game_id)
	config.record_abandon(save_data)
