extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/nonograms_menu.tres")


func _on_menu_ready() -> void:
	super()
	%GalleryButton.text = "Picture gallery   ·   " + %Gallery.progress_text
	%GalleryButton.pressed.connect(_open_gallery)
	%GalleryBack.pressed.connect(_close_gallery)
	%Gallery.resume_requested.connect(_on_continue_pressed)
	%Gallery.level_selected.connect(func(n: int, id: int) -> void:
		_on_new_game_pressed(_start_picture.bind(n, id))
	)


func _open_gallery() -> void:
	%MenuScroll.hide()
	$Illustration.hide()
	%Gallery.open(_choices.selected, _save_adapter.restore_if_resumable())


func _close_gallery() -> void:
	%Gallery.hide()
	$Illustration.show()
	%MenuScroll.show()
	%GalleryButton.grab_focus()


func _start_picture(n: int, id: int) -> void:
	SceneTransition.navigate(config.game_scene_path, func(screen: Node) -> void:
		screen.start_new_game(n, id)
	)


func _get_prefetch_spec() -> Dictionary:
	var n := _get_current_option_value()
	if not (n in NonogramsLogic.SIZES):
		return {}
	var puzzle_seed := NonogramsGenerator.next_seed(n,
			GameStatsManager.get_counters(_get_game_id()), GameStatsManager.get_history(_get_game_id()))
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), n),
		"seed": puzzle_seed,
		"work": func(cancelled: Callable) -> Dictionary:
			return NonogramsGenerator.generate(n, puzzle_seed, cancelled),
	}
