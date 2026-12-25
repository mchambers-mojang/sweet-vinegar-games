extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/minesweeper_menu.tres")


func _get_prefetch_spec() -> Dictionary:
	var n := _get_current_option_value()
	if not (n in MinesweeperPuzzle.SIZES):
		return {}
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), n),
		"seed": puzzle_seed,
		"work": func(is_cancelled: Callable) -> MinesweeperPuzzle:
			return MinesweeperGenerator.generate(n, puzzle_seed, is_cancelled),
	}
