extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/harbor_menu.tres")


func _get_prefetch_spec() -> Dictionary:
	var n := _get_current_option_value()
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key("harbor", n),
		"seed": puzzle_seed,
		"work": func(cancel: Callable) -> HarborPuzzle:
			return HarborGenerator.generate(n, puzzle_seed, cancel),
	}
