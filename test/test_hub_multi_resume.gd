extends GutTest

## Tests for Multi-Game Resume on the Hub:
## - GameSaveManager recency tracking, legacy migration fallback, and clear_save cleanup
## - Hub UI with 0, 1, and 3 paused games (hero card, toggle pill, drawer rows,
##   live board previews, timer-setting reactivity, Resume launch, Quit confirmation,
##   live dismissal updates, and gallery "Paused" badges)
## - MenuScroll mouse-drag compatibility (MOUSE_FILTER_PASS across drawer controls)
## - Responsive layout bounds at portrait (390×844) and wide desktop (1280×844)
## - Palette switching across Neon, Dark, Light, Dark Custom, and Light Custom themes

const GameCard := preload("res://scripts/menu/game_card.gd")

const TEST_SAVES_PATH := "user://test_hub_multi_resume_saves.cfg"
const TEST_STATS_PATH := "user://test_hub_multi_resume_stats.cfg"
const TEST_SETTINGS_PATH := "user://test_hub_multi_resume_settings.cfg"
const TEST_REPLAY_PATH := "user://test_hub_multi_resume_active_replay.json"
const TEST_REPLAY_DIR := "user://test_hub_multi_resume_replays"
const TEST_REPLAY_INDEX := "user://test_hub_multi_resume_replays_index.json"

var _orig_saves_path: String
var _orig_stats_path: String
var _orig_settings_path: String
var _orig_replay_path: String
var _orig_replay_dir: String
var _orig_replay_index: String
var _orig_show_timer: bool
var _orig_setup_complete: bool
var _orig_theme_mode: String
var _orig_custom_palettes: Array
var _orig_custom_index: int


class _SpyMenuConfig extends MenuConfig:
	var resumed_payloads: Array[Dictionary] = []
	var resume_preview: Control

	func resume_game(data: Dictionary, preview: Control = null) -> void:
		resumed_payloads.append(data.duplicate(true))
		resume_preview = preview


func before_each() -> void:
	_orig_saves_path = GameSaveManager.save_path
	_orig_stats_path = GameStatsManager.save_path
	_orig_settings_path = PlatformSettings.save_path
	_orig_replay_path = ReplaySystem.active_replay_path
	_orig_replay_dir = ReplaySystem.replays_dir
	_orig_replay_index = ReplaySystem.index_path
	_orig_show_timer = PlatformSettings.show_timer
	_orig_setup_complete = PlayerIdentity.is_setup_complete
	_orig_theme_mode = AppTheme.palette.get_mode()
	_orig_custom_palettes = AppTheme.palette.custom_palettes.duplicate(true)
	_orig_custom_index = AppTheme.palette.active_custom_palette_index

	GameSaveManager.save_path = TEST_SAVES_PATH
	GameStatsManager.save_path = TEST_STATS_PATH
	PlatformSettings.save_path = TEST_SETTINGS_PATH
	ReplaySystem.active_replay_path = TEST_REPLAY_PATH
	ReplaySystem.replays_dir = TEST_REPLAY_DIR
	ReplaySystem.index_path = TEST_REPLAY_INDEX

	_clean_test_files()
	GameStatsManager.clear_all()
	PlatformSettings.show_timer = true
	PlayerIdentity.is_setup_complete = true
	AppTheme.set_theme_mode("neon")


func after_each() -> void:
	if ReplaySystem.has_active_session():
		ReplaySystem.finish_session("abandoned", 0, 0.0)
	_clean_test_files()

	GameSaveManager.save_path = _orig_saves_path
	GameStatsManager.save_path = _orig_stats_path
	PlatformSettings.save_path = _orig_settings_path
	ReplaySystem.active_replay_path = _orig_replay_path
	ReplaySystem.replays_dir = _orig_replay_dir
	ReplaySystem.index_path = _orig_replay_index
	PlatformSettings.show_timer = _orig_show_timer
	PlayerIdentity.is_setup_complete = _orig_setup_complete
	AppTheme.palette.custom_palettes = _orig_custom_palettes.duplicate(true)
	AppTheme.palette.active_custom_palette_index = _orig_custom_index
	AppTheme.set_theme_mode(_orig_theme_mode)


func _clean_test_files() -> void:
	GameSaveManager.clear_all()
	for p in [TEST_STATS_PATH, TEST_SETTINGS_PATH, TEST_REPLAY_PATH, TEST_REPLAY_INDEX]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	if DirAccess.dir_exists_absolute(TEST_REPLAY_DIR):
		var d := DirAccess.open(TEST_REPLAY_DIR)
		if d:
			d.list_dir_begin()
			var fname := d.get_next()
			while not fname.is_empty():
				if not d.current_is_dir():
					d.remove(fname)
				fname = d.get_next()
			d.list_dir_end()
		DirAccess.remove_absolute(TEST_REPLAY_DIR)


# --- Fixture Helpers ---

func _make_aquarium(elapsed := 148.0) -> Dictionary:
	var logic := AquariumLogic.new()
	logic.setup(AquariumGenerator.generate(5, 42))
	logic.tap(0)
	var save := logic.serialize()
	save["random_seed"] = 42
	save["elapsed_time"] = elapsed
	return save


func _make_bridges(tier := 1, elapsed := 212.0, replay_id := "") -> Dictionary:
	var logic := BridgesGenerator.generate(tier, 23)
	var save := logic.serialize()
	save.merge({
		"random_seed": 23,
		"elapsed_time": elapsed,
		"replay_id": replay_id,
	})
	return save


func _make_shikaku(elapsed := 64.0, mode := ShikakuLogic.RULE_SET_STANDARD, replay_id := "") -> Dictionary:
	var gen := ShikakuGenerator.generate(10, 10, 77, mode)
	var anchors: Dictionary = gen.get("anchors", {})
	var ser_anchors: Dictionary = {}
	for k in anchors:
		ser_anchors["%d,%d" % [k.x, k.y]] = anchors[k]
	return {
		"width": 10,
		"height": 10,
		"mode": mode,
		"anchors": ser_anchors,
		"placed_rects": [{"x": 0, "y": 0, "w": 2, "h": 2}],
		"elapsed_time": elapsed,
		"replay_id": replay_id,
		"is_completed": false,
	}


func _spawn_hub(viewport_size := Vector2i(390, 844)) -> Control:
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	add_child_autofree(viewport)
	var hub := load(Scenes.GAME_PICKER).instantiate() as Control
	viewport.add_child(hub)
	return hub


# ===========================================================================
# 1. GameSaveManager recency tracking & migration fallback
# ===========================================================================

func test_save_manager_tracks_recent_played_order_and_deduplicates() -> void:
	GameSaveManager.save_game("shikaku", {"k": 1}, true)
	GameSaveManager.save_game("bridges", {"k": 2}, true)
	GameSaveManager.save_game("aquarium", {"k": 3}, true)
	assert_eq(GameSaveManager.get_last_played(), "aquarium")
	assert_eq(GameSaveManager.get_recent_played(), ["aquarium", "bridges", "shikaku"])

	# Re-playing an older game promotes it to index 0 without duplicating.
	GameSaveManager.save_game("shikaku", {"k": 4}, true)
	assert_eq(GameSaveManager.get_last_played(), "shikaku")
	assert_eq(GameSaveManager.get_recent_played(), ["shikaku", "aquarium", "bridges"])

	# Untracked save (mark_played = false) must not alter recency order or last_played.
	GameSaveManager.save_game("bridges", {"k": 5}, false)
	assert_eq(GameSaveManager.get_last_played(), "shikaku")
	assert_eq(GameSaveManager.get_recent_played(), ["shikaku", "aquarium", "bridges"])


func test_save_manager_falls_back_from_legacy_config_without_recent_played() -> void:
	# Simulate an older game_saves.cfg written before _hub/recent_played existed.
	var cfg := ConfigFile.new()
	cfg.set_value("sudoku", "_version", 1)
	cfg.set_value("sudoku", "score", 1)
	cfg.set_value("aquarium", "_version", 1)
	cfg.set_value("aquarium", "size", 5)
	cfg.set_value("shikaku", "_version", 1)
	cfg.set_value("shikaku", "width", 10)
	cfg.set_value(GameSaveManager.HUB_SECTION, GameSaveManager.LAST_PLAYED, "aquarium")
	assert_eq(cfg.save(TEST_SAVES_PATH), OK)

	var recent := GameSaveManager.get_recent_played()
	assert_eq(recent[0], "aquarium", "last_played must lead when recent_played is absent")
	assert_has(recent, "sudoku")
	assert_has(recent, "shikaku")
	assert_eq(recent.size(), 3)

	# Playing a new game seeds recent_played with prior last_played so recency isn't lost.
	GameSaveManager.save_game("bridges", {"k": 9}, true)
	var after_play := GameSaveManager.get_recent_played()
	assert_eq(after_play[0], "bridges")
	assert_eq(after_play[1], "aquarium")
	assert_eq(after_play.size(), 4)


func test_save_manager_falls_back_when_hub_section_is_absent() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("aquarium", "_version", 1)
	cfg.set_value("shikaku", "_version", 1)
	assert_eq(cfg.save(TEST_SAVES_PATH), OK)

	var recent := GameSaveManager.get_recent_played()
	assert_eq(recent.size(), 2)
	assert_has(recent, "aquarium")
	assert_has(recent, "shikaku")


func test_save_manager_clear_save_removes_from_recent_played_and_preserves_last_played_contract() -> void:
	GameSaveManager.save_game("shikaku", {"k": 1}, true)
	GameSaveManager.save_game("bridges", {"k": 2}, true)
	GameSaveManager.save_game("aquarium", {"k": 3}, true)

	# Clearing a non-primary save removes only that id and keeps last_played intact.
	GameSaveManager.clear_save("bridges")
	assert_eq(GameSaveManager.get_last_played(), "aquarium")
	assert_eq(GameSaveManager.get_recent_played(), ["aquarium", "shikaku"])

	# Clearing the last_played game clears last_played while leaving older paused games in recent_played.
	GameSaveManager.clear_save("aquarium")
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_eq(GameSaveManager.get_recent_played(), ["shikaku"])

	GameSaveManager.clear_save("shikaku")
	assert_eq(GameSaveManager.get_recent_played(), [])


# ===========================================================================
# 2. Hub with 0, 1, and 3 paused games
# ===========================================================================

func test_hub_with_zero_paused_games_shows_no_resume_or_badges() -> void:
	var hub := _spawn_hub()
	await wait_process_frames(3)

	assert_null(hub.resume_button)
	assert_null(hub.resume_drawer)
	for card in hub._game_buttons.values():
		assert_false((card as GameCard).in_progress)


func test_hub_with_one_paused_game_shows_hero_and_gallery_badge_only() -> void:
	GameSaveManager.save_game("aquarium", _make_aquarium(), true)
	var hub := _spawn_hub()
	await wait_process_frames(3)

	assert_not_null(hub.resume_button)
	assert_eq(hub.resume_button.entry.id, "aquarium")
	assert_eq(hub.resume_button.get_index(), 0)
	assert_null(hub.resume_drawer)
	assert_true((hub._game_buttons["aquarium"] as GameCard).in_progress)
	assert_eq((hub._game_buttons["aquarium"] as GameCard).accessibility_name, "Aquarium, in progress")
	assert_false((hub._game_buttons["bridges"] as GameCard).in_progress)


func test_cancelled_resume_returns_the_same_miniature_to_the_hub() -> void:
	GameSaveManager.save_game("bridges", _make_bridges(), true)
	var hub := _spawn_hub()
	await wait_process_frames(3)
	var old_motion := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	SceneTransition.cancel_transition()
	var preview: Control = hub.resume_button._preview
	var initial := preview.get_transform()
	var overlay_children := SceneTransition._overlay.get_child_count()
	hub.resume_button.pressed.emit()
	assert_same(SceneTransition._preview, preview)
	SceneTransition._tween.custom_step(0.075)
	assert_lt(preview.rotation, initial.get_rotation())
	assert_gt(preview.scale.x, initial.get_scale().x)
	SceneTransition._tween.custom_step(0.5)
	SceneTransition.cancel_transition()
	assert_same(preview.get_parent(), hub.resume_button)
	assert_true(preview.get_transform().is_equal_approx(initial))
	assert_false(SceneTransition.is_transitioning)
	await wait_process_frames(3)
	assert_eq(SceneTransition._overlay.get_child_count(), overlay_children, "Cancel also removes the slow-load notice")
	PlatformSettings.reduce_motion = true
	hub.resume_button.pressed.emit()
	assert_null(SceneTransition._preview)
	SceneTransition.cancel_transition()
	PlatformSettings.reduce_motion = old_motion


func test_continue_lands_on_the_playable_grid_not_the_tray_or_keypad(id = use_parameters(["domino_weave", "calcudoku"])) -> void:
	var data: Dictionary
	if id == "domino_weave":
		data = DominoWeaveGenerator.new().generate(8, 42).serialize()
	else:
		var puzzle := CalcudokuGenerator.generate(4, 42)
		var model := CalcudokuLogic.new()
		model.setup(4, puzzle.cages, puzzle.solution)
		data = model.serialize()
	data.merge({"elapsed_time": 14.0, "random_seed": 42})
	GameSaveManager.save_game(id, data, true)
	var menu := load(GameRegistry.get_entry(id).menu_scene_path).instantiate() as GameMenu
	get_tree().root.add_child(menu)
	await wait_process_frames(3)
	var miniature = menu.get_node("%Preview").get_child(0).get_child(0)
	var original_size: Vector2 = miniature.size
	var sizes: Array[Vector2] = []
	miniature.resized.connect(func() -> void: sizes.append(miniature.size))
	var previous := get_tree().current_scene
	var stack := SceneTransition._nav_stack.duplicate()
	var reduced := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	SceneTransition.cancel_transition()
	SceneTransition._nav_stack.clear()
	get_tree().current_scene = menu
	menu.get_node("%ContinueButton").pressed.emit()
	assert_same(SceneTransition._preview, miniature.get_parent())
	await SceneTransition.transition_completed
	# The finished preview remains available until the end of this frame.
	var landed: Rect2 = miniature.get_global_transform_with_canvas() * miniature.grid_rect()
	var game = get_tree().current_scene
	await wait_process_frames(2)
	var live: Rect2 = game.board.get_global_transform_with_canvas() * game.board.grid_rect()
	assert_true(landed.is_equal_approx(live), "%s: %s vs %s" % [id, landed, live])
	assert_true(sizes.is_empty(), "Scale the %s preview from %s without reflowing every frame: %s" % [id, original_size, sizes])
	assert_false(is_instance_valid(miniature))
	get_tree().current_scene = previous
	game.queue_free()
	SceneTransition._nav_stack = stack
	PlatformSettings.reduce_motion = reduced


func test_new_puzzles_join_a_custom_hub_without_displacing_resume_or_restoring_hidden_games() -> void:
	var old_order := GameRegistry.default_hub_order()
	old_order.erase("crosslights")
	old_order.erase("parcel_post")
	old_order.reverse()
	GameRegistry.save_hub_order(old_order, ["bridges"])
	GameSaveManager.save_game("aquarium", _make_aquarium(), true)
	GameSaveManager.save_game("bridges", _make_bridges(), true)

	var hub := _spawn_hub()
	await wait_process_frames(3)
	var added: Array[String] = []
	for i in 2:
		var card := hub.game_buttons_container.get_child(i) as GameCard
		assert_true(card.is_visible_in_tree())
		added.append(card.entry.id)
	added.sort()
	assert_eq(added, ["crosslights", "parcel_post"])
	assert_eq(GameRegistry.hub_order().slice(2), old_order)
	assert_false(hub._game_buttons.bridges.visible)
	assert_eq(hub.resume_button.entry.id, "aquarium")
	assert_null(hub.resume_drawer)
	assert_eq(GameSaveManager.get_recent_played(), ["bridges", "aquarium"])


func test_return_from_settings_filters_and_restores_resume_without_touching_game_data() -> void:
	var replay_id := ReplaySystem.start_session("shikaku", 77, {"width": 10, "height": 10})
	GameSaveManager.save_game("shikaku", _make_shikaku(64.0, 0, replay_id), true)
	GameSaveManager.save_game("bridges", _make_bridges(), true)
	GameSaveManager.save_game("aquarium", _make_aquarium(), true)
	GameStatsManager.record("aquarium", {"time": 61.0, "size": 5})
	GameStatsManager.set_counter("aquarium", "games_won", 1)
	var saves := FileAccess.get_file_as_bytes(TEST_SAVES_PATH)
	var hub := _spawn_hub()
	var viewport := hub.get_viewport()
	await wait_process_frames(3)
	hub.resume_drawer.set_expanded(true, false)
	viewport.remove_child(hub)
	PlatformSettings.set_section_value("hub", "hidden_games", ["aquarium"])
	viewport.add_child(hub)
	await wait_process_frames(3)
	assert_false(hub._game_buttons.aquarium.visible)
	assert_false(hub._game_buttons.aquarium.in_progress)
	assert_eq(hub.resume_button.entry.id, "bridges")
	assert_eq(hub.resume_drawer.row_count(), 1)
	assert_false(hub.resume_drawer.get_row("shikaku").is_empty())
	assert_true(AchievementCatalog.is_available("aquarium_first_win"))
	assert_has(GameRegistry.get_replay_supported_game_ids(), "aquarium")
	var summary := CollectionStatsScreen.compute_collection_summary()
	assert_eq(summary.total_solved, 1)
	assert_eq(summary.recent_solves[0].game_id, "aquarium")

	viewport.remove_child(hub)
	PlatformSettings.set_section_value("hub", "hidden_games", ["aquarium", "shikaku"])
	viewport.add_child(hub)
	await wait_process_frames(3)
	assert_eq(hub.resume_button.entry.id, "bridges")
	assert_false(hub.resume_drawer.visible)
	assert_eq(hub.resume_drawer.row_count(), 0)
	viewport.remove_child(hub)
	PlatformSettings.set_section_value("hub", "hidden_games", ["aquarium", "bridges", "shikaku"])
	viewport.add_child(hub)
	await wait_process_frames(3)
	assert_null(hub.resume_button)
	assert_null(hub.resume_drawer)
	assert_true(hub._resumables.is_empty())
	assert_true(ReplaySystem.is_recording(replay_id))
	assert_eq(FileAccess.get_file_as_bytes(TEST_SAVES_PATH), saves)

	viewport.remove_child(hub)
	PlatformSettings.set_section_value("hub", "hidden_games", [])
	viewport.add_child(hub)
	await wait_process_frames(3)
	assert_eq(hub.resume_button.entry.id, "aquarium")
	assert_true(hub._game_buttons.aquarium.in_progress)
	assert_eq(hub.resume_drawer.row_count(), 2)
	assert_eq(GameSaveManager.get_recent_played(), ["aquarium", "bridges", "shikaku"])
	assert_eq(FileAccess.get_file_as_bytes(TEST_SAVES_PATH), saves)


func test_hub_with_three_paused_games_orders_by_recency_toggles_drawer_and_renders_previews() -> void:
	GameSaveManager.save_game("shikaku", _make_shikaku(64.0), true)
	GameSaveManager.save_game("bridges", _make_bridges(1, 212.0), true)
	GameSaveManager.save_game("aquarium", _make_aquarium(148.0), true)

	var hub := _spawn_hub()
	await wait_process_frames(4)

	# Hero card is the most recently played game.
	assert_not_null(hub.resume_button)
	assert_eq(hub.resume_button.entry.id, "aquarium")
	assert_eq(hub.resume_button.get_index(), 0)

	# Drawer starts collapsed with sleek toggle pill.
	assert_not_null(hub.resume_drawer)
	assert_true(hub.resume_drawer.visible)
	assert_false(hub.resume_drawer.is_expanded)
	assert_false(hub.resume_drawer.drawer_panel.visible)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	hub.get_viewport().push_input(escape, true)
	assert_false(hub.resume_drawer.is_expanded, "Escape must not open a closed drawer")
	hub.resume_drawer.set_expanded(true, false)
	hub.get_viewport().push_input(escape, true)
	assert_false(hub.resume_drawer.is_expanded, "Escape closes the drawer without quitting a game")
	assert_eq(hub.resume_drawer.row_count(), 2)
	assert_gte(hub.resume_drawer.toggle_button.custom_minimum_size.y, 44.0)
	assert_eq(hub.resume_drawer._toggle_label.text, "+2 more paused")
	assert_eq(hub.resume_drawer.toggle_button.accessibility_name, "Show 2 more paused games")

	# Gallery cards reflect all 3 paused games with subtle badges.
	for id in ["aquarium", "bridges", "shikaku"]:
		assert_true((hub._game_buttons[id] as GameCard).in_progress, "%s card should show in-progress badge" % id)
	assert_false((hub._game_buttons["slitherlink"] as GameCard).in_progress)

	# Expand drawer via toggle press.
	hub.resume_drawer.toggle_button.pressed.emit()
	await wait_process_frames(3)
	assert_true(hub.resume_drawer.is_expanded)
	assert_true(hub.resume_drawer.drawer_panel.visible)
	assert_eq(hub.resume_drawer.toggle_button.accessibility_name, "Hide 2 more paused games")
	assert_eq(hub.resume_drawer.row_count(), 2)

	# Rows are ordered by recency: bridges first, shikaku second.
	var drawer: HubResumeDrawer = hub.resume_drawer
	var bridges_row: Dictionary = drawer.get_row("bridges")
	var shikaku_row: Dictionary = drawer.get_row("shikaku")
	assert_false(bridges_row.is_empty())
	assert_false(shikaku_row.is_empty())
	assert_lt(bridges_row["row"].get_index(), shikaku_row["row"].get_index())

	# Each row has a real scaled board preview and live GameCard.save_details().
	assert_not_null(bridges_row["preview"])
	assert_almost_eq((bridges_row["preview"] as Panel).scale.x, 48.0 / GameCard.PREVIEW_SIZE, 0.001)
	assert_true((bridges_row["preview"] as Panel).get_child(0) is BridgesBoard)
	assert_eq((bridges_row["title_label"] as Label).text, "Bridges")
	assert_true((bridges_row["details_label"] as Label).text.contains("Challenge"))
	assert_true((bridges_row["details_label"] as Label).text.contains("03:32"))

	assert_not_null(shikaku_row["preview"])
	assert_true((shikaku_row["preview"] as Panel).get_child(0) is ShikakuBoard)
	assert_eq((shikaku_row["title_label"] as Label).text, "Shikaku")
	assert_true((shikaku_row["details_label"] as Label).text.contains("10×10"))
	assert_true((shikaku_row["details_label"] as Label).text.contains("01:04"))

	# Toggling PlatformSettings.show_timer updates drawer row details & accessibility names live.
	PlatformSettings.show_timer = false
	PlatformSettings.settings_changed.emit()
	assert_false((bridges_row["details_label"] as Label).text.contains("03:32"))
	assert_false((bridges_row["resume_button"] as Button).accessibility_name.contains("03:32"))
	assert_eq((shikaku_row["details_label"] as Label).text, "10×10")

	PlatformSettings.show_timer = true
	PlatformSettings.settings_changed.emit()
	assert_true((bridges_row["details_label"] as Label).text.contains("03:32"))

	# Collapse drawer via toggle press.
	hub.resume_drawer.toggle_button.pressed.emit()
	await wait_process_frames(2)
	assert_false(hub.resume_drawer.is_expanded)
	assert_false(hub.resume_drawer.drawer_panel.visible)


func test_hub_drawer_resume_launches_chosen_secondary_game() -> void:
	var bridges_save := _make_bridges(1, 212.0)
	GameSaveManager.save_game("shikaku", _make_shikaku(64.0), true)
	GameSaveManager.save_game("bridges", bridges_save, true)
	GameSaveManager.save_game("aquarium", _make_aquarium(148.0), true)

	var hub := _spawn_hub()
	await wait_process_frames(3)
	hub.resume_drawer.set_expanded(true, false)

	var spy_cfg := _SpyMenuConfig.new()
	spy_cfg.game_id = "bridges"
	var drawer: HubResumeDrawer = hub.resume_drawer
	var bridges_row: Dictionary = drawer.get_row("bridges")
	var orig_entry := bridges_row["entry"] as GameEntry
	var orig_cfg := orig_entry.menu_config
	orig_entry.menu_config = spy_cfg

	(bridges_row["resume_button"] as Button).pressed.emit()
	orig_entry.menu_config = orig_cfg

	assert_eq(spy_cfg.resumed_payloads.size(), 1, "Tapping secondary row Resume must call entry.menu_config.resume_game")
	assert_not_null(spy_cfg.resume_preview)
	assert_eq(int(spy_cfg.resumed_payloads[0].get("tier", -1)), 1)
	assert_almost_eq(float(spy_cfg.resumed_payloads[0].get("elapsed_time", 0.0)), 212.0, 0.01)


func test_hub_drawer_quit_confirms_abandons_stats_and_replay_and_updates_live() -> void:
	var shikaku_replay_id := ReplaySystem.start_session("shikaku", 77, {"width": 10, "height": 10})
	GameSaveManager.save_game("shikaku", _make_shikaku(64.0, ShikakuLogic.RULE_SET_STANDARD, shikaku_replay_id), true)
	GameSaveManager.save_game("bridges", _make_bridges(1, 212.0, "other_replay"), true)
	GameSaveManager.save_game("aquarium", _make_aquarium(148.0), true)

	GameStatsManager.set_counter("bridges", "current_streak", 4)
	GameStatsManager.set_counter("general", "current_win_streak", 7)

	var hub := _spawn_hub()
	await wait_process_frames(3)
	hub.resume_drawer.set_expanded(true, false)
	await wait_process_frames(2)

	# Clicking Quit on Bridges opens a destructive confirmation dialog; Cancel keeps everything intact.
	var bridges_quit := hub.resume_drawer.get_row("bridges")["quit_button"] as Button
	bridges_quit.pressed.emit()
	await wait_process_frames(2)
	var dialog := hub.find_children("*", "ConfirmationDialog", false, false).back() as ConfirmationDialog
	assert_not_null(dialog, "Quit button must open ConfirmationDialog")
	assert_eq(dialog.title, "Quit Bridges?")
	dialog.canceled.emit()
	await wait_process_frames(2)
	assert_true(GameSaveManager.has_saved_game("bridges"), "Canceling quit must keep save")
	assert_eq(hub.resume_drawer.row_count(), 2)

	# Confirming Quit on Bridges clears only Bridges, records abandon stats, keeps Shikaku's active replay.
	bridges_quit.pressed.emit()
	await wait_process_frames(2)
	dialog = hub.find_children("*", "ConfirmationDialog", false, false).back() as ConfirmationDialog
	assert_not_null(dialog)
	dialog.confirmed.emit()
	await wait_process_frames(3)

	assert_false(GameSaveManager.has_saved_game("bridges"))
	assert_true(GameSaveManager.has_saved_game("aquarium"))
	assert_true(GameSaveManager.has_saved_game("shikaku"))
	assert_eq(GameStatsManager.get_counter("bridges", "abandoned_t1"), 1)
	assert_eq(GameStatsManager.get_counter("bridges", "current_streak"), 0)
	assert_eq(GameStatsManager.get_counter("general", "current_win_streak"), 0)
	assert_true(ReplaySystem.is_recording(shikaku_replay_id), "Quitting Bridges must not close Shikaku's active replay")
	assert_false((hub._game_buttons["bridges"] as GameCard).in_progress)
	assert_true((hub._game_buttons["shikaku"] as GameCard).in_progress)
	assert_eq(hub.resume_drawer.row_count(), 1)
	assert_eq(hub.resume_drawer._toggle_label.text, "+1 more paused")
	assert_true(hub.resume_drawer.get_row("bridges").is_empty())

	# Confirming Quit on Shikaku abandons its active replay, clears its save, and hides the drawer (1 game left).
	var shikaku_quit := hub.resume_drawer.get_row("shikaku")["quit_button"] as Button
	shikaku_quit.pressed.emit()
	await wait_process_frames(2)
	dialog = hub.find_children("*", "ConfirmationDialog", false, false).back() as ConfirmationDialog
	assert_not_null(dialog)
	assert_eq(dialog.title, "Quit Shikaku?")
	dialog.confirmed.emit()
	await wait_process_frames(3)

	assert_false(GameSaveManager.has_saved_game("shikaku"))
	assert_eq(GameStatsManager.get_counter("shikaku", "abandoned_s10"), 1)
	assert_false(ReplaySystem.is_recording(shikaku_replay_id), "Quitting Shikaku must finalize its active replay")
	assert_false((hub._game_buttons["shikaku"] as GameCard).in_progress)
	assert_false(hub.resume_drawer.visible, "Drawer must hide once only 1 paused game remains")
	assert_not_null(hub.resume_button)
	assert_eq(hub.resume_button.entry.id, "aquarium")
	assert_true((hub._game_buttons["aquarium"] as GameCard).in_progress)


func test_failed_quit_or_replacement_keeps_the_board_replay_and_streak() -> void:
	var replay_id := ReplaySystem.start_session("bridges", 23, {"tier": 1})
	GameSaveManager.save_game("bridges", _make_bridges(1, 212.0, replay_id), true)
	GameSaveManager.save_game("aquarium", _make_aquarium(), true)
	GameStatsManager.set_counter("general", "current_win_streak", 7)
	var hub := _spawn_hub()
	var menu := load(Scenes.BRIDGES_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	await wait_process_frames(3)
	hub.resume_drawer.set_expanded(true, false)
	assert_eq(DirAccess.make_dir_absolute(TEST_SAVES_PATH + ".tmp"), OK)
	hub.resume_drawer.get_row("bridges").quit_button.pressed.emit()
	var dialog := hub.find_children("*", "ConfirmationDialog", false, false).back() as ConfirmationDialog
	dialog.confirmed.emit()
	await wait_process_frames(2)
	var starts := []
	menu._on_new_game_pressed(func() -> void: starts.append(true))
	dialog = menu.find_children("*", "ConfirmationDialog", false, false).back() as ConfirmationDialog
	dialog.confirmed.emit()
	await wait_process_frames(2)
	assert_eq(DirAccess.remove_absolute(TEST_SAVES_PATH + ".tmp"), OK)
	var notice := GameSaveManager.get_node("SaveNotice") as CanvasLayer
	var messages := notice.find_children("*", "Label", true, false)
	assert_eq(messages.size(), 1)
	assert_string_contains(messages[0].text, "Couldn't save")
	assert_true(get_viewport().get_visible_rect().encloses(messages[0].get_global_rect()))
	assert_true(starts.is_empty())
	assert_false(menu.has_node(MicroTutorial.LAYER_NAME))
	assert_eq(hub.resume_drawer.row_count(), 1)
	assert_true(hub._game_buttons.bridges.in_progress)
	assert_true(menu.get_node("%SavedGameRow").visible)
	assert_true(ReplaySystem.is_recording(replay_id))
	assert_eq(GameStatsManager.get_counter("bridges", "abandoned_t1"), 0)
	assert_eq(GameStatsManager.get_counter("general", "current_win_streak"), 7)
	assert_eq(GameSaveManager.get_recent_played(), ["aquarium", "bridges"])


func test_menu_quit_does_not_clear_a_different_board_after_confirmation() -> void:
	GameSaveManager.save_game("bridges", _make_bridges(), true)
	var menu := load(Scenes.BRIDGES_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	menu.get_node("%QuitButton").pressed.emit()
	var dialog := menu.find_children("*", "ConfirmationDialog", false, false).back() as ConfirmationDialog
	GameSaveManager.save_game("bridges", _make_bridges(0), true)
	dialog.confirmed.emit()
	assert_false(SceneTransition.is_transitioning)
	assert_eq(GameSaveManager.load_game("bridges").tier, 0)
	assert_eq(GameStatsManager.get_counter("bridges", "abandoned_t1"), 0)
	assert_eq(GameStatsManager.get_counter("bridges", "abandoned_t0"), 0)


func test_menu_config_record_abandon_handles_mode_aware_games() -> void:
	var shikaku_cfg := GameRegistry.get_entry("shikaku").menu_config
	shikaku_cfg.record_abandon({"width": 10, "mode": ShikakuLogic.RULE_SET_SHAPES})
	assert_eq(GameStatsManager.get_counter("shikaku", "abandoned_shapes_s10"), 1)
	shikaku_cfg.record_abandon({"width": 7, "mode": ShikakuLogic.RULE_SET_PERIMETERS})
	assert_eq(GameStatsManager.get_counter("shikaku", "abandoned_perimeter_s7"), 1)

	var crown_cfg := GameRegistry.get_entry("crown_grid").menu_config
	crown_cfg.record_abandon({"tier": 1, "rule_set": CrownGridLogic.RULE_DOUBLE})
	assert_eq(GameStatsManager.get_counter("crown_grid", "abandoned_double_t1"), 1)
	crown_cfg.record_abandon({"tier": 2, "rule_set": CrownGridLogic.RULE_CLASSIC})
	assert_eq(GameStatsManager.get_counter("crown_grid", "abandoned_t2"), 1)

	var pipes_cfg := GameRegistry.get_entry("pipes").menu_config
	pipes_cfg.record_abandon({"size": 6, "rule_set": PipesPuzzle.RULE_TORUS})
	assert_eq(GameStatsManager.get_counter("pipes", "abandoned_torus_s6"), 1)
	pipes_cfg.record_abandon({"size": 8, "rule_set": PipesPuzzle.RULE_CLASSIC})
	assert_eq(GameStatsManager.get_counter("pipes", "abandoned_s8"), 1)
	pipes_cfg.record_abandon({"size": 8, "rule_set": PipesPuzzle.RULE_SPLIT})
	assert_eq(GameStatsManager.get_counter("pipes", "abandoned_split_s8"), 1)
	assert_eq(GameStatsManager.get_counter("pipes", "abandoned_s8"), 1)


# ===========================================================================
# 3. MenuScroll drag compatibility & responsive layout bounds
# ===========================================================================

func test_drawer_panels_and_buttons_pass_mouse_drags_to_menu_scroll() -> void:
	GameSaveManager.save_game("shikaku", _make_shikaku(), true)
	GameSaveManager.save_game("bridges", _make_bridges(), true)
	GameSaveManager.save_game("aquarium", _make_aquarium(), true)

	var hub := _spawn_hub(Vector2i(390, 844))
	await wait_process_frames(4)
	hub.resume_drawer.set_expanded(true, false)
	await wait_process_frames(3)

	# Verify every interactive button and panel wrapper inside the drawer passes mouse input.
	var drawer: HubResumeDrawer = hub.resume_drawer
	assert_eq(drawer.mouse_filter, Control.MOUSE_FILTER_PASS)
	assert_eq(drawer.toggle_button.mouse_filter, Control.MOUSE_FILTER_PASS)
	assert_eq(drawer.drawer_panel.mouse_filter, Control.MOUSE_FILTER_PASS)
	for id in ["bridges", "shikaku"]:
		var row: Dictionary = drawer.get_row(id)
		assert_eq((row["resume_button"] as Button).mouse_filter, Control.MOUSE_FILTER_PASS)
		assert_eq((row["quit_button"] as Button).mouse_filter, Control.MOUSE_FILTER_PASS)

	# Dragging vertically starting over a drawer row must scroll the Hub without firing resume.
	watch_signals(drawer)
	var viewport := hub.get_viewport()
	var drag_start: Vector2 = (drawer.get_row("bridges")["resume_button"] as Button).get_global_rect().get_center()
	var before_scroll: int = hub.game_scroll.scroll_vertical
	var motion := GutInputFactory.mouse_motion(drag_start)
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(drag_start), true)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion = GutInputFactory.mouse_relative_motion(Vector2(0, -140), motion)
	viewport.push_input(motion, true)
	await wait_process_frames(2)
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	await wait_process_frames(2)

	assert_gt(hub.game_scroll.scroll_vertical, before_scroll, "Mouse drag over drawer row must scroll GameScroll")
	assert_signal_not_emitted(hub.resume_drawer, "resume_requested")
	assert_true(hub.resume_drawer.is_expanded)


func test_drawer_layout_bounds_at_portrait_390_and_wide_1280() -> void:
	GameSaveManager.save_game("shikaku", _make_shikaku(), true)
	GameSaveManager.save_game("bridges", _make_bridges(), true)
	GameSaveManager.save_game("aquarium", _make_aquarium(), true)

	var hub := _spawn_hub(Vector2i(390, 844))
	var viewport := hub.get_viewport() as SubViewport
	var drawer: HubResumeDrawer = hub.resume_drawer

	for sz: Vector2i in [Vector2i(390, 844), Vector2i(1280, 844)]:
		viewport.size = sz
		drawer.set_expanded(false, false)
		await wait_process_frames(4)
		var area: Rect2 = hub.game_scroll.get_global_rect()
		assert_eq(hub.game_scroll.scroll_horizontal, 0)
		assert_true(area.encloses(hub.resume_button.get_global_rect()), "Hero fits at %s collapsed" % str(sz))
		assert_true(area.encloses(drawer.toggle_button.get_global_rect()), "Toggle fits at %s collapsed" % str(sz))
		assert_gte(drawer.toggle_button.size.y, 44.0)

		drawer.set_expanded(true, false)
		await wait_process_frames(4)
		area = hub.game_scroll.get_global_rect()
		assert_eq(hub.game_scroll.scroll_horizontal, 0)
		var drawer_rect: Rect2 = drawer.drawer_panel.get_global_rect()
		assert_gte(drawer_rect.position.x, area.position.x - 1.0)
		assert_lte(drawer_rect.end.x, area.end.x + 1.0)
		for id in ["bridges", "shikaku"]:
			var row: Dictionary = drawer.get_row(id)
			var rbtn := row["resume_button"] as Button
			var qbtn := row["quit_button"] as Button
			assert_gte(rbtn.global_position.x, area.position.x - 1.0)
			assert_lte(qbtn.get_global_rect().end.x, area.end.x + 1.0)
			assert_gte(qbtn.size.x, 44.0)
			assert_gte(qbtn.size.y, 44.0)
			assert_gt((row["title_label"] as Label).size.x, 70.0, "Title has generous room at %s" % str(sz))
		for card: Button in hub.game_buttons_container.get_children():
			if card.visible:
				assert_gte(card.custom_minimum_size.y, 114.0)


# ===========================================================================
# 4. Palette switching across Light, Dark, Neon, and Custom themes
# ===========================================================================

func test_multi_resume_adapts_cleanly_across_all_palettes() -> void:
	GameSaveManager.save_game("shikaku", _make_shikaku(), true)
	GameSaveManager.save_game("bridges", _make_bridges(), true)
	GameSaveManager.save_game("aquarium", _make_aquarium(), true)

	var hub := _spawn_hub()
	await wait_process_frames(3)
	hub.resume_drawer.set_expanded(true, false)
	await wait_process_frames(2)

	var dark_custom_idx := AppTheme.palette.add_custom_palette(
		"TestDarkCustom",
		Color(0.05, 0.02, 0.10),
		Color(2.0, 1.4, 0.0),
		Color(2.0, 0.2, 1.6),
		Color(2.2, 0.15, 0.15)
	)
	var light_custom_idx := AppTheme.palette.add_custom_palette(
		"TestLightCustom",
		Color(0.96, 0.94, 0.89),
		Color(0.11, 0.42, 0.62),
		Color(0.68, 0.28, 0.12),
		Color(0.76, 0.14, 0.18)
	)

	var modes := [
		{"mode": "neon", "custom_idx": -1, "expect_glow": true},
		{"mode": "dark", "custom_idx": -1, "expect_glow": false},
		{"mode": "light", "custom_idx": -1, "expect_glow": false},
		{"mode": "custom", "custom_idx": dark_custom_idx, "expect_glow": true},
		{"mode": "custom", "custom_idx": light_custom_idx, "expect_glow": false},
	]

	for cfg in modes:
		if int(cfg["custom_idx"]) >= 0:
			AppTheme.palette.active_custom_palette_index = int(cfg["custom_idx"])
		AppTheme.set_theme_mode(str(cfg["mode"]))
		await wait_process_frames(2)

		var expected_mod := Color(0.81, 0.81, 0.81) if bool(cfg["expect_glow"]) else Color.WHITE
		assert_eq(hub.get_node("%Content").modulate, expected_mod,
			"Hub content modulate must follow AppTheme.uses_glow() in %s" % str(cfg))

		var drawer: HubResumeDrawer = hub.resume_drawer
		var bg := Color("080d1d") if MenuStyle.neon() else AppTheme.get_color("background")
		var toggle_box := drawer.toggle_button.get_theme_stylebox("normal") as StyleBoxFlat
		var toggle_surface := bg.blend(toggle_box.bg_color)
		var toggle_fg: Color = drawer._toggle_label.get_theme_color("font_color")
		assert_ne(toggle_fg, Color.MAGENTA)
		assert_gte(ThemePalette.contrast_ratio(toggle_fg, toggle_surface), 4.5,
			"Toggle label contrast must be >= 4.5 in %s" % str(cfg))

		var drawer_box := drawer.drawer_panel.get_theme_stylebox("panel") as StyleBoxFlat
		var drawer_surface := bg.blend(drawer_box.bg_color)
		var row: Dictionary = drawer.get_row("bridges")
		var title_fg := (row["title_label"] as Label).get_theme_color("font_color")
		var details_fg := (row["details_label"] as Label).get_theme_color("font_color")
		assert_gte(ThemePalette.contrast_ratio(title_fg, drawer_surface), 4.5,
			"Row title contrast must be >= 4.5 in %s" % str(cfg))
		assert_gte(ThemePalette.contrast_ratio(details_fg, drawer_surface), 4.5,
			"Row details contrast must be >= 4.5 in %s" % str(cfg))

		var chip_box := (row["chip"] as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat
		var other := drawer.get_row("shikaku")
		var other_box := (other["chip"] as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat
		assert_eq(chip_box.bg_color, other_box.bg_color, "Resume actions share one accent across games")
		var chip_fg := (row["chip_label"] as Label).get_theme_color("font_color")
		assert_ne(chip_box.bg_color, Color.MAGENTA)
		assert_gte(ThemePalette.contrast_ratio(chip_fg, chip_box.bg_color), 4.5,
			"Resume chip contrast must be >= 4.5 in %s" % str(cfg))


func test_secondary_sudoku_drawer_preview_mounts_lazily_in_tree_without_oob_errors() -> void:
	var sudoku := SudokuLogic.new()
	assert_true(sudoku.init_new_game(0, 42))
	var sudoku_save := sudoku.serialize()
	sudoku_save["random_seed"] = 42
	sudoku_save["elapsed_time"] = 55.0
	sudoku_save["replay_id"] = "r_sudoku"
	SudokuSaveAdapter.new().save(sudoku_save, true)
	GameSaveManager.save_game("aquarium", _make_aquarium(148.0), true)

	var hub := _spawn_hub()
	await wait_process_frames(4)

	var drawer: HubResumeDrawer = hub.resume_drawer
	assert_not_null(drawer)
	assert_false(drawer.is_expanded)
	var sudoku_row: Dictionary = drawer.get_row("sudoku")
	assert_false(sudoku_row.is_empty())
	assert_null(sudoku_row["preview"], "Collapsed drawer must not build hidden previews during Hub startup")

	drawer.toggle_button.pressed.emit()
	await wait_process_frames(3)
	sudoku_row = drawer.get_row("sudoku")
	assert_not_null(sudoku_row["preview"], "Expanding drawer must build live Sudoku preview cleanly")
	var preview := sudoku_row["preview"] as Panel
	assert_true(preview.get_child(0) is SudokuBoard)
	var board := preview.get_child(0) as SudokuBoard
	assert_eq(board.cells.size(), 81, "Sudoku preview must have all 81 cells populated in-tree")
