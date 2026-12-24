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
	recorder._dirty = false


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
