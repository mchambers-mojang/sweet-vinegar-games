extends GameStatsScreen


func _get_game_id() -> String:
	return "domino_weave"


func _get_display_name() -> String:
	return "Domino Weave"


func _get_menu_scene_path() -> String:
	return Scenes.DOMINO_WEAVE_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for count in range(DominoWeaveLogic.MIN_SAVED_TILES, DominoWeaveLogic.MAX_TILES + 1):
		var started: int = _stats.get_counter(_get_game_id(), "started_s%d" % count)
		if count < DominoWeaveLogic.MIN_TILES and not started:
			continue
		var times := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == count
		)
		_add_timed_bucket_section(
			"%d tiles" % count,
			_stats.get_counter(_get_game_id(), "best_s%d" % count),
			times,
			started,
			_stats.get_counter(_get_game_id(), "completed_s%d" % count),
			_stats.get_counter(_get_game_id(), "abandoned_s%d" % count)
		)
