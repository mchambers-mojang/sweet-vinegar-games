extends GutTest

## Unit tests for GameRulesRegistry — registration, defaults, signal emission,
## and isolated persistence via PlatformSettings.

const PlatformSettingsScript := preload("res://scripts/autoload/platform_settings.gd")
const RulesRegistryScript := preload("res://scripts/autoload/game_rules_registry.gd")
const SudokuMenuConfig := preload("res://assets/menu/sudoku_menu.tres")
const BlockudokuMenuConfig := preload("res://assets/menu/blockudoku_menu.tres")
const NumberPathMenuConfig := preload("res://assets/menu/number_path_menu.tres")

const TEST_SETTINGS_PATH := "user://test_game_rules_registry.cfg"


func before_each() -> void:
	_cleanup_test_file()


func after_each() -> void:
	_cleanup_test_file()


func _cleanup_test_file() -> void:
	if FileAccess.file_exists(TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(TEST_SETTINGS_PATH)


func _make_store() -> Node:
	var store: Node = PlatformSettingsScript.new()
	autofree(store)
	store.save_path = TEST_SETTINGS_PATH
	return store


func _make_registry(store: Node) -> Node:
	var registry: Node = RulesRegistryScript.new()
	autofree(registry)
	registry.settings_store = store
	return registry


func test_register_rules_uses_defaults_when_unpersisted() -> void:
	var store := _make_store()
	var registry := _make_registry(store)

	registry.register_rules("sudoku", {
		"input_mode": "cell_first",
		"error_mode": "strict",
		"highlight_row_col_box": true,
	})

	assert_eq(registry.get_rule("sudoku", "input_mode"), "cell_first")
	assert_eq(registry.get_rule("sudoku", "error_mode"), "strict")
	assert_true(registry.get_rule("sudoku", "highlight_row_col_box"))


func test_register_rules_is_idempotent() -> void:
	var store := _make_store()
	var registry := _make_registry(store)

	registry.register_rules("sudoku", {"input_mode": "cell_first"})
	registry.set_rule("sudoku", "input_mode", "number_first")
	registry.register_rules("sudoku", {"input_mode": "cell_first"})

	assert_eq(registry.get_rule("sudoku", "input_mode"), "number_first")


func test_set_rule_emits_signal_and_persists_across_instances() -> void:
	var store := _make_store()
	var registry := _make_registry(store)

	registry.register_rules("blockudoku", {
		"drag_offset": 0,
		"rotation_mode": false,
	})

	var events: Array[Dictionary] = []
	registry.rule_changed.connect(func(game_id: String, key: String) -> void:
		events.append({"game_id": game_id, "key": key})
	)

	registry.set_rule("blockudoku", "drag_offset", 2)
	registry.set_rule("blockudoku", "rotation_mode", true)
	registry.save()

	assert_eq(events.size(), 2)
	assert_eq(events[0], {"game_id": "blockudoku", "key": "drag_offset"})
	assert_eq(events[1], {"game_id": "blockudoku", "key": "rotation_mode"})

	var fresh_registry := _make_registry(_make_store())
	fresh_registry.register_rules("blockudoku", {
		"drag_offset": 0,
		"rotation_mode": false,
		"new_rule": "fallback",
	})

	assert_eq(fresh_registry.get_rule("blockudoku", "drag_offset"), 2)
	assert_true(fresh_registry.get_rule("blockudoku", "rotation_mode"))
	assert_eq(fresh_registry.get_rule("blockudoku", "new_rule"), "fallback")


func test_save_preserves_other_platform_settings_sections() -> void:
	var store := _make_store()
	store.show_timer = false
	store.save_settings()

	var registry := _make_registry(store)
	registry.register_rules("crown_grid", {"auto_mark": false})
	registry.set_rule("crown_grid", "auto_mark", true)
	registry.save()

	var reloaded_store := _make_store()
	reloaded_store.load_settings()
	assert_false(reloaded_store.show_timer)
	assert_true(reloaded_store.get_section_value("crown_grid", "auto_mark", false))


# --- Rule schema registration & scene resolution ---

func test_register_rule_schema_extracts_defaults_and_returns_defensive_copy() -> void:
	var store := _make_store()
	var registry := _make_registry(store)

	var descriptors: Array[Dictionary] = [
		{
			"key": "assist_mode",
			"label": "Assist Mode",
			"type": "bool",
			"default": true,
		},
		{
			"key": "style",
			"label": "Visual Style",
			"type": "enum",
			"default": "vivid",
			"options": ["Classic", "Vivid"],
			"values": ["classic", "vivid"],
		},
		{
			"key": "speed",
			"label": "Speed",
			"type": "enum",
			"default": 2,
			"options": ["Slow", "Normal", "Fast"],
		},
	]
	var scenes: Array[String] = ["res://scenes/custom_menu.tscn", "res://scenes/custom_game.tscn"]
	registry.register_rule_schema("custom_game", "Custom Game", descriptors, scenes)

	assert_true(registry.get_rule("custom_game", "assist_mode"))
	assert_eq(registry.get_rule("custom_game", "style"), "vivid")
	assert_eq(registry.get_rule("custom_game", "speed"), 2)

	var schema: Dictionary = registry.get_rule_schema("custom_game")
	assert_eq(schema.get("section_title"), "Custom Game")
	var returned_descriptors: Array = schema.get("descriptors", [])
	assert_eq(returned_descriptors.size(), 3)
	assert_eq(returned_descriptors[0]["key"], "assist_mode")
	assert_eq(returned_descriptors[1]["values"], ["classic", "vivid"])
	assert_false(returned_descriptors[2].has("values"))

	# Mutating the returned copy must not corrupt registry state
	returned_descriptors[0]["label"] = "Mutated"
	var fresh_schema: Dictionary = registry.get_rule_schema("custom_game")
	assert_eq(fresh_schema["descriptors"][0]["label"], "Assist Mode")

	assert_eq(registry.get_rule_schema("unknown_game"), {})


func test_register_rule_schema_persisted_values_take_precedence_over_defaults() -> void:
	var store := _make_store()
	store.write_section("custom_game", {"assist_mode": false})

	var registry := _make_registry(store)
	var descriptors: Array[Dictionary] = [
		{"key": "assist_mode", "label": "Assist Mode", "type": "bool", "default": true},
		{"key": "speed", "label": "Speed", "type": "enum", "default": 1, "options": ["Slow", "Normal", "Fast"]},
	]
	registry.register_rule_schema("custom_game", "Custom Game", descriptors)

	assert_false(registry.get_rule("custom_game", "assist_mode"))
	assert_eq(registry.get_rule("custom_game", "speed"), 1)


func test_resolve_game_id_for_scene_and_reregistration_clears_stale_scenes() -> void:
	var store := _make_store()
	var registry := _make_registry(store)

	var descriptors: Array[Dictionary] = [
		{"key": "flag", "label": "Flag", "type": "bool", "default": false},
	]
	var initial_scenes: Array[String] = ["res://scenes/alpha_menu.tscn", "res://scenes/alpha_game.tscn"]
	registry.register_rule_schema("alpha", "Alpha", descriptors, initial_scenes)

	assert_eq(registry.resolve_game_id_for_scene("res://scenes/alpha_menu.tscn"), "alpha")
	assert_eq(registry.resolve_game_id_for_scene("res://scenes/alpha_game.tscn"), "alpha")
	assert_eq(registry.resolve_game_id_for_scene("res://scenes/unknown.tscn"), "")

	var updated_scenes: Array[String] = ["res://scenes/alpha_v2.tscn"]
	registry.register_rule_schema("alpha", "Alpha V2", descriptors, updated_scenes)

	assert_eq(registry.resolve_game_id_for_scene("res://scenes/alpha_menu.tscn"), "")
	assert_eq(registry.resolve_game_id_for_scene("res://scenes/alpha_v2.tscn"), "alpha")


func test_crown_grid_menu_and_board_share_assistance_preferences() -> void:
	var registry := _make_registry(_make_store())
	assert_eq(registry.resolve_game_id_for_scene(Scenes.CROWN_GRID_MENU), "crown_grid")
	var config: MenuConfig = preload("res://assets/menu/crown_grid_menu.tres")
	for key: String in config.game_rules:
		assert_eq(registry.get_rule("crown_grid", key), config.game_rules[key])
		registry.set_rule("crown_grid", key, true)
	registry.save()
	var fresh := _make_registry(_make_store())
	var id: String = fresh.resolve_game_id_for_scene(Scenes.CROWN_GRID_GAME)
	assert_eq(id, "crown_grid")
	assert_true(fresh.get_rule(id, "auto_mark"))
	assert_true(fresh.get_rule(id, "strict_assistance"))


func test_builtin_schemas_register_sudoku_blockudoku_and_number_path() -> void:
	var store := _make_store()
	var registry := _make_registry(store)

	# Scene resolution
	assert_eq(registry.resolve_game_id_for_scene(Scenes.SUDOKU_MENU), "sudoku")
	assert_eq(registry.resolve_game_id_for_scene(Scenes.SUDOKU_GAME), "sudoku")
	assert_eq(registry.resolve_game_id_for_scene(Scenes.BLOCKUDOKU_MENU), "blockudoku")
	assert_eq(registry.resolve_game_id_for_scene(Scenes.BLOCKUDOKU_GAME), "blockudoku")
	assert_eq(registry.resolve_game_id_for_scene(Scenes.NUMBER_PATH_MENU), "number_path")
	assert_eq(registry.resolve_game_id_for_scene(Scenes.NUMBER_PATH_GAME), "number_path")
	assert_eq(registry.resolve_game_id_for_scene(Scenes.GAME_PICKER), "")

	# Sudoku schema & defaults match SudokuMenuConfig
	var sudoku_schema: Dictionary = registry.get_rule_schema("sudoku")
	assert_eq(sudoku_schema["section_title"], "Sudoku")
	assert_eq(sudoku_schema["descriptors"].size(), 4)
	for key in SudokuMenuConfig.game_rules.keys():
		assert_eq(registry.get_rule("sudoku", key), SudokuMenuConfig.game_rules[key],
			"Sudoku default mismatch for key '%s'" % key)

	# Blockudoku schema & defaults match BlockudokuMenuConfig
	var blockudoku_schema: Dictionary = registry.get_rule_schema("blockudoku")
	assert_eq(blockudoku_schema["section_title"], "Blockudoku Shapes")
	assert_eq(blockudoku_schema["descriptors"].size(), 10)
	for key in BlockudokuMenuConfig.game_rules.keys():
		assert_eq(registry.get_rule("blockudoku", key), BlockudokuMenuConfig.game_rules[key],
			"Blockudoku default mismatch for key '%s'" % key)

	# Number Path schema & defaults match NumberPathBoard and NumberPathMenuConfig
	var np_schema: Dictionary = registry.get_rule_schema(NumberPathBoard.GAME_ID)
	assert_eq(np_schema["section_title"], "Number Path")
	assert_eq(np_schema["descriptors"].size(), 2)
	assert_eq(np_schema["descriptors"][0]["key"], NumberPathBoard.RULE_CHECKPOINT_STYLE)
	assert_eq(np_schema["descriptors"][0]["values"], Array(NumberPathBoard.CHECKPOINT_STYLES))
	assert_eq(np_schema["descriptors"][1]["key"], NumberPathBoard.RULE_NUMBER_SIZE)
	assert_eq(np_schema["descriptors"][1]["values"], Array(NumberPathBoard.NUMBER_SIZES))
	for key in NumberPathBoard.DEFAULT_RULES.keys():
		assert_eq(registry.get_rule(NumberPathBoard.GAME_ID, key), NumberPathBoard.DEFAULT_RULES[key],
			"Number Path default mismatch for key '%s'" % key)
	for key in NumberPathMenuConfig.game_rules.keys():
		assert_eq(registry.get_rule(NumberPathBoard.GAME_ID, key), NumberPathMenuConfig.game_rules[key],
			"Number Path menu config default mismatch for key '%s'" % key)


func test_builtin_opt_in_smart_assists_default_false_and_persist() -> void:
	var store := _make_store()
	var registry := _make_registry(store)

	# Scene resolution
	assert_eq(registry.resolve_game_id_for_scene(Scenes.TENTS_MENU), "tents")
	assert_eq(registry.resolve_game_id_for_scene(Scenes.TENTS_GAME), "tents")
	assert_eq(registry.resolve_game_id_for_scene(Scenes.MINESWEEPER_MENU), "minesweeper")
	assert_eq(registry.resolve_game_id_for_scene(Scenes.MINESWEEPER_GAME), "minesweeper")

	# All 3b opt-in assists default to false
	assert_false(registry.get_rule("tents", "auto_grass"))
	assert_false(registry.get_rule("minesweeper", "auto_flag_numbers"))
	assert_false(registry.get_rule("minesweeper", "no_flag_mode"))
	assert_false(registry.get_rule("sudoku", "auto_prune_notes"))

	var tents_cfg: MenuConfig = preload("res://assets/menu/tents_menu.tres")
	for key: String in tents_cfg.game_rules:
		assert_eq(registry.get_rule("tents", key), tents_cfg.game_rules[key])
	var ms_cfg: MenuConfig = preload("res://assets/menu/minesweeper_menu.tres")
	for key: String in ms_cfg.game_rules:
		assert_eq(registry.get_rule("minesweeper", key), ms_cfg.game_rules[key])

	# Toggle and verify persistence across registry instances
	registry.set_rule("tents", "auto_grass", true)
	registry.set_rule("minesweeper", "auto_flag_numbers", true)
	registry.set_rule("minesweeper", "no_flag_mode", true)
	registry.set_rule("sudoku", "auto_prune_notes", true)
	registry.save()

	var reloaded := _make_registry(_make_store())
	assert_eq(reloaded.resolve_game_id_for_scene(Scenes.TENTS_GAME), "tents")
	assert_true(reloaded.get_rule("tents", "auto_grass"))
	assert_true(reloaded.get_rule("minesweeper", "auto_flag_numbers"))
	assert_true(reloaded.get_rule("minesweeper", "no_flag_mode"))
	assert_true(reloaded.get_rule("sudoku", "auto_prune_notes"))
