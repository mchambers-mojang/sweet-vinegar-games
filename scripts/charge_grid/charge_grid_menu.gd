extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/charge_grid_menu.tres")


func _get_prefetch_spec() -> Dictionary:
	var tier := _get_current_option_value()
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), tier),
		"seed": puzzle_seed,
		"work": func(is_cancelled: Callable) -> ChargeGridLogic:
			return ChargeGridGenerator.generate(tier, puzzle_seed, is_cancelled),
	}
