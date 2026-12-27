extends GameMenu

var _rule_set_index := PipesPuzzle.RULE_CLASSIC


func _init() -> void:
	config = preload("res://assets/menu/pipes_menu.tres")


func _on_menu_ready() -> void:
	super._on_menu_ready()
	_bind_rule_choices(%ModeButton, _on_mode_changed)


func _on_mode_changed(index: int) -> void:
	_rule_set_index = index
	match index:
		PipesPuzzle.RULE_SPLIT:
			%Description.text = "Power every tile from A or B. Keep the two sources apart and match every pipe end."
		PipesPuzzle.RULE_TORUS:
			%Description.text = "Edges wrap top-to-bottom and left-to-right. Power every tile with no leaks or loops."
		_:
			%Description.text = "Rotate conduits to power every tile with no leaks or loops."


func _get_help_topic() -> String:
	return PipesPuzzle.HELP_TOPICS[_rule_set_index]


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
	for rules: int in [PipesPuzzle.RULE_TORUS, PipesPuzzle.RULE_SPLIT]:
		for n in config.option_values:
			modes.append(PipesPuzzle.leaderboard_mode(rules, n))
			labels.append("%s %d×%d" % [PipesPuzzle.MODE_NAMES[rules], n, n])
	return {
		"modes": modes,
		"labels": labels,
		"selected_index": modes.find(PipesPuzzle.leaderboard_mode(_rule_set_index, _get_current_option_value())),
	}


func _on_abandon_confirmed() -> void:
	var saved: Dictionary = _save_adapter.restore() if _save_adapter != null else GameSaveManager.load_game(config.game_id)
	config.record_abandon(saved)
