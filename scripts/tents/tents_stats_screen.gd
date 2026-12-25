extends GameStatsScreen


func _get_game_id() -> String:
	return "tents"


func _get_display_name() -> String:
	return "Tents & Trees"


func _get_menu_scene_path() -> String:
	return Scenes.TENTS_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for n: int in TentsPuzzle.SIZES:
		var history := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n
		)
		_add_timed_bucket_section(
			"%d×%d" % [n, n],
			_stats.get_counter("tents", "best_s%d" % n),
			history,
			_stats.get_counter("tents", "started_s%d" % n),
			_stats.get_counter("tents", "completed_s%d" % n),
			_stats.get_counter("tents", "abandoned_s%d" % n)
		)
