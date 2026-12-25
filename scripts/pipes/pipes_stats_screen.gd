extends GameStatsScreen


func _get_game_id() -> String:
	return "pipes"


func _get_display_name() -> String:
	return "Pipes"


func _get_menu_scene_path() -> String:
	return Scenes.PIPES_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for n: int in PipesPuzzle.SIZES:
		var history := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n
		)
		_add_timed_bucket_section(
			"%s (%d×%d)" % [PipesPuzzle.SIZE_LABELS[n], n, n],
			_stats.get_counter("pipes", "best_s%d" % n),
			history,
			_stats.get_counter("pipes", "started_s%d" % n),
			_stats.get_counter("pipes", "completed_s%d" % n),
			_stats.get_counter("pipes", "abandoned_s%d" % n)
		)
