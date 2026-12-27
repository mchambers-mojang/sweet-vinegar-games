extends GutTest

## Focused tests for the compact top-right "Surprise Me" Hub button:
## - Existence, visibility, accessibility/tooltip metadata, >= 44×44 touch target,
##   and non-overlapping/non-clipping Header layout at 390×844 and 1280×844.
## - pick_surprise_entry() excludes hidden secret_tap entries (Carom)
##   until unlocked, avoids back-to-back repeats, is deterministic with a seeded
##   RNG, and always yields an entry with an existing menu_scene_path.
## - Pressing %SurpriseButton navigates cleanly and themes identically to
##   %SettingsButton across all 5 palettes (neon, dark, light, custom, custom_light).

const GamePickerScript := preload("res://scripts/game_picker.gd")

const TEST_SAVES_PATH := "user://test_hub_surprise_saves.cfg"
const TEST_SETTINGS_PATH := "user://test_hub_surprise_settings.cfg"

var _orig_saves_path: String
var _orig_settings_path: String
var _orig_setup_complete: bool
var _orig_theme_mode: String
var _orig_custom_palettes: Array
var _orig_custom_index: int
var _orig_reduce_motion: bool
var _orig_shake: bool
var _orig_shock: bool
var _orig_particles: bool
var _orig_ripples: bool
var _orig_saved_effects: Dictionary
var _orig_current_scene: Node
var _orig_nav_stack: Array
var _nav_cleanup_nodes: Array[Node] = []


func before_each() -> void:
	_orig_saves_path = GameSaveManager.save_path
	_orig_settings_path = PlatformSettings.save_path
	_orig_setup_complete = PlayerIdentity.is_setup_complete
	_orig_theme_mode = AppTheme.palette.get_mode()
	_orig_custom_palettes = AppTheme.palette.custom_palettes.duplicate(true)
	_orig_custom_index = AppTheme.palette.active_custom_palette_index
	_orig_reduce_motion = PlatformSettings.reduce_motion
	_orig_shake = PlatformSettings.screen_shake_enabled
	_orig_shock = PlatformSettings.shockwave_enabled
	_orig_particles = PlatformSettings.particle_effects_enabled
	_orig_ripples = PlatformSettings.touch_ripples_enabled
	_orig_saved_effects = PlatformSettings._reduce_motion_saved_effects.duplicate()
	_orig_current_scene = get_tree().current_scene
	_orig_nav_stack = SceneTransition._nav_stack.duplicate()
	_nav_cleanup_nodes.clear()

	GameSaveManager.save_path = TEST_SAVES_PATH
	PlatformSettings.save_path = TEST_SETTINGS_PATH
	_clean_test_files()
	GameSaveManager.clear_all()
	PlayerIdentity.is_setup_complete = true
	AppTheme.set_theme_mode("neon")
	GamePickerScript._last_surprise_id = ""
	SceneTransition.cancel_transition()


func after_each() -> void:
	PuzzlePrefetchCache.clear()
	SceneTransition.cancel_transition()
	for node in _nav_cleanup_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_nav_cleanup_nodes.clear()
	if is_instance_valid(_orig_current_scene):
		get_tree().current_scene = _orig_current_scene
	SceneTransition._nav_stack = _orig_nav_stack

	GamePickerScript._last_surprise_id = ""
	_clean_test_files()
	GameSaveManager.save_path = _orig_saves_path
	PlatformSettings.save_path = _orig_settings_path
	PlayerIdentity.is_setup_complete = _orig_setup_complete
	PlatformSettings.reduce_motion = _orig_reduce_motion
	PlatformSettings.screen_shake_enabled = _orig_shake
	PlatformSettings.shockwave_enabled = _orig_shock
	PlatformSettings.particle_effects_enabled = _orig_particles
	PlatformSettings.touch_ripples_enabled = _orig_ripples
	PlatformSettings._reduce_motion_saved_effects = _orig_saved_effects
	AppTheme.palette.custom_palettes = _orig_custom_palettes.duplicate(true)
	AppTheme.palette.active_custom_palette_index = _orig_custom_index
	AppTheme.set_theme_mode(_orig_theme_mode)


func _clean_test_files() -> void:
	for p in [TEST_SAVES_PATH, TEST_SETTINGS_PATH]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func _spawn_hub(viewport_size := Vector2i(390, 844)) -> Control:
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	add_child_autofree(viewport)
	var hub := load(Scenes.GAME_PICKER).instantiate() as Control
	viewport.add_child(hub)
	return hub


func test_code_opens_practice_from_hub_and_returns_to_hub() -> void:
	PlatformSettings.reduce_motion = true
	SceneTransition._nav_stack.clear()
	var hub := load(Scenes.GAME_PICKER).instantiate() as Control
	_nav_cleanup_nodes.append(hub)
	get_tree().root.add_child(hub)
	get_tree().current_scene = hub
	await wait_process_frames(3)
	hub.get_node("%PuzzleCodeButton").pressed.emit()
	var dialog := hub.find_children("*", "AcceptDialog", true, false).front() as PuzzleCodeDialog
	var field := dialog.find_child("PuzzleCodeInput", true, false) as LineEdit
	field.text = "PIPES-4C-1403"
	field.text_changed.emit(field.text)
	dialog.confirmed.emit()
	await SceneTransition.transition_completed
	var game := get_tree().current_scene as GameScreen
	_nav_cleanup_nodes.append(game)
	await wait_until(game._is_initialized, 4.0)
	assert_eq(game.scene_file_path, Scenes.PIPES_GAME)
	assert_eq(game.puzzle_code().text(), "PIPES-4C-1403")
	assert_false(GameSaveManager.has_saved_game("pipes"))
	game.get_node("%BackButton").pressed.emit()
	await SceneTransition.transition_completed
	_nav_cleanup_nodes.append(get_tree().current_scene)
	assert_eq(get_tree().current_scene.scene_file_path, Scenes.GAME_PICKER)
	assert_true(GameSaveManager.get_recent_played().is_empty())


func test_hidden_game_code_button_refreshes_when_the_same_menu_returns() -> void:
	var menu := load(Scenes.PIPES_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var button := menu.get_node("%PuzzleCodeButton") as Button
	assert_true(button.visible)
	remove_child(menu)
	PlatformSettings.set_section_value("hub", "hidden_games", ["pipes"])
	add_child(menu)
	assert_false(button.visible)
	remove_child(menu)
	PlatformSettings.set_section_value("hub", "hidden_games", [])
	add_child(menu)
	assert_true(button.visible)


func test_hidden_game_keeps_open_practice_restart_and_play_again_but_rejects_new_codes() -> void:
	PlatformSettings.reduce_motion = true
	SceneTransition._nav_stack.clear()
	var code := PuzzleCode.parse("PIPES-4C-1403")
	var game := load(Scenes.PIPES_GAME).instantiate() as GameScreen
	_nav_cleanup_nodes.append(game)
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	game.launch_practice(code, Scenes.GAME_PICKER)
	await wait_until(game._is_initialized, 4.0)
	SceneTransition.push(Scenes.SETTINGS)
	await SceneTransition.transition_completed
	PlatformSettings.set_section_value("hub", "hidden_games", ["pipes"])
	SceneTransition.pop()
	await SceneTransition.transition_completed
	assert_null(PuzzleCode.parse(code.text()))

	for action in ["Restart puzzle", "Play this puzzle again"]:
		var dialog: AcceptDialog
		if action == "Restart puzzle":
			game.get_node("%PauseButton").pressed.emit()
			var paused := game.get_node("%Paused")
			for button: Button in paused.find_children("*", "Button", true, false):
				if button.text == action:
					button.pressed.emit()
					break
			dialog = paused.find_children("*", "ConfirmationDialog", false, false).front()
		else:
			dialog = game.show_completion_dialog("Solved", "Complete", Scenes.PIPES_MENU, Callable())
		dialog.confirmed.emit()
		assert_true(SceneTransition.is_transitioning, action + " should reopen the active practice puzzle")
		if not SceneTransition.is_transitioning:
			return
		await SceneTransition.transition_completed
		game = get_tree().current_scene as GameScreen
		_nav_cleanup_nodes.append(game)
		await wait_until(game._is_initialized, 4.0)
		assert_true(game._is_initialized())
		assert_same(game.puzzle_code(), code)
	assert_false(GameSaveManager.has_saved_game("pipes"))
	assert_null(PuzzleCode.parse(code.text()))


func test_all_hidden_offers_game_order_and_restores_only_selected_games() -> void:
	var order := GameRegistry.default_hub_order()
	order.reverse()
	GameRegistry.save_hub_order(order, order)
	var hub := _spawn_hub(Vector2i(320, 568))
	await wait_process_frames(4)
	var choose := hub.get_node("%ChooseGamesButton") as Button
	assert_true(choose.is_visible_in_tree())
	assert_true(hub.game_scroll.get_global_rect().encloses(choose.get_global_rect()))
	assert_false(hub.surprise_button.visible)
	assert_false(hub.get_node("%PuzzleCodeButton").visible)
	assert_null(hub.pick_surprise_entry())
	assert_null(PuzzleCode.parse("PIPES-4C-1403"))
	(hub._game_buttons.pipes as Button).pressed.emit()
	assert_false(SceneTransition.is_transitioning)

	choose.pressed.emit()
	var dialog := hub.find_children("*", "AcceptDialog", true, false).front() as GameDialog
	var switches := dialog.find_children("*", "CheckButton", true, false)
	assert_eq(switches.size(), order.size())
	for toggle: CheckButton in switches:
		assert_false(toggle.button_pressed)
		if toggle.accessibility_name == "Show Sudoku on Hub":
			toggle.button_pressed = true
	dialog.confirmed.emit()
	await wait_process_frames(3)
	assert_false(choose.is_visible_in_tree())
	assert_true(hub._game_buttons.sudoku.is_visible_in_tree())
	assert_eq(hub.pick_surprise_entry().id, "sudoku")
	assert_true(hub.surprise_button.visible)
	assert_true(hub.get_node("%PuzzleCodeButton").visible)
	assert_eq(GameRegistry.hub_order(), order)
	assert_false(hub._game_buttons.carom.visible)
	hub.get_node("%PuzzleCodeButton").pressed.emit()
	var code := hub.find_children("*", "AcceptDialog", true, false).front() as PuzzleCodeDialog
	assert_false(code._suggestion.visible, "Don't suggest a hidden Pipes puzzle")
	code._fill("PIPES-4C-1403")
	assert_true(code.get_ok_button().disabled)
	code._fill("SUDOKU-0C-42")
	assert_false(code.get_ok_button().disabled)


func test_visibility_survives_order_migration_without_overriding_secret_taps() -> void:
	PlatformSettings.write_section("hub", {
		"game_order": ["pipes", "sudoku"],
		"hidden_games": ["pipes", "pipes", 42, "retired", "carom"],
	})
	var hub := _spawn_hub()
	await wait_process_frames(3)
	assert_eq(GameRegistry.hidden_hub_games(), ["pipes"])
	assert_false(hub._game_buttons.pipes.visible)
	assert_true(hub._game_buttons.nonograms.visible)
	assert_false(hub._game_buttons.carom.visible)
	var carom := GameRegistry.get_entry("carom")
	for i in carom.tap_mouse_count:
		hub._register_secret_tap(carom, float(i) * 0.1, false)
	await wait_process_frames(3)
	var viewport := hub.get_viewport()
	viewport.remove_child(hub)
	PlatformSettings.set_section_value("hub", "hidden_games", ["sudoku"])
	viewport.add_child(hub)
	await wait_process_frames(3)
	assert_true(hub._game_buttons.carom.visible)
	assert_true(hub._game_buttons.pipes.visible)
	assert_not_null(PuzzleCode.parse("PIPES-4C-1403"))
	assert_false(hub._game_buttons.sudoku.visible)
	assert_false(_spawn_hub()._game_buttons.carom.visible)


func test_surprise_button_exists_and_fits_header_without_overlap_at_phone_and_desktop() -> void:
	for vp_size: Vector2i in [Vector2i(320, 640), Vector2i(390, 844), Vector2i(1280, 844)]:
		var hub := _spawn_hub(vp_size)
		await wait_process_frames(4)

		var surprise_btn := hub.get_node_or_null("%SurpriseButton") as Button
		var code_btn := hub.get_node("%PuzzleCodeButton") as Button
		var settings_btn := hub.get_node_or_null("%SettingsButton") as Button
		var title_label := hub.get_node_or_null("%TitleLabel") as Label
		var header := surprise_btn.get_parent() as HBoxContainer if surprise_btn else null

		assert_not_null(surprise_btn, "Hub must expose %%SurpriseButton at %s" % str(vp_size))
		assert_not_null(settings_btn)
		assert_not_null(title_label)
		assert_not_null(header)
		assert_true(surprise_btn.visible, "%%SurpriseButton must be visible at %s" % str(vp_size))
		assert_not_null(surprise_btn.icon, "%%SurpriseButton must have a monochrome icon")
		assert_eq(surprise_btn.accessibility_name, "Surprise Me")
		assert_eq(surprise_btn.tooltip_text, "Surprise Me — pick a random game")
		assert_eq(surprise_btn.get_index(), code_btn.get_index() - 1)
		assert_eq(code_btn.get_index(), settings_btn.get_index() - 1)
		assert_eq(code_btn.accessibility_name, "Enter puzzle code")
		assert_eq(code_btn.size, settings_btn.size)

		assert_gte(surprise_btn.size.x, 44.0, "Touch target width must be >= 44px at %s" % str(vp_size))
		assert_gte(surprise_btn.size.y, 44.0, "Touch target height must be >= 44px at %s" % str(vp_size))
		assert_eq(surprise_btn.size, settings_btn.size,
			"%%SurpriseButton should match %%SettingsButton compact size at %s" % str(vp_size))

		var title_rect := title_label.get_global_rect()
		var surprise_rect := surprise_btn.get_global_rect()
		var settings_rect := settings_btn.get_global_rect()
		var header_rect := header.get_global_rect()

		var title_width := title_label.get_theme_font("font").get_string_size(title_label.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, title_label.get_theme_font_size("font_size")).x
		assert_lte(title_width, title_rect.size.x + 0.5, "Title must fit at %s" % str(vp_size))
		assert_lte(title_rect.end.x, surprise_rect.position.x + 0.5,
			"TitleLabel must not overlap %%SurpriseButton at %s" % str(vp_size))
		assert_lte(surprise_rect.end.x, code_btn.get_global_rect().position.x + 0.5)
		assert_lte(code_btn.get_global_rect().end.x, settings_rect.position.x + 0.5)
		assert_lte(settings_rect.end.x, vp_size.x + 0.5)
		assert_lte(settings_rect.end.x, header_rect.end.x + 1.0,
			"Header action buttons must stay inside Header bounds at %s" % str(vp_size))
		assert_almost_eq(surprise_rect.position.y, settings_rect.position.y, 1.0,
			"%%SurpriseButton and %%SettingsButton must align vertically at %s" % str(vp_size))


func test_pick_surprise_entry_excludes_hidden_secret_tap_entries_until_visible() -> void:
	var hub := _spawn_hub()
	await wait_process_frames(3)

	var secret_ids: Array[String] = []
	for entry: GameEntry in GameRegistry.ENTRIES:
		if entry.unlock_rule == "secret_tap":
			secret_ids.append(entry.id)
			var btn := hub._game_buttons.get(entry.id) as Button
			assert_not_null(btn)
			assert_false(btn.visible, "Secret entry '%s' should start hidden" % entry.id)
	assert_has(secret_ids, "carom")
	assert_false("nonograms" in secret_ids)

	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var seen_ids: Dictionary = {}
	var prev_id := ""
	for _i in 60:
		var picked: GameEntry = hub.pick_surprise_entry(rng)
		assert_not_null(picked)
		assert_false(picked.id in secret_ids,
			"Locked secret_tap entry '%s' must never be picked" % picked.id)
		assert_true((hub._game_buttons[picked.id] as Button).visible)
		assert_false(picked.menu_scene_path.is_empty())
		assert_true(ResourceLoader.exists(picked.menu_scene_path),
			"Picked entry '%s' must have an existing menu_scene_path" % picked.id)
		if not prev_id.is_empty():
			assert_ne(picked.id, prev_id, "pick_surprise_entry must not repeat back-to-back")
		prev_id = picked.id
		seen_ids[picked.id] = true
	assert_gt(seen_ids.size(), 5, "Surprise picker should draw across eligible games")

	for game_id: String in hub._game_buttons:
		(hub._game_buttons[game_id] as Button).visible = (game_id == "nonograms")
	assert_eq(hub.pick_surprise_entry(rng).id, "nonograms")

	# Unlock Carom via secret taps and isolate it to confirm visible secret entries become eligible.
	var carom_entry := GameRegistry.get_entry("carom")
	for tap_index in carom_entry.tap_mouse_count:
		hub._register_secret_tap(carom_entry, float(tap_index) * 0.1, false)
	await wait_process_frames(3)
	assert_true((hub._game_buttons["carom"] as Button).visible)

	for game_id: String in hub._game_buttons:
		(hub._game_buttons[game_id] as Button).visible = (game_id == "carom")
	GamePickerScript._last_surprise_id = ""
	var unlocked_pick: GameEntry = hub.pick_surprise_entry(rng)
	assert_not_null(unlocked_pick)
	assert_eq(unlocked_pick.id, "carom", "Visible unlocked secret_tap entry should be eligible")


func test_pick_surprise_entry_is_deterministic_and_avoids_repeats() -> void:
	var hub := _spawn_hub()
	await wait_process_frames(3)

	var rng_a := RandomNumberGenerator.new()
	rng_a.seed = 98765
	var seq_a: Array[String] = []
	GamePickerScript._last_surprise_id = ""
	for _i in 8:
		seq_a.append(hub.pick_surprise_entry(rng_a).id)

	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 98765
	var seq_b: Array[String] = []
	GamePickerScript._last_surprise_id = ""
	for _i in 8:
		seq_b.append(hub.pick_surprise_entry(rng_b).id)

	assert_eq(seq_a, seq_b, "Same RNG seed and clean history must produce identical picks")

	# With exactly 2 visible games, back-to-back draws must strictly alternate.
	for game_id: String in hub._game_buttons:
		(hub._game_buttons[game_id] as Button).visible = (game_id in ["sudoku", "minesweeper"])
	GamePickerScript._last_surprise_id = ""
	var last_id := ""
	for _i in 10:
		var picked: GameEntry = hub.pick_surprise_entry(rng_a)
		assert_not_null(picked)
		if not last_id.is_empty():
			assert_ne(picked.id, last_id, "With 2 eligible games, draws must strictly alternate")
		last_id = picked.id

	# With exactly 1 visible game, picker still returns that game without failing.
	for game_id: String in hub._game_buttons:
		(hub._game_buttons[game_id] as Button).visible = (game_id == "sudoku")
	for _i in 3:
		var solo: GameEntry = hub.pick_surprise_entry(rng_a)
		assert_not_null(solo)
		assert_eq(solo.id, "sudoku")

	# With 0 visible games, picker safely returns null.
	for game_id: String in hub._game_buttons:
		(hub._game_buttons[game_id] as Button).visible = false
	assert_null(hub.pick_surprise_entry(rng_a))


func test_pressing_surprise_button_themes_and_navigates_across_all_five_palettes() -> void:
	PlatformSettings.reduce_motion = true
	SceneTransition._nav_stack.clear()

	var dark_custom_idx := AppTheme.palette.add_custom_palette(
		"SurpriseDarkCustom",
		Color(0.05, 0.02, 0.10),
		Color(2.0, 1.4, 0.0),
		Color(2.0, 0.2, 1.6),
		Color(2.2, 0.15, 0.15)
	)
	var light_custom_idx := AppTheme.palette.add_custom_palette(
		"SurpriseLightCustom",
		Color(0.96, 0.94, 0.89),
		Color(0.11, 0.42, 0.62),
		Color(0.68, 0.28, 0.12),
		Color(0.76, 0.14, 0.18)
	)

	var themes := [
		{"mode": "neon", "custom_idx": -1},
		{"mode": "dark", "custom_idx": -1},
		{"mode": "light", "custom_idx": -1},
		{"mode": "custom", "custom_idx": dark_custom_idx},
		{"mode": "custom", "custom_idx": light_custom_idx},
	]

	for cfg in themes:
		if int(cfg["custom_idx"]) >= 0:
			AppTheme.palette.active_custom_palette_index = int(cfg["custom_idx"])
		AppTheme.set_theme_mode(str(cfg["mode"]))
		SceneTransition.cancel_transition()

		var hub := load(Scenes.GAME_PICKER).instantiate() as Control
		_nav_cleanup_nodes.append(hub)
		get_tree().root.add_child(hub)
		get_tree().current_scene = hub
		await wait_process_frames(3)

		var surprise_btn := hub.get_node("%SurpriseButton") as Button
		var settings_btn := hub.get_node("%SettingsButton") as Button
		assert_eq(
			surprise_btn.get_theme_color("icon_normal_color"),
			settings_btn.get_theme_color("icon_normal_color"),
			"%%SurpriseButton icon tint must match %%SettingsButton in %s" % str(cfg)
		)
		var surprise_box := surprise_btn.get_theme_stylebox("normal") as StyleBoxFlat
		var settings_box := settings_btn.get_theme_stylebox("normal") as StyleBoxFlat
		assert_eq(surprise_box.bg_color, settings_box.bg_color)
		assert_eq(surprise_box.border_color, settings_box.border_color)

		var bg := Color("080d1d") if MenuStyle.neon() else AppTheme.get_color("background")
		var surface := bg.blend(surprise_box.bg_color)
		var icon_color := surprise_btn.get_theme_color("icon_normal_color")
		assert_gte(ThemePalette.contrast_ratio(icon_color, surface), 4.5,
			"%%SurpriseButton icon contrast must be >= 4.5 in %s" % str(cfg))

		var prior_id: String = GamePickerScript._last_surprise_id
		surprise_btn.pressed.emit()
		assert_true(SceneTransition.is_transitioning,
			"Pressing %%SurpriseButton must trigger SceneTransition.navigate in %s" % str(cfg))
		await SceneTransition.transition_completed

		var picked_id: String = GamePickerScript._last_surprise_id
		assert_false(picked_id.is_empty())
		if not prior_id.is_empty():
			assert_ne(picked_id, prior_id, "Consecutive button presses must not repeat games")

		var picked_entry := GameRegistry.get_entry(picked_id)
		assert_not_null(picked_entry)
		var new_scene := get_tree().current_scene
		assert_not_null(new_scene)
		assert_ne(new_scene, hub)
		assert_eq(new_scene.scene_file_path, picked_entry.menu_scene_path,
			"Pressing %%SurpriseButton must navigate to the picked game's menu scene in %s" % str(cfg))

		PuzzlePrefetchCache.clear()
		_nav_cleanup_nodes.append(new_scene)
		new_scene.queue_free()
		get_tree().current_scene = _orig_current_scene
		await wait_process_frames(2)
