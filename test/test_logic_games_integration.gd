extends GutTest

## Shared integration tests for the generative logic-games collection release.
## Covers the shared registration surfaces for the puzzle Games and Modes:
## Hub registry entries, Scenes constants, replay allowlist/factory parity,
## help resources, save coexistence, achievement trigger keys, leaderboard mode
## labels/mapping, LaunchParams backward compatibility, and legacy behavior.

const ReplayPlayerScript := preload("res://scripts/replays/replay_player.gd")
const SudokuStatsScreenScript := preload("res://scripts/sudoku/sudoku_stats_screen.gd")
const HUB_SETTINGS := "user://test_hub_settings.cfg"

const NEW_GAME_IDS := ["crown_grid", "eclipse_grid", "number_path", "akari", "aquarium", "domino_weave",
		"charge_grid", "bridges", "slitherlink", "skyscrapers", "minesweeper", "pipes", "islands", "tents", "harbor", "calcudoku", "nonograms"]

const EXPECTED_LEADERBOARD_MODES := {
	"crown_grid": ["easy", "medium", "hard", "expert"],
	"eclipse_grid": ["4", "6", "8", "10"],
	"number_path": ["easy", "medium", "hard", "expert"],
	"akari": ["5", "7", "9"],
	"aquarium": ["5", "7", "9", "11"],
	"domino_weave": ["8", "9", "10", "11", "12"],
	"charge_grid": ["easy", "medium", "hard"],
	"bridges": ["starter", "challenge", "hard", "expert"],
	"slitherlink": ["starter", "challenge", "hard", "expert"],
	"skyscrapers": ["starter", "challenge", "hard"],
	"minesweeper": ["6", "9", "12"],
	"pipes": ["4", "6", "8"],
	"islands": ["5", "7", "9"],
	"tents": ["5", "7", "9"],
	"harbor": ["5", "7"],
	"calcudoku": ["4", "5", "6", "7"],
}

var _settings_path: String


func before_each() -> void:
	_settings_path = PlatformSettings.save_path
	PlatformSettings.save_path = HUB_SETTINGS
	if FileAccess.file_exists(HUB_SETTINGS):
		DirAccess.remove_absolute(HUB_SETTINGS)


func after_each() -> void:
	PlatformSettings.save_path = _settings_path
	if FileAccess.file_exists(HUB_SETTINGS):
		DirAccess.remove_absolute(HUB_SETTINGS)


# ---------------------------------------------------------------------------
# GameRegistry entries and scene-path loading
# ---------------------------------------------------------------------------

func test_registry_contains_new_distinct_games() -> void:
	var ids: Array[String] = []
	for entry: GameEntry in GameRegistry.ENTRIES:
		ids.append(entry.id)
	for gid in NEW_GAME_IDS:
		assert_true(gid in ids, "GameRegistry must contain '%s'" % gid)


func test_every_hub_entry_resource_is_registered() -> void:
	for file in ResourceLoader.list_directory("res://assets/menu/"):
		if file.ends_with("_entry.tres"):
			assert_has(GameRegistry.ENTRIES, load("res://assets/menu/" + file),
				"Add %s to GameRegistry.ENTRIES" % file)


func test_registry_entries_have_loadable_menu_scenes() -> void:
	for entry: GameEntry in GameRegistry.ENTRIES:
		assert_not_null(entry.cover, "%s needs Hub artwork" % entry.id)
		assert_false(entry.menu_scene_path.is_empty(),
			"Entry '%s' must define a menu_scene_path" % entry.id)
		assert_true(ResourceLoader.exists(entry.menu_scene_path),
			"Entry '%s' menu scene must exist: %s" % [entry.id, entry.menu_scene_path])
		var packed := ResourceLoader.load(entry.menu_scene_path) as PackedScene
		assert_not_null(packed, "Entry '%s' menu scene must load as a PackedScene" % entry.id)
		var config := entry.menu_config
		if not packed or not config:
			continue
		var menu := autofree(packed.instantiate()) as GameMenu
		assert_not_null(menu, "%s must load a GameMenu" % entry.id)
		if not menu:
			continue
		assert_same(menu.config, config, "%s menu and Hub must share a MenuConfig" % entry.id)
		if config.option_button_unique_name.is_empty():
			continue
		var choices := menu.get_node_or_null("%" + config.option_button_unique_name) as MenuChoices
		assert_not_null(choices, "%s needs the configured MenuChoices" % entry.id)
		if not choices:
			continue
		var count := choices.labels.size()
		assert_between(config.option_default_index, 0, count - 1, "%s default option" % entry.id)
		if not config.option_values.is_empty():
			assert_eq(config.option_values.size(), count, "%s launch values must match tiles" % entry.id)
		if not config.leaderboard_modes.is_empty():
			assert_eq(config.leaderboard_modes.size(), count, "%s leaderboard slots must match tiles" % entry.id)


func test_registry_game_ids_are_unique() -> void:
	var seen: Dictionary = {}
	for entry: GameEntry in GameRegistry.ENTRIES:
		assert_false(entry.id.is_empty(), "Missing Game ID in %s" % entry.resource_path)
		assert_false(seen.has(entry.id), "Duplicate game id in GameRegistry: %s" % entry.id)
		seen[entry.id] = true


func test_new_games_have_no_unlock_rule() -> void:
	for entry: GameEntry in GameRegistry.ENTRIES:
		if entry.id in NEW_GAME_IDS:
			assert_eq(entry.unlock_rule, "",
				"Distinct game '%s' should always be visible in the Hub" % entry.id)


func _portrait_hub(saved_game_id := "", data: Dictionary = {}) -> Control:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var hub := load(Scenes.GAME_PICKER).instantiate() as Control
	var was_setup := PlayerIdentity.is_setup_complete
	var original := GameSaveManager.save_path
	GameSaveManager.save_path = "user://test_hub_saves.cfg"
	GameSaveManager.clear_all()
	if not saved_game_id.is_empty():
		GameSaveManager.save_game(saved_game_id, data, true)
	PlayerIdentity.is_setup_complete = true
	viewport.add_child(hub)
	PlayerIdentity.is_setup_complete = was_setup
	GameSaveManager.clear_all()
	GameSaveManager.save_path = original
	return hub


func test_portrait_hub_shows_public_games_above_the_footer() -> void:
	var hub := _portrait_hub()
	await wait_process_frames(3)
	assert_null(hub.resume_button)
	var visible_area: Rect2 = hub.game_scroll.get_global_rect()
	var public_games := GameRegistry.ENTRIES.filter(func(entry: GameEntry) -> bool: return entry.unlock_rule.is_empty())
	for entry: GameEntry in public_games:
		var button := hub._game_buttons[entry.id] as Button
		assert_true(button.is_visible_in_tree())
		if public_games.size() > 8:
			hub.game_scroll.ensure_control_visible(button)
			await wait_process_frames(1)
		assert_true(visible_area.encloses(button.get_global_rect()), entry.title)
	assert_lte(visible_area.end.y, hub.games_button.global_position.y)
	assert_lte(hub.achievements_button.get_global_rect().end.y, 844.0)


func test_hub_initializes_game_order_in_existing_settings() -> void:
	PlatformSettings.set_section_value("display", "show_timer", false)
	_portrait_hub()
	assert_eq(PlatformSettings.get_section_value("hub", "game_order"), GameRegistry.default_hub_order())
	assert_eq(PlatformSettings.get_section_value("display", "show_timer"), false)


func test_hub_prepends_only_unseen_games_and_remembers_them_across_updates() -> void:
	PlatformSettings.set_section_value("hub", "game_order",
			["blockudoku", "retired", "carom", "blockudoku", 42, "shikaku"])
	var hub := _portrait_hub()
	var expected := GameRegistry.default_hub_order()
	expected.erase("blockudoku")
	expected.erase("shikaku")
	expected.append_array(["blockudoku", "shikaku"])
	assert_eq(PlatformSettings.get_section_value("hub", "game_order"), expected)
	assert_false(hub._game_buttons.carom.visible)
	for i in expected.size():
		assert_eq(hub.game_buttons_container.get_child(i).entry.id, expected[i])

	var extra := GameRegistry.get_entry("sudoku").duplicate() as GameEntry
	extra.id = "later_release"
	GameRegistry.ENTRIES.append(extra)
	var updated := _portrait_hub()
	GameRegistry.ENTRIES.pop_back()
	expected.push_front(extra.id)
	assert_eq(PlatformSettings.get_section_value("hub", "game_order"), expected)
	for i in expected.size():
		assert_eq(updated.game_buttons_container.get_child(i).entry.id, expected[i])


func test_returning_from_settings_reorders_existing_cards_without_replacing_resume() -> void:
	var hub := _portrait_hub("aquarium", _unfinished_aquarium())
	var viewport := hub.get_viewport()
	var resume: Button = hub.resume_button
	var favorite: Button = hub._game_buttons.blockudoku
	await wait_process_frames(3)
	hub.game_scroll.scroll_vertical = 100
	viewport.remove_child(hub)
	var order := GameRegistry.hub_order()
	order.erase("blockudoku")
	order.push_front("blockudoku")
	GameRegistry.save_hub_order(order)
	viewport.add_child(hub)
	await wait_process_frames(3)
	assert_eq(hub.game_buttons_container.get_child(0), favorite)
	assert_eq(hub.game_scroll.scroll_vertical, 0)
	assert_eq(hub.resume_button, resume)
	assert_eq(resume.get_index(), 0)
	assert_eq(_portrait_hub().game_buttons_container.get_child(0).entry.id, "blockudoku")


func test_games_tab_starts_selected_and_stays_selected_when_tapped_to_scroll_up() -> void:
	var hub := _portrait_hub()
	await wait_process_frames(3)
	var tab: Button = hub.games_button
	assert_true(tab.button_pressed)
	assert_false(hub.replays_button.button_pressed)
	assert_false(hub.achievements_button.button_pressed)
	hub.game_scroll.scroll_vertical = 100
	assert_gt(hub.game_scroll.scroll_vertical, 0)
	var point := tab.get_global_rect().get_center()
	var viewport := hub.get_viewport()
	viewport.push_input(GutInputFactory.mouse_motion(point), true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(point), true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(point), true)
	viewport.push_input(GutInputFactory.mouse_motion(Vector2.ZERO), true)
	assert_true(tab.button_pressed)
	assert_eq(hub.game_scroll.scroll_vertical, 0)


func _unfinished_aquarium() -> Dictionary:
	var logic := AquariumLogic.new()
	logic.setup(AquariumGenerator.generate(5, 42))
	logic.tap(0)
	var save := logic.serialize()
	save["random_seed"] = 42
	return save


func test_hub_resumes_only_a_valid_unfinished_board() -> void:
	var save := _unfinished_aquarium()
	var hub := _portrait_hub("aquarium", save)
	assert_not_null(hub.resume_button)
	assert_eq(hub.resume_button.entry.id, "aquarium")
	var board := hub.resume_button._preview.get_child(0) as AquariumBoard
	assert_eq(board.logic.levels, save["levels"])
	save["levels"] = AquariumSolver.solve(board.logic)[0]
	save["undo_stack"] = []
	assert_null(_portrait_hub("aquarium", save).resume_button)
	assert_null(_portrait_hub("aquarium", {"size": 5}).resume_button)


func test_menu_preview_tracks_the_timer_and_dragging_it_reveals_the_last_action() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 568)
	add_child_autofree(viewport)
	var menu := load(Scenes.AQUARIUM_MENU).instantiate() as GameMenu
	var save := _unfinished_aquarium()
	save.elapsed_time = 134.0
	var original := GameSaveManager.save_path
	var timer := PlatformSettings.show_timer
	GameSaveManager.save_path = "user://test_menu_preview.cfg"
	GameSaveManager.save_game("aquarium", save, true)
	PlatformSettings.show_timer = true
	viewport.add_child(menu)
	GameSaveManager.clear_all()
	GameSaveManager.save_path = original
	var board := menu.get_node("%Preview").get_child(0).get_child(0) as AquariumBoard
	assert_eq(board.logic.levels, save.levels)
	var resume := menu.get_node("%ContinueButton") as Button
	assert_true(resume.accessibility_name.contains("02:14"))
	PlatformSettings.show_timer = false
	PlatformSettings.settings_changed.emit()
	assert_eq(menu.get_node("%Details").text, "5×5")
	assert_false(resume.accessibility_name.contains("02:14"))
	PlatformSettings.show_timer = timer
	PlatformSettings.settings_changed.emit()

	await wait_process_frames(4)
	var scroll := menu.get_node("%MenuScroll") as ScrollContainer
	var last := menu.get_node("%LeaderboardButton") as Button
	assert_false(scroll.get_global_rect().encloses(last.get_global_rect()))
	watch_signals(resume)
	var motion := GutInputFactory.mouse_motion(board.get_global_rect().get_center())
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion = GutInputFactory.mouse_relative_motion(Vector2(30, -250), motion)
	viewport.push_input(motion, true)
	await wait_process_frames(2)
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	assert_signal_not_emitted(resume, "pressed")
	assert_true(scroll.get_global_rect().encloses(last.get_global_rect()))
	assert_eq(scroll.scroll_horizontal, 0)


func test_hub_reflows_on_resize_without_losing_the_saved_board() -> void:
	var hub := _portrait_hub("aquarium", _unfinished_aquarium())
	var viewport := hub.get_viewport() as SubViewport
	var preview: Control = hub.resume_button._preview
	var layouts := {633: 3, 1500: 4, 390: 2}
	for width: int in layouts:
		viewport.size = Vector2i(width, 844)
		await wait_process_frames(4)
		var area: Rect2 = hub.game_scroll.get_global_rect()
		assert_almost_eq(area.get_center().x, width * 0.5, 1.0)
		assert_gt(area.size.x, width * 0.75)
		assert_true(area.encloses(hub.resume_button.get_global_rect()))
		assert_same(hub.resume_button._preview, preview)
		assert_eq(hub.game_scroll.scroll_horizontal, 0)
		var columns := {}
		for card: Button in hub._game_buttons.values():
			if card.visible:
				columns[card.global_position.x] = true
				assert_gte(card.global_position.x, area.position.x)
				assert_lte(card.get_global_rect().end.x, area.end.x)
		assert_eq(columns.size(), layouts[width])


func test_secret_card_survives_reflow_and_routes_to_the_shared_carom_menu() -> void:
	var hub := _portrait_hub()
	var viewport := hub.get_viewport() as SubViewport
	var card := hub._game_buttons.carom as Button
	await wait_process_frames(4)
	assert_false(card.visible)
	for i in 5:
		hub._handle_unlock_taps(i * 0.1, false)
	await wait_process_frames(4)
	assert_true(card.visible)
	assert_not_null(card.entry.cover)
	assert_true(hub.game_scroll.get_global_rect().encloses(card.get_global_rect()), "Reveal on unlock")
	viewport.size = Vector2i(1500, 844)
	await wait_process_frames(4)
	var scroll_pos: Vector2 = hub.game_scroll.get_global_rect().get_center()
	for _tick in 12:
		if hub.game_scroll.get_global_rect().encloses(card.get_global_rect()):
			break
		var wheel := GutInputFactory.new_mouse_button_event(scroll_pos, scroll_pos, true, MOUSE_BUTTON_WHEEL_DOWN)
		wheel.factor = 4.0
		viewport.push_input(wheel, true)
		await wait_process_frames(1)
	assert_true(hub.game_scroll.get_global_rect().encloses(card.get_global_rect()), "Reachable by wheel after resize")
	var menu := load(card.entry.menu_scene_path).instantiate() as CaromMenu
	viewport.add_child(menu)
	await wait_process_frames(3)
	var start := menu.get_node("%NewGameButton") as Button
	var online := menu.get_node("%OnlineButton") as Button
	assert_same(menu.config, card.entry.menu_config)
	assert_false(menu.get_node("%SavedGameRow").is_visible_in_tree())
	assert_false(menu.get_node("%StatsButton").is_visible_in_tree())
	assert_true(online.pressed.is_connected(menu._on_online_pressed))
	assert_lt(start.size.x, viewport.size.x * 0.5)
	assert_gt(start.global_position.x, 750.0, "Controls sit beside the illustration")
	viewport.size = Vector2i(390, 844)
	await wait_process_frames(4)
	assert_true(viewport.get_visible_rect().encloses(online.get_global_rect()))
	assert_almost_eq(start.get_global_rect().get_center().x, 195.0, 1.0)


func test_gallery_mouse_drag_reaches_carom_without_opening_a_game() -> void:
	var hub := _portrait_hub("aquarium", _unfinished_aquarium())
	await wait_process_frames(4)
	for i in 7:
		hub._handle_unlock_taps(i * 0.08, true)
	await wait_process_frames(4)
	var card := hub._game_buttons.carom as Button
	var area: Rect2 = hub.game_scroll.get_global_rect()
	assert_true(area.encloses(card.get_global_rect()), "Reveal below Resume")
	hub.games_button.pressed.emit()
	await wait_process_frames(2)
	assert_false(area.intersects(card.get_global_rect()))

	var viewport := hub.get_viewport()
	var start := hub._game_buttons[GameRegistry.ENTRIES.front().id] as Button
	var motion := GutInputFactory.mouse_motion(start.get_global_rect().get_center())
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
	assert_true(start.button_pressed)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	var remaining := card.get_global_rect().end.y - area.end.y
	for i in ceili(remaining / 46.0):
		motion = GutInputFactory.mouse_relative_motion(Vector2(3, -46), motion)
		viewport.push_input(motion, true)
		await wait_process_frames(1)
	assert_false(start.button_pressed, "Dragging cancels the pending click")
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	await wait_process_frames(2)
	assert_true(area.encloses(card.get_global_rect()))
	assert_eq(hub.game_scroll.scroll_horizontal, 0)


func test_larger_gallery_scrolls_only_vertically_and_keeps_navigation_fixed() -> void:
	var original := GameRegistry.ENTRIES.duplicate()
	for i in 4:
		var extra := GameRegistry.ENTRIES[i].duplicate() as GameEntry
		extra.id = "extra_%d" % i
		GameRegistry.ENTRIES.append(extra)
	var hub := _portrait_hub()
	GameRegistry.ENTRIES.assign(original)
	await wait_process_frames(4)
	var area: Rect2 = hub.game_scroll.get_global_rect()
	var last := hub._game_buttons["extra_3"] as Button
	var header: Vector2 = hub.title_label.global_position
	var footer: Vector2 = hub.games_button.global_position
	var left := last.global_position.x
	assert_false(area.intersects(last.get_global_rect()))
	assert_eq(hub.game_scroll.horizontal_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED)
	var pan := InputEventPanGesture.new()
	pan.position = area.get_center()
	pan.delta = Vector2(4, 2)
	hub.get_viewport().push_input(pan, true)
	await wait_process_frames(2)
	assert_gt(hub.game_scroll.scroll_vertical, 0)
	assert_eq(hub.game_scroll.scroll_horizontal, 0)
	last.grab_focus()
	await wait_process_frames(2)
	assert_true(area.encloses(last.get_global_rect()))
	assert_eq(last.global_position.x, left)
	assert_eq(hub.title_label.global_position, header)
	assert_eq(hub.games_button.global_position, footer)
	assert_false(hub.get_node("%ScrollCue").visible)


func test_registry_get_entry_resolves_registered_and_rejects_unknown() -> void:
	for entry: GameEntry in GameRegistry.ENTRIES:
		assert_eq(GameRegistry.get_entry(entry.id), entry,
			"GameRegistry.get_entry must resolve '%s'" % entry.id)
	assert_null(GameRegistry.get_entry(""))
	assert_null(GameRegistry.get_entry("does_not_exist"))


func test_registry_adapter_completeness_across_all_entries() -> void:
	var supported_replays := GameRegistry.get_replay_supported_game_ids()
	for entry: GameEntry in GameRegistry.ENTRIES:
		var save_adapter := GameRegistry.create_save_adapter(entry.id)
		if entry.save_adapter_script != null:
			assert_not_null(save_adapter,
				"Registered save_adapter_script must instantiate for '%s'" % entry.id)
			assert_eq(save_adapter._get_game_id(), entry.id,
				"Save adapter game_id must match GameEntry.id for '%s'" % entry.id)
		else:
			assert_null(save_adapter,
				"Entry '%s' without save_adapter_script must return null" % entry.id)

		var replay_adapter := GameRegistry.create_replay_adapter(entry.id)
		if entry.replay_adapter_script != null:
			assert_true(GameRegistry.supports_replay(entry.id),
				"supports_replay must be true for '%s'" % entry.id)
			assert_true(entry.id in supported_replays,
				"get_replay_supported_game_ids must include '%s'" % entry.id)
			assert_not_null(replay_adapter,
				"Registered replay_adapter_script must instantiate for '%s'" % entry.id)
		else:
			assert_false(GameRegistry.supports_replay(entry.id),
				"supports_replay must be false for '%s'" % entry.id)
			assert_false(entry.id in supported_replays,
				"get_replay_supported_game_ids must omit '%s'" % entry.id)
			assert_null(replay_adapter,
				"Entry '%s' without replay_adapter_script must return null" % entry.id)

	assert_null(GameRegistry.create_save_adapter("does_not_exist"))
	assert_null(GameRegistry.create_replay_adapter("does_not_exist"))
	assert_false(GameRegistry.supports_replay("does_not_exist"))


func test_registry_save_adapter_types_for_all_puzzle_games() -> void:
	assert_true(GameRegistry.create_save_adapter("sudoku") is SudokuSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("shikaku") is ShikakuSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("blockudoku") is BlockudokuSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("crown_grid") is CrownGridSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("eclipse_grid") is EclipseGridSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("number_path") is NumberPathSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("akari") is AkariSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("aquarium") is AquariumSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("domino_weave") is DominoWeaveSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("charge_grid") is ChargeGridSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("bridges") is BridgesSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("slitherlink") is SlitherlinkSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("skyscrapers") is SkyscrapersSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("nonograms") is NonogramsSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("minesweeper") is MinesweeperSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("pipes") is PipesSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("islands") is IslandsSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("tents") is TentsSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("harbor") is HarborSaveAdapter)
	assert_true(GameRegistry.create_save_adapter("calcudoku") is CalcudokuSaveAdapter)
	assert_null(GameRegistry.create_save_adapter("carom"))


func test_all_puzzle_game_screens_resolve_matching_save_adapter() -> void:
	var game_screens := {
		"sudoku": "res://scripts/sudoku/sudoku_game_screen.gd",
		"shikaku": "res://scripts/shikaku/shikaku_game_screen.gd",
		"blockudoku": "res://scripts/blockudoku/blockudoku_game_screen.gd",
		"crown_grid": "res://scripts/crown_grid/crown_grid_game_screen.gd",
		"eclipse_grid": "res://scripts/eclipse_grid/eclipse_grid_game_screen.gd",
		"number_path": "res://scripts/number_path/number_path_game_screen.gd",
		"akari": "res://scripts/akari/akari_game_screen.gd",
		"aquarium": "res://scripts/aquarium/aquarium_game_screen.gd",
		"domino_weave": "res://scripts/domino_weave/domino_weave_game_screen.gd",
		"charge_grid": "res://scripts/charge_grid/charge_grid_game_screen.gd",
		"bridges": "res://scripts/bridges/bridges_game_screen.gd",
		"slitherlink": "res://scripts/slitherlink/slitherlink_game_screen.gd",
		"skyscrapers": "res://scripts/skyscrapers/skyscrapers_game_screen.gd",
		"nonograms": "res://scripts/nonograms/nonograms_game_screen.gd",
		"minesweeper": "res://scripts/minesweeper/minesweeper_game_screen.gd",
		"pipes": "res://scripts/pipes/pipes_game_screen.gd",
		"islands": "res://scripts/islands/islands_game_screen.gd",
		"tents": "res://scripts/tents/tents_game_screen.gd",
		"harbor": "res://scripts/harbor/harbor_game_screen.gd",
		"calcudoku": "res://scripts/calcudoku/calcudoku_game_screen.gd",
	}
	for expected_id: String in game_screens.keys():
		var screen: GameScreen = load(game_screens[expected_id]).new()
		var adapter := screen._get_save_adapter()
		assert_not_null(adapter, "%s must resolve a save adapter via GameRegistry" % expected_id)
		assert_eq(adapter._get_game_id(), expected_id,
			"%s GameScreen save adapter id must match" % expected_id)
		screen.free()


# ---------------------------------------------------------------------------
# Scenes constants
# ---------------------------------------------------------------------------

func test_scene_constants_point_to_existing_scenes() -> void:
	var paths := [
		Scenes.SUDOKU_MENU, Scenes.SUDOKU_GAME, Scenes.SUDOKU_STATS,
		Scenes.BLOCKUDOKU_MENU, Scenes.BLOCKUDOKU_GAME, Scenes.BLOCKUDOKU_STATS,
		Scenes.SHIKAKU_MENU, Scenes.SHIKAKU_GAME, Scenes.SHIKAKU_STATS,
		Scenes.CROWN_GRID_MENU, Scenes.CROWN_GRID_GAME, Scenes.CROWN_GRID_STATS,
		Scenes.ECLIPSE_GRID_MENU, Scenes.ECLIPSE_GRID_GAME, Scenes.ECLIPSE_GRID_STATS,
		Scenes.NUMBER_PATH_MENU, Scenes.NUMBER_PATH_GAME, Scenes.NUMBER_PATH_STATS,
		Scenes.AKARI_MENU, Scenes.AKARI_GAME, Scenes.AKARI_STATS,
		Scenes.AQUARIUM_MENU, Scenes.AQUARIUM_GAME, Scenes.AQUARIUM_STATS,
		Scenes.DOMINO_WEAVE_MENU, Scenes.DOMINO_WEAVE_GAME, Scenes.DOMINO_WEAVE_STATS,
		Scenes.CHARGE_GRID_MENU, Scenes.CHARGE_GRID_GAME, Scenes.CHARGE_GRID_STATS,
		Scenes.BRIDGES_MENU, Scenes.BRIDGES_GAME, Scenes.BRIDGES_STATS,
		Scenes.SLITHERLINK_MENU, Scenes.SLITHERLINK_GAME, Scenes.SLITHERLINK_STATS,
		Scenes.SKYSCRAPERS_MENU, Scenes.SKYSCRAPERS_GAME, Scenes.SKYSCRAPERS_STATS,
		Scenes.NONOGRAMS_MENU, Scenes.NONOGRAMS_GAME, Scenes.NONOGRAMS_STATS,
		Scenes.MINESWEEPER_MENU, Scenes.MINESWEEPER_GAME, Scenes.MINESWEEPER_STATS,
		Scenes.PIPES_MENU, Scenes.PIPES_GAME, Scenes.PIPES_STATS,
		Scenes.ISLANDS_MENU, Scenes.ISLANDS_GAME, Scenes.ISLANDS_STATS,
		Scenes.TENTS_MENU, Scenes.TENTS_GAME, Scenes.TENTS_STATS,
		Scenes.HARBOR_MENU, Scenes.HARBOR_GAME, Scenes.HARBOR_STATS,
		Scenes.CALCUDOKU_MENU, Scenes.CALCUDOKU_GAME, Scenes.CALCUDOKU_STATS,
	]
	for path: String in paths:
		assert_true(ResourceLoader.exists(path), "Scene constant path must exist: %s" % path)


func test_sudoku_scenes_load_and_instantiate_cleanly() -> void:
	assert_eq(Scenes.SUDOKU_MENU, "res://scenes/sudoku_menu.tscn")
	assert_eq(Scenes.SUDOKU_GAME, "res://scenes/sudoku_game.tscn")
	assert_eq(Scenes.SUDOKU_STATS, "res://scenes/sudoku_stats.tscn")
	for path: String in [Scenes.SUDOKU_MENU, Scenes.SUDOKU_GAME, Scenes.SUDOKU_STATS]:
		var packed := ResourceLoader.load(path) as PackedScene
		assert_not_null(packed, "Sudoku scene must load as PackedScene: %s" % path)
		var inst := packed.instantiate()
		assert_not_null(inst, "Sudoku scene must instantiate cleanly: %s" % path)
		inst.free()


# ---------------------------------------------------------------------------
# MenuConfig resources: uniqueness and leaderboard modes
# ---------------------------------------------------------------------------

func test_menu_configs_load_with_matching_ids() -> void:
	for entry: GameEntry in GameRegistry.ENTRIES:
		var config := entry.menu_config
		if not config:
			assert_false(entry.id in NEW_GAME_IDS, "%s needs a MenuConfig" % entry.id)
			continue
		assert_eq(config.game_id, entry.id, "MenuConfig game_id must match %s" % entry.id)
		assert_true(ResourceLoader.exists(config.game_scene_path), "%s game scene must exist" % entry.id)
		if entry.id in NEW_GAME_IDS or not config.stats_scene_path.is_empty():
			assert_true(ResourceLoader.exists(config.stats_scene_path), "%s stats scene must exist" % entry.id)
		if config.has_save_support:
			assert_not_null(entry.save_adapter_script, "%s needs a save adapter for Resume" % entry.id)
			assert_not_null(entry.banner, "%s needs Resume artwork" % entry.id)
		if not config.help_topic.is_empty():
			assert_not_null(HowToPlay._load_help(config.help_topic), "%s help topic must load" % entry.id)


func test_puzzle_screens_apply_custom_palettes_on_return_from_settings() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	AppTheme.set_theme_mode("light")
	var screens: Array[GameScreen] = []
	for entry: GameEntry in GameRegistry.ENTRIES:
		if not entry.menu_config:
			continue
		var packed := load(entry.menu_config.game_scene_path) as PackedScene
		assert_not_null(packed, "%s must have a playable scene" % entry.id)
		if not packed:
			continue
		var screen := autofree(packed.instantiate()) as GameScreen
		if not screen:
			continue
		assert_eq(screen._get_game_id(), entry.id, "%s must launch its own Game Screen" % entry.id)
		screen._suppress_auto_resume = true
		add_child(screen)
		screen.get_node("%Layout").set_status("Conflict", "text_error")
		remove_child(screen)
		screens.append(screen)

	# Settings changes the palette while the previous screen is outside the tree.
	assert_gt(screens.size(), 0)
	for bg in [Color.BLACK, Color.WHITE]:
		var accent := Color.YELLOW if bg == Color.BLACK else Color.NAVY_BLUE
		var secondary := Color.CYAN if bg == Color.BLACK else Color.PURPLE
		var conflict := Color.PINK if bg == Color.BLACK else Color.MAROON
		var index := palette.add_custom_palette("Integration", bg, accent, secondary, conflict)
		palette.active_custom_palette_index = index
		AppTheme.set_theme_mode("custom")
		for screen in screens:
			add_child(screen)
			var id := screen._get_game_id()
			assert_eq(screen.get_node("%Title").get_theme_color("font_color"), accent, "%s title" % id)
			var hint := screen.get_node_or_null("%HintButton") as Button
			if hint and hint.visible:
				assert_eq(hint.get_theme_color("font_color"), secondary, "%s hint" % id)
			assert_eq(screen.get_node("%Status").get_theme_color("font_color"), conflict, "%s error" % id)
			remove_child(screen)
		palette.remove_custom_palette(index)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_menu_configs_have_expected_leaderboard_modes() -> void:
	for gid in EXPECTED_LEADERBOARD_MODES.keys():
		var entry := GameRegistry.get_entry(gid)
		if not entry or not entry.menu_config:
			fail_test("%s needs a registered MenuConfig" % gid)
			continue
		var config := entry.menu_config
		assert_eq(Array(config.leaderboard_modes), EXPECTED_LEADERBOARD_MODES[gid],
			"%s leaderboard modes must match spec" % gid)
		assert_true(config.leaderboard_is_time_based,
			"%s leaderboards are time-based" % gid)


func test_leaderboard_keys_are_unique_across_new_games() -> void:
	var seen: Dictionary = {}
	for gid in EXPECTED_LEADERBOARD_MODES.keys():
		for mode: String in EXPECTED_LEADERBOARD_MODES[gid]:
			var key := "%s:%s" % [gid, mode]
			assert_false(seen.has(key), "Duplicate leaderboard key: %s" % key)
			seen[key] = true


# ---------------------------------------------------------------------------
# Replay allowlist / factory parity
# ---------------------------------------------------------------------------

func test_replay_factory_returns_adapter_for_supported_games() -> void:
	var player := ReplayPlayerScript.new()
	var supported := GameRegistry.get_replay_supported_game_ids()
	for game_id in ["sudoku", "shikaku", "blockudoku"] + NEW_GAME_IDS:
		assert_has(supported, game_id, "Each puzzle game must support replay playback")
	var seen: Dictionary = {}
	for game_mode in supported:
		assert_false(seen.has(game_mode), "Replay allowlist contains duplicate '%s'" % game_mode)
		seen[game_mode] = true
		assert_true(GameRegistry.supports_replay(game_mode))
		var adapter: GameReplayAdapter = player._create_adapter(game_mode)
		assert_not_null(adapter,
			"Replay factory must support registered replay game '%s'" % game_mode)
	player.free()


func test_replay_factory_returns_correct_adapter_types() -> void:
	var player := ReplayPlayerScript.new()
	assert_true(player._create_adapter("sudoku") is SudokuReplayAdapter)
	assert_true(player._create_adapter("shikaku") is ShikakuReplayAdapter)
	assert_true(player._create_adapter("blockudoku") is BlockudokuReplayAdapter)
	assert_true(player._create_adapter("crown_grid") is CrownGridReplayAdapter)
	assert_true(player._create_adapter("eclipse_grid") is EclipseGridReplayAdapter)
	assert_true(player._create_adapter("number_path") is NumberPathReplayAdapter)
	assert_true(player._create_adapter("akari") is AkariReplayAdapter)
	assert_true(player._create_adapter("aquarium") is AquariumReplayAdapter)
	assert_true(player._create_adapter("domino_weave") is DominoWeaveReplayAdapter)
	assert_true(player._create_adapter("charge_grid") is ChargeGridReplayAdapter)
	assert_true(player._create_adapter("bridges") is BridgesReplayAdapter)
	assert_true(player._create_adapter("slitherlink") is SlitherlinkReplayAdapter)
	assert_true(player._create_adapter("skyscrapers") is SkyscrapersReplayAdapter)
	assert_true(player._create_adapter("nonograms") is NonogramsReplayAdapter)
	assert_true(player._create_adapter("minesweeper") is MinesweeperReplayAdapter)
	assert_true(player._create_adapter("pipes") is PipesReplayAdapter)
	assert_true(player._create_adapter("islands") is IslandsReplayAdapter)
	assert_true(player._create_adapter("tents") is TentsReplayAdapter)
	assert_true(player._create_adapter("harbor") is HarborReplayAdapter)
	assert_true(player._create_adapter("calcudoku") is CalcudokuReplayAdapter)
	player.free()


func test_replay_factory_rejects_unknown_mode() -> void:
	var player := ReplayPlayerScript.new()
	assert_null(player._create_adapter("carom"),
		"Carom is not a supported puzzle replay mode")
	assert_null(player._create_adapter("does_not_exist"))
	player.free()


# ---------------------------------------------------------------------------
# Help resources
# ---------------------------------------------------------------------------

func test_help_resources_load_for_all_hub_games() -> void:
	var topics := ["sudoku", "shikaku", "blockudoku", "carom",
		"crown_grid", "crown_grid_double", "eclipse_grid", "number_path", "akari", "aquarium", "domino_weave", "charge_grid",
		"bridges", "slitherlink", "skyscrapers", "nonograms", "minesweeper", "pipes", "pipes_torus", "pipes_split",
		"islands", "tents", "harbor", "calcudoku",
		"sudoku_mini", "sudoku_variants", "shikaku_shapes", "shikaku_perimeters"]
	for topic: String in topics:
		var path := "res://assets/help/%s_help.tres" % topic
		assert_true(ResourceLoader.exists(path), "Help resource must exist: %s" % path)
		var content: HelpContent = load(path)
		assert_not_null(content, "Help must load for %s" % topic)
		assert_false(content.body.is_empty(), "%s help body must not be empty" % topic)


# ---------------------------------------------------------------------------
# Save coexistence across all puzzle Games
# ---------------------------------------------------------------------------

func test_save_adapters_have_distinct_game_ids() -> void:
	var adapters := {
		"sudoku": SudokuSaveAdapter.new(),
		"shikaku": ShikakuSaveAdapter.new(),
		"blockudoku": BlockudokuSaveAdapter.new(),
		"crown_grid": CrownGridSaveAdapter.new(),
		"eclipse_grid": EclipseGridSaveAdapter.new(),
		"number_path": NumberPathSaveAdapter.new(),
		"akari": AkariSaveAdapter.new(),
		"aquarium": AquariumSaveAdapter.new(),
		"domino_weave": DominoWeaveSaveAdapter.new(),
		"charge_grid": ChargeGridSaveAdapter.new(),
		"bridges": BridgesSaveAdapter.new(),
		"slitherlink": SlitherlinkSaveAdapter.new(),
		"skyscrapers": SkyscrapersSaveAdapter.new(),
		"nonograms": NonogramsSaveAdapter.new(),
		"minesweeper": MinesweeperSaveAdapter.new(),
		"pipes": PipesSaveAdapter.new(),
		"islands": IslandsSaveAdapter.new(),
		"tents": TentsSaveAdapter.new(),
		"harbor": HarborSaveAdapter.new(),
		"calcudoku": CalcudokuSaveAdapter.new(),
	}
	var seen: Dictionary = {}
	for expected_id in adapters.keys():
		var gid: String = adapters[expected_id]._get_game_id()
		assert_eq(gid, expected_id, "Save adapter id mismatch for %s" % expected_id)
		assert_false(seen.has(gid), "Duplicate save section id: %s" % gid)
		seen[gid] = true


func test_saves_coexist_in_distinct_sections() -> void:
	var test_path := "user://test_logic_games_saves.cfg"
	var original := GameSaveManager.save_path
	GameSaveManager.save_path = test_path
	GameSaveManager.clear_all()

	var adapters := {
		"sudoku": SudokuSaveAdapter.new(),
		"shikaku": ShikakuSaveAdapter.new(),
		"blockudoku": BlockudokuSaveAdapter.new(),
		"crown_grid": CrownGridSaveAdapter.new(),
		"eclipse_grid": EclipseGridSaveAdapter.new(),
		"number_path": NumberPathSaveAdapter.new(),
		"akari": AkariSaveAdapter.new(),
		"aquarium": AquariumSaveAdapter.new(),
		"domino_weave": DominoWeaveSaveAdapter.new(),
		"charge_grid": ChargeGridSaveAdapter.new(),
		"bridges": BridgesSaveAdapter.new(),
		"slitherlink": SlitherlinkSaveAdapter.new(),
		"skyscrapers": SkyscrapersSaveAdapter.new(),
		"nonograms": NonogramsSaveAdapter.new(),
		"minesweeper": MinesweeperSaveAdapter.new(),
		"pipes": PipesSaveAdapter.new(),
		"islands": IslandsSaveAdapter.new(),
		"tents": TentsSaveAdapter.new(),
		"harbor": HarborSaveAdapter.new(),
		"calcudoku": CalcudokuSaveAdapter.new(),
	}
	var sentinel := 1
	for game_id in adapters:
		adapters[game_id].save({"integration_sentinel": sentinel})
		sentinel += 1

	sentinel = 1
	for game_id in adapters:
		assert_eq(
			int(adapters[game_id].restore().get("integration_sentinel", -1)),
			sentinel,
			"%s save must remain isolated" % game_id)
		sentinel += 1

	# Clearing one must not disturb the others.
	adapters["crown_grid"].clear()
	assert_false(adapters["crown_grid"].has_save(), "Crown save cleared")
	for game_id in adapters:
		if game_id != "crown_grid":
			assert_true(adapters[game_id].has_save(),
				"%s save intact after clearing Crown" % game_id)

	GameSaveManager.clear_all()
	GameSaveManager.save_path = original
	if FileAccess.file_exists(test_path):
		DirAccess.remove_absolute(test_path)


# ---------------------------------------------------------------------------
# Achievement trigger keys, categories, uniqueness
# ---------------------------------------------------------------------------

func test_achievement_ids_unique_and_match_dict_key() -> void:
	for id in AchievementCatalog.DEFINITIONS.keys():
		var definition: Dictionary = AchievementCatalog.DEFINITIONS[id]
		assert_eq(str(definition.get("id", "")), id,
			"Achievement dict key must match its id field: %s" % id)


func test_new_game_achievement_categories_registered() -> void:
	for category in ["Crown Grid", "Eclipse Grid", "Number Path", "Akari", "Aquarium", "Domino Weave",
			"Charge Grid", "Bridges", "Slitherlink", "Skyscrapers", "Nonograms", "Minesweeper", "Pipes", "Islands", "Tents & Trees", "Harbor", "Calcudoku"]:
		assert_true(AchievementCatalog.CATEGORY_ORDER.has(category),
			"CATEGORY_ORDER must include %s" % category)


func test_achievement_categories_all_have_defined_order() -> void:
	for id in AchievementCatalog.DEFINITIONS.keys():
		var category: String = str(AchievementCatalog.DEFINITIONS[id].get("category", ""))
		assert_true(AchievementCatalog.CATEGORY_ORDER.has(category),
			"Achievement '%s' uses unordered category '%s'" % [id, category])


func test_new_game_achievements_reference_real_stat_keys() -> void:
	# The stat trigger keys must match the {game_id}.{counter} the game screens emit.
	var expected_keys := {
		"crown_grid_first_win": "crown_grid.games_won",
		"crown_grid_easy_win": "crown_grid.completed_t0",
		"crown_grid_expert_win": "crown_grid.completed_t3",
		"crown_grid_double_hard": "crown_grid.completed_double_t2",
		"crown_grid_10_wins": "crown_grid.games_won",
		"crown_grid_streak_5": "crown_grid.current_streak",
		"eclipse_grid_first_win": "eclipse_grid.games_won",
		"eclipse_grid_small_win": "eclipse_grid.completed_s4",
		"eclipse_grid_large_win": "eclipse_grid.completed_s10",
		"eclipse_grid_10_wins": "eclipse_grid.games_won",
		"eclipse_grid_streak_5": "eclipse_grid.current_streak",
		"number_path_first_win": "number_path.games_won",
		"number_path_easy_win": "number_path.completed_easy",
		"number_path_expert_win": "number_path.completed_expert",
		"number_path_10_wins": "number_path.games_won",
		"number_path_streak_5": "number_path.current_streak",
		"akari_first_win": "akari.games_won",
		"akari_unassisted": "akari.unassisted_wins",
		"akari_large_win": "akari.completed_s9",
		"akari_streak_5": "akari.current_streak",
		"aquarium_first_win": "aquarium.games_won",
		"aquarium_large_win": "aquarium.completed_s7",
		"aquarium_streak_5": "aquarium.current_streak",
		"domino_weave_first_win": "domino_weave.games_won",
		"domino_weave_large_win": "domino_weave.completed_s12",
		"domino_weave_streak_5": "domino_weave.current_streak",
		"charge_grid_first_win": "charge_grid.games_won",
		"charge_grid_hard_win": "charge_grid.completed_t2",
		"charge_grid_streak_5": "charge_grid.current_streak",
		"bridges_first_win": "bridges.games_won",
		"bridges_challenge_win": "bridges.completed_t1",
		"bridges_streak_5": "bridges.current_streak",
		"slitherlink_first_win": "slitherlink.games_won",
		"slitherlink_challenge_win": "slitherlink.completed_t1",
		"slitherlink_streak_5": "slitherlink.current_streak",
		"skyscrapers_first_win": "skyscrapers.games_won",
		"skyscrapers_challenge_win": "skyscrapers.completed_t1",
		"skyscrapers_streak_5": "skyscrapers.current_streak",
		"nonograms_first_win": "nonograms.games_won",
		"nonograms_unassisted": "nonograms.unassisted_wins",
		"nonograms_challenge_win": "nonograms.completed_s10",
		"nonograms_streak_5": "nonograms.current_streak",
		"minesweeper_first_win": "minesweeper.games_won",
		"minesweeper_unassisted": "minesweeper.unassisted_wins",
		"minesweeper_challenge_win": "minesweeper.completed_s12",
		"minesweeper_streak_5": "minesweeper.current_streak",
		"pipes_first_win": "pipes.games_won",
		"pipes_unassisted": "pipes.unassisted_wins",
		"pipes_challenge_win": "pipes.completed_s8",
		"pipes_split_win": "pipes.split_wins",
		"pipes_streak_5": "pipes.current_streak",
		"islands_first_win": "islands.games_won",
		"islands_unassisted": "islands.unassisted_wins",
		"islands_large_win": "islands.completed_s9",
		"islands_streak_5": "islands.current_streak",
		"tents_first_win": "tents.games_won",
		"tents_unassisted": "tents.unassisted_wins",
		"tents_large_win": "tents.completed_s9",
		"tents_streak_5": "tents.current_streak",
		"harbor_first_win": "harbor.games_won",
		"harbor_unassisted": "harbor.unassisted_wins",
		"harbor_challenge_win": "harbor.completed_s7",
		"harbor_streak_5": "harbor.current_streak",
		"calcudoku_first_win": "calcudoku.games_won",
		"calcudoku_unassisted": "calcudoku.unassisted_wins",
		"calcudoku_expert_win": "calcudoku.completed_s7",
		"calcudoku_streak_5": "calcudoku.current_streak",
		"sudoku_mini_win": "sudoku.completed_mini",
		"shikaku_shapes_win": "shikaku.completed_shapes_s5",
		"shikaku_shapes_15_win": "shikaku.completed_shapes_s15",
		"shikaku_perimeters_win": "shikaku.completed_perimeter_s5",
	}
	for id in expected_keys.keys():
		assert_true(AchievementCatalog.DEFINITIONS.has(id),
			"Missing achievement definition: %s" % id)
		var trigger: Dictionary = AchievementCatalog.DEFINITIONS[id].get("trigger", {})
		assert_eq(str(trigger.get("key", "")), expected_keys[id],
			"Achievement '%s' trigger key must be %s" % [id, expected_keys[id]])


func test_achievement_prerequisites_reference_existing_ids() -> void:
	for id in AchievementCatalog.DEFINITIONS.keys():
		var prereq: String = str(AchievementCatalog.DEFINITIONS[id].get("prerequisite_id", ""))
		if prereq != "":
			assert_true(AchievementCatalog.DEFINITIONS.has(prereq),
				"Achievement '%s' references missing prerequisite '%s'" % [id, prereq])


# ---------------------------------------------------------------------------
# LaunchParams backward compatibility
# ---------------------------------------------------------------------------

func test_launch_params_defaults_unchanged() -> void:
	var params := LaunchParams.new()
	assert_eq(params.option_value, 0)
	assert_eq(params.rule_set, 0, "Default rule_set must remain standard (0)")
	assert_false(params.online)


func test_menu_config_builds_launch_params_without_rule_set() -> void:
	# MenuConfig defaults to Classic; the menu applies the selected rule set.
	var config: MenuConfig = load("res://assets/menu/crown_grid_menu.tres")
	var params: LaunchParams = config.build_launch_params(1)
	assert_eq(params.rule_set, 0, "MenuConfig must not set a non-standard rule_set")


# ---------------------------------------------------------------------------
# Mode labels / option-to-mode mapping and legacy Sudoku/Shikaku behavior
# ---------------------------------------------------------------------------

func test_sudoku_mini_is_a_mode_not_a_hub_game() -> void:
	for entry: GameEntry in GameRegistry.ENTRIES:
		assert_ne(entry.id, "mini", "Mini Sudoku must not be a separate Hub Game")
		assert_ne(entry.id, "sudoku_mini", "Mini Sudoku must not be a separate Hub Game")
	var menu = load("res://scripts/sudoku/sudoku_menu.gd").new()
	menu._rule_set_index = menu.RULE_SET_MINI
	var params: LaunchParams = menu._build_launch_params(4)
	assert_eq(params.rule_set, menu.RULE_SET_MINI)
	assert_eq(params.option_value, 0, "Mini must force its single quick-play option")
	assert_eq(Array(menu.MINI_MODES), ["mini"])
	menu.free()


func test_shikaku_variants_are_modes_not_hub_games() -> void:
	for entry: GameEntry in GameRegistry.ENTRIES:
		assert_ne(entry.id, "shapes", "Shikaku Shapes must not be a separate Hub Game")
		assert_ne(entry.id, "shikaku_shapes", "Shikaku Shapes must not be a separate Hub Game")
		assert_false(entry.id in ["perimeters", "shikaku_perimeters"])
	var menu = load("res://scripts/shikaku/shikaku_menu.gd").new()
	var config: MenuConfig = load("res://assets/menu/shikaku_menu.tres")
	var sizes := Array(config.option_values)
	assert_eq(sizes, [5, 7, 8, 10, 12, 15])
	menu._mode_index = menu.MODE_SHAPES
	for size in sizes:
		var params: LaunchParams = menu._build_launch_params(size)
		assert_eq(params.rule_set, menu.MODE_SHAPES)
		assert_eq(params.option_value, size)
	assert_eq(Array(menu.SHAPES_LEADERBOARD_MODES),
		["shapes_5", "shapes_7", "shapes_8", "shapes_10", "shapes_12", "shapes_15"])
	menu._mode_index = menu.MODE_PERIMETERS
	for size in [5, 7]:
		var params: LaunchParams = menu._build_launch_params(size)
		assert_eq(params.rule_set, 2)
		assert_eq(params.option_value, size)
	menu.free()


func test_pipes_variants_are_modes_not_hub_games() -> void:
	for entry: GameEntry in GameRegistry.ENTRIES:
		assert_ne(entry.id, "pipes_torus", "Pipes Torus must not be a separate Hub Game")
		assert_ne(entry.id, "torus", "Pipes Torus must not be a separate Hub Game")
		assert_false(entry.id in ["pipes_split", "split_circuit"])
	var menu = load("res://scripts/pipes/pipes_menu.gd").new()
	var config: MenuConfig = load("res://assets/menu/pipes_menu.tres")
	var sizes := Array(config.option_values)
	assert_eq(sizes, [4, 6, 8])
	menu._rule_set_index = PipesPuzzle.RULE_TORUS
	for size in sizes:
		var params: LaunchParams = menu._build_launch_params(size)
		assert_eq(params.rule_set, PipesPuzzle.RULE_TORUS)
		assert_eq(params.option_value, size)
	assert_eq(menu._get_help_topic(), "pipes_torus")
	menu._rule_set_index = PipesPuzzle.RULE_SPLIT
	for size in sizes:
		var params: LaunchParams = menu._build_launch_params(size)
		assert_eq(params.rule_set, 2)
		assert_eq(params.option_value, size)
	assert_eq(menu._get_help_topic(), "pipes_split")
	assert_eq(Array(menu._get_leaderboard_entries().modes),
		["4", "6", "8", "torus_4", "torus_6", "torus_8", "split_4", "split_6", "split_8"])
	menu.free()


func test_legacy_sudoku_and_shikaku_launch_defaults_remain_standard() -> void:
	var sudoku = load("res://scripts/sudoku/sudoku_menu.gd").new()
	var sudoku_params: LaunchParams = sudoku._build_launch_params(3)
	assert_eq(sudoku_params.rule_set, sudoku.RULE_SET_STANDARD)
	assert_eq(sudoku_params.option_value, 3)
	sudoku.free()

	var shikaku = load("res://scripts/shikaku/shikaku_menu.gd").new()
	var shikaku_params: LaunchParams = shikaku._build_launch_params(10)
	assert_eq(shikaku_params.rule_set, shikaku.MODE_STANDARD)
	assert_eq(shikaku_params.option_value, 10)
	shikaku.free()


func test_mini_stats_history_excludes_standard_sudoku() -> void:
	var test_path := "user://test_logic_games_stats.cfg"
	var original := GameStatsManager.save_path
	GameStatsManager.save_path = test_path
	GameStatsManager.clear("sudoku")
	GameStatsManager.record("sudoku", {
		"time": 45.0,
		"difficulty": 0,
		"rule_set": 4,
	})
	GameStatsManager.record("sudoku", {
		"time": 120.0,
		"difficulty": 0,
		"rule_set": 0,
	})

	var screen := SudokuStatsScreenScript.new()
	var mini_times: Array = screen._get_time_history_for_rule_set(4)
	screen.free()
	assert_eq(mini_times, [45.0])

	GameStatsManager.save_path = original
	if FileAccess.file_exists(test_path):
		DirAccess.remove_absolute(test_path)


func test_crown_grid_option_values_map_to_leaderboard_modes() -> void:
	# Crown Grid tier options (0..3) map positionally to easy/medium/hard/expert.
	var config: MenuConfig = load("res://assets/menu/crown_grid_menu.tres")
	assert_eq(config.option_values.size(), config.leaderboard_modes.size(),
		"Each Crown Grid option value must map to one leaderboard mode")


func test_eclipse_grid_option_values_are_raw_sizes() -> void:
	var config: MenuConfig = load("res://assets/menu/eclipse_grid_menu.tres")
	var values: Array[int] = []
	for v in config.option_values:
		values.append(v)
	assert_eq(values, [4, 6, 8, 10], "Eclipse Grid sizes are raw 4/6/8/10")
	assert_eq(Array(config.leaderboard_modes), ["4", "6", "8", "10"])


func test_calcudoku_option_values_map_to_leaderboard_modes() -> void:
	var config: MenuConfig = load("res://assets/menu/calcudoku_menu.tres")
	var values: Array[int] = []
	for v in config.option_values:
		values.append(v)
	assert_eq(values, [4, 5, 6, 7], "Calcudoku sizes are raw 4/5/6/7")
	assert_eq(Array(config.leaderboard_modes), ["4", "5", "6", "7"])
	assert_eq(config.abandon_stat_save_key, "size")
	assert_eq(config.abandon_stat_prefix, "abandoned_s")
