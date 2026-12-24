extends GameMenu

## Number Path main menu — config-driven via assets/menu/number_path_menu.tres

const GameScreenScript := preload("res://scripts/number_path/number_path_game_screen.gd")


func _init() -> void:
	config = preload("res://assets/menu/number_path_menu.tres")


func _get_prefetch_spec() -> Dictionary:
	var tier := _get_current_option_value()
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), tier),
		"seed": puzzle_seed,
		"work": func(is_cancelled: Callable) -> Dictionary:
			return GameScreenScript.generate_puzzle_for_tier(
				tier, puzzle_seed, GameScreenScript.GENERATION_BUDGET_MSEC, is_cancelled
			),
	}
