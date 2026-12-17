extends GutTest

## Scene tests for data-driven SettingsScreen over GameRulesRegistry.
## Verifies built-in game rule sections, control interaction + isolated persistence,
## game-picker (no game rules) rendering, and extensibility via custom schemas.

const SettingsScene := preload("res://scenes/settings.tscn")
const SettingsScreenScript := preload("res://scripts/settings_screen.gd")
const PlatformSettingsScript := preload("res://scripts/autoload/platform_settings.gd")

const TEST_SETTINGS_PATH := "user://test_settings_screen.cfg"

var _orig_save_path: String = ""
var _orig_return_scene: String = ""
var _orig_rules: Dictionary = {}
var _orig_registered: Dictionary = {}
var _orig_schemas: Dictionary = {}
var _orig_scene_to_game_id: Dictionary = {}
var _orig_builtins_registered: bool = false


func before_each() -> void:
	_orig_save_path = PlatformSettings.save_path
	_orig_return_scene = SettingsScreenScript.return_scene
	_orig_rules = GameRulesRegistry._rules.duplicate(true)
	_orig_registered = GameRulesRegistry._registered.duplicate(true)
	_orig_schemas = GameRulesRegistry._schemas.duplicate(true)
	_orig_scene_to_game_id = GameRulesRegistry._scene_to_game_id.duplicate(true)
	_orig_builtins_registered = GameRulesRegistry._builtins_registered

	_cleanup_test_file()
	PlatformSettings.save_path = TEST_SETTINGS_PATH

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
	_cleanup_test_file()
	PlatformSettings.save_path = _orig_save_path


func _cleanup_test_file() -> void:
	if FileAccess.file_exists(TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(TEST_SETTINGS_PATH)


func _open_settings(scene_path: String) -> Control:
	SettingsScreenScript.return_scene = scene_path
	var screen: Control = SettingsScene.instantiate()
	add_child_autofree(screen)
	return screen


func _get_headers(screen: Control) -> Array[String]:
	var headers: Array[String] = []
	for child in screen.settings_list.get_children():
		if child is Label:
			headers.append((child as Label).text)
	return headers


func _find_row_control(screen: Control, label_text: String) -> Control:
	for child in screen.settings_list.get_children():
		if child is HBoxContainer and child.get_child_count() >= 2:
			var label := child.get_child(0) as Label
			if label != null and label.text == label_text:
				return child.get_child(1) as Control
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
		assert_eq(_get_headers(screen), ["Sudoku", "General", "Effects", "Leaderboards"])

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

		var pencil := _find_row_control(screen, "Auto-Remove Pencil Marks") as CheckButton
		assert_not_null(pencil)
		assert_true(pencil.button_pressed)


func test_blockudoku_scenes_render_expected_header_and_controls() -> void:
	for scene_path in [Scenes.BLOCKUDOKU_MENU, Scenes.BLOCKUDOKU_GAME]:
		var screen := _open_settings(scene_path)
		assert_eq(_get_headers(screen), ["Blockudoku Shapes", "General", "Effects", "Leaderboards"])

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
		assert_eq(_get_headers(screen), ["Number Path", "General", "Effects", "Leaderboards"])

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
	assert_eq(_get_headers(screen), ["General", "Effects", "Leaderboards"])
	assert_null(_find_row_control(screen, "Input Mode"))
	assert_null(_find_row_control(screen, "Drag Offset"))
	assert_null(_find_row_control(screen, "Checkpoint Style"))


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
	assert_eq(_get_headers(screen), ["Custom Puzzle", "General", "Effects", "Leaderboards"])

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
