extends GameMenu

const MODE_CLASSIC := PipesPuzzle.RULE_CLASSIC
const MODE_TORUS := PipesPuzzle.RULE_TORUS

static var TORUS_LEADERBOARD_MODES := PackedStringArray(["torus_4", "torus_6", "torus_8"])
static var TORUS_LEADERBOARD_LABELS := PackedStringArray(["Torus 4×4", "Torus 6×6", "Torus 8×8"])

var _rule_set_index: int = MODE_CLASSIC


func _init() -> void:
	config = preload("res://assets/menu/pipes_menu.tres")


func _on_menu_ready() -> void:
	super._on_menu_ready()
	var saved_rule_set := int(PlatformSettings.get_section_value("last_rule_set", config.game_id, MODE_CLASSIC))
	if saved_rule_set == MODE_TORUS:
		%ModeButton.selected = MODE_TORUS
		_on_mode_changed(MODE_TORUS)
	else:
		%ModeButton.selected = MODE_CLASSIC
		_on_mode_changed(MODE_CLASSIC)
	%ModeButton.item_selected.connect(func(index: int) -> void:
		_on_mode_changed(index)
		PlatformSettings.set_section_value("last_rule_set", config.game_id, _rule_set_index)
		_warm_prefetch()
	)


func _on_mode_changed(index: int) -> void:
	_rule_set_index = MODE_TORUS if index == MODE_TORUS else MODE_CLASSIC
	if has_node("%Description"):
		%Description.text = (
			"Edges wrap top-to-bottom and left-to-right. Power every tile with no leaks or loops."
			if _rule_set_index == MODE_TORUS
			else "Rotate conduits to power every tile with no leaks or loops."
		)


func _get_help_topic() -> String:
	return "pipes_torus" if _rule_set_index == MODE_TORUS else "pipes"


func _build_launch_params(option_value: int) -> LaunchParams:
	var params := super._build_launch_params(option_value)
	params.rule_set = _rule_set_index
	return params


func _get_prefetch_spec() -> Dictionary:
	var n := _get_current_option_value()
	if not (n in PipesPuzzle.SIZES):
		return {}
	var rule_set := _rule_set_index
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), n, rule_set),
		"seed": puzzle_seed,
		"work": func(cancelled: Callable) -> PipesPuzzle:
			return PipesGenerator.generate(n, puzzle_seed, cancelled, rule_set),
	}


func _get_leaderboard_entries() -> Dictionary:
	var entries := super._get_leaderboard_entries()
	var modes: PackedStringArray = entries["modes"]
	var labels: PackedStringArray = entries["labels"]
	if modes.is_empty():
		return entries
	var classic_count := modes.size()
	for i in range(TORUS_LEADERBOARD_MODES.size()):
		modes.append(TORUS_LEADERBOARD_MODES[i])
		labels.append(TORUS_LEADERBOARD_LABELS[i])
	var selected_lb_idx: int = entries["selected_index"]
	if _rule_set_index == MODE_TORUS:
		selected_lb_idx = classic_count + clampi(_get_current_option_index(), 0, TORUS_LEADERBOARD_MODES.size() - 1)
	return {
		"modes": modes,
		"labels": labels,
		"selected_index": selected_lb_idx,
	}


func _on_abandon_confirmed() -> void:
	var saved: Dictionary = _save_adapter.restore() if _save_adapter != null else GameSaveManager.load_game(config.game_id)
	var size_val := int(saved.get(config.abandon_stat_save_key, config.abandon_stat_default))
	var rules := int(saved.get("rule_set", MODE_CLASSIC))
	var key := ("abandoned_torus_s%d" if rules == MODE_TORUS else "abandoned_s%d") % size_val
	GameStatsManager.increment_counter(config.game_id, key)
	GameStatsManager.set_counter(config.game_id, "current_streak", 0)
	GameStatsManager.set_counter("general", "current_win_streak", 0)
