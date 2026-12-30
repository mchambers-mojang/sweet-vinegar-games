extends GutTest

## Unit tests for ReplaySystem (recording section) — in-memory session lifecycle and crash recovery.

const ReplaySystemScript := preload("res://scripts/autoload/replay_system.gd")
const TEST_ROOT := "user://test_replay_recorder/"

var recorder: Node


func before_each() -> void:
	_remove_test_data()
	_open_recorder()


func _open_recorder() -> void:
	recorder = ReplaySystemScript.new()
	recorder.active_replay_path = TEST_ROOT + "active_replay.json"
	recorder.replays_dir = TEST_ROOT + "replays"
	recorder.index_path = TEST_ROOT + "replays_index.json"
	recorder.legacy_replays_path = TEST_ROOT + "replays.json"
	add_child_autofree(recorder)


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


func test_quitting_a_parked_board_after_relaunch_keeps_the_current_game_recording() -> void:
	var first: String = recorder.start_session("blockudoku", 42, {})
	recorder.record_input(0.5, "piece_placed", {"grid_x": 4})
	var current: String = recorder.start_session("harbor", 7, {})
	recorder.record_input(1.5, "harbor_mark", {"index": 2})
	recorder.flush_active_replay()
	recorder.free()
	_open_recorder()
	recorder.record_input(2.25, "harbor_mark", {"index": 3})
	var saved := {"replay_id": first, "score": 26, "elapsed_time": 2.0}
	recorder.abandon_saved_session(saved)
	recorder.abandon_saved_session(saved)
	assert_true(recorder.is_recording(current))
	assert_eq(recorder.get_recent_replays().size(), 1)
	assert_false(recorder.resume_session("blockudoku", saved))
	var replay: Dictionary = recorder.get_replay_by_id(first)
	assert_eq(replay.footer.outcome, "abandoned")
	assert_eq(int(replay.footer.final_score), 26)
	assert_eq(replay.frames.size(), 1)
	var result: Dictionary = recorder.finish_session("win", 2, 2.25)
	assert_eq(result.id, current)
	assert_eq(result.frames.map(func(f): return int(f.seq)), [0, 1])
	assert_eq(result.frames.map(func(f): return int(f.tick)), [1500, 2250])


func test_finishing_another_game_and_relaunching_preserves_the_original_seed_and_moves() -> void:
	const SEED := 9223372036854775799
	var id: String = recorder.start_session("shikaku", SEED, {"width": 5})
	recorder.record_input(1.125, "rectangle_placed", {"x": 1})
	recorder.flush_active_replay()
	var writes: int = recorder._active_save_count
	recorder.start_session("harbor", 42, {})
	assert_eq(recorder._active_save_count, writes + 1, "Only the new header needs writing")
	recorder.save_replay(recorder.finish_session("win", 5, 3.0))
	recorder.free()
	_open_recorder()
	assert_false(recorder.has_active_session())
	assert_false(recorder.resume_session("harbor", {"replay_id": id}))
	assert_true(recorder.resume_session("shikaku", {"replay_id": id}))
	recorder.record_input(2.0, "rectangle_removed", {"index": 0})
	var completed: Dictionary = recorder.finish_session("win", 1, 2.0)
	assert_eq(int(completed.header.seed), SEED)
	assert_eq(completed.frames.map(func(f): return f.input_event.type), ["rectangle_placed", "rectangle_removed"])
	recorder.save_replay(completed)
	assert_false(recorder.resume_session("shikaku", {"replay_id": id}))
	assert_eq(int(recorder.get_replay_by_id(id).header.seed), SEED)
	assert_eq(int(recorder.import_replay_code(recorder.export_replay_code(id)).header.seed), SEED)


func test_legacy_active_snapshot_continues_its_sequence_and_clock_after_a_switch() -> void:
	const SEED := 9007199254740993
	var path: String = recorder.active_replay_path
	recorder.free()
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({
		"id": "old-id", "header": {"game_mode": "sudoku", "seed": SEED, "initial_state": {"difficulty": 1}},
		"frames": [{"seq": 12, "tick": 3400, "input_event": {"type": "number_input", "payload": {}}}],
		"footer": {},
	}))
	file.close()
	_open_recorder()
	assert_true(recorder.is_recording("old-id"))
	recorder.start_session("harbor", 5, {})
	assert_true(recorder.resume_session("sudoku", {"replay_id": "old-id", "random_seed": SEED, "generation_difficulty": 2}))
	GameEvents.move_made.emit("harbor", {"elapsed_time": 4.0, "event_type": "harbor_mark"})
	recorder.record_input(3.0, "number_input", {})
	var replay: Dictionary = recorder.finish_session("win", 2, 4.0)
	assert_eq(int(replay.header.seed), SEED)
	assert_eq(PuzzleCode.from_replay(replay).text(), "SUDOKU-2C-9007199254740993")
	assert_eq(replay.frames.map(func(f): return int(f.seq)), [12, 13])
	assert_eq(replay.frames.map(func(f): return int(f.tick)), [3400, 3400])


func test_blocked_parking_cannot_overwrite_the_outgoing_recording() -> void:
	var first: String = recorder.start_session("crosslights", 42, {})
	recorder.record_input(1.0, "puzzle_edit", {"index": 7})
	var obstacle: String = recorder._paused_path(first)
	assert_eq(DirAccess.make_dir_absolute(obstacle), OK)
	var second: String = recorder.start_session("harbor", 10, {})
	recorder.record_input(0.5, "harbor_mark", {"index": 12})
	recorder.flush_active_replay()
	assert_eq(DirAccess.remove_absolute(obstacle), OK)
	recorder.free()
	_open_recorder()
	assert_true(recorder.resume_session("crosslights", {"replay_id": first}))
	assert_eq(recorder._active_replay.frames.map(func(f): return int(f.input_event.payload.index)), [7])
	assert_true(recorder.resume_session("harbor", {"replay_id": second}))
	assert_eq(recorder._active_replay.frames.map(func(f): return int(f.input_event.payload.index)), [12])


func test_malformed_snapshot_falls_back_to_the_saved_board() -> void:
	var id: String = recorder.start_session("crosslights", 42, {})
	recorder.start_session("harbor", 7, {})
	var file := FileAccess.open(recorder._snapshot_path(id), FileAccess.WRITE)
	file.store_string(JSON.stringify({"id": id, "header": {"game_mode": "crosslights"}, "frames": [null]}))
	file.close()
	assert_false(recorder.resume_session("crosslights", {"replay_id": id}))
	assert_eq(recorder._active_replay.header.game_mode, "harbor")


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
