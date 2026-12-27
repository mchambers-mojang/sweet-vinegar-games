extends GameMenu


func _init() -> void:
	config = preload("res://assets/menu/nonograms_menu.tres")


func _on_menu_ready() -> void:
	super()
	%GalleryButton.text = "Picture gallery   ·   " + %Gallery.progress_text
	%GalleryButton.pressed.connect(open_gallery)
	%GalleryBack.pressed.connect(_close_gallery)
	%Gallery.resume_requested.connect(_on_continue_pressed)
	%Gallery.level_selected.connect(func(n: int, id: int) -> void:
		_on_new_game_pressed(_start_picture.bind(n, id, %LevelScroll.scroll_vertical))
	)


func open_gallery(n := -1, picture_id := -1, scroll_y := 0) -> void:
	%MenuScroll.hide()
	$Illustration.hide()
	var index := _choices.selected if n == -1 else NonogramsLogic.SIZES.find(n)
	%Gallery.open(index, _save_adapter.restore_if_resumable(), picture_id, scroll_y)


func _close_gallery() -> void:
	%Gallery.hide()
	$Illustration.show()
	%MenuScroll.show()
	%GalleryButton.grab_focus()


func _start_picture(n: int, id: int, scroll_y: int) -> void:
	SceneTransition.navigate(config.game_scene_path, func(screen: Node) -> void:
		screen.start_new_game(n, id, scroll_y)
	)


func _resume_game(data: Dictionary) -> void:
	if %Gallery.visible:
		data["gallery_scroll"] = %LevelScroll.scroll_vertical
	super(data)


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
