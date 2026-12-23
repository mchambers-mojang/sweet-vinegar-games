extends GameStatsScreen


func _get_game_id() -> String:
	return "aquarium"


func _get_display_name() -> String:
	return "Aquarium"


func _get_menu_scene_path() -> String:
	return Scenes.AQUARIUM_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for n: int in AquariumLogic.SIZE_NAMES:
		var times := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n
		)
		_add_timed_bucket_section(
			AquariumLogic.SIZE_NAMES[n],
			_stats.get_counter(_get_game_id(), "best_s%d" % n),
			times,
			_stats.get_counter(_get_game_id(), "started_s%d" % n),
			_stats.get_counter(_get_game_id(), "completed_s%d" % n),
			_stats.get_counter(_get_game_id(), "abandoned_s%d" % n)
		)
