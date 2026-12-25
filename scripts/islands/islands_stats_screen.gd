extends GameStatsScreen


func _get_game_id() -> String:
	return "islands"


func _get_display_name() -> String:
	return "Islands"


func _get_menu_scene_path() -> String:
	return Scenes.ISLANDS_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for n: int in IslandsPuzzle.SIZES:
		var history := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n
		)
		_add_timed_bucket_section(
			"%d×%d" % [n, n],
			_stats.get_counter("islands", "best_s%d" % n),
			history,
			_stats.get_counter("islands", "started_s%d" % n),
			_stats.get_counter("islands", "completed_s%d" % n),
			_stats.get_counter("islands", "abandoned_s%d" % n)
		)
