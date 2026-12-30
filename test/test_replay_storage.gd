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


func test_library_features_latest_bookmark_once_and_keeps_other_rows_newest_first() -> void:
	var library := (load(Scenes.REPLAYS) as PackedScene).instantiate()
	add_child_autofree(library)
	library._build_ui(storage.get_recent_replays())
	assert_true(library.get_node("%Empty").visible)
	assert_true(library.get_node("%ImportButton").is_visible_in_tree())
	for game in ["sudoku", "aquarium", "shikaku", "akari"]:
		var replay := _make_replay(game, game)
		replay.header.initial_state = {"size": 7} if game == "aquarium" else {}
		if game != "akari":
			replay.frames = [{"tick": 1000}]
		storage.save_replay(replay)
	library._build_ui(storage.get_recent_replays())
	assert_false(library.get_node("%Empty").visible)
	assert_eq(library.get_node("%FeatureTitle").text, "Akari")
	assert_true(library.get_node("%WatchButton").disabled)
	storage.bookmark_replay("sudoku")
	storage.bookmark_replay("aquarium")
	library._build_ui(storage.get_recent_replays())
	assert_eq(library.get_node("%FeatureTitle").text, "Aquarium")
	assert_eq(library.get_node("%FeatureDetails").text, "Classic · 7×7")
	assert_false(library.get_node("%WatchButton").disabled)
	var bookmarks := library.get_node("%Bookmarks").find_children("*", "Button", true, false)
	var recent: Array[Node] = library._recent.find_children("*", "Button", true, false)
	assert_eq(bookmarks.size(), 2, "One other bookmark with play and options")
	assert_true(bookmarks[0].accessibility_name.begins_with("Play Sudoku"))
	assert_eq(recent.size(), 4, "Two recent replays, not the featured bookmark")
	assert_true(recent[0].accessibility_name.begins_with("Play Akari"))
	assert_true(recent[0].disabled)
	assert_false(recent[1].disabled)
	assert_true(recent[2].accessibility_name.begins_with("Play Shikaku"))


func test_library_and_imported_viewer_offer_the_same_starting_code_without_requiring_play_from_here() -> void:
	const SEED := 9223372036854775799
	const CODE := "PIPES-4W-9223372036854775799"
	var replay := _make_replay("torus", "pipes")
	replay.header.seed = SEED
	replay.header.initial_state = PipesLogic.new(PipesGenerator.generate(4, SEED, Callable(), PipesPuzzle.RULE_TORUS)).board_state()
	replay.frames = [{"tick": 500, "input_event": {"type": "lock_toggled", "payload": {"index": 0, "locked": 1}}}]
	storage.save_replay(replay)
	storage._load_index()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 568)
	viewport.gui_embed_subwindows = true
	add_child_autofree(viewport)
	var library := (load(Scenes.REPLAYS) as PackedScene).instantiate()
	viewport.add_child(library)
	library._show_options(storage.get_recent_replays()[0])
	await wait_process_frames(3)
	var dialog := library.find_children("*", "AcceptDialog", true, false).front() as GameDialog
	assert_true(dialog.find_children("*", "Button", true, false).any(
			func(button: Button) -> bool: return button.text == "Share replay code"))
	assert_string_contains(dialog.find_child("CopyPuzzleCode", true, false).text, CODE)
	assert_true(viewport.get_visible_rect().encloses(Rect2(dialog.position, dialog.size)))
	dialog.custom_action.emit(&"cancel")
	await wait_process_frames(2)
	library._show_options(_make_replay("blocks", "blockudoku"))
	dialog = library.find_children("*", "AcceptDialog", true, false).front() as GameDialog
	assert_null(dialog.find_child("CopyPuzzleCode", true, false))
	assert_true(dialog.find_children("*", "Button", true, false).any(
			func(button: Button) -> bool: return button.text == "Share replay code"))
	dialog.custom_action.emit(&"cancel")

	var shared: String = storage.export_replay_code("torus")
	var viewer := (load(Scenes.REPLAY_VIEWER) as PackedScene).instantiate()
	viewport.add_child(viewer)
	viewer._load_replay(storage.import_replay_code(shared))
	viewer.setup_actions({}, shared)
	assert_false(viewer.bookmark_button.visible)
	assert_false(viewer.practice_button.visible)
	assert_true(viewer.get_node("%ShareButton").visible)
	viewer.play_button.pressed.emit()
	viewer.get_node("%TopBar/PuzzleCodeButton").pressed.emit()
	assert_false(viewer._playing)
	assert_string_contains(viewer.find_child("CopyPuzzleCode", true, false).text, CODE)
	assert_eq(viewer._imported_code, shared)


func test_replay_options_follow_the_selected_recording_and_keep_delete_separate() -> void:
	var library := (load(Scenes.REPLAYS) as PackedScene).instantiate()
	add_child_autofree(library)
	storage.save_replay(_make_replay("empty", "akari"))
	var saved := _make_replay("saved", "sudoku")
	saved.frames = [{"tick": 1000}]
	storage.save_replay(saved)
	storage.bookmark_replay("saved")
	library._build_ui(storage.get_recent_replays())
	library.get_node("%FeatureMore").pressed.emit()
	await wait_process_frames(2)
	var dialog := library.find_children("*", "AcceptDialog", true, false).front() as GameDialog
	assert_not_null(dialog)
	if not dialog:
		return
	assert_eq(dialog.title, "Sudoku")
	assert_false(dialog.get_ok_button().disabled)
	assert_true(dialog.find_children("*", "Button", true, false).any(
			func(button: Button) -> bool: return button.text == "Remove bookmark"))
	library.get_viewport().push_input(GutInputFactory.mouse_left_button_down(Vector2(2, 2)), true)
	library.get_viewport().push_input(GutInputFactory.mouse_left_button_up(Vector2(2, 2)), true)
	await wait_process_frames(2)
	assert_false(is_instance_valid(dialog))

	var more := library._recent.find_children("*", "Button", true, false).back() as Button
	more.pressed.emit()
	await wait_process_frames(2)
	dialog = library.find_children("*", "AcceptDialog", true, false).front() as GameDialog
	assert_eq(dialog.title, "Akari")
	assert_true(dialog.get_ok_button().disabled)
	for button: Button in dialog.find_children("*", "Button", true, false):
		if button.text == "Delete replay":
			button.pressed.emit()
			break
	await wait_process_frames(2)
	assert_false(is_instance_valid(dialog))
	var confirm := library.find_children("*", "ConfirmationDialog", true, false).front() as ConfirmationDialog
	assert_true(confirm.dialog_text.contains("Akari"))
	confirm.canceled.emit()


func test_library_drag_over_cover_and_play_row_scrolls_without_opening_a_recording() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var library := (load(Scenes.REPLAYS) as PackedScene).instantiate()
	viewport.add_child(library)
	for i in 10:
		var replay := _make_replay(str(i), "aquarium")
		replay.frames = [{"tick": 1000}]
		storage.save_replay(replay)
	library._build_ui(storage.get_recent_replays())
	await wait_process_frames(4)
	var scroll := library.get_node("%Scroll") as ScrollContainer
	var row := library._recent.find_children("*", "Button", true, false)[0] as Button
	watch_signals(row)
	for target: Control in [library.get_node("%Artwork"), row]:
		var before := scroll.scroll_vertical
		var motion := GutInputFactory.mouse_motion(target.get_global_rect().get_center())
		viewport.push_input(motion, true)
		viewport.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion = GutInputFactory.mouse_relative_motion(Vector2(0, -32), motion)
		viewport.push_input(motion, true)
		await wait_process_frames(2)
		viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
		assert_gt(scroll.scroll_vertical, before)
		assert_signal_not_emitted(row, "pressed")


func test_domino_weave_replay_describes_the_tray_not_a_square_grid() -> void:
	var replay := _make_replay("tray", "domino_weave")
	replay.header.initial_state = {"size": 7, "height": 3}
	assert_eq(ReplayUI.details(replay), "7 tiles")
	replay.header.initial_state = {}
	replay.footer.final_state = {"size": 12}
	assert_eq(ReplayUI.details(replay), "12 tiles")


func test_crown_replay_distinguishes_double_from_legacy_classic() -> void:
	var replay := _make_replay("crowns", "crown_grid")
	replay.header.initial_state = {"tier": 2, "size": 8}
	assert_eq(ReplayUI.details(replay), "Hard · 8×8")
	replay.header.initial_state = {"tier": 0, "size": 8, "rule_set": CrownGridLogic.RULE_DOUBLE}
	assert_eq(ReplayUI.details(replay), "Double Crown · Easy · 8×8")


func test_replay_details_preserve_recorded_combined_sudoku_rules_and_score() -> void:
	var sudoku := _make_replay("combo", "sudoku")
	sudoku.header.initial_state = {"rule_set": SudokuVariants.THERMO | SudokuVariants.KROPKI, "difficulty": 1}
	assert_eq(ReplayUI.details(sudoku), "Thermo + Kropki · Medium")
	var block := _make_replay("score", "blockudoku")
	block.footer = {"final_score": 1240, "duration": 517.2, "outcome": "game_over"}
	assert_true(ReplayUI.summary(block).ends_with("1,240 pts · 08:37"))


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


func test_import_does_not_turn_an_overflowing_seed_into_another_puzzle() -> void:
	var replay := _make_replay("overflow", "pipes")
	replay.header.seed = "9223372036854775808"
	replay.header.initial_state = {"size": 4}
	var imported: Dictionary = storage.import_replay_code(Marshalls.utf8_to_base64(JSON.stringify({"replay": replay})))
	assert_eq(imported.id, "overflow")
	assert_null(PuzzleCode.from_replay(imported))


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


func test_removing_bookmark_restores_rolling_retention_in_recording_order() -> void:
	storage.save_replay(_make_replay("older", "sudoku"))
	storage.bookmark_replay("older")
	for i in storage.MAX_AUTO_REPLAYS:
		storage.save_replay(_make_replay("r%d" % i, "shikaku"))
	storage.bookmark_replay("r1")
	assert_false(storage.unbookmark_would_delete("r1"))
	assert_true(storage.bookmark_replay("r1", false))
	storage._load_index()
	assert_false(storage.get_recent_replays()[1]["bookmarked"])
	assert_true(storage.unbookmark_would_delete("older"))
	assert_true(storage.bookmark_replay("older", false))
	storage._load_index()
	assert_eq(storage.get_recent_replays(100).size(), storage.MAX_AUTO_REPLAYS)
	assert_false(FileAccess.file_exists(storage.replays_dir.path_join("older.json")))
	assert_false(storage.bookmark_replay("older", true))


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
