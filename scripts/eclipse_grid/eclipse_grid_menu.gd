extends GameMenu

## Eclipse Grid main menu — config-driven via assets/menu/eclipse_grid_menu.tres

func _init() -> void:
	config = preload("res://assets/menu/eclipse_grid_menu.tres")


func _get_prefetch_spec() -> Dictionary:
	var sz := _get_current_option_value()
	if sz not in [4, 6, 8, 10]:
		sz = 4
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), sz),
		"seed": puzzle_seed,
		"work": func(is_cancelled: Callable) -> Dictionary:
			return EclipseGridGenerator.generate(sz, puzzle_seed, is_cancelled),
	}
