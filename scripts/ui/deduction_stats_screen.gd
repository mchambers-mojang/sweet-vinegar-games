extends GameStatsScreen

@export var config: MenuConfig


func _get_game_id() -> String:
	return config.game_id


func _get_display_name() -> String:
	return config.display_name


func _get_menu_scene_path() -> String:
	return config.menu_scene_path


func _populate_stats() -> void:
	_add_overall_section()
	if config.game_id == "crosslights":
		for tier in config.retired_tier_modes.size():
			_add_tier(tier)
		for rules in CrosslightsLogic.MODE_NAMES.size():
			for tier in config.option_values:
				_add_tier(tier, rules)
	else:
		for tier in config.tier_modes.size():
			_add_tier(tier)


func _add_tier(tier: int, rules := -1) -> void:
	var key := config.tier_stat_key(tier, rules)
	var times := _get_filtered_time_history(func(entry: Dictionary) -> bool:
		return entry.get("tier") == tier and config.tier_stat_key(tier, int(entry.get("rule_set", -1))) == key
	)
	var started: int = _stats.get_counter(config.game_id, "started_" + key)
	var completed: int = _stats.get_counter(config.game_id, "completed_" + key)
	var abandoned: int = _stats.get_counter(config.game_id, "abandoned_" + key)
	var best: int = _stats.get_counter(config.game_id, "best_" + key)
	if tier < config.retired_tier_modes.size() and times.is_empty() and not (started or completed or abandoned or best):
		return
	_add_timed_bucket_section(config.tier_label(tier, rules), best, times, started, completed, abandoned)
