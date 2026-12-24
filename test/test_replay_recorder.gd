extends GutTest

## Unit tests for ReplaySystem (recording section) — in-memory session lifecycle and crash recovery.

const ReplaySystemScript := preload("res://scripts/autoload/replay_system.gd")
const TEST_ROOT := "user://test_replay_recorder/"

var recorder: Node


func before_each() -> void:
	_remove_test_data()
	recorder = Node.new()
	recorder.set_script(ReplaySystemScript)
	recorder.active_replay_path = TEST_ROOT + "active_replay.json"
	recorder.replays_dir = TEST_ROOT + "replays"
	recorder.index_path = TEST_ROOT + "replays_index.json"
	recorder.legacy_replays_path = TEST_ROOT + "replays.json"
	add_child_autofree(recorder)
	# Reset internal state after _ready
	recorder._active_replay = {}
	recorder._id_rng = RandomNumberGenerator.new()
	recorder._active_sequence = 0
	recorder._save_timer = 0.0
	recorder._unflushed_moves = 0
	recorder._active_save_count = 0
	recorder._set_dirty(false)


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


func test_start_session_creates_active() -> void:
	recorder.start_session("blockudoku", 42, {"board": "empty"}, {"timer": false})
	assert_true(recorder.has_active_session())
	assert_eq(recorder._active_replay["header"]["game_mode"], "blockudoku")
	assert_eq(recorder._active_replay["header"]["seed"], 42)


func test_record_input_appends_frame() -> void:
	recorder.start_session("shikaku", 1, {})
	recorder.record_input(1.0, "rectangle_placed", {"x": 0, "y": 0, "w": 2, "h": 2})
	recorder.record_input(2.0, "rectangle_placed", {"x": 2, "y": 0, "w": 2, "h": 2})
	var frames: Array = recorder._active_replay["frames"]
	assert_eq(frames.size(), 2)
	assert_eq(frames[0]["input_event"]["type"], "rectangle_placed")


func test_finish_session_returns_replay() -> void:
	recorder.start_session("sudoku", 99, {"puzzle": "hard"})
	recorder.record_input(5.0, "number_input", {"index": 3, "value": 7})
	var replay: Dictionary = recorder.finish_session("win", 100, 5.0, {"filled": 81})
	assert_false(replay.is_empty())
	assert_eq(replay["header"]["game_mode"], "sudoku")
	assert_eq(replay["footer"]["outcome"], "win")
	assert_eq(replay["footer"]["final_score"], 100)
	var frames: Array = replay["frames"]
	assert_eq(frames.size(), 1)


func test_finish_clears_active_session() -> void:
	recorder.start_session("blockudoku", 1, {})
	assert_true(recorder.has_active_session())
	recorder.finish_session("game_over", 0, 10.0)
	assert_false(recorder.has_active_session())


func test_quitting_only_finishes_the_matching_recording() -> void:
	var id: String = recorder.start_session("aquarium", 42, {})
	recorder.abandon_saved_session({"replay_id": "another-save"})
	assert_true(recorder.has_active_session())
	recorder.abandon_saved_session({"replay_id": id, "elapsed_time": 12.5})
	assert_false(recorder.has_active_session())
	var replay: Dictionary = recorder.get_replay_by_id(id)
	assert_eq(replay.footer.outcome, "abandoned")
	assert_eq(replay.footer.duration, 12.5)


func test_crash_payload_includes_active_frames() -> void:
	recorder.start_session("shikaku", 7, {})
	recorder.record_input(1.0, "rectangle_placed", {"x": 0, "y": 0, "w": 1, "h": 1})
	recorder.record_input(2.0, "rectangle_placed", {"x": 1, "y": 0, "w": 1, "h": 1})
	var payload: Dictionary = recorder.get_crash_recovery_payload()
	assert_false(payload.is_empty())
	var active: Dictionary = payload["active_replay"]
	assert_false(active.is_empty())
	var frames: Array = active["frames"]
	assert_eq(frames.size(), 2)


func _read_active_replay_from_disk() -> Dictionary:
	if not FileAccess.file_exists(recorder.active_replay_path):
		return {}
	var file := FileAccess.open(recorder.active_replay_path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	return parsed if parsed is Dictionary else {}


func test_process_is_dirty_gated_across_session_lifecycle() -> void:
	assert_false(recorder.is_processing(), "ReplaySystem should not run _process when clean")

	recorder.start_session("sudoku", 11, {})
	assert_false(recorder.is_processing(), "start_session flushes header immediately and stays clean")

	recorder.record_input(0.5, "number_input", {"index": 0, "value": 4})
	assert_true(recorder._dirty)
	assert_true(recorder.is_processing(), "record_input should enable _process while dirty")

	recorder.flush_active_replay()
	assert_false(recorder._dirty)
	assert_false(recorder.is_processing(), "flush_active_replay should disable _process once flushed")

	recorder.record_input(1.0, "number_input", {"index": 1, "value": 5})
	assert_true(recorder.is_processing())

	recorder.finish_session("win", 10, 1.0)
	assert_false(recorder._dirty)
	assert_false(recorder.is_processing(), "finish_session should disable _process")


func test_debounced_flush_waits_for_longer_save_interval() -> void:
	assert_gte(ReplaySystemScript.SAVE_INTERVAL, 10.0)
	recorder.start_session("shikaku", 5, {})
	assert_eq(recorder._active_save_count, 1)

	recorder.record_input(1.0, "rectangle_placed", {"x": 0, "y": 0, "w": 2, "h": 2})
	recorder._process(2.0)
	recorder._process(5.0)
	assert_eq(recorder._active_save_count, 1, "Should not rewrite active_replay.json before SAVE_INTERVAL")
	assert_eq((_read_active_replay_from_disk().get("frames", []) as Array).size(), 0)
	assert_true(recorder._dirty)
	assert_true(recorder.is_processing())

	recorder._process(ReplaySystemScript.SAVE_INTERVAL)
	assert_eq(recorder._active_save_count, 2, "Should flush once SAVE_INTERVAL elapses")
	assert_eq((_read_active_replay_from_disk().get("frames", []) as Array).size(), 1)
	assert_false(recorder._dirty)
	assert_false(recorder.is_processing())


func test_batched_moves_flush_once_at_threshold() -> void:
	recorder.start_session("blockudoku", 3, {})
	assert_eq(recorder._active_save_count, 1)

	var batch_size: int = ReplaySystemScript.MAX_UNFLUSHED_MOVES
	for i in range(batch_size - 1):
		recorder.record_input(float(i) * 0.1, "piece_placed", {"step": i})
	assert_eq(recorder._active_save_count, 1, "Moves below MAX_UNFLUSHED_MOVES should stay buffered")
	assert_true(recorder._dirty)
	assert_true(recorder.is_processing())

	recorder.record_input(float(batch_size) * 0.1, "piece_placed", {"step": batch_size - 1})
	assert_eq(recorder._active_save_count, 2, "Reaching MAX_UNFLUSHED_MOVES should flush once")
	assert_eq((_read_active_replay_from_disk().get("frames", []) as Array).size(), batch_size)
	assert_false(recorder._dirty)
	assert_false(recorder.is_processing())


func test_clean_flush_skips_redundant_disk_write() -> void:
	recorder.start_session("akari", 19, {})
	assert_eq(recorder._active_save_count, 1)
	recorder.flush_active_replay()
	assert_eq(recorder._active_save_count, 1, "Clean active replay already on disk should not be rewritten")


func test_lifecycle_notifications_flush_dirty_active_replay() -> void:
	var notifications := [
		Node.NOTIFICATION_APPLICATION_PAUSED,
		Node.NOTIFICATION_APPLICATION_FOCUS_OUT,
		Node.NOTIFICATION_WM_CLOSE_REQUEST,
	]
	recorder.start_session("sudoku", 23, {})
	var expected_writes := 1
	for i in notifications.size():
		var what: int = notifications[i]
		# Clean notification must not trigger a redundant write.
		recorder.notification(what)
		assert_eq(recorder._active_save_count, expected_writes)

		# Dirty notification must flush immediately and stop _process.
		recorder.record_input(float(i + 1), "number_input", {"index": i, "value": i + 1})
		assert_true(recorder._dirty)
		assert_true(recorder.is_processing())
		recorder.notification(what)
		expected_writes += 1
		assert_eq(recorder._active_save_count, expected_writes)
		assert_eq((_read_active_replay_from_disk().get("frames", []) as Array).size(), i + 1)
		assert_false(recorder._dirty)
		assert_false(recorder.is_processing())
