extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/domino_weave_menu.tres")


func _on_new_game_pressed() -> void:
	var has_game: bool = _save_adapter.has_save() if _save_adapter else GameSaveManager.has_saved_game(_get_game_id())
	if not has_game and not MicroTutorial.has_seen(_get_game_id()):
		MicroTutorial.present(self, _get_game_id(), _start_game)
		return
	super()
