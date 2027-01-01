extends Node

## Unified replay autoload — merges session recording lifecycle and file I/O
## into a single module. Path properties are configurable for isolated unit tests.


# ============================================================
# Recorder (session lifecycle)
# ============================================================

const ACTIVE_REPLAY_PATH := "user://active_replay.json"
const SAVE_INTERVAL := 15.0
const MAX_UNFLUSHED_MOVES := 20
const SECONDS_TO_MS := 1000.0
const MAX_JSON_INT := (1 << 53) - 1

var active_replay_path: String = ACTIVE_REPLAY_PATH
# The disk slot can still belong to a paused game if a rename failed.
var _primary_id := ""
var _active_replay: Dictionary = {}
var _id_rng := RandomNumberGenerator.new()
var _active_sequence: int = 0
var _save_timer: float = 0.0
var _unflushed_moves: int = 0
var _dirty: bool = false
var _active_save_count: int = 0


func _init() -> void:
	_id_rng.randomize()


func _ready() -> void:
	set_process(false)
	_id_rng.randomize()
	_activate(_read_snapshot(active_replay_path))
	_primary_id = _active_replay.get("id", "")
	_ensure_replays_dir()
	_migrate_legacy_replays()
	_load_index()
	if is_instance_valid(CrashCollector):
		CrashCollector.register_replay_hook(get_crash_recovery_payload)
	if is_instance_valid(GameEvents) and not GameEvents.move_made.is_connected(_on_game_events_move_made):
		GameEvents.move_made.connect(_on_game_events_move_made)


func _exit_tree() -> void:
	if is_instance_valid(CrashCollector):
		CrashCollector.unregister_replay_hook(get_crash_recovery_payload)
	if is_instance_valid(GameEvents) and GameEvents.move_made.is_connected(_on_game_events_move_made):
		GameEvents.move_made.disconnect(_on_game_events_move_made)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, \
		NOTIFICATION_APPLICATION_FOCUS_OUT, \
		NOTIFICATION_WM_CLOSE_REQUEST:
			if _dirty and not _active_replay.is_empty():
				flush_active_replay()


func _process(delta: float) -> void:
	if not _dirty:
		set_process(false)
		return
	_save_timer += delta
	if _save_timer >= SAVE_INTERVAL:
		_flush_dirty_active_replay()


func start_session(game_mode: String, session_seed: int, initial_state: Dictionary, settings_snapshot: Dictionary = {}) -> String:
	_park_active_replay(game_mode)
	_activate({
		"id": "%d_%d_%d" % [Time.get_unix_time_from_system(), Time.get_ticks_usec(), _id_rng.randi()],
		"header": {
			"game_mode": game_mode,
			"version": _get_game_version(),
			"seed": session_seed,
			"settings_snapshot": settings_snapshot,
			"timestamp": Time.get_unix_time_from_system(),
			"initial_state": initial_state,
		},
		"frames": [],
		"footer": {},
	})
	if _primary_id.is_empty():
		_primary_id = _active_replay.id
	_flush_dirty_active_replay()
	return _active_replay.id


func resume_session(game_mode: String, data: Dictionary) -> bool:
	var replay := _saved_recording(data, game_mode)
	if replay.is_empty():
		return false
	var current := is_recording(replay.id)
	var count := _saved_frame_count(replay, data)
	if count > replay.frames.size():
		push_warning("ReplaySystem: incomplete recording, starting from the saved board")
		return false
	if not current:
		_park_active_replay(game_mode)
		if _primary_id.is_empty():
			var err := DirAccess.rename_absolute(_paused_path(replay.id), active_replay_path)
			if err == OK:
				_primary_id = replay.id
			else:
				push_warning("ReplaySystem: continuing in the paused file (%s)" % error_string(err))
	# A recovered save can be older than the last successful replay flush.
	var trimmed: bool = count < replay.frames.size()
	if trimmed:
		replay.frames.resize(count)
	if not current or trimmed:
		_activate(replay)
		_set_dirty(trimmed)
	return true


func active_frame_count() -> int:
	return _active_replay.get("frames", []).size()


func has_active_session() -> bool:
	return not _active_replay.is_empty()


func is_recording(replay_id: String) -> bool:
	return not replay_id.is_empty() and _active_replay.get("id") == replay_id


## Quitting an inactive save must not swap out or flush the foreground game.
func abandon_saved_session(data: Dictionary) -> void:
	var replay := _saved_recording(data)
	if replay.is_empty():
		return
	var score := int(data.get("score", 0))
	var duration := float(data.get("elapsed_time", 0.0))
	var completed := _completed_replay(replay, "abandoned", score, duration, {})
	var count := _saved_frame_count(replay, data)
	if count < completed.frames.size():
		completed.frames.resize(count)
	if save_replay(completed).is_empty():
		return
	if is_recording(replay.id):
		_activate({})
	_remove_snapshot(replay.id)


func flush_active_replay() -> void:
	if _active_replay.is_empty():
		_save_timer = 0.0
		_unflushed_moves = 0
		_set_dirty(false)
		return
	if not _dirty and FileAccess.file_exists(_snapshot_path(_active_replay.id)):
		_save_timer = 0.0
		_unflushed_moves = 0
		set_process(false)
		return
	_flush_dirty_active_replay()


func record_input(elapsed_time: float, event_type: String, payload: Dictionary) -> void:
	if _active_replay.is_empty():
		return
	var frames: Array = _active_replay.get("frames", [])
	var previous_tick := 0 if frames.is_empty() else int(frames.back().get("tick", 0))
	frames.append({
		"tick": maxi(previous_tick, roundi(maxf(0.0, elapsed_time) * SECONDS_TO_MS)),
		"seq": _active_sequence,
		"input_event": {
			"type": event_type,
			"payload": payload,
		},
	})
	_active_sequence += 1
	_active_replay["frames"] = frames
	_unflushed_moves += 1
	if _unflushed_moves >= MAX_UNFLUSHED_MOVES:
		_flush_dirty_active_replay()
	else:
		_set_dirty(true)


## Finalizes the active session and returns the completed replay Dictionary.
## The caller is responsible for persisting it via save_replay().
## Returns an empty Dictionary if there is no active session.
func finish_session(outcome: String, final_score: int, duration: float, final_state: Dictionary = {}) -> Dictionary:
	if _active_replay.is_empty():
		return {}
	var completed := _completed_replay(_active_replay, outcome, final_score, duration, final_state)
	_activate({})
	_remove_snapshot(completed.id)
	return completed


func _completed_replay(replay: Dictionary, outcome: String, score: int, duration: float, final_state: Dictionary) -> Dictionary:
	var completed := replay.duplicate(true)
	completed["footer"] = {
		"final_score": score,
		"duration": duration,
		"outcome": outcome,
		"final_state": final_state,
	}
	return completed


func get_crash_recovery_payload() -> Dictionary:
	var payload := _recorder_crash_payload()
	payload.merge(_storage_crash_payload(), true)
	return payload


# --- Recorder private helpers ---

func _saved_frame_count(replay: Dictionary, data: Dictionary) -> int:
	var count: Variant = data.get("replay_frame_count")
	return count if count is int and count >= 0 else replay.frames.size()


func _recorder_crash_payload() -> Dictionary:
	return {
		"active_replay": _active_replay,
	}


func _set_dirty(dirty: bool) -> void:
	_dirty = dirty
	set_process(_dirty)


func _flush_dirty_active_replay() -> void:
	_save_timer = 0.0
	_unflushed_moves = 0
	if _active_replay.is_empty():
		_set_dirty(false)
		return
	var path := _snapshot_path(_active_replay.id)
	_ensure_parent_dir(path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file or not file.store_string(JSON.stringify(_for_json(_active_replay))):
		_set_dirty(true)
		push_warning("ReplaySystem: could not write recording, will retry: %s" % path)
		return
	_set_dirty(false)
	_active_save_count += 1


func _activate(replay: Dictionary) -> void:
	_active_replay = replay
	var frames: Array = replay.get("frames", [])
	_active_sequence = frames.size()
	if not frames.is_empty():
		_active_sequence = maxi(_active_sequence, int(frames.back().get("seq", -1)) + 1)
	_save_timer = 0.0
	_unflushed_moves = 0
	_set_dirty(false)


func _snapshot_path(replay_id: String) -> String:
	if replay_id == _primary_id:
		return active_replay_path
	return _paused_path(replay_id)


func _paused_path(replay_id: String) -> String:
	return active_replay_path.get_basename() + "." + replay_id + ".json"


## One save per game. Move its existing snapshot rather than copying all paused
## frame histories into every autosave.
func _park_active_replay(next_game: String) -> void:
	if _active_replay.is_empty():
		return
	if _active_replay.header.game_mode == next_game:
		if is_recording(_primary_id):
			_primary_id = ""
		return
	flush_active_replay()
	if not is_recording(_primary_id):
		return
	var err := DirAccess.rename_absolute(active_replay_path, _paused_path(_primary_id))
	if err == OK:
		_primary_id = ""
	else:
		push_warning("ReplaySystem: keeping outgoing recording in place (%s)" % error_string(err))


func _saved_recording(data: Dictionary, game_mode := "") -> Dictionary:
	var replay_id := str(data.get("replay_id", ""))
	if not replay_id.is_valid_filename():
		return {}
	var replay := _active_replay if is_recording(replay_id) else _read_snapshot(_snapshot_path(replay_id))
	if replay.get("id") != replay_id or (not game_mode.is_empty() and replay.header.game_mode != game_mode):
		return {}
	# Older JSON snapshots rounded large numeric seeds, but ConfigFile kept the exact integer.
	var saved_seed: Variant = data.get("random_seed")
	var recorded_seed: Variant = replay.header.get("seed")
	if saved_seed is int and recorded_seed is float and float(saved_seed) == recorded_seed:
		replay.header.seed = saved_seed
	# In-progress recordings from older builds may have these only in the save.
	var initial: Variant = replay.header.get("initial_state")
	if initial is Dictionary:
		for key in ["generation_difficulty", "fallback_seed", "is_killer", "killer_cages"]:
			if data.has(key) and not initial.has(key):
				var value: Variant = data[key]
				initial[key] = value.duplicate(true) if value is Array or value is Dictionary else value
	return replay


func _read_snapshot(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("ReplaySystem: could not open %s (error %d)" % [path, FileAccess.get_open_error()])
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary or not parsed.get("id") is String or not parsed.id.is_valid_filename() \
			or not parsed.get("header") is Dictionary or not parsed.header.get("game_mode") is String \
			or not parsed.get("frames") is Array or not parsed.frames.all(_valid_saved_frame) \
			or not parsed.get("footer", {}) is Dictionary or not parsed.get("footer", {}).is_empty():
		push_warning("ReplaySystem: ignoring invalid recording: %s" % path)
		return {}
	return _restore_seed(parsed)


func _valid_saved_frame(frame: Variant) -> bool:
	return frame is Dictionary and frame.get("input_event") is Dictionary \
			and typeof(frame.get("tick")) in [TYPE_INT, TYPE_FLOAT] \
			and typeof(frame.get("seq", 0)) in [TYPE_INT, TYPE_FLOAT]


## JSON.parse_string reads numbers as doubles. Encode only out-of-range seeds
## as decimal strings, without copying the frame list or changing live state.
func _for_json(replay: Dictionary) -> Dictionary:
	var value: Variant = replay.get("header", {}).get("seed")
	if not value is int or (value >= -MAX_JSON_INT and value <= MAX_JSON_INT):
		return replay
	var encoded := replay.duplicate()
	encoded.header = replay.header.duplicate()
	encoded.header.seed = str(value)
	return encoded


func _restore_seed(replay: Dictionary) -> Dictionary:
	var header: Variant = replay.get("header")
	if header is Dictionary and header.get("seed") is String and header.seed.is_valid_int():
		var value := int(header.seed)
		if str(value) == header.seed:
			header.seed = value
	return replay


func _remove_snapshot(replay_id: String) -> void:
	var path := _snapshot_path(replay_id)
	if _primary_id == replay_id:
		_primary_id = ""
	if FileAccess.file_exists(path):
		var err := DirAccess.remove_absolute(path)
		if err != OK:
			push_error("ReplaySystem: could not remove %s (error %d)" % [path, err])


func _ensure_parent_dir(file_path: String) -> void:
	var dir_path := file_path.get_base_dir()
	if not dir_path.is_empty() and dir_path != "user://" and not DirAccess.dir_exists_absolute(dir_path):
		DirAccess.make_dir_recursive_absolute(dir_path)


func _get_game_version() -> String:
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	if not version.is_empty():
		return version
	var features = ProjectSettings.get_setting("application/config/features", PackedStringArray())
	return ",".join(features)


# --- GameEvents subscriptions ---

func _on_game_events_move_made(game_id: String, move_data: Dictionary) -> void:
	if _active_replay.is_empty() or _active_replay.header.game_mode != game_id:
		return
	var elapsed: float = move_data.get("elapsed_time", 0.0)
	var event_type: String = move_data.get("event_type", "move")
	var payload: Dictionary = move_data.duplicate()
	payload.erase("elapsed_time")
	payload.erase("event_type")
	record_input(elapsed, event_type, payload)


# ============================================================
# Storage (file I/O)
# ============================================================

const REPLAYS_DIR := "user://replays"
const REPLAYS_INDEX_PATH := "user://replays_index.json"
const LEGACY_REPLAYS_PATH := "user://replays.json"
const FORMAT_VERSION := 1
const MAX_AUTO_REPLAYS := 20
const MinesweeperCode := preload("res://scripts/minesweeper/minesweeper_replay_code.gd")

var replays_dir: String = REPLAYS_DIR
var index_path: String = REPLAYS_INDEX_PATH
var legacy_replays_path: String = LEGACY_REPLAYS_PATH

# Only metadata (header + footer + id + bookmarked) — no frames in memory
var _replay_index: Array[Dictionary] = []
var _pending_playback: Dictionary = {}


func _storage_crash_payload() -> Dictionary:
	var latest: Dictionary = {}
	if not _replay_index.is_empty():
		latest = _load_replay_file(str(_replay_index[-1].get("id", "")))
	return {
		"latest_completed_replay": latest,
		"replay_code": export_latest_replay_code(),
	}


func set_pending_playback(replay: Dictionary) -> void:
	_pending_playback = replay


func get_pending_playback() -> Dictionary:
	var replay := _pending_playback
	_pending_playback = {}
	return replay


## Persists a completed replay dict and returns the replay_id.
## Also updates the index and enforces the rolling buffer limit.
func save_replay(replay: Dictionary) -> String:
	if replay.is_empty():
		return ""
	var replay_id := str(replay.get("id", ""))
	if replay_id.is_empty():
		return ""
	if not _save_replay_file(replay_id, replay):
		return ""
	var meta := _extract_metadata(replay)
	_replay_index.append(meta)
	_enforce_rolling_buffer()
	_save_index()
	return replay_id


func delete_replay(replay_id: String) -> bool:
	for i in range(_replay_index.size() - 1, -1, -1):
		if str(_replay_index[i].get("id", "")) == replay_id:
			_replay_index.remove_at(i)
			_delete_replay_file(replay_id)
			_save_index()
			return true
	return false


## Give the player a chance to cancel before unpinning an older recording.
func unbookmark_would_delete(replay_id: String) -> bool:
	var newer := 0
	for i in range(_replay_index.size() - 1, -1, -1):
		var entry := _replay_index[i]
		if entry.get("id") == replay_id:
			return newer >= MAX_AUTO_REPLAYS
		if not entry.get("bookmarked", false):
			newer += 1
	return false


func bookmark_replay(replay_id: String, bookmarked: bool = true) -> bool:
	for entry in _replay_index:
		if str(entry.get("id", "")) == replay_id:
			entry["bookmarked"] = bookmarked
			if not bookmarked:
				_enforce_rolling_buffer()
			_save_index()
			return true
	return false


func bookmark_latest_replay() -> bool:
	if _replay_index.is_empty():
		return false
	_replay_index[-1]["bookmarked"] = true
	_save_index()
	return true


func get_recent_replays(limit: int = MAX_AUTO_REPLAYS) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var start := maxi(0, _replay_index.size() - limit)
	for i in range(start, _replay_index.size()):
		result.append(_replay_index[i])
	return result


## The local library includes older bookmarks but never a clipboard import.
func get_local_metadata() -> Array[Dictionary]:
	return _replay_index.duplicate()


func get_replay_by_id(replay_id: String) -> Dictionary:
	return _load_replay_file(replay_id)


func export_replay_code(replay_id: String) -> String:
	var replay := get_replay_by_id(replay_id)
	if replay.is_empty():
		return ""
	return share_code(replay)


func share_code(replay: Dictionary, original := "") -> String:
	if original.begins_with(MinesweeperCode.PREFIX):
		return original
	var encoded := _for_json(replay)
	if replay.get("header", {}).get("game_mode") == "minesweeper":
		var compact := MinesweeperCode.encode(encoded)
		if not compact.is_empty() and (original.is_empty() or compact.length() < original.length()):
			return compact
	if not original.is_empty():
		return original
	var blob := {
		"format_version": FORMAT_VERSION,
		"replay": encoded,
	}
	var json_str := JSON.stringify(blob)
	var compressed := json_str.to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
	return "SVG1_" + Marshalls.raw_to_base64(compressed)


func export_latest_replay_code() -> String:
	if _replay_index.is_empty():
		return ""
	return export_replay_code(str(_replay_index[-1].get("id", "")))


func import_replay_code(code: String) -> Dictionary:
	if code.is_empty():
		return {}
	if code.begins_with(MinesweeperCode.PREFIX):
		return _restore_seed(MinesweeperCode.decode(code))
	var decoded: String = ""
	if code.begins_with("SVG1_"):
		# Compressed format (v1)
		var raw := Marshalls.base64_to_raw(code.substr(5))
		if raw.is_empty():
			return {}
		var decompressed := raw.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
		if decompressed.is_empty():
			return {}
		decoded = decompressed.get_string_from_utf8()
	else:
		# Legacy uncompressed base64
		decoded = Marshalls.base64_to_utf8(code)
	if decoded.is_empty():
		return {}
	var parsed = JSON.parse_string(decoded)
	if not parsed is Dictionary or not parsed.get("replay") is Dictionary:
		return {}
	return _restore_seed(parsed.replay)


# --- Storage private helpers ---

func _extract_metadata(replay: Dictionary) -> Dictionary:
	var header: Dictionary = replay.get("header", {})
	var footer: Dictionary = replay.get("footer", {})
	return {
		"id": replay.get("id", ""),
		"bookmarked": replay.get("bookmarked", false),
		"frame_count": replay.get("frames", []).size(),
		"header": header,
		"footer": footer,
	}


func _replay_file_path(replay_id: String) -> String:
	return replays_dir.path_join(replay_id + ".json")


func _save_replay_file(replay_id: String, replay: Dictionary) -> bool:
	_ensure_replays_dir()
	var path := _replay_file_path(replay_id)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file and file.store_string(JSON.stringify(_for_json(replay))):
		return true
	push_error("ReplaySystem: Failed to save replay file: %s" % path)
	return false


func _load_replay_file(replay_id: String) -> Dictionary:
	var path := _replay_file_path(replay_id)
	if not FileAccess.file_exists(path):
		push_warning("ReplaySystem: Replay file not found: %s" % path)
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("ReplaySystem: Failed to open replay file: %s (error: %d)" % [path, FileAccess.get_open_error()])
		return {}
	var text := file.get_as_text()
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		return _restore_seed(parsed)
	push_error("ReplaySystem: Failed to parse replay JSON: %s (length: %d)" % [path, text.length()])
	return {}


func _delete_replay_file(replay_id: String) -> void:
	var path := _replay_file_path(replay_id)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _save_index() -> void:
	_ensure_parent_dir(index_path)
	var file := FileAccess.open(index_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(_replay_index.map(_for_json)))


func _load_index() -> void:
	_replay_index.clear()
	if not FileAccess.file_exists(index_path):
		return
	var file := FileAccess.open(index_path, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed is Array:
		for entry in parsed:
			if entry is Dictionary:
				_replay_index.append(_restore_seed(entry))


func _enforce_rolling_buffer() -> void:
	var non_bookmarked_seen := 0
	for i in range(_replay_index.size() - 1, -1, -1):
		if _replay_index[i].get("bookmarked", false):
			continue
		non_bookmarked_seen += 1
		if non_bookmarked_seen > MAX_AUTO_REPLAYS:
			var old_id := str(_replay_index[i].get("id", ""))
			_delete_replay_file(old_id)
			_replay_index.remove_at(i)


func _ensure_replays_dir() -> void:
	if not DirAccess.dir_exists_absolute(replays_dir):
		DirAccess.make_dir_recursive_absolute(replays_dir)


func _migrate_legacy_replays() -> void:
	if not FileAccess.file_exists(legacy_replays_path):
		return
	if FileAccess.file_exists(index_path):
		DirAccess.remove_absolute(legacy_replays_path)
		return
	var file := FileAccess.open(legacy_replays_path, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if not (parsed is Array):
		DirAccess.remove_absolute(legacy_replays_path)
		return
	for replay in parsed:
		if not (replay is Dictionary):
			continue
		var replay_id := str(replay.get("id", ""))
		if replay_id.is_empty():
			continue
		_save_replay_file(replay_id, replay)
		_replay_index.append(_extract_metadata(replay))
	_save_index()
	DirAccess.remove_absolute(legacy_replays_path)
