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


func _on_new_game_pressed() -> void:
	var has_game: bool = _save_adapter.has_save() if _save_adapter else GameSaveManager.has_saved_game(_get_game_id())
	if not has_game and not MicroTutorial.has_seen(_get_game_id()):
		MicroTutorial.present(self, _get_game_id(), _start_game)
		return
	super()
