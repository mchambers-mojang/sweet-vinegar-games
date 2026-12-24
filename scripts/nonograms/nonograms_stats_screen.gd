extends GameStatsScreen


func _get_game_id() -> String:
	return "nonograms"


func _get_display_name() -> String:
	return "Nonograms"


func _get_menu_scene_path() -> String:
	return Scenes.NONOGRAMS_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for n: int in NonogramsLogic.SIZES:
		var history := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n
		)
		_add_timed_bucket_section(
			NonogramsLogic.SIZE_NAMES.get(n, "%d×%d" % [n, n]),
			_stats.get_counter("nonograms", "best_s%d" % n),
			history,
			_stats.get_counter("nonograms", "started_s%d" % n),
			_stats.get_counter("nonograms", "completed_s%d" % n),
			_stats.get_counter("nonograms", "abandoned_s%d" % n)
		)
