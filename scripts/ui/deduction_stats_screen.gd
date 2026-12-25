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
	for tier in config.leaderboard_modes.size():
		var times := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("tier") == tier
		)
		_add_timed_bucket_section(DeductionPuzzle.mode_name(config.leaderboard_modes, tier),
			_stats.get_counter(config.game_id, "best_t%d" % tier), times,
			_stats.get_counter(config.game_id, "started_t%d" % tier),
			_stats.get_counter(config.game_id, "completed_t%d" % tier),
			_stats.get_counter(config.game_id, "abandoned_t%d" % tier)
		)
