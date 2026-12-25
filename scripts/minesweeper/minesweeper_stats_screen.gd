extends GameStatsScreen


func _get_game_id() -> String:
	return "minesweeper"


func _get_display_name() -> String:
	return "Minesweeper"


func _get_menu_scene_path() -> String:
	return Scenes.MINESWEEPER_MENU


func _populate_stats() -> void:
	_add_overall_section()
	for n: int in MinesweeperPuzzle.SIZES:
		var history := _get_filtered_time_history(func(entry: Dictionary) -> bool:
			return entry.get("size") == n
		)
		_add_timed_bucket_section(
			"%s (%d×%d)" % [MinesweeperPuzzle.SIZE_LABELS[n], n, n],
			_stats.get_counter("minesweeper", "best_s%d" % n),
			history,
			_stats.get_counter("minesweeper", "started_s%d" % n),
			_stats.get_counter("minesweeper", "completed_s%d" % n),
			_stats.get_counter("minesweeper", "abandoned_s%d" % n)
		)
