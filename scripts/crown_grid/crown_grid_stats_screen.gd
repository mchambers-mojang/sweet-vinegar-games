extends GameStatsScreen
class_name CrownGridStatsScreen

## Crown Grid statistics display screen

const MENU: MenuConfig = preload("res://assets/menu/crown_grid_menu.tres")

static func tier_key(tier: int, rule_set: int) -> String:
	return ("double_t%d" if rule_set == CrownGridLogic.RULE_DOUBLE else "t%d") % tier


func _get_game_id() -> String:
	return "crown_grid"


func _get_display_name() -> String:
	return "Crown Grid"


func _get_menu_scene_path() -> String:
	return Scenes.CROWN_GRID_MENU


func _populate_stats() -> void:
	_add_overall_section()
	_add_tiers(CrownGridLogic.RULE_CLASSIC, CrownGridGenerator.TIER_SIZES)
	_add_tiers(CrownGridLogic.RULE_DOUBLE, DoubleCrownGenerator.TIER_SIZES)


func _add_tiers(rule_set: int, sizes: Dictionary) -> void:
	var prefix := "Double Crown " if rule_set == CrownGridLogic.RULE_DOUBLE else "Classic "
	for t: int in sizes:
		var key := tier_key(t, rule_set)
		_add_timed_bucket_section(
			prefix + DeductionPuzzle.mode_name(MENU.leaderboard_modes, t) + " (%d×%d)" % [sizes[t], sizes[t]],
			_stats.get_counter("crown_grid", "best_" + key),
			_get_history_for_tier(t, rule_set),
			_stats.get_counter("crown_grid", "started_" + key),
			_stats.get_counter("crown_grid", "completed_" + key),
			_stats.get_counter("crown_grid", "abandoned_" + key)
		)


func _get_history_for_tier(t: int, rule_set := CrownGridLogic.RULE_CLASSIC) -> Array:
	return _get_filtered_time_history(func(entry: Dictionary) -> bool:
		return entry.get("tier") == t and entry.get("rule_set", CrownGridLogic.RULE_CLASSIC) == rule_set
	)
