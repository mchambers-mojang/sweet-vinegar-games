extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/aquarium_menu.tres")


func _get_prefetch_spec() -> Dictionary:
	var n := _get_current_option_value()
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), n),
		"seed": puzzle_seed,
		"work": func(is_cancelled: Callable) -> Dictionary:
			return AquariumGenerator.generate(n, puzzle_seed, is_cancelled),
	}
