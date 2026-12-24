extends GameStatsScreen


func _get_game_id() -> String:
	return "charge_grid"


func _get_display_name() -> String:
	return "Charge Grid"


func _get_menu_scene_path() -> String:
	return Scenes.CHARGE_GRID_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for tier in ChargeGridLogic.SIZES.size():
		var dimensions: Vector2i = ChargeGridLogic.SIZES[tier]
		var times := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("tier") == tier
		)
		_add_timed_bucket_section(
			"%s (%d×%d)" % [ChargeGridLogic.MODES[tier].capitalize(), dimensions.x, dimensions.y],
			_stats.get_counter(_get_game_id(), "best_t%d" % tier),
			times,
			_stats.get_counter(_get_game_id(), "started_t%d" % tier),
			_stats.get_counter(_get_game_id(), "completed_t%d" % tier),
			_stats.get_counter(_get_game_id(), "abandoned_t%d" % tier)
		)
