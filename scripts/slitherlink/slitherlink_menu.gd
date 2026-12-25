extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/slitherlink_menu.tres")


func _get_prefetch_spec() -> Dictionary:
	var tier := _get_current_option_value()
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), tier),
		"seed": puzzle_seed,
		"work": func(cancel_check: Callable) -> SlitherlinkLogic:
			return SlitherlinkGenerator.generate(tier, puzzle_seed, cancel_check),
	}
