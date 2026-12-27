extends GutTest

## Unit tests for HelpContent resource loading and structure.

const GAMES: Array[String] = [
	"sudoku",
	"sudoku_anti_knight",
	"sudoku_anti_king",
	"sudoku_killer",
	"sudoku_mini",
	"sudoku_variants",
	"sudoku_x",
	"sudoku_thermo",
	"sudoku_kropki",
	"sudoku_controls",
	"akari",
	"aquarium",
	"domino_weave",
	"charge_grid",
	"crosslights",
	"crosslights_detours",
	"parcel_post",
	"nonograms",
	"eclipse_grid",
	"number_path",
	"bridges",
	"slitherlink",
	"skyscrapers",
	"minesweeper",
	"pipes",
	"pipes_torus",
	"pipes_split",
	"islands",
	"tents",
	"harbor",
	"calcudoku",
	"crown_grid",
	"crown_grid_double",
	"shikaku",
	"shikaku_shapes",
	"shikaku_perimeters",
	"blockudoku",
	"carom",
]


func _load(game_mode: String) -> HelpContent:
	return ResourceLoader.load("res://assets/help/%s_help.tres" % game_mode) as HelpContent


func test_all_help_resources_load() -> void:
	for game in GAMES:
		var content := _load(game)
		assert_not_null(content, "%s_help.tres should load as HelpContent" % game)


func test_all_help_resources_have_non_empty_title() -> void:
	for game in GAMES:
		var content := _load(game)
		assert_false(content.title.is_empty(), "%s help title should not be empty" % game)


func test_all_help_resources_have_non_empty_body() -> void:
	for game in GAMES:
		var content := _load(game)
		assert_false(content.body.is_empty(), "%s help body should not be empty" % game)


func test_single_topic_puzzle_help_fits_on_a_phone_without_scrolling() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	viewport.gui_embed_subwindows = true
	add_child_autofree(viewport)
	var host := Control.new()
	viewport.add_child(host)
	var topics := ResourceLoader.list_directory(HowToPlay.HELP_DIR)
	for game_id in GameRegistry.default_hub_order():
		if game_id == "sudoku":
			continue # Sudoku composes the selected rules and a separate rules reference.
		for topic in topics:
			if not topic.begins_with(game_id + "_") or not topic.ends_with("_help.tres"):
				continue
			HowToPlay.show_for(host, topic.trim_suffix("_help.tres"), game_id)
			await wait_process_frames(5)
			var dialog := host.find_children("*", "GameDialog", true, false).front() as GameDialog
			assert_false(dialog._scroll.get_v_scroll_bar().visible, topic)
			assert_true(dialog.get_visible_rect().encloses(dialog._actions.get_global_rect()), topic)
			assert_true(dialog.get_visible_rect().encloses(dialog.get_ok_button().get_global_rect()), topic)
			dialog.confirmed.emit()
			await wait_process_frames(1)


func test_sudoku_help_title_is_correct() -> void:
	assert_eq(_load("sudoku").title, "Sudoku")


func _open_guide(screen: Control, caption: String) -> String:
	for button: Button in screen.find_children("*", "Button", true, false):
		if button.text == caption:
			button.pressed.emit()
			break
	var dialogs := screen.find_children("*", "AcceptDialog", true, false)
	assert_eq(dialogs.size(), 1)
	if dialogs.is_empty():
		return ""
	var guide := dialogs[0] as AcceptDialog
	var lines := PackedStringArray()
	for label: Label in guide.find_children("*", "Label", true, false):
		lines.append(label.text)
	guide.confirmed.emit()
	return "\n".join(lines)


func test_sudoku_guide_distinguishes_current_rules_from_other_choices() -> void:
	var settings_path := PlatformSettings.save_path
	PlatformSettings.save_path = "user://test_sudoku_guide_settings.cfg"
	var menu = load(Scenes.SUDOKU_MENU).instantiate()
	add_child_autofree(menu)
	menu._extra_rules.get_child(1).button_pressed = true
	DirAccess.remove_absolute(PlatformSettings.save_path)
	PlatformSettings.save_path = settings_path
	var text := _open_guide(menu, "How to Play")
	assert_string_contains(text, "Other rules")
	assert_string_contains(text.get_slice("Other rules", 0), "bulb")
	assert_false(text.get_slice("Other rules", 0).contains("Kropki"))
	assert_string_contains(text.get_slice("Other rules", 1), "Kropki")
	assert_string_contains(text, "No dot")
	assert_string_contains(text, "knight's move")


func test_sudoku_in_game_guide_only_explains_the_active_combination() -> void:
	var game = load(Scenes.SUDOKU_GAME).instantiate()
	game._suppress_auto_resume = true
	add_child_autofree(game)
	game.rule_set = SudokuVariants.ANTI_KING | SudokuVariants.X | SudokuVariants.KROPKI
	var text := _open_guide(game, "?")
	assert_string_contains(text, "Anti-King")
	assert_string_contains(text, "diagonals")
	assert_string_contains(text, "Black dots")
	assert_false(text.contains("Thermo"))
	assert_false(text.contains("Anti-Knight"))
	assert_false(text.contains("Other rules"))


func test_sudoku_variant_help_describes_special_rules() -> void:
	assert_string_contains(_load("sudoku_anti_knight").body, "knight's move")
	assert_string_contains(_load("sudoku_anti_king").body, "diagonally")
	assert_string_contains(_load("sudoku_killer").body, "cage")
	assert_string_contains(_load("sudoku_mini").body, "6×6")
	assert_string_contains(_load("shikaku_shapes").body, "shape")


func test_sudoku_menu_help_topic_tracks_selected_rule_set() -> void:
	var menu = load("res://scripts/sudoku/sudoku_menu.gd").new()
	menu._rule_set_index = menu.RULE_SET_ANTI_KNIGHT
	assert_eq(menu._get_help_topic(), "sudoku_anti_knight")
	menu._rule_set_index = menu.RULE_SET_ANTI_KING
	assert_eq(menu._get_help_topic(), "sudoku_anti_king")
	menu._rule_set_index = menu.RULE_SET_KILLER
	assert_eq(menu._get_help_topic(), "sudoku_killer")
	menu._rule_set_index = menu.RULE_SET_MINI
	assert_eq(menu._get_help_topic(), "sudoku_mini")
	menu.free()


func test_sudoku_game_help_topic_tracks_active_rule_set() -> void:
	var game = load("res://scripts/sudoku/sudoku_game_screen.gd").new()
	game.rule_set = game.RULE_SET_ANTI_KNIGHT
	assert_eq(game._get_help_topic(), "sudoku_anti_knight")
	game.rule_set = game.RULE_SET_ANTI_KING
	assert_eq(game._get_help_topic(), "sudoku_anti_king")
	game.rule_set = game.RULE_SET_KILLER
	assert_eq(game._get_help_topic(), "sudoku_killer")
	game.rule_set = game.RULE_SET_MINI
	assert_eq(game._get_help_topic(), "sudoku_mini")
	game.free()


func test_shikaku_help_topic_tracks_selected_mode() -> void:
	var menu = load("res://scripts/shikaku/shikaku_menu.gd").new()
	menu._mode_index = menu.MODE_STANDARD
	assert_eq(menu._get_help_topic(), "shikaku")
	menu._mode_index = menu.MODE_SHAPES
	assert_eq(menu._get_help_topic(), "shikaku_shapes")
	menu.free()

	var game = load("res://scripts/shikaku/shikaku_game_screen.gd").new()
	game.mode = ShikakuLogic.RULE_SET_SHAPES
	assert_eq(game._get_help_topic(), "shikaku_shapes")
	game.mode = ShikakuLogic.RULE_SET_PERIMETERS
	assert_eq(game._get_help_topic(), "shikaku_perimeters")
	assert_string_contains(_load(game._get_help_topic()).body, "perimeter 12")
	game.free()


func test_shikaku_help_title_is_correct() -> void:
	assert_eq(_load("shikaku").title, "Shikaku")


func test_blockudoku_help_title_is_correct() -> void:
	assert_eq(_load("blockudoku").title, "Blockudoku")


func test_carom_help_title_is_correct() -> void:
	assert_eq(_load("carom").title, "Carom")


func test_load_help_returns_null_for_unknown_game() -> void:
	var content := HowToPlay._load_help("nonexistent_game")
	assert_null(content, "Unknown game should return null")


func test_load_help_returns_content_for_known_game() -> void:
	var content := HowToPlay._load_help("sudoku")
	assert_not_null(content, "Known game should return a HelpContent resource")


func test_long_guide_scrolls_without_moving_dismiss_button_and_cleans_up_on_cancel() -> void:
	var host := Control.new()
	add_child_autofree(host)
	SudokuHelp.show_for(host, SudokuVariants.STANDARD, true)
	await wait_process_frames(6)
	var dialog := host.find_children("*", "AcceptDialog", true, false)[0] as GameDialog
	var scroll := dialog.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer
	var button := dialog.get_ok_button()
	var before := button.get_global_rect()
	assert_true(dialog.get_visible_rect().encloses(before))
	assert_gte(before.size.y, 44.0)
	scroll.scroll_vertical = 1000
	await wait_process_frames(2)
	assert_gt(scroll.scroll_vertical, 0)
	assert_eq(button.get_global_rect(), before)
	dialog.canceled.emit()
	await wait_process_frames(2)
	assert_eq(host.get_child_count(), 0)
