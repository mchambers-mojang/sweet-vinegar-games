extends GameStatsScreen


func _get_game_id() -> String:
	return "parcel_post"


func _get_display_name() -> String:
	return "Parcel Post"


func _get_menu_scene_path() -> String:
	return Scenes.PARCEL_POST_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for tier in ParcelPostLogic.MODES.size():
		var times := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("tier") == tier
		)
		_add_timed_bucket_section(
			"%s (%d×%d)" % [ParcelPostLogic.MODES[tier].capitalize(), tier + 3, tier + 3],
			_stats.get_counter("parcel_post", "best_t%d" % tier),
			times,
			_stats.get_counter("parcel_post", "started_t%d" % tier),
			_stats.get_counter("parcel_post", "completed_t%d" % tier),
			_stats.get_counter("parcel_post", "abandoned_t%d" % tier)
		)
