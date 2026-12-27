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
	var modes := config.tier_modes
	for tier in modes.size():
		var times := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("tier") == tier
		)
		var started: int = _stats.get_counter(config.game_id, "started_t%d" % tier)
		var completed: int = _stats.get_counter(config.game_id, "completed_t%d" % tier)
		var abandoned: int = _stats.get_counter(config.game_id, "abandoned_t%d" % tier)
		var best: int = _stats.get_counter(config.game_id, "best_t%d" % tier)
		if tier < config.retired_tier_modes.size() and times.is_empty() and not (started or completed or abandoned or best):
			continue
		_add_timed_bucket_section(DeductionPuzzle.mode_name(modes, tier), best, times, started, completed, abandoned)
