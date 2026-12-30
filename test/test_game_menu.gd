extends GutTest

## GUT tests for GameMenu config-driven behaviour.
##
## These tests exercise the pure-logic parts of GameMenu and MenuConfig
## (virtual-method delegation, option-value resolution, config defaults)
## without spinning up a full scene tree.


const GameMenuScript := preload("res://scripts/game_menu.gd")
const MenuConfigScript := preload("res://scripts/menu/menu_config.gd")

var _settings_path: String


func before_each() -> void:
	_settings_path = PlatformSettings.save_path
	PlatformSettings.save_path = "user://test_game_menu_settings.cfg"
	DirAccess.remove_absolute(PlatformSettings.save_path)


func after_each() -> void:
	PuzzlePrefetchCache.clear()
	DirAccess.remove_absolute(PlatformSettings.save_path)
	PlatformSettings.save_path = _settings_path


func _open_menu(scene_path: String) -> GameMenu:
	var menu := load(scene_path).instantiate() as GameMenu
	add_child_autofree(menu)
	return menu


# ---------------------------------------------------------------------------
# MenuConfig — default values
# ---------------------------------------------------------------------------

func test_menu_config_default_game_id() -> void:
	var cfg := MenuConfigScript.new()
	assert_eq(cfg.game_id, "")


func test_menu_config_default_display_name() -> void:
	var cfg := MenuConfigScript.new()
	assert_eq(cfg.display_name, "")


func test_menu_config_default_help_topic() -> void:
	var cfg := MenuConfigScript.new()
	assert_eq(cfg.help_topic, "")


func test_menu_config_default_has_save_support_is_true() -> void:
	var cfg := MenuConfigScript.new()
	assert_true(cfg.has_save_support)


func test_menu_config_default_start_button_unique_name() -> void:
	var cfg := MenuConfigScript.new()
	assert_eq(cfg.start_button_unique_name, "NewGameButton")


func test_menu_config_default_option_values_is_empty() -> void:
	var cfg := MenuConfigScript.new()
	assert_eq(cfg.option_values.size(), 0)


func test_menu_config_default_title_color_key_is_empty() -> void:
	var cfg := MenuConfigScript.new()
	assert_eq(cfg.title_color_key, "")


func test_menu_config_default_game_rules_is_empty() -> void:
	var cfg := MenuConfigScript.new()
	assert_true(cfg.game_rules.is_empty())


# ---------------------------------------------------------------------------
# MenuConfig — property assignment
# ---------------------------------------------------------------------------

func test_menu_config_stores_game_id() -> void:
	var cfg := MenuConfigScript.new()
	cfg.game_id = "sudoku"
	assert_eq(cfg.game_id, "sudoku")


func test_menu_config_stores_display_name() -> void:
	var cfg := MenuConfigScript.new()
	cfg.display_name = "Sudoku"
	assert_eq(cfg.display_name, "Sudoku")


func test_menu_config_stores_has_save_support_false() -> void:
	var cfg := MenuConfigScript.new()
	cfg.has_save_support = false
	assert_false(cfg.has_save_support)


func test_menu_config_stores_option_values() -> void:
	var cfg := MenuConfigScript.new()
	cfg.option_values = PackedInt32Array([5, 7, 8, 10, 12, 15])
	assert_eq(cfg.option_values.size(), 6)
	assert_eq(cfg.option_values[0], 5)
	assert_eq(cfg.option_values[3], 10)
	assert_eq(cfg.option_values[5], 15)


func test_menu_config_stores_game_rules() -> void:
	var cfg := MenuConfigScript.new()
	cfg.game_rules = {"input_mode": "cell_first", "error_mode": "strict"}
	assert_eq(cfg.game_rules["input_mode"], "cell_first")
	assert_eq(cfg.game_rules["error_mode"], "strict")


# ---------------------------------------------------------------------------
# GameMenu without config — virtual method defaults
# ---------------------------------------------------------------------------

func test_game_menu_no_config_get_game_id_returns_empty() -> void:
	var menu := GameMenuScript.new()
	assert_eq(menu._get_game_id(), "")
	menu.free()


func test_game_menu_no_config_get_display_name_returns_empty() -> void:
	var menu := GameMenuScript.new()
	assert_eq(menu._get_display_name(), "")
	menu.free()


func test_game_menu_no_config_has_save_support_returns_true() -> void:
	var menu := GameMenuScript.new()
	assert_true(menu._has_save_support())
	menu.free()


func test_game_menu_no_config_get_help_topic_returns_empty() -> void:
	var menu := GameMenuScript.new()
	assert_eq(menu._get_help_topic(), "")
	menu.free()


# ---------------------------------------------------------------------------
# GameMenu with config — virtual method delegation
# ---------------------------------------------------------------------------

func test_game_menu_config_get_game_id() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.game_id = "shikaku"
	assert_eq(menu._get_game_id(), "shikaku")
	menu.free()


func test_game_menu_config_get_display_name() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.display_name = "Shikaku"
	assert_eq(menu._get_display_name(), "Shikaku")
	menu.free()


func test_game_menu_config_get_help_topic() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.help_topic = "carom"
	assert_eq(menu._get_help_topic(), "carom")
	menu.free()


func test_game_menu_config_get_menu_scene_path() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.menu_scene_path = "res://scenes/shikaku_menu.tscn"
	assert_eq(menu._get_menu_scene_path(), "res://scenes/shikaku_menu.tscn")
	menu.free()


func test_game_menu_config_get_game_scene_path() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.game_scene_path = "res://scenes/sudoku_game.tscn"
	assert_eq(menu._get_game_scene_path(), "res://scenes/sudoku_game.tscn")
	menu.free()


func test_game_menu_config_get_stats_scene_path() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.stats_scene_path = "res://scenes/sudoku_stats.tscn"
	assert_eq(menu._get_stats_scene_path(), "res://scenes/sudoku_stats.tscn")
	menu.free()


func test_game_menu_config_has_save_support_true() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.has_save_support = true
	assert_true(menu._has_save_support())
	menu.free()


func test_game_menu_config_has_save_support_false() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.has_save_support = false
	assert_false(menu._has_save_support())
	menu.free()


# ---------------------------------------------------------------------------
# GameMenu._resolve_option_value — option index-to-value mapping
# ---------------------------------------------------------------------------

func test_resolve_option_value_no_config_returns_index() -> void:
	var menu := GameMenuScript.new()
	# config is null
	assert_eq(menu._resolve_option_value(3), 3)
	menu.free()


func test_resolve_option_value_no_option_values_returns_index() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	# option_values is empty — index is returned as-is
	assert_eq(menu._resolve_option_value(2), 2)
	assert_eq(menu._resolve_option_value(0), 0)
	menu.free()


func test_resolve_option_value_with_values_array() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.option_values = PackedInt32Array([5, 7, 8, 10, 12, 15])
	assert_eq(menu._resolve_option_value(0), 5)
	assert_eq(menu._resolve_option_value(1), 7)
	assert_eq(menu._resolve_option_value(3), 10)
	assert_eq(menu._resolve_option_value(5), 15)
	menu.free()


func test_resolve_option_value_out_of_bounds_returns_index() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.option_values = PackedInt32Array([5, 7])
	# index 5 is beyond the array → return index
	assert_eq(menu._resolve_option_value(5), 5)
	menu.free()


func test_resolve_option_value_negative_index_returns_index() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.option_values = PackedInt32Array([5, 7])
	# negative idx should just be returned unchanged
	assert_eq(menu._resolve_option_value(-1), -1)
	menu.free()


# ---------------------------------------------------------------------------
# GameMenu._get_current_option_index — without a live scene
# ---------------------------------------------------------------------------

func test_get_current_option_index_no_config() -> void:
	var menu := GameMenuScript.new()
	# No config, no scene — must return 0 safely
	assert_eq(menu._get_current_option_index(), 0)
	menu.free()


func test_get_current_option_index_empty_button_name() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.option_button_unique_name = ""
	assert_eq(menu._get_current_option_index(), 0)
	menu.free()


func test_get_current_option_index_missing_node_returns_zero() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.option_button_unique_name = "NonExistentButton"
	# Node not in scene — must return 0 gracefully
	assert_eq(menu._get_current_option_index(), 0)
	menu.free()


# ---------------------------------------------------------------------------
# Preloaded .tres config files — smoke-test the actual game configs
# ---------------------------------------------------------------------------

func test_sudoku_config_tres_is_valid() -> void:
	var cfg: MenuConfig = preload("res://assets/menu/sudoku_menu.tres")
	assert_not_null(cfg)
	assert_eq(cfg.game_id, "sudoku")
	assert_eq(cfg.display_name, "Sudoku")
	assert_true(cfg.has_save_support)
	assert_eq(cfg.option_button_unique_name, "DifficultyButton")
	assert_eq(cfg.option_default_index, 1)
	assert_eq(cfg.abandon_stat_prefix, "abandoned_d")
	assert_eq(cfg.abandon_stat_save_key, "difficulty")
	assert_eq(cfg.title_color_key, "text_given")
	assert_false(cfg.game_rules.is_empty())


func test_shikaku_config_tres_is_valid() -> void:
	var cfg: MenuConfig = preload("res://assets/menu/shikaku_menu.tres")
	assert_not_null(cfg)
	assert_eq(cfg.game_id, "shikaku")
	assert_eq(cfg.display_name, "Shikaku")
	assert_true(cfg.has_save_support)
	assert_eq(cfg.option_button_unique_name, "SizeButton")
	assert_eq(cfg.option_default_index, 3)
	assert_eq(cfg.option_values.size(), 6)
	assert_eq(cfg.option_values[0], 5)
	assert_eq(cfg.option_values[3], 10)
	assert_eq(cfg.abandon_stat_prefix, "abandoned_s")
	assert_eq(cfg.abandon_stat_save_key, "width")
	assert_eq(cfg.abandon_stat_default, 10)


func test_carom_config_tres_is_valid() -> void:
	var cfg: MenuConfig = preload("res://assets/menu/carom_menu.tres")
	assert_not_null(cfg)
	assert_eq(cfg.game_id, "carom")
	assert_eq(cfg.display_name, "Carom")
	assert_false(cfg.has_save_support)
	assert_eq(cfg.start_button_unique_name, "NewGameButton")
	assert_eq(cfg.option_button_unique_name, "DifficultyButton")
	assert_eq(cfg.option_default_index, 1)


func test_blockudoku_config_tres_is_valid() -> void:
	var cfg: MenuConfig = preload("res://assets/menu/blockudoku_menu.tres")
	assert_not_null(cfg)
	assert_eq(cfg.game_id, "blockudoku")
	assert_eq(cfg.display_name, "Blockudoku")
	assert_true(cfg.has_save_support)
	assert_eq(cfg.option_button_unique_name, "")
	assert_false(cfg.game_rules.is_empty())
	assert_true(cfg.game_rules.get("pentominoes", false))


# ---------------------------------------------------------------------------
# Shikaku option-value mapping via preloaded config
# ---------------------------------------------------------------------------

func test_shikaku_resolve_option_value_index_3_gives_10() -> void:
	var menu := GameMenuScript.new()
	menu.config = preload("res://assets/menu/shikaku_menu.tres")
	assert_eq(menu._resolve_option_value(3), 10)
	menu.free()


func test_shikaku_resolve_option_value_index_0_gives_5() -> void:
	var menu := GameMenuScript.new()
	menu.config = preload("res://assets/menu/shikaku_menu.tres")
	assert_eq(menu._resolve_option_value(0), 5)
	menu.free()


func test_shikaku_resolve_option_value_index_5_gives_15() -> void:
	var menu := GameMenuScript.new()
	menu.config = preload("res://assets/menu/shikaku_menu.tres")
	assert_eq(menu._resolve_option_value(5), 15)
	menu.free()


# ---------------------------------------------------------------------------
# Sudoku option-value mapping (index == value, no option_values array)
# ---------------------------------------------------------------------------

func test_sudoku_resolve_option_value_index_is_value() -> void:
	var menu := GameMenuScript.new()
	menu.config = preload("res://assets/menu/sudoku_menu.tres")
	# option_values is empty for Sudoku — index is used directly
	for i in range(5):
		assert_eq(menu._resolve_option_value(i), i)
	menu.free()


# ---------------------------------------------------------------------------
# MenuConfig — leaderboard field defaults
# ---------------------------------------------------------------------------

func test_menu_config_default_leaderboard_modes_is_empty() -> void:
	var cfg := MenuConfigScript.new()
	assert_eq(cfg.leaderboard_modes.size(), 0)


func test_menu_config_default_leaderboard_is_time_based() -> void:
	var cfg := MenuConfigScript.new()
	assert_true(cfg.leaderboard_is_time_based)


func test_menu_config_stores_leaderboard_modes() -> void:
	var cfg := MenuConfigScript.new()
	cfg.leaderboard_modes = PackedStringArray(["easy", "medium", "hard", "expert", ""])
	assert_eq(cfg.leaderboard_modes.size(), 5)
	assert_eq(cfg.leaderboard_modes[0], "easy")
	assert_eq(cfg.leaderboard_modes[4], "")


func test_menu_config_stores_leaderboard_is_time_based_false() -> void:
	var cfg := MenuConfigScript.new()
	cfg.leaderboard_is_time_based = false
	assert_false(cfg.leaderboard_is_time_based)


# ---------------------------------------------------------------------------
# Leaderboard config in .tres files
# ---------------------------------------------------------------------------

func test_sudoku_config_leaderboard_modes() -> void:
	var cfg: MenuConfig = preload("res://assets/menu/sudoku_menu.tres")
	assert_eq(cfg.leaderboard_modes.size(), 5)
	assert_eq(cfg.leaderboard_modes[0], "easy")
	assert_eq(cfg.leaderboard_modes[1], "medium")
	assert_eq(cfg.leaderboard_modes[2], "hard")
	assert_eq(cfg.leaderboard_modes[3], "expert")
	assert_eq(cfg.leaderboard_modes[4], "evil")
	assert_true(cfg.leaderboard_is_time_based)


func test_shikaku_config_leaderboard_modes() -> void:
	var cfg: MenuConfig = preload("res://assets/menu/shikaku_menu.tres")
	assert_eq(cfg.leaderboard_modes.size(), 6)
	assert_eq(cfg.leaderboard_modes[0], "5")
	assert_eq(cfg.leaderboard_modes[1], "7")
	assert_eq(cfg.leaderboard_modes[2], "8")
	assert_eq(cfg.leaderboard_modes[3], "10")
	assert_eq(cfg.leaderboard_modes[4], "12")
	assert_eq(cfg.leaderboard_modes[5], "15")
	assert_true(cfg.leaderboard_is_time_based)


func test_blockudoku_config_leaderboard_modes() -> void:
	var cfg: MenuConfig = preload("res://assets/menu/blockudoku_menu.tres")
	assert_eq(cfg.leaderboard_modes.size(), 1)
	assert_eq(cfg.leaderboard_modes[0], "standard")
	assert_false(cfg.leaderboard_is_time_based)


func test_sudoku_menu_script_loads() -> void:
	var menu_script := load("res://scripts/sudoku/sudoku_menu.gd")
	assert_not_null(menu_script, "Sudoku Game Menu script must parse and load")


func test_sudoku_matrix_combines_extras_but_only_one_chess_rule() -> void:
	var menu = load(Scenes.SUDOKU_MENU).instantiate()
	add_child_autofree(menu)
	menu._chess_rules.get_child(1).button_pressed = true
	menu._chess_rules.get_child(2).button_pressed = true
	menu._extra_rules.get_child(0).button_pressed = true
	menu._extra_rules.get_child(2).button_pressed = true
	var mix := SudokuVariants.ANTI_KING | SudokuVariants.X | SudokuVariants.KROPKI
	assert_eq(menu._build_launch_params(1).rule_set, mix)
	assert_false(menu._chess_rules.get_child(1).button_pressed)
	menu._board_rules.get_child(1).button_pressed = true
	assert_true(menu._chess_rules.get_child(1).disabled)
	assert_true(menu._extra_rules.get_child(0).disabled)
	assert_eq(menu._build_launch_params(1).rule_set, SudokuVariants.KILLER)
	menu._board_rules.get_child(0).button_pressed = true
	assert_eq(menu._build_launch_params(1).rule_set, mix)
	menu._extra_rules.get_child(2).button_pressed = false
	assert_eq(menu._build_launch_params(1).rule_set, SudokuVariants.ANTI_KING | SudokuVariants.X)


func test_reopen_sudoku_restores_chess_extras_and_difficulty_after_code_practice() -> void:
	var menu := _open_menu(Scenes.SUDOKU_MENU)
	menu.get_node("%DifficultyButton").get_child(2).pressed.emit()
	menu._chess_rules.get_child(2).button_pressed = true
	menu._extra_rules.get_child(0).button_pressed = true
	menu._extra_rules.get_child(2).button_pressed = true
	var mix := SudokuVariants.ANTI_KING | SudokuVariants.X | SudokuVariants.KROPKI
	assert_eq(PlatformSettings.get_section_value("last_rule_set", "sudoku", -1), mix)
	menu.queue_free()
	await wait_process_frames(1)

	var practice := load(Scenes.SUDOKU_GAME).instantiate() as GameScreen
	add_child_autofree(practice)
	practice.launch_practice(PuzzleCode.parse("SUDOKU-0V4-15"), Scenes.SUDOKU_MENU)
	assert_eq(practice.rule_set, SudokuVariants.MINI)
	assert_eq(practice.difficulty, 0)
	practice.queue_free()
	await wait_process_frames(1)

	var reopened := _open_menu(Scenes.SUDOKU_MENU)
	var launch := reopened._build_launch_params(reopened._get_current_option_value())
	assert_eq(launch.option_value, 2)
	assert_eq(launch.rule_set, mix)
	assert_true(reopened._chess_rules.get_child(2).button_pressed)
	assert_true(reopened._extra_rules.get_child(0).button_pressed)
	assert_false(reopened._extra_rules.get_child(1).button_pressed)
	assert_true(reopened._extra_rules.get_child(2).button_pressed)
	assert_eq(reopened._get_help_topic(), "sudoku_variants")
	var entries := reopened._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], "antiking_x_kropki_hard")
	assert_eq(PuzzlePrefetchCache.active_key(), SudokuVariants.prefetch_key(2, mix))


func test_reopen_sudoku_mini_preserves_the_hidden_standard_difficulty() -> void:
	var menu := _open_menu(Scenes.SUDOKU_MENU)
	menu.get_node("%DifficultyButton").get_child(SudokuSolver.Difficulty.EVIL).pressed.emit()
	menu._board_rules.get_child(2).button_pressed = true
	var reopened := _open_menu(Scenes.SUDOKU_MENU)
	assert_true(reopened._board_rules.get_child(2).button_pressed)
	assert_false(reopened.get_node("%DifficultyButton").visible)
	assert_true(reopened._extra_rules.get_child(0).disabled)
	assert_eq(reopened._build_launch_params(reopened._get_current_option_value()).option_value, 0)
	assert_eq(PuzzlePrefetchCache.active_key(), SudokuVariants.prefetch_key(0, SudokuVariants.MINI))
	reopened._board_rules.get_child(0).button_pressed = true
	assert_eq(reopened._get_current_option_value(), SudokuSolver.Difficulty.EVIL)


func test_reopen_sudoku_applies_difficulty_limits_before_prefetch() -> void:
	PlatformSettings.set_section_value("last_mode", "sudoku", SudokuSolver.Difficulty.EVIL)
	for rules: int in [SudokuVariants.KILLER, SudokuVariants.ANTI_KNIGHT | SudokuVariants.THERMO]:
		PlatformSettings.set_section_value("last_rule_set", "sudoku", rules)
		var menu := _open_menu(Scenes.SUDOKU_MENU)
		var launch := menu._build_launch_params(menu._get_current_option_value())
		assert_eq(launch.rule_set, rules)
		assert_eq(launch.option_value, SudokuSolver.Difficulty.EXPERT)
		assert_true(menu.get_node("%DifficultyButton").get_child(SudokuSolver.Difficulty.EVIL).disabled)
		assert_eq(PuzzlePrefetchCache.active_key(), SudokuVariants.prefetch_key(SudokuSolver.Difficulty.EXPERT, rules))
		assert_eq(PlatformSettings.get_section_value("last_mode", "sudoku", -1), SudokuSolver.Difficulty.EVIL)


func test_reopen_sudoku_keeps_the_displayed_level_after_removing_an_extra() -> void:
	var menu := _open_menu(Scenes.SUDOKU_MENU)
	menu.get_node("%DifficultyButton").get_child(SudokuSolver.Difficulty.EVIL).pressed.emit()
	menu._extra_rules.get_child(0).button_pressed = true
	menu._extra_rules.get_child(0).button_pressed = false
	assert_eq(menu._get_current_option_value(), SudokuSolver.Difficulty.EXPERT)
	var reopened := _open_menu(Scenes.SUDOKU_MENU)
	assert_eq(reopened._get_help_topic(), "sudoku")
	assert_eq(reopened._get_current_option_value(), SudokuSolver.Difficulty.EXPERT)


func test_reopen_ignores_invalid_fields_without_resetting_other_choices() -> void:
	PlatformSettings.write_section("last_mode", {"shikaku": "obsolete", "sudoku": 2, "pipes": 1})
	PlatformSettings.write_section("last_rule_set", {
		"shikaku": ShikakuLogic.RULE_SET_SHAPES,
		"sudoku": SudokuVariants.KILLER | SudokuVariants.X,
		"pipes": 99,
	})
	var shikaku := _open_menu(Scenes.SHIKAKU_MENU)
	assert_eq(shikaku._get_current_option_value(), 10)
	assert_eq(shikaku._get_help_topic(), "shikaku_shapes")
	var sudoku := _open_menu(Scenes.SUDOKU_MENU)
	assert_eq(sudoku._get_current_option_value(), 2)
	assert_eq(sudoku._get_help_topic(), "sudoku")
	var pipes := _open_menu(Scenes.PIPES_MENU)
	assert_eq(pipes._get_current_option_value(), 6)
	assert_eq(pipes._get_help_topic(), "pipes")


func test_mini_keeps_sudoku_menu_still_and_restores_standard_difficulty() -> void:
	var menu = load(Scenes.SUDOKU_MENU).instantiate()
	add_child_autofree(menu)
	var difficulty := menu.get_node("%DifficultyButton") as MenuChoices
	difficulty.selected = 4
	var mini := menu._board_rules.get_child(2) as Button
	var start := menu.get_node("%NewGameButton") as Button
	await get_tree().process_frame
	await get_tree().process_frame
	var board_rect := mini.get_global_rect()
	var start_rect := start.get_global_rect()
	mini.button_pressed = true
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(mini.get_global_rect(), board_rect)
	assert_eq(start.get_global_rect(), start_rect)
	assert_false(difficulty.is_visible_in_tree())
	assert_eq(menu._build_launch_params(menu._get_current_option_value()).option_value, 0)
	menu._board_rules.get_child(0).button_pressed = true
	assert_true(difficulty.is_visible_in_tree())
	assert_eq(difficulty.selected, 4)


func test_sudoku_rule_keeps_its_selected_border_under_the_mouse() -> void:
	var menu = load(Scenes.SUDOKU_MENU).instantiate()
	add_child_autofree(menu)
	var rule: Button = menu._extra_rules.get_child(1)
	rule.button_pressed = true
	for state in ["pressed", "hover_pressed"]:
		var style := rule.get_theme_stylebox(state) as StyleBoxFlat
		assert_not_null(style, state)
		if style:
			assert_gt(style.border_width_left, 0, state)
			assert_gt(style.border_color.a, 0.0, state)


func test_sudoku_links_stay_at_the_bottom_while_options_scroll() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 568)
	add_child_autofree(viewport)
	var menu := (load(Scenes.SUDOKU_MENU) as PackedScene).instantiate()
	viewport.add_child(menu)
	await wait_process_frames(5)
	var scroll := menu.get_node("%MenuScroll") as ScrollContainer
	var footer := menu.get_node("%Links") as HBoxContainer
	var initial := footer.get_global_rect()
	assert_lte(initial.end.y, 568.0)
	assert_lte(scroll.get_global_rect().end.y, initial.position.y)
	scroll.scroll_vertical = 2000
	await wait_process_frames(3)
	assert_gt(scroll.scroll_vertical, 0)
	assert_eq(footer.get_global_rect(), initial)
	for link: Button in footer.get_children():
		assert_true(link.is_visible_in_tree())
		assert_true(initial.encloses(link.get_global_rect()))
	assert_true(scroll.get_global_rect().encloses(menu.get_node("%NewGameButton").get_global_rect()))


func test_sudoku_game_screen_script_loads() -> void:
	var game_script := load("res://scripts/sudoku/sudoku_game_screen.gd")
	assert_not_null(game_script, "Sudoku Game Screen script must parse and load")


# ---------------------------------------------------------------------------
# LaunchParams — defaults and property assignment
# ---------------------------------------------------------------------------

const LaunchParamsScript := preload("res://scripts/menu/launch_params.gd")


func test_launch_params_default_option_value_is_zero() -> void:
	var p := LaunchParamsScript.new()
	assert_eq(p.option_value, 0)


func test_launch_params_default_online_is_false() -> void:
	var p := LaunchParamsScript.new()
	assert_false(p.online)


func test_launch_params_stores_option_value() -> void:
	var p := LaunchParamsScript.new()
	p.option_value = 3
	assert_eq(p.option_value, 3)


func test_launch_params_stores_online_true() -> void:
	var p := LaunchParamsScript.new()
	p.online = true
	assert_true(p.online)


# ---------------------------------------------------------------------------
# MenuConfig.build_launch_params — option value is propagated
# ---------------------------------------------------------------------------

func test_build_launch_params_sets_option_value() -> void:
	var cfg := MenuConfigScript.new()
	var p := cfg.build_launch_params(5)
	assert_eq(p.option_value, 5)


func test_build_launch_params_zero_when_no_option() -> void:
	var cfg := MenuConfigScript.new()
	var p := cfg.build_launch_params(0)
	assert_eq(p.option_value, 0)


func test_build_launch_params_online_is_false_by_default() -> void:
	var cfg := MenuConfigScript.new()
	var p := cfg.build_launch_params(2)
	assert_false(p.online)


# ---------------------------------------------------------------------------
# ShikakuMenu._on_abandon_confirmed — mode-aware abandon counter
# ---------------------------------------------------------------------------

const ShikakuMenuScript := preload("res://scripts/shikaku/shikaku_menu.gd")
const _TEST_SHIKAKU_SAVES_PATH := "user://test_shikaku_menu_saves.cfg"
const _TEST_SHIKAKU_STATS_PATH := "user://test_shikaku_menu_stats.cfg"


func test_shikaku_menu_abandon_standard_increments_standard_counter() -> void:
	# Redirect both singletons to isolated test files.
	var orig_gsm := GameSaveManager.save_path
	var orig_stats := GameStatsManager.save_path
	GameSaveManager.save_path = _TEST_SHIKAKU_SAVES_PATH
	GameSaveManager.clear_all()
	GameStatsManager.save_path = _TEST_SHIKAKU_STATS_PATH
	GameStatsManager.clear("shikaku")

	GameSaveManager.save_game("shikaku", {"width": 5, "height": 5, "mode": ShikakuLogic.RULE_SET_STANDARD})
	# Instantiate without adding to scene tree so _ready() is not triggered.
	var menu := ShikakuMenuScript.new()
	menu._on_abandon_confirmed()
	menu.free()

	assert_eq(GameStatsManager.get_counter("shikaku", "abandoned_s5"), 1,
		"Standard abandon must increment 'abandoned_s5'")
	assert_eq(GameStatsManager.get_counter("shikaku", "abandoned_shapes_s5"), 0,
		"Standard abandon must not touch Shapes counter")

	# Restore
	GameSaveManager.save_path = orig_gsm
	GameStatsManager.save_path = orig_stats
	if FileAccess.file_exists(_TEST_SHIKAKU_SAVES_PATH):
		DirAccess.remove_absolute(_TEST_SHIKAKU_SAVES_PATH)
	if FileAccess.file_exists(_TEST_SHIKAKU_STATS_PATH):
		DirAccess.remove_absolute(_TEST_SHIKAKU_STATS_PATH)


func test_shikaku_menu_abandon_shapes_increments_shapes_counter() -> void:
	# Redirect both singletons to isolated test files.
	var orig_gsm := GameSaveManager.save_path
	var orig_stats := GameStatsManager.save_path
	GameSaveManager.save_path = _TEST_SHIKAKU_SAVES_PATH
	GameSaveManager.clear_all()
	GameStatsManager.save_path = _TEST_SHIKAKU_STATS_PATH
	GameStatsManager.clear("shikaku")

	GameSaveManager.save_game("shikaku", {"width": 7, "height": 7, "mode": ShikakuLogic.RULE_SET_SHAPES})
	# Instantiate without adding to scene tree so _ready() is not triggered.
	var menu := ShikakuMenuScript.new()
	menu._on_abandon_confirmed()
	menu.free()

	assert_eq(GameStatsManager.get_counter("shikaku", "abandoned_shapes_s7"), 1,
		"Shapes abandon must increment 'abandoned_shapes_s7'")
	assert_eq(GameStatsManager.get_counter("shikaku", "abandoned_s7"), 0,
		"Shapes abandon must not touch Standard counter")

	# Restore
	GameSaveManager.save_path = orig_gsm
	GameStatsManager.save_path = orig_stats
	if FileAccess.file_exists(_TEST_SHIKAKU_SAVES_PATH):
		DirAccess.remove_absolute(_TEST_SHIKAKU_SAVES_PATH)
	if FileAccess.file_exists(_TEST_SHIKAKU_STATS_PATH):
		DirAccess.remove_absolute(_TEST_SHIKAKU_STATS_PATH)


# ---------------------------------------------------------------------------
# GameMenu._get_save_adapter — automatic GameRegistry resolution
# ---------------------------------------------------------------------------

func test_blockudoku_menu_resolves_blockudoku_save_adapter() -> void:
	var menu: GameMenu = load("res://scripts/blockudoku/blockudoku_menu.gd").new()
	var adapter := menu._get_save_adapter()
	assert_true(adapter is BlockudokuSaveAdapter,
		"BlockudokuMenu must resolve BlockudokuSaveAdapter via GameRegistry")
	menu.free()


func test_all_puzzle_menus_resolve_matching_save_adapter() -> void:
	for entry in GameRegistry.ENTRIES:
		if not entry.menu_config or not entry.menu_config.has_save_support:
			continue
		var menu := autofree(load(entry.menu_scene_path).instantiate()) as GameMenu
		var adapter := menu._get_save_adapter()
		assert_not_null(adapter, "%s must resolve a save adapter" % entry.id)
		assert_eq(menu._get_game_id(), entry.id)
		if adapter:
			assert_eq(adapter._get_game_id(), entry.id)


func test_unconfigured_and_carom_menu_return_null_save_adapter() -> void:
	var empty_menu := GameMenuScript.new()
	assert_null(empty_menu._get_save_adapter())
	empty_menu.free()

	var carom_menu := GameMenuScript.new()
	carom_menu.config = preload("res://assets/menu/carom_menu.tres")
	assert_null(carom_menu._get_save_adapter())
	carom_menu.free()


# ---------------------------------------------------------------------------
# GameMenu._build_launch_params & _get_leaderboard_entries hooks
# ---------------------------------------------------------------------------

func test_game_menu_default_build_launch_params_delegates_to_config() -> void:
	var menu := GameMenuScript.new()
	menu.config = preload("res://assets/menu/shikaku_menu.tres")
	var params := menu._build_launch_params(12)
	assert_eq(params.option_value, 12)
	assert_eq(params.rule_set, 0)
	menu.free()


func test_game_menu_default_leaderboard_entries_filters_empty_modes() -> void:
	var menu := GameMenuScript.new()
	menu.config = MenuConfigScript.new()
	menu.config.leaderboard_modes = PackedStringArray(["easy", "", "hard"])
	var entries := menu._get_leaderboard_entries()
	assert_eq(Array(entries["modes"]), ["easy", "hard"])
	assert_eq(Array(entries["labels"]), ["Easy", "Hard"])
	assert_eq(int(entries["selected_index"]), 0)
	menu.free()


func test_domino_weave_tray_selection_matches_launch_and_leaderboard() -> void:
	var entry := GameRegistry.get_entry("domino_weave")
	var menu := (load(entry.menu_scene_path) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	assert_same(menu.config, entry.menu_config)
	assert_eq(menu._get_help_topic(), "domino_weave")
	menu._update_details({"size": 7})
	assert_eq(menu.get_node("%Details").text, "7 tiles")
	var sizes := menu.get_node("%SizeButton") as MenuChoices
	assert_eq(sizes.labels.size(), 5)
	for i in 5:
		sizes.selected = i
		var params := menu._build_launch_params(menu._get_current_option_value())
		var entries := menu._get_leaderboard_entries()
		assert_eq(params.option_value, 8 + i)
		assert_eq(entries.modes[entries.selected_index], str(params.option_value))
		assert_eq(entries.labels[entries.selected_index], "%d tiles" % params.option_value)


func test_charge_grid_continue_displays_rectangular_board_size() -> void:
	var entry := GameRegistry.get_entry("charge_grid")
	var menu := (load(entry.menu_scene_path) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	menu._update_details({"width": 5, "height": 4})
	assert_eq(menu.get_node("%Details").text, "5×4")


func test_named_tiers_keep_launch_and_leaderboard_separate_from_resume() -> void:
	for entry in GameRegistry.ENTRIES:
		if entry.id not in MenuConfig.TIER_ONLY_GAMES:
			continue
		var menu := _open_menu(entry.menu_scene_path)
		var modes := menu.config.leaderboard_modes
		var all_modes := menu.config.tier_modes
		assert_eq(menu._get_help_topic(), entry.id)
		assert_eq(Array(menu.config.option_values), range(menu.config.retired_tier_modes.size(), all_modes.size()))
		assert_eq(menu.config.abandon_stat_save_key, "tier")
		assert_eq(menu.config.abandon_stat_prefix, "abandoned_t")
		for index in modes.size():
			if menu._choices:
				menu._choices.selected = index
			var params := menu._build_launch_params(menu._get_current_option_value())
			assert_eq(params.option_value, menu.config.option_values[index])
			var entries := menu._get_leaderboard_entries()
			assert_eq(entries.modes[entries.selected_index], menu.config.tier_board(params.option_value, params.rule_set))
			assert_string_contains(entries.labels[entries.selected_index], menu.config.tier_label(params.option_value, params.rule_set))
		for saved_tier in all_modes.size():
			menu._update_details({"tier": saved_tier})
			assert_eq(menu.get_node("%Details").text, all_modes[saved_tier].capitalize())
		if entry.id == "crosslights":
			menu._update_details({"tier": 5, "rule_set": 1})
			assert_eq(menu.get_node("%Details").text, "Detours · Master")
			menu._update_details({"tier": 5, "rule_set": 0})
			assert_eq(menu.get_node("%Details").text, "Classic · Master")


func test_crown_grid_continue_distinguishes_same_size_saves_by_recorded_variant() -> void:
	var menu := (load(Scenes.CROWN_GRID_MENU) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	menu._update_details({"size": 8, "rule_set": CrownGridLogic.RULE_DOUBLE})
	assert_eq(menu.get_node("%Details").text, "Double 8×8")
	menu._update_details({"size": 8})
	assert_eq(menu.get_node("%Details").text, "8×8")


func test_classic_master_tile_restores_launch_prefetch_and_leaderboard() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var scene := load(Scenes.CROWN_GRID_MENU) as PackedScene
	var menu := scene.instantiate() as CrownGridMenu
	viewport.add_child(menu)
	await wait_process_frames(3)
	var tile := menu.get_node("%TierButton").get_child(4) as Button
	assert_eq(tile.accessibility_name, "Master 10×10")
	assert_gte(tile.size.x, 44.0)
	assert_lte(tile.get_global_rect().end.x, 390.0)
	var center := tile.get_global_rect().get_center()
	viewport.push_input(GutInputFactory.mouse_left_button_down(center), true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(center), true)
	var launch := menu._build_launch_params(menu._get_current_option_value())
	assert_eq(launch.rule_set, CrownGridLogic.RULE_CLASSIC)
	assert_eq(launch.option_value, 4)
	var entries := menu._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], "master")
	assert_eq(entries.labels[entries.selected_index], "Master 10×10")
	var reopened := scene.instantiate() as CrownGridMenu
	viewport.add_child(reopened)
	assert_true(reopened.get_node("%TierButton").get_child(4).button_pressed)
	assert_eq(reopened._get_prefetch_spec().key, PuzzlePrefetchCache.make_key("crown_grid", 4, 0))


func test_double_crown_tile_switches_launch_help_and_leaderboard_together() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var scene := load(Scenes.CROWN_GRID_MENU) as PackedScene
	var menu := scene.instantiate() as GameMenu
	viewport.add_child(menu)
	var modes := menu.get_node("%ModeButton") as MenuChoices
	var tiers := menu.get_node("%DoubleTierButton") as MenuChoices
	for tile: Button in [modes.get_child(1), tiers.get_child(2)]:
		await wait_process_frames(3)
		var center := tile.get_global_rect().get_center()
		viewport.push_input(GutInputFactory.mouse_left_button_down(center), true)
		viewport.push_input(GutInputFactory.mouse_left_button_up(center), true)
		assert_true(tile.button_pressed)
	var launch := menu._build_launch_params(menu._get_current_option_value())
	assert_eq(launch.rule_set, CrownGridLogic.RULE_DOUBLE)
	assert_eq(launch.option_value, 2)
	assert_eq(menu._get_help_topic(), "crown_grid_double")
	var entries := menu._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], "double_hard")
	var reopened := scene.instantiate() as GameMenu
	viewport.add_child(reopened)
	assert_true(reopened.get_node("%ModeButton").get_child(1).button_pressed)
	assert_true(reopened.get_node("%DoubleTierButton").get_child(2).button_pressed)


func test_shikaku_menu_leaderboard_entries_include_shapes_modes() -> void:
	var menu := ShikakuMenuScript.new()
	menu._mode_index = menu.MODE_STANDARD
	var std_entries := menu._get_leaderboard_entries()
	assert_eq(std_entries["modes"].size(), 18)
	assert_eq(std_entries["modes"][0], "5")
	assert_eq(std_entries["modes"][6], "shapes_5")
	assert_eq(int(std_entries["selected_index"]), 0)

	menu._mode_index = menu.MODE_SHAPES
	var shapes_entries := menu._get_leaderboard_entries()
	assert_eq(shapes_entries["modes"].size(), 18)
	assert_eq(int(shapes_entries["selected_index"]), 6)
	menu.free()


func test_shikaku_perimeters_remembers_its_own_supported_size_and_prefetch() -> void:
	PlatformSettings.set_section_value("last_mode", "shikaku", 5)
	PlatformSettings.set_section_value("last_mode", "shikaku_perimeters", 6)
	var menu := _open_menu(Scenes.SHIKAKU_MENU)
	var modes := menu.get_node("%ModeButton") as MenuChoices
	modes.get_child(2).pressed.emit()
	var sizes := menu.get_node("%PerimeterSizeButton") as MenuChoices
	assert_true(sizes.visible)
	assert_false(menu.get_node("%SizeButton").visible)
	assert_eq(menu._get_current_option_value(), 5)
	assert_eq(sizes.labels, menu.get_node("%SizeButton").labels)
	for i in menu.config.option_values.size():
		var n := menu.config.option_values[i]
		sizes.get_child(i).pressed.emit()
		var selection := menu._build_launch_params(menu._get_current_option_value())
		assert_eq(selection.option_value, n)
		assert_eq(selection.rule_set, ShikakuLogic.RULE_SET_PERIMETERS)
		assert_eq(PuzzlePrefetchCache.active_key(), "shikaku:%d:2" % n)
		var boards := menu._get_leaderboard_entries()
		assert_eq(boards.modes[boards.selected_index], "perimeter_%d" % n)
		assert_eq(boards.labels[boards.selected_index], "Perimeters %d×%d" % [n, n])
	sizes.get_child(1).pressed.emit()
	var reopened := _open_menu(Scenes.SHIKAKU_MENU)
	var params := reopened._build_launch_params(reopened._get_current_option_value())
	assert_eq(params.rule_set, 2)
	assert_eq(params.option_value, 7)
	assert_eq(reopened._get_help_topic(), "shikaku_perimeters")
	assert_eq(PuzzlePrefetchCache.active_key(), "shikaku:7:2")
	var entries := reopened._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], "perimeter_7")
	assert_eq(entries.labels[entries.selected_index], "Perimeters 7×7")
	reopened.get_node("%PerimeterSizeButton").get_child(4).pressed.emit()
	var large := _open_menu(Scenes.SHIKAKU_MENU)
	assert_eq(large._get_current_option_value(), 12)
	assert_eq(PuzzlePrefetchCache.active_key(), "shikaku:12:2")
	large.get_node("%ModeButton").get_child(0).pressed.emit()
	assert_eq(large._get_current_option_value(), 15)


func test_reopen_shikaku_restores_shapes_and_size_from_tile_clicks() -> void:
	PlatformSettings.set_section_value("last_mode", "shikaku", 0)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var scene := load(Scenes.SHIKAKU_MENU) as PackedScene
	var menu := scene.instantiate() as GameMenu
	viewport.add_child(menu)
	await wait_process_frames(4)
	assert_eq(menu._get_help_topic(), "shikaku")
	assert_eq(menu._get_current_option_value(), 5)
	var sizes := menu.get_node("%SizeButton") as MenuChoices
	for tile: Button in [menu.get_node("%ModeButton").get_child(1), sizes.get_child(4)]:
		var center := tile.get_global_rect().get_center()
		viewport.push_input(GutInputFactory.mouse_left_button_down(center), true)
		viewport.push_input(GutInputFactory.mouse_left_button_up(center), true)
		assert_true(tile.button_pressed)
	var launch := menu._build_launch_params(menu._get_current_option_value())
	assert_eq(launch.rule_set, ShikakuLogic.RULE_SET_SHAPES)
	assert_eq(launch.option_value, 12)
	var entries := menu._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], "shapes_12")
	PuzzlePrefetchCache.clear()
	var reopened := scene.instantiate() as GameMenu
	viewport.add_child(reopened)
	assert_eq(reopened._get_current_option_value(), 12)
	assert_true(reopened.get_node("%SizeButton").get_child(4).button_pressed)
	assert_true(reopened.get_node("%ModeButton").get_child(1).button_pressed)
	assert_eq(reopened.get_node("%Description").text, menu.get_node("%Description").text)
	assert_eq(reopened._get_help_topic(), "shikaku_shapes")
	assert_eq(reopened._build_launch_params(reopened._get_current_option_value()).rule_set, ShikakuLogic.RULE_SET_SHAPES)
	entries = reopened._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], "shapes_12")
	assert_eq(PuzzlePrefetchCache.active_key(), PuzzlePrefetchCache.make_key("shikaku", 12, ShikakuLogic.RULE_SET_SHAPES))


func test_sudoku_menu_leaderboard_entries_include_variants_and_mini() -> void:
	var menu = load("res://scripts/sudoku/sudoku_menu.gd").new()
	menu._rule_set_index = menu.RULE_SET_STANDARD
	var std_entries: Dictionary = menu._get_leaderboard_entries()
	assert_eq(std_entries["modes"].size(), 18)
	assert_eq(std_entries["modes"][0], "easy")
	assert_eq(std_entries["modes"][5], "antiknight_easy")
	assert_eq(std_entries["modes"][9], "antiking_easy")
	assert_eq(std_entries["modes"][13], "killer_easy")
	assert_eq(std_entries["modes"][17], "mini")
	assert_eq(int(std_entries["selected_index"]), 0)

	menu._rule_set_index = menu.RULE_SET_ANTI_KNIGHT
	assert_eq(int(menu._get_leaderboard_entries()["selected_index"]), 5)
	menu._rule_set_index = menu.RULE_SET_ANTI_KING
	assert_eq(int(menu._get_leaderboard_entries()["selected_index"]), 9)
	menu._rule_set_index = menu.RULE_SET_KILLER
	assert_eq(int(menu._get_leaderboard_entries()["selected_index"]), 13)
	menu._rule_set_index = menu.RULE_SET_MINI
	assert_eq(int(menu._get_leaderboard_entries()["selected_index"]), 17)
	menu.free()
