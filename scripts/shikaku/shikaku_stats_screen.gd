extends GameStatsScreen

## Shikaku statistics display screen

const SIZE_NAMES := {5: "5×5", 7: "7×7", 8: "8×8", 10: "10×10", 12: "12×12", 15: "15×15"}
const SIZES := [5, 7, 8, 10, 12, 15]


func _get_game_id() -> String:
	return "shikaku"


func _get_display_name() -> String:
	return "Shikaku"


func _get_menu_scene_path() -> String:
	return Scenes.SHIKAKU_MENU


func _populate_stats() -> void:
	_add_overall_section()

	for s in SIZES:
		_add_size_section(s, ShikakuLogic.RULE_SET_STANDARD)

	for s in SIZES:
		_add_size_section(s, ShikakuLogic.RULE_SET_SHAPES)


## Render per-size stats rows for a given mode (Standard or Shapes).
func _add_size_section(s: int, mode: int) -> void:
	var mode_prefix := "shapes_" if mode == ShikakuLogic.RULE_SET_SHAPES else ""
	_add_timed_bucket_section(
		("Shapes " if mode == ShikakuLogic.RULE_SET_SHAPES else "Standard ") + SIZE_NAMES[s],
		_stats.get_counter("shikaku", "best_%ss%d" % [mode_prefix, s]),
		_get_time_history_for_size_mode(s, mode),
		_stats.get_counter("shikaku", "started_%ss%d" % [mode_prefix, s]),
		_stats.get_counter("shikaku", "completed_%ss%d" % [mode_prefix, s]),
		_stats.get_counter("shikaku", "abandoned_%ss%d" % [mode_prefix, s]),
		[],
		true
	)


## Return completed-game times for a given grid size and mode.
## History entries include a "mode" field; entries without it default to Standard.
func _get_time_history_for_size_mode(s: int, mode: int) -> Array:
	return _get_filtered_time_history(func(entry: Dictionary) -> bool:
		var entry_mode: int = entry.get("mode", ShikakuLogic.RULE_SET_STANDARD)
		return entry.get("grid_size") == s and entry_mode == mode
	)
