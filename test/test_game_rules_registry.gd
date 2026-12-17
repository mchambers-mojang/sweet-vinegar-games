extends GutTest

## Unit tests for GameRulesRegistry — registration, defaults, signal emission,
## and isolated persistence via PlatformSettings.

const PlatformSettingsScript := preload("res://scripts/autoload/platform_settings.gd")
const RulesRegistryScript := preload("res://scripts/autoload/game_rules_registry.gd")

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
