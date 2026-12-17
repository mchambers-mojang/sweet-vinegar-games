extends GameStatsScreen

## Eclipse Grid statistics display screen

const SIZE_NAMES: Dictionary = {4: "Easy 4×4", 6: "Medium 6×6", 8: "Hard 8×8", 10: "Expert 10×10"}
const SIZES: Array[int] = [4, 6, 8, 10]


func _get_game_id() -> String:
	return "eclipse_grid"


func _get_display_name() -> String:
	return "Eclipse Grid"


func _get_menu_scene_path() -> String:
	return Scenes.ECLIPSE_GRID_MENU


func _populate_stats() -> void:
	_add_overall_section()

	for s in SIZES:
		_add_timed_bucket_section(
			SIZE_NAMES[s],
			_stats.get_counter("eclipse_grid", "best_s%d" % s),
			_get_time_history(s),
			_stats.get_counter("eclipse_grid", "started_s%d" % s),
			_stats.get_counter("eclipse_grid", "completed_s%d" % s)
		)


func _get_time_history(s: int) -> Array:
	return _get_filtered_time_history(func(entry: Dictionary) -> bool:
		return entry.get("size") == s
	)
