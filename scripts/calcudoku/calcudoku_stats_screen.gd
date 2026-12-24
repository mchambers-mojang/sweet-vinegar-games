extends GameStatsScreen


func _get_game_id() -> String:
	return "calcudoku"


func _get_display_name() -> String:
	return "Calcudoku"


func _get_menu_scene_path() -> String:
	return Scenes.CALCUDOKU_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for n: int in CalcudokuLogic.SIZES:
		var history := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n
		)
		_add_timed_bucket_section(
			"%d×%d" % [n, n],
			_stats.get_counter("calcudoku", "best_s%d" % n),
			history,
			_stats.get_counter("calcudoku", "started_s%d" % n),
			_stats.get_counter("calcudoku", "completed_s%d" % n),
			_stats.get_counter("calcudoku", "abandoned_s%d" % n)
		)
