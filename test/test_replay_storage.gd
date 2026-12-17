extends GutTest

## Unit tests for ReplaySystem (storage section) — persistence, indexing, import/export, and pending playback.

const ReplaySystemScript := preload("res://scripts/autoload/replay_system.gd")
const TEST_ROOT := "user://test_replay_storage/"

var storage: Node


func before_each() -> void:
	_remove_test_data()
	storage = Node.new()
	storage.set_script(ReplaySystemScript)
	storage.active_replay_path = TEST_ROOT + "active_replay.json"
	storage.replays_dir = TEST_ROOT + "replays"
	storage.index_path = TEST_ROOT + "replays_index.json"
	storage.legacy_replays_path = TEST_ROOT + "replays.json"
	add_child_autofree(storage)
	storage._replay_index = [] as Array[Dictionary]
	storage._pending_playback = {}


func after_each() -> void:
	_remove_test_data()


func _remove_test_data() -> void:
	if not DirAccess.dir_exists_absolute(TEST_ROOT):
		return
	var dir := DirAccess.open(TEST_ROOT)
	for file in dir.get_files():
		DirAccess.remove_absolute(TEST_ROOT + file)
	for child_dir in dir.get_directories():
		var child_path := TEST_ROOT + child_dir + "/"
		var child := DirAccess.open(child_path)
		for file in child.get_files():
			DirAccess.remove_absolute(child_path + file)
		DirAccess.remove_absolute(child_path)
	DirAccess.remove_absolute(TEST_ROOT)


# --- Helpers ---

func _make_replay(id: String, game_mode: String, timestamp: int = 0) -> Dictionary:
	return {
		"id": id,
		"header": {
			"game_mode": game_mode,
			"seed": 1,
			"timestamp": timestamp,
			"initial_state": {},
			"settings_snapshot": {},
			"version": "1.0",
		},
		"frames": [],
		"footer": {
			"final_score": 10,
			"duration": 5.0,
			"outcome": "win",
			"final_state": {},
		},
	}


# --- Tests ---

func test_save_and_retrieve_replay() -> void:
	var replay := _make_replay("abc123", "shikaku")
	var saved_id: String = storage.save_replay(replay)
	assert_eq(saved_id, "abc123")
	var retrieved: Dictionary = storage.get_replay_by_id("abc123")
	assert_false(retrieved.is_empty())
	assert_eq(retrieved["id"], "abc123")
	assert_eq(retrieved["header"]["game_mode"], "shikaku")


func test_recent_replays_ordered() -> void:
	storage.save_replay(_make_replay("r1", "blockudoku", 100))
	storage.save_replay(_make_replay("r2", "shikaku", 200))
	storage.save_replay(_make_replay("r3", "sudoku", 300))
	var recent: Array[Dictionary] = storage.get_recent_replays(10)
	assert_eq(recent.size(), 3)
	# get_recent_replays returns oldest-to-newest (index order)
	assert_eq(recent[0]["id"], "r1")
	assert_eq(recent[1]["id"], "r2")
	assert_eq(recent[2]["id"], "r3")


func test_delete_removes_replay() -> void:
	storage.save_replay(_make_replay("del1", "sudoku"))
	assert_false(storage.get_replay_by_id("del1").is_empty())
	var ok: bool = storage.delete_replay("del1")
	assert_true(ok)
	assert_true(storage.get_replay_by_id("del1").is_empty())


func test_export_import_roundtrip() -> void:
	var replay := _make_replay("export1", "blockudoku")
	storage.save_replay(replay)
	var code: String = storage.export_replay_code("export1")
	assert_true(code.begins_with("SVG1_"))
	var imported: Dictionary = storage.import_replay_code(code)
	assert_false(imported.is_empty())
	assert_eq(imported["id"], "export1")
	assert_eq(imported["header"]["game_mode"], "blockudoku")


func test_rolling_buffer_limit() -> void:
	# Save MAX_AUTO_REPLAYS + 2 non-bookmarked replays; oldest two should be evicted
	var limit: int = storage.MAX_AUTO_REPLAYS
	for i in range(limit + 2):
		storage.save_replay(_make_replay("r%d" % i, "shikaku"))
	var remaining: Array[Dictionary] = storage.get_recent_replays(limit + 2)
	assert_eq(remaining.size(), limit)
	# r0 and r1 should have been evicted
	for entry in remaining:
		assert_ne(entry["id"], "r0")
		assert_ne(entry["id"], "r1")


func test_set_get_pending_playback() -> void:
	var replay := {"id": "pending1", "frames": []}
	storage.set_pending_playback(replay)
	var retrieved: Dictionary = storage.get_pending_playback()
	assert_eq(retrieved["id"], "pending1")


func test_get_pending_clears_after_read() -> void:
	storage.set_pending_playback({"id": "once"})
	storage.get_pending_playback()
	var second: Dictionary = storage.get_pending_playback()
	assert_true(second.is_empty())


func test_crash_recovery_payload_empty_when_no_replays() -> void:
	var payload: Dictionary = storage.get_crash_recovery_payload()
	assert_true(payload.has("latest_completed_replay"))
	assert_true(payload.has("replay_code"))
	assert_true(payload["latest_completed_replay"].is_empty())
	assert_true(payload["replay_code"].is_empty())


func test_crash_recovery_payload_has_latest() -> void:
	storage.save_replay(_make_replay("cr1", "shikaku"))
	storage.save_replay(_make_replay("cr2", "sudoku"))
	var payload: Dictionary = storage.get_crash_recovery_payload()
	var latest: Dictionary = payload["latest_completed_replay"]
	assert_eq(latest["id"], "cr2")
	var code: String = payload["replay_code"]
	assert_true(code.begins_with("SVG1_"))


func test_bookmarked_replay_survives_rolling_eviction() -> void:
	storage.save_replay(_make_replay("keep_me", "sudoku"))
	assert_true(storage.bookmark_replay("keep_me"))
	var limit: int = storage.MAX_AUTO_REPLAYS
	for i in range(limit + 3):
		storage.save_replay(_make_replay("auto_%d" % i, "shikaku"))
	assert_false(storage.get_replay_by_id("keep_me").is_empty())


func test_finish_and_save_end_to_end_without_tree() -> void:
	var standalone: Node = ReplaySystemScript.new()
	autofree(standalone)
	standalone.active_replay_path = TEST_ROOT + "standalone_active.json"
	standalone.replays_dir = TEST_ROOT + "standalone_replays"
	standalone.index_path = TEST_ROOT + "standalone_index.json"
	standalone.legacy_replays_path = TEST_ROOT + "standalone_legacy.json"

	var replay_id: String = standalone.start_session("sudoku", 7, {"grid": []})
	standalone.record_input(1.25, "number_input", {"index": 0, "value": 5})
	var completed: Dictionary = standalone.finish_session("win", 500, 12.5)
	var saved_id: String = standalone.save_replay(completed)

	assert_eq(saved_id, replay_id)
	assert_false(standalone.has_active_session())
	var loaded: Dictionary = standalone.get_replay_by_id(saved_id)
	assert_eq(loaded["id"], replay_id)
	assert_eq(loaded["frames"].size(), 1)
