extends GutTest

## Unit tests for LeaderboardManager — the platform autoload that auto-submits
## scores to the server on GameEvents.leaderboard_score_ready.
##
## Tests verify:
##   - Submission is skipped when profile is incomplete.
##   - Handler is called without errors when profile is complete.

const LeaderboardScreenScript := preload("res://scripts/ui/leaderboard_screen.gd")
const BlockudokuScreenScript := preload("res://scripts/blockudoku/blockudoku_game_screen.gd")


class MockStats:
	var high_score: int

	func _init(initial_high_score: int) -> void:
		high_score = initial_high_score

	func get_counter(_game_id: String, _counter_name: String) -> int:
		return high_score

	func set_counter(_game_id: String, _counter_name: String, value: int) -> void:
		high_score = value


class TestManager extends "res://scripts/autoload/leaderboard_manager.gd":
	var submissions: Array[Dictionary] = []

	func _submit(score: Dictionary) -> void:
		submissions.append(score)


# ============================================================
# Setup / teardown
# ============================================================

var manager: Node

# Saved PlayerIdentity state, restored after each test.
var _saved_setup_complete: bool
var _saved_display_name: String
var _saved_device_id: String
var _saved_data_enabled: bool


func before_each() -> void:
	_saved_setup_complete = PlayerIdentity.is_setup_complete
	_saved_display_name = PlayerIdentity.display_name
	_saved_device_id = PlayerIdentity.device_id
	_saved_data_enabled = PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = true

	manager = TestManager.new()
	add_child_autofree(manager)
	manager._pending = [] as Array[HTTPRequest]


func after_each() -> void:
	PlayerIdentity.is_setup_complete = _saved_setup_complete
	PlayerIdentity.display_name = _saved_display_name
	PlayerIdentity.device_id = _saved_device_id
	PlayerIdentity.leaderboard_data_enabled = _saved_data_enabled


# ============================================================
# Profile-gating tests (directly call the handler method)
# ============================================================

func test_no_submit_when_setup_incomplete() -> void:
	PlayerIdentity.is_setup_complete = false
	PlayerIdentity.display_name = "TestPlayer"
	PlayerIdentity.device_id = "00000000-0000-0000-0000-000000000001"

	manager._on_leaderboard_score_ready("sudoku", "easy", 120.0, "SUDOKU-0C-1")
	assert_eq(manager.submissions.size(), 0)


func test_no_submit_when_display_name_empty() -> void:
	PlayerIdentity.is_setup_complete = true
	PlayerIdentity.display_name = ""
	PlayerIdentity.device_id = "00000000-0000-0000-0000-000000000001"

	manager._on_leaderboard_score_ready("shikaku", "10", 60.0, "SHIKAKU-10C-42")
	assert_eq(manager.submissions.size(), 0)


func test_no_submit_when_device_id_empty() -> void:
	PlayerIdentity.is_setup_complete = true
	PlayerIdentity.display_name = "TestPlayer"
	PlayerIdentity.device_id = ""

	manager._on_leaderboard_score_ready("blockudoku", "standard", 1500.0, "")
	assert_eq(manager.submissions.size(), 0)


func test_submission_includes_only_the_starting_code_when_available() -> void:
	PlayerIdentity.is_setup_complete = true
	PlayerIdentity.display_name = "TestPlayer"
	PlayerIdentity.device_id = "00000000-0000-0000-0000-000000000001"
	PlayerIdentity.leaderboard_data_enabled = true

	manager._on_leaderboard_score_ready("sudoku", "medium", 200.0, "SUDOKU-1C-0")
	manager._on_leaderboard_score_ready("blockudoku", "standard", 1500.0, "")
	assert_eq(manager.submissions, [{
		"device_id": PlayerIdentity.device_id,
		"game": "sudoku",
		"mode": "medium",
		"value": 200.0,
		"puzzle_code": "SUDOKU-1C-0",
	}, {
		"device_id": PlayerIdentity.device_id,
		"game": "blockudoku",
		"mode": "standard",
		"value": 1500.0,
	}])


func test_no_submit_when_data_disabled() -> void:
	PlayerIdentity.is_setup_complete = true
	PlayerIdentity.display_name = "TestPlayer"
	PlayerIdentity.device_id = "00000000-0000-0000-0000-000000000001"
	PlayerIdentity.leaderboard_data_enabled = false

	manager._on_leaderboard_score_ready("sudoku", "easy", 120.0, "SUDOKU-0C-1")
	# Kill switch must prevent any network request
	assert_eq(manager.submissions.size(), 0)


# ============================================================
# Cleanup helper
# ============================================================

func test_cleanup_removes_from_pending() -> void:
	var http := HTTPRequest.new()
	manager.add_child(http)
	manager._pending.append(http)

	manager._cleanup(http)
	assert_eq(manager._pending.size(), 0)


func test_blockudoku_leaderboard_score_restores_local_personal_best() -> void:
	var stats := MockStats.new(0)
	var screen := LeaderboardScreenScript.new()
	screen.set("_stats", stats)
	screen.set("_game_id", "blockudoku")
	screen.set("_current_mode", "standard")

	screen.call("_sync_personal_best", 1200.0)

	assert_eq(stats.high_score, 1200)
	var game_screen: Node = BlockudokuScreenScript.new()
	game_screen._stats = stats
	game_screen.logic = BlockudokuLogic.new()
	game_screen.logic.score = 3
	game_screen._check_for_new_best()
	assert_false(game_screen._new_best_shown, "First placement must not beat the synchronized personal best")
	game_screen.free()
	screen.free()


func test_blockudoku_leaderboard_score_never_lowers_local_personal_best() -> void:
	var stats := MockStats.new(1500)
	var screen := LeaderboardScreenScript.new()
	screen.set("_stats", stats)
	screen.set("_game_id", "blockudoku")
	screen.set("_current_mode", "standard")

	screen.call("_sync_personal_best", 1200.0)

	assert_eq(stats.high_score, 1500)

	screen.free()


func test_phone_leaderboard_pins_own_rank_until_player_is_in_top_ten() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	viewport.gui_embed_subwindows = true
	add_child_autofree(viewport)
	var screen := load(Scenes.LEADERBOARD).instantiate() as LeaderboardScreen
	PlayerIdentity.device_id = "local"
	var top := []
	for i in range(1, 11):
		top.append({"rank": i, "device_id": str(i), "display_name": "A long player name ".repeat(3), "value": 60 + i})
	var now := Time.get_unix_time_from_system()
	top[0]["puzzle_code"] = "SUDOKU-2C-5"
	top[1]["puzzle_code"] = "PIPES-4C-42"
	top[2]["puzzle_code"] = "not a code"
	top[3]["puzzle_code"] = null
	screen._cache["sudoku:hard"] = {"time": now, "data": {"top": top, "player_rank": 42,
			"player_score": 125, "player_puzzle_code": "SUDOKU-2C-27"}}
	screen._cache["sudoku:easy"] = {"time": now, "data": {"top": [
		{"rank": 1, "device_id": "other", "display_name": "Sam", "value": 15},
		{"rank": 1, "device_id": "local", "display_name": "Alex", "value": 15}
	], "player_rank": 1, "player_score": 15}}
	screen.setup("sudoku", ["easy", "hard"], ["Easy", "Hard"], true, 1, Scenes.SUDOKU_MENU)
	viewport.add_child(screen)
	await wait_process_frames(5)
	assert_eq(screen._mode_dropdown.selected, 1)
	assert_eq(screen._entry_list.get_child_count(), 10)
	assert_has(_row_text(screen.columns), "BEST TIME")
	assert_false(screen.scroll.get_v_scroll_bar().visible, "The top ten and pinned rank fit at the design size")
	viewport.size = Vector2i(360, 580)
	await wait_process_frames(3)
	assert_true(screen._player_row.visible)
	var pinned := screen._player_row.get_global_rect()
	assert_true(viewport.get_visible_rect().encloses(pinned))
	assert_has(_row_text(screen._player_row), "#42")
	assert_has(_row_text(screen._player_row), "02:05")
	var buttons := screen._entry_list.find_children("PuzzleCodeButton", "Button", true, false)
	assert_eq(buttons.size(), 1)
	assert_string_contains(buttons[0].accessibility_name, "SUDOKU-2C-5")
	screen._player_row.find_child("PuzzleCodeButton", true, false).pressed.emit()
	var dialog := screen.find_children("*", "AcceptDialog", true, false)[0] as GameDialog
	assert_string_contains(dialog.find_child("CopyPuzzleCode", true, false).text, "SUDOKU-2C-27")
	dialog.confirmed.emit()
	await wait_process_frames(2)
	var first := screen._entry_list.get_child(0) as Control
	var motion := GutInputFactory.mouse_motion(first.get_global_rect().get_center())
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion = GutInputFactory.mouse_relative_motion(Vector2(0, -25), motion)
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	assert_gt(screen.scroll.scroll_vertical, 0, "Dragging inside the standings card scrolls the list")
	var last := screen._entry_list.get_child(-1) as Control
	screen.scroll.ensure_control_visible(last)
	await wait_process_frames(2)
	assert_true(screen.scroll.get_global_rect().encloses(last.get_global_rect()))
	assert_eq(screen._player_row.get_global_rect(), pinned)
	screen._mode_dropdown.item_selected.emit(0)
	await wait_process_frames(2)
	assert_false(screen._player_row.visible)
	assert_null(screen.find_child("PuzzleCodeButton", true, false))
	assert_eq(_row_text(screen._entry_list).count("#1"), 2, "Tied players share the same medal rank")
	assert_has(_row_text(screen._entry_list), "You · Alex")
	assert_has(_row_text(screen._entry_list), "00:15")
	assert_eq(screen.scroll.scroll_vertical, 0)


func test_score_leaderboard_replaces_results_with_empty_and_error_states() -> void:
	var screen := load(Scenes.LEADERBOARD).instantiate() as LeaderboardScreen
	add_child_autofree(screen)
	screen._cache["blockudoku:standard"] = {"time": Time.get_unix_time_from_system(), "data": {
		"top": [{"rank": 1, "display_name": "Alex", "value": 4000}]}}
	screen.setup("blockudoku", ["standard"], ["Standard"], false, 0, Scenes.BLOCKUDOKU_MENU)
	assert_false(screen._mode_dropdown.visible)
	assert_true(screen.get_node("%Heading").is_visible_in_tree())
	assert_has(_row_text(screen.columns), "HIGH SCORE")
	assert_has(_row_text(screen._entry_list), "4000")
	screen._show_data({"top": []})
	await wait_process_frames(2)
	assert_eq(screen._status_label.text, "No scores yet")
	assert_false(screen._entry_list.visible)
	assert_false(screen.get_node("%Heading").is_visible_in_tree())
	screen._on_request_completed(HTTPRequest.RESULT_TIMEOUT, 0, [], PackedByteArray())
	assert_eq(screen._status_label.text, "Leaderboard unavailable")
	assert_true(screen._status_label.is_visible_in_tree())
	assert_false(screen._player_row.visible)


func _row_text(list: Control) -> Array[String]:
	var text: Array[String] = []
	for label: Label in list.find_children("*", "Label", true, false):
		text.append(label.text)
	return text
