extends Node

## Per-game rule registry — games register their own keys, defaults, and
## declarative settings UI schemas on load.

signal rule_changed(game_id: String, key: String)

## Optional override for unit-test isolation; defaults to the PlatformSettings autoload.
var settings_store: Object = null

# _rules[game_id][key] = value
var _rules: Dictionary = {}
# _registered[game_id] = true once register_rules has been called
var _registered: Dictionary = {}
# _schemas[game_id] = {"section_title": String, "descriptors": Array[Dictionary]}
var _schemas: Dictionary = {}
# _scene_to_game_id[scene_path] = game_id
var _scene_to_game_id: Dictionary = {}
var _builtins_registered: bool = false


func _ready() -> void:
	_ensure_builtin_schemas()


## Register rules for a game. Persisted values take precedence over defaults.
## Safe to call multiple times — subsequent calls are no-ops.
func register_rules(game_id: String, defaults: Dictionary) -> void:
	if _registered.get(game_id, false):
		return
	_registered[game_id] = true
	var store := _get_settings_store()
	if store == null:
		_rules[game_id] = defaults.duplicate()
		return
	var persisted: Dictionary = store.read_section(game_id, defaults)
	var stored: Dictionary = {}
	for key in defaults.keys():
		stored[key] = persisted.get(key, defaults[key])
	_rules[game_id] = stored


## Register a declarative settings UI schema for a game, map any associated
## scene paths to game_id, and register extracted rule defaults automatically.
##
## Each descriptor Dictionary declares:
##   - "key": String — rule key stored under game_id
##   - "label": String — human-readable label in SettingsScreen
##   - "type": String — "bool" (toggle) or "enum" (option dropdown)
##   - "default": Variant — default value for the rule
##   - For "enum": "options": Array[String] (display labels) and optional
##     "values": Array (stored values; defaults to [0, 1, ...] indices when omitted)
func register_rule_schema(
		game_id: String,
		section_title: String,
		descriptors: Array[Dictionary],
		scene_paths: Array[String] = [],
) -> void:
	if game_id.is_empty():
		return

	var defaults: Dictionary = {}
	var copied_descriptors: Array[Dictionary] = []
	for desc in descriptors:
		var copy: Dictionary = desc.duplicate(true)
		var key: String = str(copy.get("key", ""))
		if key.is_empty():
			continue
		if copy.has("default"):
			defaults[key] = copy["default"]
		copied_descriptors.append(copy)

	for existing_path in _scene_to_game_id.keys():
		if _scene_to_game_id[existing_path] == game_id:
			_scene_to_game_id.erase(existing_path)

	for scene_path in scene_paths:
		if not scene_path.is_empty():
			_scene_to_game_id[scene_path] = game_id

	_schemas[game_id] = {
		"section_title": section_title,
		"descriptors": copied_descriptors,
	}

	if not defaults.is_empty():
		register_rules(game_id, defaults)
		if _rules.has(game_id):
			var store := _get_settings_store()
			for key in defaults.keys():
				if not _rules[game_id].has(key):
					if store != null:
						_rules[game_id][key] = store.get_section_value(game_id, key, defaults[key])
					else:
						_rules[game_id][key] = defaults[key]


## Return {"section_title": String, "descriptors": Array[Dictionary]} for game_id,
## or {} if no schema is registered.
func get_rule_schema(game_id: String) -> Dictionary:
	_ensure_builtin_schemas()
	if not _schemas.has(game_id):
		return {}
	var raw: Dictionary = _schemas[game_id]
	var copied_descriptors: Array[Dictionary] = []
	for desc in raw.get("descriptors", []):
		copied_descriptors.append((desc as Dictionary).duplicate(true))
	return {
		"section_title": str(raw.get("section_title", "")),
		"descriptors": copied_descriptors,
	}


## Map a scene path (e.g. Scenes.SUDOKU_MENU / Scenes.SUDOKU_GAME) to its
## registered game_id, or "" if none is associated.
func resolve_game_id_for_scene(scene_path: String) -> String:
	_ensure_builtin_schemas()
	return str(_scene_to_game_id.get(scene_path, ""))


func get_rule(game_id: String, key: String, default: Variant = null) -> Variant:
	if not _rules.has(game_id):
		push_warning("GameRulesRegistry: game_id '%s' not registered" % game_id)
		return default
	return _rules[game_id].get(key, default)


func set_rule(game_id: String, key: String, value: Variant) -> void:
	if not _rules.has(game_id):
		push_warning("GameRulesRegistry: game_id '%s' not registered" % game_id)
		return
	_rules[game_id][key] = value
	rule_changed.emit(game_id, key)


func save() -> void:
	var store := _get_settings_store()
	if store == null:
		return
	for game_id in _rules.keys():
		store.write_section(str(game_id), _rules[game_id])


func _get_settings_store() -> Object:
	if settings_store != null:
		return settings_store
	return PlatformSettings


func _ensure_builtin_schemas() -> void:
	if _builtins_registered:
		return
	_builtins_registered = true
	_register_builtin_schemas()


func _register_builtin_schema(
		game_id: String,
		section_title: String,
		descriptors: Array[Dictionary],
		scene_paths: Array[String],
) -> void:
	if _schemas.has(game_id):
		return
	var unclaimed_paths: Array[String] = []
	for path in scene_paths:
		if not _scene_to_game_id.has(path):
			unclaimed_paths.append(path)
	register_rule_schema(game_id, section_title, descriptors, unclaimed_paths)


func _register_builtin_schemas() -> void:
	var sudoku_descriptors: Array[Dictionary] = [
		{
			"key": "input_mode",
			"label": "Input Mode",
			"type": "enum",
			"default": "cell_first",
			"options": ["Cell First", "Number First"],
			"values": ["cell_first", "number_first"],
		},
		{
			"key": "error_mode",
			"label": "Error Mode",
			"type": "enum",
			"default": "strict",
			"options": ["Strict (3 Strikes)", "Free"],
			"values": ["strict", "free"],
		},
		{
			"key": "highlight_row_col_box",
			"label": "Highlight Row/Column/Box",
			"type": "bool",
			"default": true,
		},
		{
			"key": "auto_prune_notes",
			"label": "Auto-Prune Notes",
			"type": "bool",
			"default": false,
		},
	]
	var sudoku_scenes: Array[String] = [Scenes.SUDOKU_MENU, Scenes.SUDOKU_GAME]
	_register_builtin_schema("sudoku", "Sudoku", sudoku_descriptors, sudoku_scenes)

	var shikaku_descriptors: Array[Dictionary] = [
		{
			"key": "highlight_mistakes",
			"label": "Highlight mistakes",
			"type": "bool",
			"default": false,
		},
	]
	_register_builtin_schema("shikaku", "Shikaku", shikaku_descriptors,
			[Scenes.SHIKAKU_MENU, Scenes.SHIKAKU_GAME])

	var tents_descriptors: Array[Dictionary] = [
		{
			"key": "auto_grass",
			"label": "Auto-Mark Grass",
			"type": "bool",
			"default": false,
		},
	]
	_register_builtin_schema("tents", "Tents & Trees", tents_descriptors,
			[Scenes.TENTS_MENU, Scenes.TENTS_GAME])

	_register_builtin_schema("harbor", "Harbor", [
		{"key": "show_counts", "label": "Show live line counts", "type": "bool", "default": false},
	], [Scenes.HARBOR_MENU, Scenes.HARBOR_GAME])

	_register_builtin_schema("nonograms", "Nonograms", [
		{
			"key": "drag_style",
			"label": "Drag painting",
			"type": "enum",
			"default": "straight",
			"options": ["Straight", "Freehand"],
			"values": ["straight", "freehand"],
		},
	], [Scenes.NONOGRAMS_MENU, Scenes.NONOGRAMS_GAME])

	var minesweeper_descriptors: Array[Dictionary] = [
		{
			"key": "tap_to_flag",
			"label": "Tap to flag, hold to reveal",
			"type": "bool",
			"default": false,
		},
		{
			"key": "auto_flag_numbers",
			"label": "Auto-Flag Saturated Numbers",
			"type": "bool",
			"default": false,
		},
		{
			"key": "no_flag_mode",
			"label": "No-Flag Mode",
			"type": "bool",
			"default": false,
		},
	]
	_register_builtin_schema("minesweeper", "Minesweeper", minesweeper_descriptors,
			[Scenes.MINESWEEPER_MENU, Scenes.MINESWEEPER_GAME])

	var blockudoku_descriptors: Array[Dictionary] = [
		{
			"key": "pentominoes",
			"label": "Pentominoes (5-cell standard)",
			"type": "bool",
			"default": true,
		},
		{
			"key": "p_pentomino",
			"label": "P-Pentomino (2×2 + tail)",
			"type": "bool",
			"default": false,
		},
		{
			"key": "w_pentomino",
			"label": "W-Pentomino (stair-step)",
			"type": "bool",
			"default": false,
		},
		{
			"key": "y_pentomino",
			"label": "Y-Pentomino (4-long + branch)",
			"type": "bool",
			"default": false,
		},
		{
			"key": "f_pentomino",
			"label": "F-Pentomino (asymmetric)",
			"type": "bool",
			"default": false,
		},
		{
			"key": "n_pentomino",
			"label": "N-Pentomino (zigzag)",
			"type": "bool",
			"default": false,
		},
		{
			"key": "hexominoes",
			"label": "Hexominoes (6-cell)",
			"type": "bool",
			"default": false,
		},
		{
			"key": "diagonals",
			"label": "Diagonals",
			"type": "bool",
			"default": false,
		},
		{
			"key": "drag_offset",
			"label": "Drag Offset",
			"type": "enum",
			"default": 1,
			"options": ["None", "Small", "Medium", "Large"],
		},
		{
			"key": "rotation_mode",
			"label": "Rotation Mode (tap to rotate)",
			"type": "bool",
			"default": false,
		},
	]
	var blockudoku_scenes: Array[String] = [Scenes.BLOCKUDOKU_MENU, Scenes.BLOCKUDOKU_GAME]
	_register_builtin_schema("blockudoku", "Blockudoku Shapes", blockudoku_descriptors, blockudoku_scenes)

	var crown_grid_descriptors: Array[Dictionary] = [
		{
			"key": "auto_mark",
			"label": "Auto-mark blocked squares",
			"type": "bool",
			"default": false,
		},
		{
			"key": "strict_assistance",
			"label": "Reject incorrect crowns",
			"type": "bool",
			"default": false,
		},
	]
	_register_builtin_schema("crown_grid", "Crown Grid", crown_grid_descriptors,
			[Scenes.CROWN_GRID_MENU, Scenes.CROWN_GRID_GAME])

	var number_path_descriptors: Array[Dictionary] = [
		{
			"key": "checkpoint_style",
			"label": "Checkpoint Style",
			"type": "enum",
			"default": "auto",
			"options": ["Auto (Theme)", "High Contrast", "Dark Core", "Solid Fill"],
			"values": ["auto", "high_contrast", "dark_core", "solid_fill"],
		},
		{
			"key": "number_size",
			"label": "Number Size",
			"type": "enum",
			"default": "normal",
			"options": ["Normal", "Large"],
			"values": ["normal", "large"],
		},
	]
	var number_path_scenes: Array[String] = [Scenes.NUMBER_PATH_MENU, Scenes.NUMBER_PATH_GAME]
	_register_builtin_schema("number_path", "Number Path", number_path_descriptors, number_path_scenes)
