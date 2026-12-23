extends GameStatsScreen

## Sudoku statistics display screen

const DIFFICULTY_NAMES := ["Easy", "Medium", "Hard", "Expert", "Evil"]
const RULE_SET_MINI := 4


func _get_game_id() -> String:
	return "sudoku"


func _get_display_name() -> String:
	return "Sudoku"


func _get_menu_scene_path() -> String:
	return Scenes.SUDOKU_MENU


func _populate_stats() -> void:
	_add_overall_section()

	for d in range(5):
		var won: int = _stats.get_counter("sudoku", "won_d%d" % d)
		var lost: int = _stats.get_counter("sudoku", "lost_d%d" % d)
		_add_timed_bucket_section(
			DIFFICULTY_NAMES[d],
			_stats.get_counter("sudoku", "best_d%d" % d),
			_get_time_history_for_difficulty(d),
			_stats.get_counter("sudoku", "started_d%d" % d),
			_stats.get_counter("sudoku", "completed_d%d" % d),
			_stats.get_counter("sudoku", "abandoned_d%d" % d),
			[["Strict W/L", "%d / %d" % [won, lost]]]
		)

	_add_header("Mini 6×6")
	_add_time_summary(
		_stats.get_counter("sudoku", "best_mini"),
		_get_time_history_for_rule_set(RULE_SET_MINI)
	)
	_add_stat_row("Completed", str(_stats.get_counter("sudoku", "completed_mini")))
	_add_separator()

	# Only show combinations the player has actually finished.
	for extras in range(SudokuVariants.X, SudokuVariants.EXTRA_MASK + 1, SudokuVariants.X):
		for base in [SudokuVariants.STANDARD, SudokuVariants.ANTI_KNIGHT, SudokuVariants.ANTI_KING]:
			var rules: int = base | extras
			for diff in 4:
				var best: int = _stats.get_counter("sudoku", "best_%s_d%d" % [SudokuVariants.mode_prefix(rules), diff])
				if best <= 0:
					continue
				_add_subheader(SudokuVariants.label(rules) + "\n" + DIFFICULTY_NAMES[diff])
				_add_time_summary(best, _get_filtered_time_history(func(entry: Dictionary) -> bool:
					return entry.get("rule_set") == rules and entry.get("difficulty") == diff
				))
				_add_separator()


func _get_time_history_for_difficulty(d: int) -> Array:
	return _get_filtered_time_history(func(entry: Dictionary) -> bool:
		return entry.get("difficulty") == d
	)


func _get_time_history_for_rule_set(rule_set: int) -> Array:
	return _get_filtered_time_history(func(entry: Dictionary) -> bool:
		return entry.get("rule_set", 0) == rule_set
	)
