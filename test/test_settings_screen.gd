extends GutTest

## Scene tests for data-driven SettingsScreen over GameRulesRegistry.
## Verifies built-in game rule sections, control interaction + isolated persistence,
## game-picker (no game rules) rendering, and extensibility via custom schemas.

const SettingsScene := preload("res://scenes/settings.tscn")
const SettingsScreenScript := preload("res://scripts/settings_screen.gd")
const EditorScene := preload("res://scenes/theme_editor.tscn")
const PaletteEditor := preload("res://scripts/theme_editor_screen.gd")
const PlatformSettingsScript := preload("res://scripts/autoload/platform_settings.gd")

const TEST_SETTINGS_PATH := "user://test_settings_screen.cfg"

var _orig_save_path: String = ""
var _orig_identity_path: String
var _orig_submission: bool
var _orig_return_scene: String = ""
var _orig_rules: Dictionary = {}
var _orig_registered: Dictionary = {}
var _orig_schemas: Dictionary = {}
var _orig_scene_to_game_id: Dictionary = {}
var _orig_builtins_registered: bool = false
var _orig_mode: String
var _orig_palettes: Array
var _orig_palette_index: int
var _orig_sound_enabled: bool
var _orig_quiet_sounds: bool
var _orig_mirror_controls: bool
var _orig_pause_on_app_switch: bool
var _orig_sfx_volume: float
var _orig_screen_shake: bool
var _orig_shockwave: bool
var _orig_particles: bool
var _orig_touch_ripples: bool
var _orig_reduce_motion_saved: Dictionary


func before_each() -> void:
	_orig_save_path = PlatformSettings.save_path
	_orig_identity_path = PlayerIdentity.save_path
	_orig_submission = PlayerIdentity.leaderboard_data_enabled
	_orig_return_scene = SettingsScreenScript.return_scene
	_orig_rules = GameRulesRegistry._rules.duplicate(true)
	_orig_registered = GameRulesRegistry._registered.duplicate(true)
	_orig_schemas = GameRulesRegistry._schemas.duplicate(true)
	_orig_scene_to_game_id = GameRulesRegistry._scene_to_game_id.duplicate(true)
	_orig_builtins_registered = GameRulesRegistry._builtins_registered
	_orig_mode = AppTheme.palette.get_mode()
	_orig_palettes = AppTheme.palette.custom_palettes
	_orig_palette_index = AppTheme.palette.active_custom_palette_index
	_orig_sound_enabled = PlatformSettings.sound_enabled
	_orig_quiet_sounds = PlatformSettings.quiet_sounds
	_orig_mirror_controls = PlatformSettings.mirror_controls
	_orig_pause_on_app_switch = PlatformSettings.pause_on_app_switch
	_orig_sfx_volume = PlatformSettings.sfx_volume
	_orig_screen_shake = PlatformSettings.screen_shake_enabled
	_orig_shockwave = PlatformSettings.shockwave_enabled
	_orig_particles = PlatformSettings.particle_effects_enabled
	_orig_touch_ripples = PlatformSettings.touch_ripples_enabled
	_orig_reduce_motion_saved = PlatformSettings._reduce_motion_saved_effects.duplicate()

	_cleanup_test_file()
	PlatformSettings.save_path = TEST_SETTINGS_PATH
	PlayerIdentity.save_path = TEST_SETTINGS_PATH
	PlatformSettings.sound_enabled = false
	PlatformSettings.quiet_sounds = false
	PlatformSettings.mirror_controls = false
	PlatformSettings.pause_on_app_switch = false
	PlatformSettings.sfx_volume = 1.0
	PlatformSettings.screen_shake_enabled = true
	PlatformSettings.shockwave_enabled = true
	PlatformSettings.particle_effects_enabled = true
	PlatformSettings.touch_ripples_enabled = true
	PlatformSettings._reduce_motion_saved_effects.clear()
	FeedbackManager.apply_sfx_bus_volume()
	AppTheme.palette.custom_palettes = []
	AppTheme.palette.active_custom_palette_index = -1

	# Reset registry cleanly against the empty isolated test settings path
	GameRulesRegistry._rules.clear()
	GameRulesRegistry._registered.clear()
	GameRulesRegistry._schemas.clear()
	GameRulesRegistry._scene_to_game_id.clear()
	GameRulesRegistry._builtins_registered = false


func after_each() -> void:
	GameRulesRegistry._rules = _orig_rules
	GameRulesRegistry._registered = _orig_registered
	GameRulesRegistry._schemas = _orig_schemas
	GameRulesRegistry._scene_to_game_id = _orig_scene_to_game_id
	GameRulesRegistry._builtins_registered = _orig_builtins_registered
	SettingsScreenScript.return_scene = _orig_return_scene
	AppTheme.palette.custom_palettes = _orig_palettes
	AppTheme.palette.active_custom_palette_index = _orig_palette_index
	AppTheme.set_theme_mode(_orig_mode)
	_cleanup_test_file()
	PlatformSettings.save_path = _orig_save_path
	PlayerIdentity.save_path = _orig_identity_path
	PlayerIdentity.leaderboard_data_enabled = _orig_submission
	PlatformSettings.sound_enabled = _orig_sound_enabled
	PlatformSettings.quiet_sounds = _orig_quiet_sounds
	PlatformSettings.mirror_controls = _orig_mirror_controls
	PlatformSettings.pause_on_app_switch = _orig_pause_on_app_switch
	PlatformSettings.sfx_volume = _orig_sfx_volume
	PlatformSettings.screen_shake_enabled = _orig_screen_shake
	PlatformSettings.shockwave_enabled = _orig_shockwave
	PlatformSettings.particle_effects_enabled = _orig_particles
	PlatformSettings.touch_ripples_enabled = _orig_touch_ripples
	PlatformSettings._reduce_motion_saved_effects = _orig_reduce_motion_saved
	FeedbackManager.apply_sfx_bus_volume()


func _cleanup_test_file() -> void:
	if FileAccess.file_exists(TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(TEST_SETTINGS_PATH)


func _open_settings(scene_path: String) -> SettingsScreenScript:
	SettingsScreenScript.return_scene = scene_path
	var screen := SettingsScene.instantiate() as SettingsScreenScript
	add_child_autofree(screen)
	return screen


func _open_phone(scene_path: String) -> SettingsScreenScript:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	SettingsScreenScript.return_scene = scene_path
	var screen := SettingsScene.instantiate() as SettingsScreenScript
	viewport.add_child(screen)
	return screen


func _get_headers(screen: SettingsScreenScript) -> Array[String]:
	var headers: Array[String] = []
	for heading: Label in screen.columns.find_children("Heading", "Label", true, false):
		headers.append(heading.text)
	return headers


func _find_row_control(screen: CollectionPage, label_text: String) -> Control:
	for control: Control in screen.columns.find_children("*", "Control", true, false):
		if control.accessibility_name == label_text or (control is Button and control.text == label_text):
			return control
	return null


func _get_option_items(btn: OptionButton) -> Array[String]:
	var items: Array[String] = []
	for i in range(btn.item_count):
		items.append(btn.get_item_text(i))
	return items


func _read_persisted_value(section: String, key: String, default: Variant = null) -> Variant:
	var reader: Node = PlatformSettingsScript.new()
	autofree(reader)
	reader.save_path = TEST_SETTINGS_PATH
	return reader.get_section_value(section, key, default)


# --- Built-in game rule sections ---

func test_sudoku_scenes_render_expected_header_and_controls() -> void:
	for scene_path in [Scenes.SUDOKU_MENU, Scenes.SUDOKU_GAME]:
		var screen := _open_settings(scene_path)
		assert_eq(_get_headers(screen), ["APPEARANCE", "SUDOKU", "GENERAL", "EFFECTS", "LEADERBOARDS"])

		var input_mode := _find_row_control(screen, "Input Mode") as OptionButton
		assert_not_null(input_mode)
		assert_eq(_get_option_items(input_mode), ["Cell First", "Number First"])
		assert_eq(input_mode.selected, 0)

		var error_mode := _find_row_control(screen, "Error Mode") as OptionButton
		assert_not_null(error_mode)
		assert_eq(_get_option_items(error_mode), ["Strict (3 Strikes)", "Free"])
		assert_eq(error_mode.selected, 0)

		var highlight := _find_row_control(screen, "Highlight Row/Column/Box") as CheckButton
		assert_not_null(highlight)
		assert_true(highlight.button_pressed)

		var pencil := _find_row_control(screen, "Auto-Prune Notes") as CheckButton
		assert_not_null(pencil)
		assert_false(pencil.button_pressed)


func test_shikaku_mistakes_stay_hidden_until_enabled_in_settings() -> void:
	var menu_settings := _open_settings(Scenes.SHIKAKU_MENU)
	var game = load(Scenes.SHIKAKU_GAME).instantiate()
	add_child_autofree(game)
	# The horizontal 2 satisfies its clue but leaves no room for the 4.
	var misplaced := Rect2i(0, 0, 2, 1)
	var correct := Rect2i(0, 2, 3, 1)
	game._setup_game({
		"width": 3, "height": 3,
		"anchors": {"0,0": 2, "2,0": 4, "1,2": 3},
		"solution": [Rect2i(0, 0, 1, 2), Rect2i(1, 0, 2, 2), correct],
		"placed_rects": [misplaced, correct],
	})
	var status := game.get_node("%Status") as Label
	assert_false(game.board.rect_is_wrong.has(true))
	assert_false(status.text.contains("striped"))

	var toggle := _find_row_control(menu_settings, "Highlight mistakes") as CheckButton
	assert_not_null(toggle)
	if not toggle:
		return
	assert_false(toggle.button_pressed)
	remove_child(game)
	toggle.button_pressed = true
	add_child(game)
	assert_true(_read_persisted_value("shikaku", "highlight_mistakes", false))
	assert_eq(game.board.rect_is_wrong, [true, false])
	assert_string_contains(status.text, "striped")

	remove_child(game)
	var game_settings := _open_settings(Scenes.SHIKAKU_GAME)
	var in_game_toggle := _find_row_control(game_settings, "Highlight mistakes") as CheckButton
	assert_true(in_game_toggle.button_pressed)
	in_game_toggle.button_pressed = false
	add_child(game)
	assert_false(game.board.rect_is_wrong.has(true))
	assert_false(status.text.contains("striped"))
	assert_eq(game.board.placed_rects, [misplaced, correct])


func test_perimeters_dead_end_stays_unmarked_until_enabled_and_rethemes_on_return() -> void:
	var settings := _open_settings(Scenes.SHIKAKU_GAME)
	var game = load(Scenes.SHIKAKU_GAME).instantiate()
	add_child_autofree(game)
	var wrong := Rect2i(3, 0, 1, 5)
	game._setup_game({
		"width": 5, "height": 5, "mode": ShikakuLogic.RULE_SET_PERIMETERS,
		"anchors": {"0,0": {"perimeter": 12}, "3,2": {"perimeter": 12}},
		"solution": [Rect2i(0, 0, 5, 1), Rect2i(2, 1, 3, 3)],
		"placed_rects": [wrong],
	})
	assert_false(game.board.rect_is_wrong.has(true))
	remove_child(game)
	var toggle := _find_row_control(settings, "Highlight mistakes") as CheckButton
	toggle.button_pressed = true
	var error := Color("a01230")
	var idx := AppTheme.palette.add_custom_palette("Paper", Color.WHITE, Color("142050"), Color.PURPLE, error)
	AppTheme.palette.active_custom_palette_index = idx
	AppTheme.set_theme_mode("custom")
	add_child(game)
	var status := game.get_node("%Status") as Label
	assert_eq(game.board.rect_is_wrong, [true])
	assert_string_contains(status.text, "striped")
	assert_eq(status.get_theme_color("font_color"), error)
	toggle.button_pressed = false
	assert_false(game.board.rect_is_wrong.has(true))
	assert_eq(game.board.placed_rects, [wrong])


func test_harbor_live_counts_are_opt_in_and_shared_between_menu_and_board() -> void:
	var menu := _open_settings(Scenes.HARBOR_MENU)
	var toggle := _find_row_control(menu, "Show live line counts") as CheckButton
	assert_not_null(toggle)
	assert_false(toggle.button_pressed)
	toggle.button_pressed = true
	assert_true(_read_persisted_value("harbor", "show_counts", false))
	var game := _open_settings(Scenes.HARBOR_GAME)
	assert_true((_find_row_control(game, "Show live line counts") as CheckButton).button_pressed)


func test_nonograms_drag_style_is_shared_between_board_and_menu() -> void:
	var game := _open_settings(Scenes.NONOGRAMS_GAME)
	var style := _find_row_control(game, "Drag painting") as OptionButton
	assert_eq(_get_option_items(style), ["Straight", "Freehand"])
	assert_eq(style.selected, 0)
	style.item_selected.emit(1)
	assert_eq(_read_persisted_value("nonograms", "drag_style", ""), "freehand")
	var menu := _open_settings(Scenes.NONOGRAMS_MENU)
	assert_eq((_find_row_control(menu, "Drag painting") as OptionButton).selected, 1)


func test_tents_and_minesweeper_scenes_render_opt_in_smart_assist_controls_off_by_default() -> void:
	for scene_path in [Scenes.TENTS_MENU, Scenes.TENTS_GAME]:
		var screen := _open_settings(scene_path)
		assert_eq(_get_headers(screen), ["APPEARANCE", "TENTS & TREES", "GENERAL", "EFFECTS", "LEADERBOARDS"])
		var auto_grass := _find_row_control(screen, "Auto-Mark Grass") as CheckButton
		assert_not_null(auto_grass)
		assert_false(auto_grass.button_pressed)

	var tents_screen := _open_settings(Scenes.TENTS_GAME)
	var auto_grass_toggle := _find_row_control(tents_screen, "Auto-Mark Grass") as CheckButton
	auto_grass_toggle.button_pressed = true
	assert_true(GameRulesRegistry.get_rule("tents", "auto_grass"))
	assert_true(_read_persisted_value("tents", "auto_grass", false))

	for scene_path in [Scenes.MINESWEEPER_MENU, Scenes.MINESWEEPER_GAME]:
		var screen := _open_settings(scene_path)
		assert_eq(_get_headers(screen), ["APPEARANCE", "MINESWEEPER", "GENERAL", "EFFECTS", "LEADERBOARDS"])
		var auto_flag := _find_row_control(screen, "Auto-Flag Saturated Numbers") as CheckButton
		assert_not_null(auto_flag)
		assert_false(auto_flag.button_pressed)
		var no_flag := _find_row_control(screen, "No-Flag Mode") as CheckButton
		assert_not_null(no_flag)
		assert_false(no_flag.button_pressed)
		var touch := _find_row_control(screen, "Tap to flag, hold to reveal") as CheckButton
		assert_not_null(touch)
		assert_false(touch.button_pressed)

	var ms_screen := _open_settings(Scenes.MINESWEEPER_GAME)
	var auto_flag_toggle := _find_row_control(ms_screen, "Auto-Flag Saturated Numbers") as CheckButton
	var no_flag_toggle := _find_row_control(ms_screen, "No-Flag Mode") as CheckButton
	var touch_toggle := _find_row_control(ms_screen, "Tap to flag, hold to reveal") as CheckButton
	auto_flag_toggle.button_pressed = true
	touch_toggle.button_pressed = true
	no_flag_toggle.button_pressed = true
	assert_true(GameRulesRegistry.get_rule("minesweeper", "auto_flag_numbers"))
	assert_true(GameRulesRegistry.get_rule("minesweeper", "no_flag_mode"))
	assert_true(_read_persisted_value("minesweeper", "auto_flag_numbers", false))
	assert_true(_read_persisted_value("minesweeper", "no_flag_mode", false))
	assert_true(_read_persisted_value("minesweeper", "tap_to_flag", false))


func test_blockudoku_scenes_render_expected_header_and_controls() -> void:
	for scene_path in [Scenes.BLOCKUDOKU_MENU, Scenes.BLOCKUDOKU_GAME]:
		var screen := _open_settings(scene_path)
		assert_eq(_get_headers(screen), ["APPEARANCE", "BLOCKUDOKU SHAPES", "GENERAL", "EFFECTS", "LEADERBOARDS"])

		var expected_toggles := {
			"Pentominoes (5-cell standard)": true,
			"P-Pentomino (2×2 + tail)": false,
			"W-Pentomino (stair-step)": false,
			"Y-Pentomino (4-long + branch)": false,
			"F-Pentomino (asymmetric)": false,
			"N-Pentomino (zigzag)": false,
			"Hexominoes (6-cell)": false,
			"Diagonals": false,
			"Rotation Mode (tap to rotate)": false,
		}
		for label_text in expected_toggles.keys():
			var toggle := _find_row_control(screen, label_text) as CheckButton
			assert_not_null(toggle, "Missing Blockudoku toggle '%s'" % label_text)
			assert_eq(toggle.button_pressed, expected_toggles[label_text],
				"Unexpected initial value for '%s'" % label_text)

		var drag_offset := _find_row_control(screen, "Drag Offset") as OptionButton
		assert_not_null(drag_offset)
		assert_eq(_get_option_items(drag_offset), ["None", "Small", "Medium", "Large"])
		assert_eq(drag_offset.selected, 1)


func test_number_path_scenes_render_expected_header_and_controls() -> void:
	for scene_path in [Scenes.NUMBER_PATH_MENU, Scenes.NUMBER_PATH_GAME]:
		var screen := _open_settings(scene_path)
		assert_eq(_get_headers(screen), ["APPEARANCE", "NUMBER PATH", "GENERAL", "EFFECTS", "LEADERBOARDS"])

		var style_btn := _find_row_control(screen, "Checkpoint Style") as OptionButton
		assert_not_null(style_btn)
		assert_eq(_get_option_items(style_btn), ["Auto (Theme)", "High Contrast", "Dark Core", "Solid Fill"])
		assert_eq(style_btn.selected, 0)

		var size_btn := _find_row_control(screen, "Number Size") as OptionButton
		assert_not_null(size_btn)
		assert_eq(_get_option_items(size_btn), ["Normal", "Large"])
		assert_eq(size_btn.selected, 0)


func test_game_picker_renders_no_game_specific_section() -> void:
	var screen := _open_settings(Scenes.GAME_PICKER)
	assert_eq(_get_headers(screen), ["APPEARANCE", "GENERAL", "EFFECTS", "LEADERBOARDS"])
	assert_false(screen.get_node("%Footer").visible)
	assert_null(_find_row_control(screen, "Input Mode"))
	assert_null(_find_row_control(screen, "Drag Offset"))
	assert_null(_find_row_control(screen, "Checkpoint Style"))


func _open_order(screen: SettingsScreenScript) -> GameDialog:
	(_find_row_control(screen, "Game order") as Button).pressed.emit()
	return screen.find_children("*", "AcceptDialog", true, false).front() as GameDialog


func _order_button(dialog: GameDialog, caption: String) -> Button:
	for button: Button in dialog.find_children("*", "Button", true, false):
		if button.accessibility_name == caption or button.text == caption:
			return button
	return null


func test_game_order_moves_favorites_and_only_commits_on_save() -> void:
	var screen := _open_phone(Scenes.GAME_PICKER)
	(screen.get_viewport() as SubViewport).size = Vector2i(320, 568)
	var dialog := _open_order(screen)
	await wait_process_frames(4)
	assert_null(_order_button(dialog, "Carom"))
	var defaults := GameRegistry.default_hub_order()
	var favorite := _order_button(dialog, "Blockudoku")
	dialog._scroll.ensure_control_visible(favorite)
	await wait_process_frames(2)
	assert_gt(dialog._scroll.scroll_vertical, 0)
	favorite.pressed.emit()
	await wait_process_frames(2)
	assert_eq(dialog._scroll.scroll_vertical, 0)
	assert_true(_order_button(dialog, "Move Blockudoku up").disabled)
	var down := _order_button(dialog, "Move Shikaku down")
	var up := _order_button(dialog, "Move Sudoku up")
	var shikaku_rank := down.get_parent().get_index()
	var sudoku_rank := up.get_parent().get_index()
	down.pressed.emit()
	up.pressed.emit()
	assert_eq(_read_persisted_value("hub", "game_order"), defaults)
	dialog.confirmed.emit()
	await wait_process_frames(2)
	var saved: Array = _read_persisted_value("hub", "game_order")
	assert_eq(saved.front(), "blockudoku")
	assert_eq(saved.find("shikaku"), shikaku_rank + 1)
	assert_eq(saved.find("sudoku"), sudoku_rank - 1)

	dialog = _open_order(screen)
	_order_button(dialog, "Reset").pressed.emit()
	_order_button(dialog, "Cancel").pressed.emit()
	await wait_process_frames(2)
	assert_eq(_read_persisted_value("hub", "game_order"), saved)
	dialog = _open_order(screen)
	_order_button(dialog, "Reset").pressed.emit()
	dialog.confirmed.emit()
	assert_eq(_read_persisted_value("hub", "game_order"), defaults)


func test_game_order_keeps_edits_for_retry_when_saving_fails() -> void:
	var screen := _open_phone(Scenes.GAME_PICKER)
	(screen.get_viewport() as SubViewport).size = Vector2i(320, 568)
	var dialog := _open_order(screen)
	await wait_process_frames(4)
	_order_button(dialog, "Blockudoku").pressed.emit()
	_order_button(dialog, "Show Sudoku on Hub").button_pressed = false
	await wait_process_frames(2)
	dialog._scroll.scroll_vertical = 200
	# The existing settings file cannot also be a directory.
	PlatformSettings.save_path = TEST_SETTINGS_PATH.path_join("unwritable.cfg")
	dialog.confirmed.emit()
	PlatformSettings.save_path = TEST_SETTINGS_PATH
	# Linux rejects the path on open; Windows rejects it on write.
	assert_push_error("settings:")
	await wait_process_frames(3)
	assert_true(dialog.visible)
	assert_string_contains(dialog._message.text, "Could not save your game order")
	assert_true(dialog._scroll.get_global_rect().encloses(dialog._message.get_global_rect()))
	assert_eq(_read_persisted_value("hub", "game_order"), GameRegistry.default_hub_order())
	assert_eq(GameRegistry.hidden_hub_games(), [])
	dialog.confirmed.emit()
	await wait_process_frames(2)
	assert_false(is_instance_valid(dialog))
	assert_eq(_read_persisted_value("hub", "game_order").front(), "blockudoku")
	assert_eq(GameRegistry.hidden_hub_games(), ["sudoku"])


func test_game_order_keeps_hidden_games_in_place_and_stages_visibility_until_save() -> void:
	var screen := _open_phone(Scenes.GAME_PICKER)
	var viewport := screen.get_viewport() as SubViewport
	viewport.size = Vector2i(320, 568)
	viewport.gui_embed_subwindows = true
	var dialog := _open_order(screen)
	await wait_process_frames(4)
	var toggle := _order_button(dialog, "Show Minesweeper on Hub") as CheckButton
	assert_true(toggle.button_pressed)
	assert_gte(toggle.size.x, 44.0)
	assert_gte(toggle.size.y, 44.0)
	assert_true(dialog._scroll.get_global_rect().encloses(toggle.get_global_rect()))
	assert_null(_order_button(dialog, "Show Carom on Hub"))
	var point := Vector2(dialog.position) + toggle.get_global_rect().get_center()
	viewport.push_input(GutInputFactory.mouse_motion(point), true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(point), true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(point), true)
	assert_false(toggle.button_pressed)
	_order_button(dialog, "Move Minesweeper down").pressed.emit()
	assert_true(GameRegistry.hidden_hub_games().is_empty())
	dialog.confirmed.emit()
	await wait_process_frames(2)
	var order := GameRegistry.hub_order()
	assert_eq(order[1], "minesweeper")
	assert_eq(GameRegistry.hidden_hub_games(), ["minesweeper"])

	dialog = _open_order(screen)
	toggle = _order_button(dialog, "Show Minesweeper on Hub")
	assert_false(toggle.button_pressed)
	assert_eq(toggle.get_parent().get_index(), 1)
	_order_button(dialog, "Reset").pressed.emit()
	assert_true(toggle.button_pressed)
	_order_button(dialog, "Cancel").pressed.emit()
	await wait_process_frames(2)
	assert_eq(GameRegistry.hidden_hub_games(), ["minesweeper"])
	assert_eq(GameRegistry.hub_order(), order)

	dialog = _open_order(screen)
	_order_button(dialog, "Show Minesweeper on Hub").button_pressed = true
	dialog.confirmed.emit()
	assert_true(GameRegistry.hidden_hub_games().is_empty())
	assert_eq(GameRegistry.hub_order(), order)


func test_shortcut_opens_the_game_section_after_layout() -> void:
	var screen := _open_phone(Scenes.BLOCKUDOKU_MENU)
	await screen.open_game_options("blockudoku")
	await wait_process_frames(2)
	var heading := screen.columns.find_children("Heading", "Label", true, false)[1] as Label
	assert_eq(heading.global_position.y, screen.scroll.global_position.y)
	var rotation := _find_row_control(screen, "Rotation Mode (tap to rotate)")
	assert_true(screen.scroll.get_global_rect().encloses(rotation.get_global_rect()))


func test_drag_over_switch_reaches_last_row_without_toggling_then_reflows_on_desktop() -> void:
	var screen := _open_phone(Scenes.GAME_PICKER)
	await wait_process_frames(4)
	var viewport := screen.get_viewport() as SubViewport
	var toggle := _find_row_control(screen, "Screen shake") as CheckButton
	var delete := _find_row_control(screen, "Delete leaderboard data")
	screen.scroll.ensure_control_visible(toggle)
	await wait_process_frames(2)
	var area: Rect2 = screen.scroll.get_global_rect()
	assert_true(area.encloses(toggle.get_global_rect()))
	assert_false(area.intersects(delete.get_global_rect()))
	watch_signals(toggle)
	var motion := GutInputFactory.mouse_motion(toggle.get_global_rect().get_center())
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	var distance := delete.get_global_rect().end.y - area.end.y + 20.0
	motion = GutInputFactory.mouse_relative_motion(Vector2(0, -distance), motion)
	viewport.push_input(motion, true)
	await wait_process_frames(2)
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	assert_signal_not_emitted(toggle, "toggled")
	assert_true(area.encloses(delete.get_global_rect()))

	viewport.size = Vector2i(1280, 800)
	await wait_process_frames(4)
	var headings := screen.columns.find_children("Heading", "Label", true, false)
	assert_eq(headings[0].global_position.y, headings[2].global_position.y)
	assert_gt(headings[2].global_position.x, headings[0].global_position.x)
	assert_true(screen.scroll.get_global_rect().encloses(delete.get_global_rect()))


func test_swatch_selection_persists_and_follows_theme_editor_on_return() -> void:
	AppTheme.set_theme_mode("light")
	var screen := _open_settings(Scenes.GAME_PICKER)
	var light := _find_row_control(screen, "Light") as Button
	var custom := _find_row_control(screen, "Custom") as Button
	assert_true(light.button_pressed)
	custom.pressed.emit()
	assert_true(custom.button_pressed)
	assert_false(light.button_pressed)
	assert_false(AppTheme.palette.get_active_custom_palette().is_empty())
	assert_eq(_read_persisted_value("display", "dark_mode"), "custom")

	remove_child(screen)
	AppTheme.set_theme_mode("dark")
	add_child(screen)
	assert_false(custom.button_pressed)
	assert_true((_find_row_control(screen, "Dark") as Button).button_pressed)


func test_palette_editor_previews_before_applying_and_updates_settings_on_return() -> void:
	AppTheme.set_theme_mode("dark")
	var settings := _open_settings(Scenes.GAME_PICKER)
	remove_child(settings)
	var editor := EditorScene.instantiate() as PaletteEditor
	add_child_autofree(editor)
	var saved := AppTheme.palette.get_active_custom_palette()
	var primary := _find_row_control(editor, "Primary") as ColorPickerButton
	primary.color = saved.bg
	primary.color_changed.emit(primary.color)
	assert_true(editor._warning.visible)
	assert_string_contains(editor._warning.text, "Primary")
	(_find_row_control(editor, "Blue & gold") as Button).pressed.emit()
	assert_false(editor._warning.visible)
	assert_true(editor._unsaved)
	assert_eq(AppTheme.palette.get_mode(), "dark")
	assert_eq(AppTheme.palette.get_active_custom_palette(), saved)
	var preview := editor._preview.colors
	assert_ne(preview.text_given, saved.accent)
	(_find_row_control(editor, "Apply & save") as Button).pressed.emit()
	assert_false(editor._unsaved)
	assert_eq(editor._status.text, "In use")
	var loaded := ThemePalette.new()
	loaded.load()
	loaded.set_mode(loaded.get_mode())
	assert_true(loaded.is_custom())
	for key in ["background", "text_given", "text_placed", "text_error"]:
		assert_true(loaded.get_color(key).is_equal_approx(preview[key]), key)
	add_child(settings)
	assert_true((_find_row_control(settings, "Custom") as Button).button_pressed)
	assert_eq(settings.title_label.get_theme_color("font_color"), preview.text_given)
	assert_eq(settings.columns.theme.get_color("button_checked_color", "CheckButton"), preview.text_placed)


func test_light_custom_background_does_not_bloom_and_low_contrast_actions_remain_readable() -> void:
	var editor := EditorScene.instantiate() as PaletteEditor
	add_child_autofree(editor)
	var apply := _find_row_control(editor, "Apply & save") as Button
	editor._set_colors({"bg": Color.WHITE, "accent": Color.BLACK, "secondary": Color("122755"), "error": Color.WHITE})
	assert_string_contains(editor._warning.text, "Error")
	apply.pressed.emit()
	assert_false(AppTheme._world_env.is_inside_tree())
	assert_eq(editor.title_label.get_theme_color("font_color"), Color.BLACK)
	var remove := _find_row_control(editor, "Delete") as Button
	assert_eq(remove.get_theme_color("font_color"), Color.BLACK)
	assert_eq(AppTheme.get_color("text_error"), Color.WHITE, "Contrast fallback must not rewrite the palette")
	(_find_row_control(editor, "Blue & gold") as Button).pressed.emit()
	assert_false(AppTheme._world_env.is_inside_tree(), "Only applying should change bloom")
	apply.pressed.emit()
	assert_true(AppTheme._world_env.is_inside_tree())
	assert_eq(remove.get_theme_color("font_color"), AppTheme.get_color("text_error"))


func test_game_dialogs_keep_applied_palette_roles_and_contrast() -> void:
	var screen := _open_phone(Scenes.GAME_PICKER)
	var menu := load(Scenes.AKARI_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var light := {"bg": Color.WHITE, "accent": Color("132549"), "secondary": Color("006252"), "error": Color("707070")}
	for colors: Dictionary in [light, ThemePalette.blue_and_gold_colors()]:
		AppTheme.palette.active_custom_palette_index = AppTheme.palette.add_custom_palette(
				"Test", colors.bg, colors.accent, colors.secondary, colors.error)
		AppTheme.set_theme_mode("custom")
		var order := _open_order(screen)
		assert_eq(order.transparent_bg, not AppTheme.uses_glow())
		assert_eq((order.get_theme_stylebox("panel") as StyleBoxFlat).bg_color, colors.bg)
		assert_eq(_order_button(order, "Blockudoku").get_theme_color("font_color"), colors.accent)
		var save := order.get_ok_button().get_theme_stylebox("normal") as StyleBoxFlat
		assert_eq(save.bg_color, colors.secondary)
		order.confirmed.emit()
		await wait_process_frames(2)
		var loaded := ThemePalette.new()
		loaded.load()
		assert_true(loaded.is_custom())
		assert_eq(loaded.get_active_custom_palette(), AppTheme.palette.get_active_custom_palette())

		menu._show_abandon_dialog()
		var prompt := menu.find_children("*", "ConfirmationDialog", false, false)[0] as ConfirmationDialog
		assert_eq(prompt.transparent_bg, not AppTheme.uses_glow())
		assert_eq((prompt.get_theme_stylebox("panel") as StyleBoxFlat).bg_color, colors.bg)
		assert_eq(prompt.get_label().get_theme_color("font_color"), colors.accent)
		assert_eq(prompt.get_label().modulate, MenuStyle.content_tint())
		var cancel := prompt.get_cancel_button()
		assert_eq(cancel.get_theme_color("font_color"), colors.secondary)
		assert_eq(Color((cancel.get_theme_stylebox("normal") as StyleBoxFlat).bg_color, 1.0), colors.secondary)
		var confirm := prompt.get_ok_button()
		assert_eq(confirm.modulate, MenuStyle.content_tint())
		assert_eq(cancel.modulate, confirm.modulate)
		var fill := (confirm.get_theme_stylebox("normal") as StyleBoxFlat).bg_color
		assert_eq(Color(fill, 1.0), colors.error)
		var text := confirm.get_theme_color("font_color")
		assert_gte(ThemePalette.contrast_ratio(text, colors.bg.blend(fill)), 4.5)
		if AppTheme.uses_glow():
			assert_eq(text, colors.error)
		prompt.canceled.emit()
		await wait_process_frames(2)


func test_deleting_the_active_palette_reverts_to_neon_and_leaves_a_saveable_draft() -> void:
	var editor := EditorScene.instantiate() as PaletteEditor
	add_child_autofree(editor)
	var apply := _find_row_control(editor, "Apply & save") as Button
	apply.pressed.emit()
	var remove := _find_row_control(editor, "Delete") as Button
	remove.pressed.emit()
	var dialog := editor.find_children("*", "ConfirmationDialog", false, false)[0] as ConfirmationDialog
	dialog.confirmed.emit()
	await wait_process_frames(1)
	assert_eq(_read_persisted_value("display", "dark_mode"), "neon")
	assert_true(remove.disabled)
	(_find_row_control(editor, "Blue & gold") as Button).pressed.emit()
	apply.pressed.emit()
	var save := editor.find_children("*", "ConfirmationDialog", false, false)[0] as ConfirmationDialog
	save.confirmed.emit()
	assert_true(AppTheme.palette.is_custom())
	assert_eq(AppTheme.palette.custom_palettes.size(), 1)
	assert_eq(AppTheme.get_color("text_primary"), editor._preview.colors.text_given)
	assert_false(remove.disabled)


func test_palette_switch_and_rename_keep_draft_until_discard_is_confirmed() -> void:
	var editor := EditorScene.instantiate() as PaletteEditor
	add_child_autofree(editor)
	(_find_row_control(editor, "Duplicate") as Button).pressed.emit()
	(_find_row_control(editor, "Blue & gold") as Button).pressed.emit()
	var draft := editor._preview.colors
	(_find_row_control(editor, "Rename") as Button).pressed.emit()
	var rename := editor.find_children("*", "ConfirmationDialog", false, false)[0] as ConfirmationDialog
	var field := rename.find_children("*", "LineEdit", true, false)[0] as LineEdit
	field.text = "Ocean"
	rename.confirmed.emit()
	await wait_process_frames(1)
	assert_true(editor._unsaved)
	assert_eq(editor._preview.colors, draft)
	assert_eq(editor._palette_option.text, "Ocean")
	for discard in [false, true]:
		editor._palette_option.select(0)
		editor._palette_option.item_selected.emit(0)
		var dialog := editor.find_children("*", "ConfirmationDialog", false, false)[0] as ConfirmationDialog
		if discard:
			dialog.confirmed.emit()
		else:
			dialog.canceled.emit()
		await wait_process_frames(1)
		assert_eq(editor._palette_option.selected, 0 if discard else 1)
		assert_eq(editor._preview.colors == draft, not discard)
		assert_eq(editor._unsaved, not discard)


func test_palette_cards_scroll_on_short_phones_and_reflow_without_clipping_long_names() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 560)
	add_child_autofree(viewport)
	AppTheme.palette.add_custom_palette("A long name that should not widen the palette editor", Color.BLACK,
			Color.WHITE, Color.YELLOW, Color.ORANGE)
	var editor := EditorScene.instantiate() as PaletteEditor
	viewport.add_child(editor)
	await wait_process_frames(4)
	assert_eq(editor.columns.columns, 1)
	assert_lte(editor.columns.size.x, editor.scroll.size.x)
	var apply := _find_row_control(editor, "Apply & save")
	var start := _find_row_control(editor, "Blue & gold") as Button
	watch_signals(start)
	var motion := GutInputFactory.mouse_motion(start.get_global_rect().get_center())
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion = GutInputFactory.mouse_relative_motion(Vector2(0, -330), motion)
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	await wait_process_frames(2)
	assert_signal_not_emitted(start, "pressed")
	assert_true(editor.scroll.get_global_rect().encloses(apply.get_global_rect()))
	viewport.size = Vector2i(1280, 800)
	await wait_process_frames(4)
	assert_eq(editor.columns.columns, 2)
	assert_gt(apply.global_position.x, start.global_position.x)


func test_platform_and_local_only_submission_switches_persist() -> void:
	var original_timer := PlatformSettings.show_timer
	var screen := _open_settings(Scenes.GAME_PICKER)
	var timer := _find_row_control(screen, "Show timer") as CheckButton
	var submission := _find_row_control(screen, "Submit scores and puzzle codes") as CheckButton
	timer.button_pressed = not timer.button_pressed
	submission.button_pressed = not submission.button_pressed
	assert_eq(_read_persisted_value("display", "show_timer"), not original_timer)
	assert_eq(_read_persisted_value("profile", "data_enabled"), not _orig_submission)
	PlatformSettings.show_timer = original_timer


func test_pause_when_switching_apps_is_opt_in_and_persists_across_games() -> void:
	var reader := PlatformSettingsScript.new()
	autofree(reader)
	reader.save_path = TEST_SETTINGS_PATH
	assert_false(reader.pause_on_app_switch)
	var screen := _open_phone(Scenes.GAME_PICKER)
	var toggle := _find_row_control(screen, "Pause when switching apps") as CheckButton
	assert_false(toggle.button_pressed)
	assert_string_contains(toggle.accessibility_description, "Resume")
	toggle.button_pressed = true
	reader.load_settings()
	assert_true(reader.pause_on_app_switch)
	var game := _open_phone(Scenes.NONOGRAMS_GAME)
	var shared := _find_row_control(game, "Pause when switching apps") as CheckButton
	assert_true(shared.button_pressed)
	shared.button_pressed = false
	reader.load_settings()
	assert_false(reader.pause_on_app_switch)


func test_precision_lens_is_opt_in_and_shared_across_games() -> void:
	var original := PlatformSettings.precision_lens_enabled
	var reader := PlatformSettingsScript.new()
	autofree(reader)
	reader.save_path = TEST_SETTINGS_PATH
	assert_false(reader.precision_lens_enabled)
	reader.write_section("display", {"show_timer": false})
	reader.load_settings()
	assert_false(reader.precision_lens_enabled)

	PlatformSettings.precision_lens_enabled = false
	var screen := _open_phone(Scenes.SHIKAKU_GAME)
	var toggle := _find_row_control(screen, "Precision lens") as CheckButton
	assert_false(toggle.button_pressed)
	assert_ne(toggle.focus_mode, Control.FOCUS_NONE)
	assert_string_contains(toggle.accessibility_description, "Shikaku")
	assert_string_contains(toggle.accessibility_description, "Minesweeper")
	toggle.button_pressed = true
	reader.load_settings()
	assert_true(reader.precision_lens_enabled)
	var other := _open_settings(Scenes.MINESWEEPER_GAME)
	var shared := _find_row_control(other, "Precision lens") as CheckButton
	assert_true(shared.button_pressed)
	shared.button_pressed = false
	reader.load_settings()
	assert_false(reader.precision_lens_enabled)
	PlatformSettings.precision_lens_enabled = original


func test_quiet_sounds_and_mirroring_persist_independently_without_enabling_audio() -> void:
	PlatformSettings.sfx_volume = 0.35
	var screen := _open_phone(Scenes.GAME_PICKER)
	var quiet := _find_row_control(screen, "Quiet sound mode") as CheckButton
	var mirror := _find_row_control(screen, "Mirror puzzle controls") as CheckButton
	for toggle in [quiet, mirror]:
		assert_false(toggle.button_pressed)
		assert_ne(toggle.focus_mode, Control.FOCUS_NONE)
		assert_false(toggle.accessibility_description.is_empty())
		toggle.button_pressed = true
	var reader := PlatformSettingsScript.new()
	autofree(reader)
	reader.save_path = TEST_SETTINGS_PATH
	reader.load_settings()
	assert_true(reader.quiet_sounds)
	assert_true(reader.mirror_controls)
	assert_false(reader.sound_enabled)
	assert_almost_eq(reader.sfx_volume, 0.35, 0.001)

	var other := _open_settings(Scenes.PIPES_GAME)
	var shared := _find_row_control(other, "Quiet sound mode") as CheckButton
	assert_true(shared.button_pressed)
	shared.button_pressed = false
	reader.load_settings()
	assert_false(reader.quiet_sounds)
	assert_true(reader.mirror_controls)


func test_mirror_controls_on_settings_return_keeps_board_and_tool_selection() -> void:
	var game := preload("res://scenes/pipes_game.tscn").instantiate()
	game._suppress_auto_resume = true
	add_child_autofree(game)
	game.logic = PipesLogic.new(PipesGenerator.generate(4, 202))
	game._setup_game({})
	game.lock_button.button_pressed = true
	await wait_process_frames(3)
	var board_rect: Rect2 = game.board.get_global_rect()
	assert_lt(game.undo_button.position.x, game.hint_button.position.x)
	assert_lt(game.rotate_button.position.x, game.lock_button.position.x)

	remove_child(game)
	var settings := _open_settings(Scenes.PIPES_GAME)
	var mirror := _find_row_control(settings, "Mirror puzzle controls") as CheckButton
	mirror.button_pressed = true
	add_child(game)
	PlatformSettings.settings_changed.emit()
	await wait_process_frames(3)
	assert_gt(game.undo_button.position.x, game.hint_button.position.x)
	assert_gt(game.rotate_button.position.x, game.lock_button.position.x)
	assert_true(game.lock_button.button_pressed)
	assert_eq(game.board.get_global_rect(), board_rect)
	mirror.button_pressed = false
	await wait_process_frames(3)
	assert_lt(game.undo_button.position.x, game.hint_button.position.x)
	assert_lt(game.rotate_button.position.x, game.lock_button.position.x)


func test_mirroring_custom_controls_keeps_digits_swatches_and_tray_in_order() -> void:
	var settings := _open_settings(Scenes.SUDOKU_GAME)
	(_find_row_control(settings, "Mirror puzzle controls") as CheckButton).button_pressed = true
	remove_child(settings)
	var sudoku := preload("res://scenes/sudoku_game.tscn").instantiate()
	var blocks := preload("res://scenes/blockudoku_game.tscn").instantiate()
	var domino := preload("res://scenes/domino_weave_game.tscn").instantiate()
	for game in [sudoku, blocks, domino]:
		game._suppress_auto_resume = true
		add_child_autofree(game)
	blocks._setup_game({})
	sudoku.notes_mode = true
	sudoku._sync_notes_button_ui()
	await wait_process_frames(3)
	assert_gt(sudoku.undo_button.position.x, sudoku.notes_button.position.x)
	assert_lt(sudoku.fill_notes_button.position.x, sudoku.color_container.position.x)
	assert_lt(sudoku._number_buttons.front().position.x, sudoku._number_buttons.back().position.x)
	assert_eq(sudoku.color_container.get_child(0).accessibility_name, sudoku.COLOR_NAMES[0])
	assert_lt(blocks._tray_panels.front().position.x, blocks._tray_panels.back().position.x)
	assert_gt(blocks.undo_button.position.x, blocks.redo_button.position.x)
	assert_gt(domino.rotate_button.position.x, domino.flip_button.position.x)
	assert_gt(domino.flip_button.position.x, domino.return_button.position.x)


func test_touch_ripples_switch_clears_the_overlay_and_preserves_particles() -> void:
	var original := PlatformSettings.touch_ripples_enabled
	var particles := PlatformSettings.particle_effects_enabled
	var screen := _open_settings(Scenes.GAME_PICKER)
	var toggle := _find_row_control(screen, "Touch ripples") as CheckButton
	toggle.button_pressed = true
	var viewport := SubViewport.new()
	add_child_autofree(viewport)
	var effect := preload("res://scripts/effects/drag_effect.gd").new()
	viewport.add_child(effect)
	viewport.push_input(GutInputFactory.mouse_left_button_down(Vector2.ZERO), true)
	viewport.push_input(GutInputFactory.mouse_motion(Vector2(40, 30)), true)
	viewport.push_input(GutInputFactory.mouse_motion(Vector2(160, 30)), true)
	await wait_process_frames(2)
	assert_true(effect._ripple_rect.visible)
	assert_true(effect._trail_canvas.visible)
	toggle.button_pressed = false
	assert_false(effect._ripple_rect.visible)
	assert_false(effect._trail_canvas.visible)
	assert_false(effect.is_processing_input())
	assert_false(_read_persisted_value("effects", "touch_ripples"))
	assert_eq(PlatformSettings.particle_effects_enabled, particles)
	toggle.button_pressed = original


func test_stop_tracking_result_refreshes_the_switch_without_another_write() -> void:
	PlayerIdentity.leaderboard_data_enabled = true
	var screen := _open_settings(Scenes.GAME_PICKER)
	var submission := _find_row_control(screen, "Submit scores and puzzle codes") as CheckButton
	watch_signals(submission)
	# PlayerIdentity has already saved the opt-out before the success callback.
	PlayerIdentity.leaderboard_data_enabled = false
	screen._show_delete_result_dialog(true, true)
	assert_false(submission.button_pressed)
	assert_signal_not_emitted(submission, "toggled")


# --- Control interaction updates GameRulesRegistry and persists ---

func test_interacting_with_sudoku_controls_updates_registry_and_persists() -> void:
	var screen := _open_settings(Scenes.SUDOKU_GAME)

	var input_mode := _find_row_control(screen, "Input Mode") as OptionButton
	input_mode.select(1)
	input_mode.item_selected.emit(1)

	var error_mode := _find_row_control(screen, "Error Mode") as OptionButton
	error_mode.select(1)
	error_mode.item_selected.emit(1)

	var highlight := _find_row_control(screen, "Highlight Row/Column/Box") as CheckButton
	highlight.button_pressed = false

	assert_eq(GameRulesRegistry.get_rule("sudoku", "input_mode"), "number_first")
	assert_eq(GameRulesRegistry.get_rule("sudoku", "error_mode"), "free")
	assert_false(GameRulesRegistry.get_rule("sudoku", "highlight_row_col_box"))

	assert_eq(_read_persisted_value("sudoku", "input_mode"), "number_first")
	assert_eq(_read_persisted_value("sudoku", "error_mode"), "free")
	assert_false(_read_persisted_value("sudoku", "highlight_row_col_box"))


func test_interacting_with_blockudoku_and_number_path_controls_updates_and_persists() -> void:
	var blockudoku_screen := _open_settings(Scenes.BLOCKUDOKU_GAME)

	var drag_offset := _find_row_control(blockudoku_screen, "Drag Offset") as OptionButton
	drag_offset.select(3)
	drag_offset.item_selected.emit(3)

	var rotation := _find_row_control(blockudoku_screen, "Rotation Mode (tap to rotate)") as CheckButton
	rotation.button_pressed = true

	assert_eq(GameRulesRegistry.get_rule("blockudoku", "drag_offset"), 3)
	assert_true(GameRulesRegistry.get_rule("blockudoku", "rotation_mode"))
	assert_eq(_read_persisted_value("blockudoku", "drag_offset"), 3)
	assert_true(_read_persisted_value("blockudoku", "rotation_mode"))

	var changed_events: Array[Dictionary] = []
	var listener := func(game_id: String, key: String) -> void:
		changed_events.append({"game_id": game_id, "key": key})
	GameRulesRegistry.rule_changed.connect(listener)

	var np_screen := _open_settings(Scenes.NUMBER_PATH_GAME)
	var style_btn := _find_row_control(np_screen, "Checkpoint Style") as OptionButton
	style_btn.select(2)
	style_btn.item_selected.emit(2)

	var size_btn := _find_row_control(np_screen, "Number Size") as OptionButton
	size_btn.select(1)
	size_btn.item_selected.emit(1)

	GameRulesRegistry.rule_changed.disconnect(listener)

	assert_eq(GameRulesRegistry.get_rule("number_path", "checkpoint_style"), "dark_core")
	assert_eq(GameRulesRegistry.get_rule("number_path", "number_size"), "large")
	assert_eq(_read_persisted_value("number_path", "checkpoint_style"), "dark_core")
	assert_eq(_read_persisted_value("number_path", "number_size"), "large")
	assert_eq(changed_events, [
		{"game_id": "number_path", "key": "checkpoint_style"},
		{"game_id": "number_path", "key": "number_size"},
	])


# --- Extensibility: custom registered schema renders automatically ---

func test_custom_registered_schema_renders_and_persists_without_code_changes() -> void:
	var descriptors: Array[Dictionary] = [
		{
			"key": "turbo_mode",
			"label": "Turbo Mode",
			"type": "bool",
			"default": false,
		},
		{
			"key": "palette_mode",
			"label": "Palette Mode",
			"type": "enum",
			"default": "retro",
			"options": ["Modern", "Retro", "Minimal"],
			"values": ["modern", "retro", "minimal"],
		},
		{
			"key": "zoom_level",
			"label": "Zoom Level",
			"type": "enum",
			"default": 1,
			"options": ["1x", "2x", "3x"],
		},
	]
	var scenes: Array[String] = ["res://scenes/custom_puzzle_menu.tscn"]
	GameRulesRegistry.register_rule_schema("custom_puzzle", "Custom Puzzle", descriptors, scenes)

	var screen := _open_settings("res://scenes/custom_puzzle_menu.tscn")
	assert_eq(_get_headers(screen), ["APPEARANCE", "CUSTOM PUZZLE", "GENERAL", "EFFECTS", "LEADERBOARDS"])

	var turbo := _find_row_control(screen, "Turbo Mode") as CheckButton
	assert_not_null(turbo)
	assert_false(turbo.button_pressed)

	var palette := _find_row_control(screen, "Palette Mode") as OptionButton
	assert_not_null(palette)
	assert_eq(_get_option_items(palette), ["Modern", "Retro", "Minimal"])
	assert_eq(palette.selected, 1)

	var zoom := _find_row_control(screen, "Zoom Level") as OptionButton
	assert_not_null(zoom)
	assert_eq(_get_option_items(zoom), ["1x", "2x", "3x"])
	assert_eq(zoom.selected, 1)

	turbo.button_pressed = true
	palette.select(2)
	palette.item_selected.emit(2)
	zoom.select(2)
	zoom.item_selected.emit(2)

	assert_true(GameRulesRegistry.get_rule("custom_puzzle", "turbo_mode"))
	assert_eq(GameRulesRegistry.get_rule("custom_puzzle", "palette_mode"), "minimal")
	assert_eq(GameRulesRegistry.get_rule("custom_puzzle", "zoom_level"), 2)

	assert_true(_read_persisted_value("custom_puzzle", "turbo_mode"))
	assert_eq(_read_persisted_value("custom_puzzle", "palette_mode"), "minimal")
	assert_eq(_read_persisted_value("custom_puzzle", "zoom_level"), 2)


# --- Reduce Motion preset & Sound volume slider ---

func test_reduce_motion_toggle_syncs_all_effect_switches_and_restores_prior_state() -> void:
	PlatformSettings.screen_shake_enabled = false
	PlatformSettings.shockwave_enabled = true
	PlatformSettings.particle_effects_enabled = false
	PlatformSettings.touch_ripples_enabled = true
	var screen := _open_settings(Scenes.GAME_PICKER)

	var reduce := _find_row_control(screen, "Reduce motion") as CheckButton
	var shake := _find_row_control(screen, "Screen shake") as CheckButton
	var shock := _find_row_control(screen, "Shockwave distortion") as CheckButton
	var particles := _find_row_control(screen, "Particle effects") as CheckButton
	var ripples := _find_row_control(screen, "Touch ripples") as CheckButton
	assert_not_null(reduce)
	assert_eq(reduce.accessibility_name, "Reduce motion")
	assert_eq(reduce.mouse_filter, Control.MOUSE_FILTER_PASS)
	assert_eq(reduce.get_index(), 0, "Reduce motion must be the top row in Effects")
	assert_false(reduce.button_pressed)

	reduce.button_pressed = true
	assert_true(PlatformSettings.reduce_motion)
	assert_false(shake.button_pressed)
	assert_false(shock.button_pressed)
	assert_false(particles.button_pressed)
	assert_false(ripples.button_pressed)
	assert_true(_read_persisted_value("effects", "reduce_motion", false))
	assert_false(_read_persisted_value("effects", "shockwave", true))
	assert_false(_read_persisted_value("effects", "touch_ripples", true))

	reduce.button_pressed = false
	assert_false(PlatformSettings.reduce_motion)
	assert_false(shake.button_pressed)
	assert_true(shock.button_pressed)
	assert_false(particles.button_pressed)
	assert_true(ripples.button_pressed)
	assert_false(_read_persisted_value("effects", "reduce_motion", true))
	assert_true(_read_persisted_value("effects", "shockwave", false))
	assert_true(_read_persisted_value("effects", "touch_ripples", false))


func test_individual_effect_switches_stay_synchronized_with_reduce_motion() -> void:
	var screen := _open_settings(Scenes.GAME_PICKER)
	var reduce := _find_row_control(screen, "Reduce motion") as CheckButton
	var shake := _find_row_control(screen, "Screen shake") as CheckButton
	var shock := _find_row_control(screen, "Shockwave distortion") as CheckButton
	var particles := _find_row_control(screen, "Particle effects") as CheckButton
	var ripples := _find_row_control(screen, "Touch ripples") as CheckButton

	# Turning all 4 off individually turns Reduce motion ON.
	shake.button_pressed = false
	shock.button_pressed = false
	particles.button_pressed = false
	assert_false(reduce.button_pressed)
	ripples.button_pressed = false
	assert_true(reduce.button_pressed)

	# Flipping one effect back on clears Reduce motion without re-enabling the others.
	particles.button_pressed = true
	assert_false(reduce.button_pressed)
	assert_false(shake.button_pressed)
	assert_false(shock.button_pressed)
	assert_true(particles.button_pressed)
	assert_false(ripples.button_pressed)

	# Turning that last effect back off turns Reduce motion on; toggling it off enables all 4.
	particles.button_pressed = false
	assert_true(reduce.button_pressed)
	reduce.button_pressed = false
	assert_true(shake.button_pressed)
	assert_true(shock.button_pressed)
	assert_true(particles.button_pressed)
	assert_true(ripples.button_pressed)


func test_sound_volume_slider_updates_label_bus_and_persists_with_drag_isolation() -> void:
	var screen := _open_phone(Scenes.GAME_PICKER)
	await wait_process_frames(4)
	var viewport := screen.get_viewport() as SubViewport
	var sound_toggle := _find_row_control(screen, "Sound effects") as CheckButton
	var slider := _find_row_control(screen, "Sound volume") as HSlider
	var value_label := screen.columns.find_child("SoundVolumeValue", true, false) as Label
	assert_not_null(slider)
	assert_not_null(value_label)
	assert_eq(slider.accessibility_name, "Sound volume")
	assert_almost_eq(slider.value, 100.0, 0.01)
	assert_eq(value_label.text, "100%")
	assert_true(slider.editable, "Volume slider stays adjustable before enabling sound")

	# Adjusting volume while Sound effects is off persists and uses muted styling.
	slider.value = 40.0
	assert_eq(value_label.text, "40%")
	assert_almost_eq(PlatformSettings.sfx_volume, 0.4, 0.001)
	assert_almost_eq(float(_read_persisted_value("feedback", "sfx_volume", 1.0)), 0.4, 0.001)
	assert_eq(slider.self_modulate, MenuStyle.muted())

	# Enabling Sound effects switches the slider to accent styling and keeps volume.
	sound_toggle.button_pressed = true
	assert_eq(slider.self_modulate, MenuStyle.accent())

	# Dragging the slider horizontally (even with vertical drift) adjusts volume without scrolling MenuScroll.
	var scroll_before := screen.scroll.scroll_vertical
	var rect := slider.get_global_rect()
	var start_pos := Vector2(rect.position.x + rect.size.x * 0.4, rect.get_center().y)
	var drag := GutInputFactory.mouse_motion(start_pos)
	viewport.push_input(drag, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(start_pos), true)
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag = GutInputFactory.mouse_relative_motion(Vector2(rect.size.x * 0.35, -24.0), drag)
	viewport.push_input(drag, true)
	await wait_process_frames(2)
	viewport.push_input(GutInputFactory.mouse_left_button_up(drag.position), true)
	await wait_process_frames(2)

	assert_eq(screen.scroll.scroll_vertical, scroll_before,
			"Dragging Sound volume slider must not hijack MenuScroll")
	assert_gt(slider.value, 55.0, "Dragging right on Sound volume slider must increase volume")
	assert_eq(value_label.text, "%d%%" % roundi(slider.value))
	var sfx_bus := AudioServer.get_bus_index(&"SFX")
	assert_almost_eq(AudioServer.get_bus_volume_db(sfx_bus), linear_to_db(PlatformSettings.sfx_volume), 0.05)
	assert_almost_eq(float(_read_persisted_value("feedback", "sfx_volume", 0.0)), PlatformSettings.sfx_volume, 0.001)

	# Mouse wheel over the volume slider scrolls the page without changing volume.
	var volume_before_wheel := slider.value
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = rect.get_center()
	viewport.push_input(wheel, true)
	await wait_process_frames(2)
	assert_almost_eq(slider.value, volume_before_wheel, 0.01, "Wheel over slider must not change volume")
	assert_gt(screen.scroll.scroll_vertical, scroll_before, "Wheel over slider must still scroll MenuScroll")

	# Dragging vertically over the Reduce motion toggle scrolls MenuScroll without toggling it.
	var reduce := _find_row_control(screen, "Reduce motion") as CheckButton
	watch_signals(reduce)
	var scroll_at_reduce := screen.scroll.scroll_vertical
	var reduce_drag := GutInputFactory.mouse_motion(reduce.get_global_rect().get_center())
	viewport.push_input(reduce_drag, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(reduce_drag.position), true)
	reduce_drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	reduce_drag = GutInputFactory.mouse_relative_motion(Vector2(0, -120.0), reduce_drag)
	viewport.push_input(reduce_drag, true)
	await wait_process_frames(2)
	viewport.push_input(GutInputFactory.mouse_left_button_up(reduce_drag.position), true)
	assert_signal_not_emitted(reduce, "toggled")
	assert_gt(screen.scroll.scroll_vertical, scroll_at_reduce)


func test_reduce_motion_and_sound_volume_update_across_all_themes() -> void:
	PlatformSettings.sound_enabled = true
	PlatformSettings.sfx_volume = 0.65
	var screen := _open_settings(Scenes.GAME_PICKER)
	var reduce := _find_row_control(screen, "Reduce motion") as CheckButton
	var slider := _find_row_control(screen, "Sound volume") as HSlider
	var value_label := screen.columns.find_child("SoundVolumeValue", true, false) as Label

	for mode in ["system", "light", "dark", "neon"]:
		AppTheme.set_theme_mode(mode)
		assert_eq(reduce.get_theme_color("font_color"), MenuStyle.ink(), "Reduce motion text in %s" % mode)
		assert_eq(reduce.get_theme_color("icon_normal_color"), MenuStyle.accent(), "Reduce motion icon in %s" % mode)
		assert_eq(slider.self_modulate, MenuStyle.accent(), "Volume slider tint in %s" % mode)
		assert_eq(value_label.get_theme_color("font_color"), MenuStyle.ink(), "Volume label in %s" % mode)

	var light_custom := {"bg": Color.WHITE, "accent": Color("132549"), "secondary": Color("006252"), "error": Color("a61c2d")}
	for colors: Dictionary in [light_custom, ThemePalette.blue_and_gold_colors()]:
		AppTheme.palette.active_custom_palette_index = AppTheme.palette.add_custom_palette(
				"VolumeThemeTest", colors.bg, colors.accent, colors.secondary, colors.error)
		AppTheme.set_theme_mode("custom")
		assert_eq(reduce.get_theme_color("font_color"), MenuStyle.ink())
		assert_eq(slider.self_modulate, MenuStyle.accent())
		assert_eq(value_label.get_theme_color("font_color"), MenuStyle.ink())
