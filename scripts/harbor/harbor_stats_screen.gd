extends GameStatsScreen


func _get_game_id() -> String:
	return "harbor"


func _get_display_name() -> String:
	return "Harbor"


func _get_menu_scene_path() -> String:
	return Scenes.HARBOR_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for n in HarborPuzzle.SIZES:
		var times := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n
		)
		_add_timed_bucket_section(
			"%s (%d×%d)" % [HarborPuzzle.SIZE_LABELS[n], n, n],
			_stats.get_counter("harbor", "best_s%d" % n),
			times,
			_stats.get_counter("harbor", "started_s%d" % n),
			_stats.get_counter("harbor", "completed_s%d" % n),
			_stats.get_counter("harbor", "abandoned_s%d" % n)
		)
