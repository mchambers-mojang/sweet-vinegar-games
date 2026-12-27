class_name GameRegistry

## Central registry of all games available in the Hub and their Platform
## capabilities (save adapters, replay adapters).
## To add a new game: create a GameEntry .tres and add it to ENTRIES below.
## The Hub (game_picker.gd), GameMenu, GameScreen, ReplaysScreen, and
## ReplayPlayer all read ENTRIES dynamically — no edits to those files needed.

static var ENTRIES: Array[GameEntry] = [
	preload("res://assets/menu/minesweeper_entry.tres"),
	preload("res://assets/menu/pipes_entry.tres"),
	preload("res://assets/menu/islands_entry.tres"),
	preload("res://assets/menu/tents_entry.tres"),
	preload("res://assets/menu/harbor_entry.tres"),
	preload("res://assets/menu/parcel_post_entry.tres"),
	preload("res://assets/menu/calcudoku_entry.tres"),
	preload("res://assets/menu/bridges_entry.tres"),
	preload("res://assets/menu/slitherlink_entry.tres"),
	preload("res://assets/menu/skyscrapers_entry.tres"),
	preload("res://assets/menu/charge_grid_entry.tres"),
	preload("res://assets/menu/crosslights_entry.tres"),
	preload("res://assets/menu/domino_weave_entry.tres"),
	preload("res://assets/menu/aquarium_entry.tres"),
	preload("res://assets/menu/akari_entry.tres"),
	preload("res://assets/menu/sudoku_entry.tres"),
	preload("res://assets/menu/shikaku_entry.tres"),
	preload("res://assets/menu/crown_grid_entry.tres"),
	preload("res://assets/menu/eclipse_grid_entry.tres"),
	preload("res://assets/menu/number_path_entry.tres"),
	preload("res://assets/menu/blockudoku_entry.tres"),
	preload("res://assets/menu/carom_entry.tres"),
	preload("res://assets/menu/nonograms_entry.tres"),
]

## Hub tabs replace the picker scene. Keep reveals until a new Hub is built.
static var _revealed_games: Dictionary[String, bool] = {}


static func begin_hub_visit() -> void:
	_revealed_games.clear()


static func reveal_for_visit(entry: GameEntry) -> void:
	_revealed_games[entry.id] = true


## Collection history follows unlocks, not the player's gallery preferences.
static func is_unlocked(entry: GameEntry) -> bool:
	return entry.unlock_rule.is_empty() or _revealed_games.has(entry.id)


static func is_visible_in_hub(entry: GameEntry, hidden: Array[String] = hidden_hub_games()) -> bool:
	return is_unlocked(entry) and entry.id not in hidden


static func default_hub_order() -> Array[String]:
	var ids: Array[String] = []
	for entry in ENTRIES:
		if entry.unlock_rule.is_empty():
			ids.append(entry.id)
	return ids


static func hidden_hub_games() -> Array[String]:
	var saved: Variant = PlatformSettings.get_section_value("hub", "hidden_games", [])
	var hidden: Array[String] = []
	if saved is Array or saved is PackedStringArray:
		for id in default_hub_order():
			if id in saved:
				hidden.append(id)
	return hidden


## Unseen games lead in registry order. Remember them even if the player
## never edits the order, so a later release can put its own additions first.
static func hub_order() -> Array[String]:
	var saved: Variant = PlatformSettings.get_section_value("hub", "game_order", [])
	var unseen := default_hub_order()
	var known: Array[String] = []
	if saved is Array or saved is PackedStringArray:
		for id in saved:
			if id is String and id in unseen:
				known.append(id)
				unseen.erase(id)
	unseen.append_array(known)
	if not saved is Array or saved != unseen:
		save_hub_order(unseen)
	return unseen


static func save_hub_order(ids: Array[String], hidden: Array[String] = hidden_hub_games()) -> Error:
	return PlatformSettings.write_section("hub", {"game_order": ids, "hidden_games": hidden})


## Return the GameEntry matching game_id, or null if not registered.
static func get_entry(game_id: String) -> GameEntry:
	if game_id.is_empty():
		return null
	for entry: GameEntry in ENTRIES:
		if entry != null and entry.id == game_id:
			return entry
	return null


## Instantiate and return the GameSaveAdapter registered for game_id, or null
## when the game is unknown or declares no save adapter.
static func create_save_adapter(game_id: String) -> GameSaveAdapter:
	var entry := get_entry(game_id)
	if entry == null or entry.save_adapter_script == null:
		return null
	var instance: Variant = entry.save_adapter_script.new()
	if instance is GameSaveAdapter:
		return instance as GameSaveAdapter
	if instance is Object and not (instance is RefCounted):
		(instance as Object).free()
	push_error("GameRegistry: save_adapter_script for '%s' does not extend GameSaveAdapter" % game_id)
	return null


## Instantiate and return the GameReplayAdapter registered for game_id, or null
## when the game is unknown or declares no replay adapter.
static func create_replay_adapter(game_id: String) -> GameReplayAdapter:
	var entry := get_entry(game_id)
	if entry == null or entry.replay_adapter_script == null:
		return null
	var instance: Variant = entry.replay_adapter_script.new()
	if instance is GameReplayAdapter:
		return instance as GameReplayAdapter
	if instance is Object and not (instance is RefCounted):
		(instance as Object).free()
	push_error("GameRegistry: replay_adapter_script for '%s' does not extend GameReplayAdapter" % game_id)
	return null


## Return true if game_id is registered and declares a replay adapter script.
static func supports_replay(game_id: String) -> bool:
	var entry := get_entry(game_id)
	return entry != null and not entry.replay_adapter_path.is_empty()


## Return the IDs of all registered games that declare a replay adapter,
## in registry order.
static func get_replay_supported_game_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry: GameEntry in ENTRIES:
		if entry != null and not entry.replay_adapter_path.is_empty():
			ids.append(entry.id)
	return ids

