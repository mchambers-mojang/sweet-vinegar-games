class_name MenuLatency
extends SceneTree

## Use a fresh process and an isolated completed profile. See docs/architecture.md.
## Avoid referencing game classes here: that would warm their scripts before boot.

const DESTINATIONS := {
	"settings": "res://scenes/settings.tscn",
	"achievements": "res://scenes/achievements.tscn",
}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or args[0] not in ["minesweeper", "sudoku", "settings", "achievements"]:
		_fail("Pass -- minesweeper, sudoku, settings or achievements")
		return
	create_timer(30.0).timeout.connect(_fail.bind("Timed out opening " + args[0]))
	_measure(args[0], "--check" in args)


func _fail(message: String) -> void:
	push_error(message)
	quit(1)


func _click(button: Button) -> void:
	if not button.is_visible_in_tree() or button.disabled:
		_fail("Inactive button: " + button.name)
		return
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)


func _usable(transition: Node) -> bool:
	return current_scene.is_node_ready() and not transition.is_transitioning \
			and transition._overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE


func _measure(target: String, check: bool) -> void:
	var transition := root.get_node("SceneTransition")
	await transition.transition_completed
	var hub_time := Time.get_ticks_usec()
	var hub := current_scene
	if hub.name != "GamePicker" or not _usable(transition):
		_fail("Expected a usable Hub; use an isolated profile with setup_complete=true")
		return
	if check:
		for card in hub._game_buttons.values():
			var config = card.entry.menu_config
			if config and not config.game_scene_path.is_empty() and ResourceLoader.has_cached(config.game_scene_path):
				_fail("Game scene loaded before selection: " + config.game_scene_path)
				return
	var button: Button
	var destination: String = DESTINATIONS.get(target, "")
	if target == "settings":
		button = hub.settings_button
	elif target == "achievements":
		button = hub.achievements_button
	else:
		button = hub._game_buttons[target]
		destination = button.entry.menu_scene_path
		hub.game_scroll.ensure_control_visible(button)
	await process_frame
	await process_frame
	var tap := Time.get_ticks_usec()
	_click(button)
	await transition.transition_completed
	var menu_time := Time.get_ticks_usec() - tap
	if not _usable(transition) or current_scene.scene_file_path != destination:
		_fail("Expected a usable " + destination)
		return
	var guide := 0
	if not DESTINATIONS.has(target):
		var start := current_scene.get_node("%NewGameButton") as Button
		current_scene.get_node("%MenuScroll").ensure_control_visible(start)
		await process_frame
		await process_frame
		var new_game := Time.get_ticks_usec()
		_click(start)
		await process_frame
		guide = Time.get_ticks_usec() - new_game
		var tutorial := current_scene.get_node_or_null("_MicroTutorialLayer")
		if not tutorial or not tutorial.active_board:
			_fail("Expected a first-play guide; use a profile without saves or seen tutorials")
			return
	if target == "settings":
		transition.pop.call_deferred()
		await transition.transition_completed
		if current_scene != hub or not _usable(transition):
			_fail("Settings did not restore the Hub")
			return
	if check:
		# A foreign board used to load from both the registry and the tutorial.
		for path in ["res://scripts/blockudoku/blockudoku_replay_adapter.gd",
				"res://scripts/blockudoku/blockudoku_save_adapter.gd",
				"res://scripts/blockudoku/blockudoku_glass.gdshader",
				"res://assets/menu/gallery/blockudoku_banner.webp"]:
			if ResourceLoader.has_cached(path):
				_fail("Loaded unrelated resource: " + path)
				return
	print("BENCH ", JSON.stringify({"target": target, "hub": hub_time / 1e3, "tap": menu_time / 1e3,
			"guide": guide / 1e3, "fade": transition.get_fade_duration() * 1000}))
	quit()
