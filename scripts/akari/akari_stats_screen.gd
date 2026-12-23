extends GameStatsScreen


func _get_game_id() -> String:
	return "akari"


func _get_display_name() -> String:
	return "Akari"


func _get_menu_scene_path() -> String:
	return Scenes.AKARI_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for n: int in AkariPuzzle.SIZES:
		var history := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n
		)
		_add_timed_bucket_section(
			"%d×%d" % [n, n],
			_stats.get_counter("akari", "best_s%d" % n),
			history,
			_stats.get_counter("akari", "started_s%d" % n),
			_stats.get_counter("akari", "completed_s%d" % n),
			_stats.get_counter("akari", "abandoned_s%d" % n)
		)
