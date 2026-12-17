extends GameStatsScreen
class_name CrownGridStatsScreen

## Crown Grid statistics display screen

const TIER_NAMES := ["Easy", "Medium", "Hard", "Expert"]
const TIER_SIZES := [6, 7, 8, 9]


func _get_game_id() -> String:
	return "crown_grid"


func _get_display_name() -> String:
	return "Crown Grid"


func _get_menu_scene_path() -> String:
	return Scenes.CROWN_GRID_MENU


func _populate_stats() -> void:
	_add_overall_section()

	for t in range(4):
		_add_timed_bucket_section(
			TIER_NAMES[t] + " (%d×%d)" % [TIER_SIZES[t], TIER_SIZES[t]],
			_stats.get_counter("crown_grid", "best_t%d" % t),
			_get_history_for_tier(t),
			_stats.get_counter("crown_grid", "started_t%d" % t),
			_stats.get_counter("crown_grid", "completed_t%d" % t)
		)


func _get_history_for_tier(t: int) -> Array:
	return _get_filtered_time_history(func(entry: Dictionary) -> bool:
		return entry.get("tier") == t
	)
