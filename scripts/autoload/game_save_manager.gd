extends Node

## Unified save manager for all Games in the Collection.
## Sole persistence store for user://game_saves.cfg — owns all ConfigFile I/O,
## corruption recovery, signal emission, and legacy per-game file migration.
## Stores opaque Dictionary blobs keyed by game_id, one ConfigFile section per game.
##
## Callers may use either the high-level save_game() / load_game() API or the
## version-aware section helpers (read_raw_section() / write_raw_section()) used
## by GameSaveAdapter subclasses that manage per-game schema versions and migration.
##
## Versioning: every saved section is stamped with VERSION_KEY so that
## schema migrations can be applied transparently on load.
## Never merge changes into a partial parse. Use the previous complete
## collection when available; otherwise refuse to overwrite unreadable data.
## Migration: per-game callables can be registered via register_migrator()
## for direct load_game() callers; GameSaveAdapter subclasses override _migrate().

const DEFAULT_SAVE_PATH := "user://game_saves.cfg"
const READ_WARNING := "Can't read saved games. New progress won't be saved."
const WRITE_WARNING := "Couldn't save changes. Check your storage and try again."
const BACKUP_WARNING := "Using a backup. Recent progress may be missing."
var save_path := DEFAULT_SAVE_PATH:
	set(value):
		save_path = value
		_last_warning = ""
var _last_warning := ""

## Current save-format version.  Bump this whenever a schema migration is needed.
const SAVE_VERSION := 1

## Internal key used to stamp the version into each saved section.
## Stripped from Dictionaries returned by load_game() so callers never see it.
const VERSION_KEY := "_version"
const HUB_SECTION := "_hub"
const LAST_PLAYED := "last_played"
const RECENT_PLAYED := "recent_played"
enum SaveStatus { ABSENT, PRESENT, UNAVAILABLE }

# Legacy file paths from the per-game save managers
const _LEGACY_PATHS := {
	"sudoku": "user://game_save.cfg",
	"blockudoku": "user://blockudoku_save.cfg",
	"shikaku": "user://shikaku_save.cfg",
}

# Registered migration callables: game_id -> Callable(data: Dictionary, from_version: int) -> Dictionary
var _migrators: Dictionary = {}

signal game_saved(game_id: String)
signal game_loaded(game_id: String)
signal game_cleared(game_id: String)
signal save_warning(message: String)


class Snapshot extends ConfigFile:
	# A comment keeps older ConfigFile readers compatible, while detecting
	# truncation even at a valid key/section boundary or after a final clear.
	const HEADER := "; game_saves bytes="
	var original := PackedByteArray()

	func read_file(path: String) -> Error:
		if DirAccess.dir_exists_absolute(path):
			return ERR_FILE_CANT_READ
		var file := FileAccess.open(path, FileAccess.READ)
		if not file:
			return FileAccess.get_open_error()
		var length := file.get_length()
		original = file.get_buffer(length)
		var err := file.get_error()
		file.close()
		if original.size() != length or err not in [OK, ERR_FILE_EOF]:
			return ERR_FILE_CANT_READ
		if length == 0:
			return ERR_FILE_EOF
		var text := original.get_string_from_utf8()
		if text.to_utf8_buffer() != original:
			return ERR_FILE_CORRUPT
		if text.begins_with(HEADER):
			var line := text.get_slice("\n", 0)
			var size := length - line.length() - 1
			if line != HEADER + str(size):
				return ERR_FILE_CORRUPT
			if size == 0:
				return OK
		# Legacy ConfigFile.save() always ended the final value with a newline.
		if not text.ends_with("\n") or parse(text) != OK:
			return ERR_FILE_CORRUPT
		# ConfigFile accepts bare garbage and sections without values.
		var sections := get_sections()
		if sections.is_empty() or (sections.size() == 1 and has_section(HUB_SECTION)):
			return ERR_FILE_CORRUPT
		return OK

	func encode() -> PackedByteArray:
		var body := encode_to_text().to_utf8_buffer()
		var bytes := (HEADER + str(body.size()) + "\n").to_utf8_buffer()
		bytes.append_array(body)
		return bytes


func _ready() -> void:
	if save_path == DEFAULT_SAVE_PATH:
		save_warning.connect(preload("res://scripts/save/save_notice.gd").present.bind(self))
		_migrate_legacy_saves(_LEGACY_PATHS)


func _warn(message: String, err: Error) -> void:
	if _last_warning == message:
		return
	_last_warning = message
	push_warning("GameSaveManager: %s (%s)" % [message, error_string(err)])
	save_warning.emit(message)


func _read() -> Snapshot:
	var primary := Snapshot.new()
	var err := primary.read_file(save_path)
	if err == OK:
		return primary
	# Don't replace an inaccessible file with a possibly older backup.
	if err in [ERR_FILE_NOT_FOUND, ERR_FILE_CORRUPT, ERR_FILE_EOF]:
		var backup := Snapshot.new()
		var backup_err := backup.read_file(save_path + ".bak")
		if backup_err == OK:
			if _last_warning.is_empty():
				_warn(BACKUP_WARNING, err)
			backup.original.clear() # Never rotate the damaged primary over the backup.
			return backup
		# Clearing the last board used to leave an empty ConfigFile.
		if backup_err == ERR_FILE_NOT_FOUND and err in [ERR_FILE_NOT_FOUND, ERR_FILE_EOF]:
			return Snapshot.new()
		if err == ERR_FILE_NOT_FOUND:
			err = backup_err
	_warn(READ_WARNING, err)
	return null


## Register a migration callable for game_id.
## The callable receives (data: Dictionary, from_version: int) and must
## return the migrated Dictionary.  Called by GameSaveAdapter subclasses
## from their _init() to keep migration logic close to the schema it owns.
func register_migrator(game_id: String, callable: Callable) -> void:
	_migrators[game_id] = callable


func has_saved_game(game_id: String) -> bool:
	return get_save_status(game_id) == SaveStatus.PRESENT


func get_save_status(game_id: String) -> SaveStatus:
	var config := _read()
	if not config:
		return SaveStatus.UNAVAILABLE
	return SaveStatus.PRESENT if config.has_section(game_id) else SaveStatus.ABSENT


## Only a successful session start/resume sets this, never a migration or menu visit.
func get_last_played() -> String:
	var config := _read()
	if not config:
		return ""
	return str(config.get_value(HUB_SECTION, LAST_PLAYED, ""))


## Returns saved game IDs ordered most-recently-played first.
## Falls back cleanly to [last_played] when recent_played is absent (older save files),
## followed by any other saved game sections present in the config file.
func get_recent_played() -> Array[String]:
	var config := _read()
	if not config:
		return []
	var ordered: Array[String] = []
	for id: String in _stored_recent_played(config):
		if id != HUB_SECTION and config.has_section(id) and not ordered.has(id):
			ordered.append(id)
	var last := str(config.get_value(HUB_SECTION, LAST_PLAYED, ""))
	if not last.is_empty() and last != HUB_SECTION and config.has_section(last) and not ordered.has(last):
		ordered.push_front(last)
	for section: String in config.get_sections():
		if section != HUB_SECTION and not ordered.has(section):
			ordered.append(section)
	return ordered


func _stored_recent_played(config: ConfigFile) -> Array[String]:
	var result: Array[String] = []
	var raw: Variant = config.get_value(HUB_SECTION, RECENT_PLAYED, [])
	if raw is Array or raw is PackedStringArray:
		for item in raw:
			var id := str(item)
			if not id.is_empty() and not result.has(id):
				result.append(id)
	return result


## Starting a game without saves must not promote any earlier puzzle.
func clear_last_played() -> bool:
	var config := _read()
	if not config:
		return false
	if not config.has_section_key(HUB_SECTION, LAST_PLAYED):
		return true
	config.erase_section_key(HUB_SECTION, LAST_PLAYED)
	return _persist(config)


func _stage(path: String, bytes: PackedByteArray) -> Error:
	# Read back through the same handle. Reopening a freshly written file can
	# block the game thread twice per move on Windows.
	var file := FileAccess.open(path, FileAccess.WRITE_READ)
	if not file:
		return FileAccess.get_open_error()
	var stored := file.store_buffer(bytes)
	file.flush()
	var err := file.get_error()
	file.seek(0)
	var verified := file.get_length() == bytes.size() and file.get_buffer(bytes.size()) == bytes
	file.close()
	if not stored or err != OK or not verified:
		return ERR_FILE_CANT_WRITE
	return OK


func _persist(config: Snapshot) -> bool:
	var temp := save_path + ".tmp"
	var backup := save_path + ".bak"
	var backup_temp := backup + ".tmp"
	var err := _stage(temp, config.encode())
	if err == OK and not config.original.is_empty():
		err = _stage(backup_temp, config.original)
		if err == OK:
			err = DirAccess.rename_absolute(backup_temp, backup)
	if err == OK:
		err = DirAccess.rename_absolute(temp, save_path)
		# On Windows rename can remove its destination before failing.
		# Keep .bak intact even if restoring the primary also fails.
		if err != OK and not config.original.is_empty() and not FileAccess.file_exists(save_path):
			var restore_err := _stage(backup_temp, config.original)
			if restore_err == OK:
				restore_err = DirAccess.rename_absolute(backup_temp, save_path)
			if restore_err != OK:
				push_warning("GameSaveManager: could not restore primary (%s)" % error_string(restore_err))
	if err != OK:
		for path: String in [temp, backup_temp]:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
		_warn(WRITE_WARNING, err)
		return false
	_last_warning = ""
	return true


## Write a raw game section stamped with an explicit schema version.
## Clears stale keys in the section, persists to save_path, and emits game_saved.
func write_raw_section(game_id: String, data: Dictionary, version: int = SAVE_VERSION, mark_played := false) -> bool:
	var config := _read()
	if not config:
		return false
	# Clear previous section to remove stale keys
	if config.has_section(game_id):
		config.erase_section(game_id)
	# Write version stamp first so it is always present and authoritative
	config.set_value(game_id, VERSION_KEY, version)
	for key in data.keys():
		var key_str := str(key)
		if key_str == VERSION_KEY:
			continue
		config.set_value(game_id, key_str, data[key])
	if mark_played:
		var recent := _stored_recent_played(config)
		if not config.has_section_key(HUB_SECTION, RECENT_PLAYED):
			var prev_last := str(config.get_value(HUB_SECTION, LAST_PLAYED, ""))
			if not prev_last.is_empty() and prev_last != game_id and config.has_section(prev_last):
				recent.append(prev_last)
		recent.erase(game_id)
		recent.push_front(game_id)
		config.set_value(HUB_SECTION, RECENT_PLAYED, recent)
		config.set_value(HUB_SECTION, LAST_PLAYED, game_id)
	if not _persist(config):
		return false
	game_saved.emit(game_id)
	return true


## Read all persisted keys for game_id, including VERSION_KEY when present.
## Returns {} if no save exists or if the file cannot be parsed (corruption).
## Emits game_loaded when the section is found.
func read_raw_section(game_id: String) -> Dictionary:
	var config := _read()
	if not config or not config.has_section(game_id):
		return {}
	var data: Dictionary = {}
	for key in config.get_section_keys(game_id):
		data[key] = config.get_value(game_id, key)
	game_loaded.emit(game_id)
	return data


## Persist data for game_id.  A version stamp is added automatically so
## that load_game() can detect stale saves and apply migrations.
func save_game(game_id: String, data: Dictionary, mark_played := false) -> bool:
	return write_raw_section(game_id, data, SAVE_VERSION, mark_played)


## Load the persisted data for game_id.
## Returns {} if no save exists or if the file cannot be parsed (corruption).
## The internal version stamp is stripped before returning; callers never see it.
## If a migration callable is registered and the saved version is older than
## SAVE_VERSION, the callable is invoked to upgrade the data in-memory.
func load_game(game_id: String) -> Dictionary:
	var data := read_raw_section(game_id)
	if data.is_empty():
		return {}
	# Read and strip the internal version stamp
	var saved_version: int = int(data.get(VERSION_KEY, 0))
	data.erase(VERSION_KEY)
	# Apply registered migration if the save is from an older version
	if saved_version < SAVE_VERSION and _migrators.has(game_id):
		data = _migrators[game_id].call(data, saved_version)
	return data


func clear_save(game_id: String) -> bool:
	var config := _read()
	if not config:
		return false
	var changed := false
	if config.has_section(game_id):
		config.erase_section(game_id)
		changed = true
	if config.get_value(HUB_SECTION, LAST_PLAYED, "") == game_id:
		config.erase_section_key(HUB_SECTION, LAST_PLAYED)
		changed = true
	if config.has_section_key(HUB_SECTION, RECENT_PLAYED):
		var recent := _stored_recent_played(config)
		if recent.has(game_id):
			recent.erase(game_id)
			if recent.is_empty():
				config.erase_section_key(HUB_SECTION, RECENT_PLAYED)
			else:
				config.set_value(HUB_SECTION, RECENT_PLAYED, recent)
			changed = true
	if changed and not _persist(config):
		return false
	game_cleared.emit(game_id)
	return true


func clear_all() -> bool:
	for suffix: String in [".tmp", ".bak.tmp", ".bak", ""]:
		var path := save_path + suffix
		if FileAccess.file_exists(path):
			var err := DirAccess.remove_absolute(path)
			if err != OK:
				_warn(WRITE_WARNING, err)
				return false
	_last_warning = ""
	return true


## One-time migration: read legacy per-game save files and import into unified file.
func _migrate_legacy_saves(paths: Dictionary) -> void:
	for game_id in paths:
		var legacy_path: String = paths[game_id]
		if not FileAccess.file_exists(legacy_path):
			continue
		# Skip if we already have data for this game
		if has_saved_game(game_id):
			DirAccess.remove_absolute(legacy_path)
			continue
		var config := ConfigFile.new()
		if config.load(legacy_path) != OK:
			continue
		# Old format: all keys under a "game" section
		if not config.has_section("game"):
			continue
		var data := {}
		for key in config.get_section_keys("game"):
			data[key] = config.get_value("game", key)
		if not data.is_empty() and save_game(game_id, data):
			DirAccess.remove_absolute(legacy_path)
