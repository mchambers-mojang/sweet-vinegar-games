extends GameMenu
class_name CrownGridMenu

## Crown Grid main menu — config-driven via assets/menu/crown_grid_menu.tres

var _rule_set_index := CrownGridLogic.RULE_CLASSIC


func _init() -> void:
	config = preload("res://assets/menu/crown_grid_menu.tres")


func _on_menu_ready() -> void:
	super._on_menu_ready()
	var double_tier := int(PlatformSettings.get_section_value("last_mode", "crown_grid_double", 0))
	if DoubleCrownGenerator.TIER_SIZES.has(double_tier):
		%DoubleTierButton.selected = double_tier
	if PlatformSettings.get_section_value("last_rule_set", config.game_id, 0) == CrownGridLogic.RULE_DOUBLE:
		%ModeButton.selected = CrownGridLogic.RULE_DOUBLE
		_on_mode_changed(CrownGridLogic.RULE_DOUBLE)
	%ModeButton.item_selected.connect(func(index: int) -> void:
		_on_mode_changed(index)
		PlatformSettings.set_section_value("last_rule_set", config.game_id, index)
		_warm_prefetch()
	)
	%DoubleTierButton.item_selected.connect(func(index: int) -> void:
		PlatformSettings.set_section_value("last_mode", "crown_grid_double", index)
		_warm_prefetch()
	)


func _get_prefetch_spec() -> Dictionary:
	var tier := _get_current_option_value()
	var rule_set := _rule_set_index
	var is_double := rule_set == CrownGridLogic.RULE_DOUBLE
	var sizes := DoubleCrownGenerator.TIER_SIZES if is_double else CrownGridGenerator.TIER_SIZES
	if not sizes.has(tier):
		return {}
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), tier, rule_set),
		"seed": puzzle_seed,
		"work": func(is_cancelled: Callable) -> Dictionary:
			if is_double:
				return DoubleCrownGenerator.generate(tier, puzzle_seed, is_cancelled)
			return CrownGridGenerator.generate(tier, puzzle_seed, is_cancelled),
	}


func _on_mode_changed(index: int) -> void:
	_rule_set_index = index
	var is_double := index == CrownGridLogic.RULE_DOUBLE
	%TierButton.visible = not is_double
	%DoubleTierButton.visible = is_double
	%Description.text = "%s per row, column and region.\nNo touching, even diagonally." % (
			"Two crowns" if is_double else "One crown")


func _get_help_topic() -> String:
	return "crown_grid_double" if _rule_set_index == CrownGridLogic.RULE_DOUBLE else "crown_grid"


func _get_current_option_index() -> int:
	if _rule_set_index == CrownGridLogic.RULE_DOUBLE:
		return %DoubleTierButton.selected
	return super._get_current_option_index()


func _build_launch_params(option_value: int) -> LaunchParams:
	var params := super._build_launch_params(option_value)
	params.rule_set = _rule_set_index
	return params


func _get_leaderboard_entries() -> Dictionary:
	var entries := super._get_leaderboard_entries()
	if _rule_set_index == CrownGridLogic.RULE_DOUBLE:
		entries.selected_index = entries.modes.size() + _get_current_option_index()
	for tier in DoubleCrownGenerator.TIER_SIZES:
		var key := config.leaderboard_modes[tier]
		entries.modes.append("double_" + key)
		entries.labels.append("Double Crown " + key.capitalize())
	return entries


func _on_abandon_confirmed() -> void:
	var saved := _save_adapter.restore() if _save_adapter else GameSaveManager.load_game(config.game_id)
	var tier := int(saved.get("tier", config.abandon_stat_default))
	var rules := int(saved.get("rule_set", CrownGridLogic.RULE_CLASSIC))
	GameStatsManager.increment_counter(config.game_id, "abandoned_" + CrownGridStatsScreen.tier_key(tier, rules))
	GameStatsManager.set_counter(config.game_id, "current_streak", 0)
	GameStatsManager.set_counter("general", "current_win_streak", 0)
