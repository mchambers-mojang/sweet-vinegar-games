extends GameStatsScreen

## Blockudoku statistics display

const ScoreHistoryGraph := preload("res://scripts/blockudoku/score_history_graph.gd")


func _get_game_id() -> String:
	return "blockudoku"


func _get_display_name() -> String:
	return "Blockudoku"


func _get_menu_scene_path() -> String:
	return Scenes.BLOCKUDOKU_MENU


func _populate_stats() -> void:
	_add_header("Blockudoku Stats")
	var score_history: Array = _get_score_history()

	var games_played: int = _stats.get_counter("blockudoku", "games_played")
	var high_score: int = _stats.get_counter("blockudoku", "high_score")
	var best_turns: int = _stats.get_counter("blockudoku", "best_turns")
	var total_score: int = _stats.get_counter("blockudoku", "total_score")
	var total_turns: int = _stats.get_counter("blockudoku", "total_turns")
	var total_clears: int = _stats.get_counter("blockudoku", "total_clears")

	_add_stat_row("Games Played", str(games_played))
	_add_stat_row("High Score", str(high_score))
	_add_stat_row("Best Turns", str(best_turns) if best_turns > 0 else "--")

	var avg_turns: float = float(total_turns) / float(games_played) if games_played > 0 else 0.0
	_add_stat_row("Average Turns", "%.1f" % avg_turns if avg_turns > 0 else "--")

	_add_stat_row("Total Score", str(total_score))
	_add_stat_row("Total Turns", str(total_turns))
	_add_stat_row("Total Lines Cleared", str(total_clears))

	var average_score_text := "--"
	if not score_history.is_empty():
		average_score_text = "%.1f" % _compute_average(score_history)
	_add_stat_row("Average Score", average_score_text)

	_add_separator()
	_add_header("Score History (Last 30 Games)")

	if score_history.is_empty():
		_add_stat_row("History", "No completed games yet")
	else:
		var score_graph := ScoreHistoryGraph.new()
		score_graph.custom_minimum_size = Vector2(0, 220)
		score_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		score_graph.set_scores(score_history)
		stats_list.add_child(score_graph)

	_add_separator()


func _get_score_history() -> Array:
	var all_history: Array = _stats.get_history("blockudoku")
	var scores: Array = []
	for entry in all_history:
		if entry is Dictionary and entry.has("score"):
			scores.append(int(entry["score"]))
	return scores
