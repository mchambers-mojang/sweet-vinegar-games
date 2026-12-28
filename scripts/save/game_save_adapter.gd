class_name GameSaveAdapter extends RefCounted

## Base class for per-game save adapters.
## Owns per-game format versioning, schema migration, and resume-eligibility
## validation for a single game section while delegating all file I/O,
## corruption recovery, and signal emission to an underlying store
## (defaulting to the GameSaveManager autoload; injectable for unit tests).
##
## Subclasses must override _get_game_id() and may override _can_resume_from()
## to add game-specific resume-eligibility checks (e.g. skip completed saves,
## validate schema on load), and _migrate() to upgrade saved data from older
## schema versions.
##
## Usage:
##   var adapter := SudokuSaveAdapter.new()
##   if adapter.can_resume():
##       game_screen.resume_game(adapter.restore())
##   adapter.save(state)
##   adapter.clear()

## Internal key used to stamp the version into each saved section.
## Stripped from Dictionaries returned to callers so they never see it.
const VERSION_KEY := "_version"

## Underlying save store — defaults to GameSaveManager; injectable in tests.
var _store: Object = null


func _init(p_store: Object = null) -> void:
	_store = p_store if p_store != null else GameSaveManager


## Return the game_id used for saves (e.g. "sudoku", "shikaku").
## Must be overridden in every concrete subclass.
func _get_game_id() -> String:
	return ""


## Return the current save-format version for this adapter.
## Override in a concrete subclass when bumping the schema version so that
## _load_raw() and save() dispatch to the subclass value at runtime.
## (GDScript constants are resolved at parse-time to the declaring class, so
## a const on the base would not reflect a const on the subclass.)
func _get_save_version() -> int:
	return 1


## Returns true if there is any persisted data for this game.
func has_save() -> bool:
	return _store.has_saved_game(_get_game_id())


func get_save_status() -> GameSaveManager.SaveStatus:
	return _store.get_save_status(_get_game_id())


## Returns true if the saved state represents an in-progress game that
## can be resumed.  Falls through to _can_resume_from() for game-specific
## logic (schema validation, completed-state check, etc.).
func can_resume() -> bool:
	return not restore_if_resumable().is_empty()


## Persist game state to the store with this adapter's version stamp.
func save(state: Dictionary, mark_played := false) -> bool:
	return _store.write_raw_section(_get_game_id(), state, _get_save_version(), mark_played)


## Load and return the persisted game state.  Returns {} if none exists or
## if the save is corrupted beyond recovery.  Applies _migrate() when the
## saved version is older than _get_save_version().
func restore() -> Dictionary:
	return _load_raw()


## A destructive prompt must not discard a different board than the one shown.
func clear(expected: Dictionary = {}) -> bool:
	if not expected.is_empty() and restore() != expected:
		return false
	return _store.clear_save(_get_game_id())


## Override to inspect the raw save data and decide whether the game is
## resumable.  Default: any non-empty save is resumable.
## Note: data may be empty even when has_save() was true if the save file
## was corrupted and could not be parsed.
func _can_resume_from(_data: Dictionary) -> bool:
	return true


## Override to upgrade save data from an older schema version.
## Receives the data dict (VERSION_KEY already stripped) and the version it
## was saved under.  Must return the migrated Dictionary.
## Default implementation is a no-op (forward-compatible with v1 baseline).
func _migrate(data: Dictionary, _from_version: int) -> Dictionary:
	return data


## Load and validate in a single step.  Returns the save data when the save
## exists and passes validation, or {} otherwise.  Use this in auto-resume
## paths to avoid reading the save file twice (once to validate, once to load).
func restore_if_resumable() -> Dictionary:
	var data := _load_raw()
	if data.is_empty() or not _can_resume_from(data):
		return {}
	if data.has("generator_version"):
		var version: Variant = data.generator_version
		var choice: Variant = data.get("tier", data.get("size", 0))
		var rules: Variant = data.get("rule_set", 0)
		if not version is int or version < 1 or not choice is int or not rules is int \
				or version > PuzzleCode.current_version(_get_game_id(), choice, rules):
			push_warning("%s: invalid generator version" % _get_game_id())
			return {}
	return data


## Internal: read section from store, strip version stamp, apply migration.
func _load_raw() -> Dictionary:
	var raw: Dictionary = _store.read_raw_section(_get_game_id())
	if raw.is_empty():
		return {}
	var data: Dictionary = raw.duplicate(true)
	var saved_version := int(data.get(VERSION_KEY, 0))
	data.erase(VERSION_KEY)
	if saved_version < _get_save_version():
		data = _migrate(data, saved_version)
	return data
