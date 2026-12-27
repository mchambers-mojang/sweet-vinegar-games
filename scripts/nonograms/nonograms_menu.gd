extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/nonograms_menu.tres")


func _get_prefetch_spec() -> Dictionary:
	var n := _get_current_option_value()
	if not (n in NonogramsLogic.SIZES):
		return {}
	var puzzle_seed := NonogramsGenerator.next_seed(n,
			GameStatsManager.get_counters(_get_game_id()), GameStatsManager.get_history(_get_game_id()))
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), n),
		"seed": puzzle_seed,
		"work": func(cancelled: Callable) -> Dictionary:
			return NonogramsGenerator.generate(n, puzzle_seed, cancelled),
	}
