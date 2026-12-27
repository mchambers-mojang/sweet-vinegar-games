extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/crosslights_menu.tres")


func _get_help_topic() -> String:
	return "crosslights_detours" if _get_current_option_value() == CrosslightsLogic.DETOURS else config.help_topic


func _get_prefetch_spec() -> Dictionary:
	var tier := _get_current_option_value()
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), tier),
		"seed": puzzle_seed,
		"work": func(cancel: Callable) -> CrosslightsLogic:
			return CrosslightsGenerator.generate(tier, puzzle_seed, cancel),
	}
