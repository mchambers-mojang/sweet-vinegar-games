extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/crosslights_menu.tres")


func _on_menu_ready() -> void:
	super._on_menu_ready()
	# Before the split, the last selected tier also determined the rules.
	var previous := CrosslightsLogic.original_rules(_get_current_option_value())
	var saved: Variant = PlatformSettings.get_section_value("last_rule_set", config.game_id, previous)
	%ModeButton.selected = saved if saved is int and saved in [0, 1] else previous
	%ModeButton.item_selected.connect(_on_rule_set_changed)
	%ModeButton.item_selected.connect(_describe_mode)
	_describe_mode(%ModeButton.selected)


func _on_option_changed(index: int) -> void:
	# A difficulty tap on a fresh profile also confirms the default mode.
	PlatformSettings.set_section_value("last_rule_set", config.game_id, %ModeButton.selected)
	super._on_option_changed(index)


func _describe_mode(rules: int) -> void:
	%Description.text = "Turn each beam into its matching ring. " + (
			"Detour around striped walls and share turns." if rules == CrosslightsLogic.WITH_WALLS
			else "Share mirrors on a wall-free board.")


func _get_help_topic() -> String:
	return "crosslights_detours" if %ModeButton.selected == CrosslightsLogic.WITH_WALLS else config.help_topic


func _build_launch_params(option_value: int) -> LaunchParams:
	var params := super._build_launch_params(option_value)
	params.rule_set = %ModeButton.selected
	return params


func _get_leaderboard_entries() -> Dictionary:
	var modes := PackedStringArray()
	var labels := PackedStringArray()
	var selected := 0
	for rules in CrosslightsLogic.MODE_NAMES.size():
		for tier in config.option_values:
			if rules == %ModeButton.selected and tier == _get_current_option_value():
				selected = modes.size()
			modes.append(config.tier_board(tier, rules))
			labels.append(config.tier_label(tier, rules))
	return {"modes": modes, "labels": labels, "selected_index": selected}


func _get_prefetch_spec() -> Dictionary:
	var tier := _get_current_option_value()
	var rules: int = %ModeButton.selected
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), tier, rules),
		"seed": puzzle_seed,
		"work": func(cancel: Callable) -> CrosslightsLogic:
			return CrosslightsGenerator.generate_open(tier, puzzle_seed, cancel, rules),
	}
