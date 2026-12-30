extends GutTest

## Unit tests for GameScreen DI constructor and session ceremony.
##
## All tests use lightweight inner-class mocks; no scene tree or autoloads needed.
## GameScreen._init() accepts 9 optional dependency objects, so tests simply
## pass mock instances and call begin_session() / save_progress() / clear_save()
## directly on the node — _ready() is never required.

## Reference save data for failed-generation lifecycle integration tests.
## Used by test_lifecycle_transition_failed_generation_redirect to plant a
## resumable save that _try_auto_resume would load if not suppressed.
const FAILED_GENERATION_TEST_PLANTED_SAVE := {
	"difficulty": 0, "random_seed": 99, "elapsed_time": 10.0, "replay_id": "old-id"
}
const SudokuMenuConfig := preload("res://assets/menu/sudoku_menu.tres")


# ---------------------------------------------------------------------------
# Mock helpers (identical to the ones that previously lived in
# test_session_controller.gd, moved here now that the DI lives in GameScreen)
# ---------------------------------------------------------------------------

class MockRecorder:
	var started := false
	var last_game_mode := ""
	var last_seed := 0
	var inputs: Array = []
	var finished := false
	var last_outcome := ""
	var last_final_score := 0
	var last_elapsed := 0.0
	var last_final_state: Dictionary = {}
	var flushed := false

	func start_session(game_mode: String, seed: int, _initial: Dictionary, _settings: Dictionary = {}) -> String:
		started = true
		last_game_mode = game_mode
		last_seed = seed
		return "mock-replay-id"

	func resume_session(_game_mode: String, _data: Dictionary) -> bool:
		return started and not finished

	func active_frame_count() -> int:
		return inputs.size()

	func record_input(timestamp: float, event_type: String, payload: Dictionary = {}) -> void:
		inputs.append({"t": timestamp, "type": event_type, "payload": payload})

	func finish_session(outcome: String, count: int, elapsed: float, extra: Dictionary = {}) -> Dictionary:
		finished = true
		last_outcome = outcome
		last_final_score = count
		last_elapsed = elapsed
		last_final_state = extra.duplicate(true)
		return {"outcome": outcome, "final_score": count, "duration": elapsed, "final_state": extra, "mock": true}

	func flush_active_replay() -> void:
		flushed = true


class MockStorage:
	var saved: Array = []
	var bookmarked := false
	var bookmark_result := true

	func save_replay(completed: Dictionary) -> void:
		saved.append(completed)

	func bookmark_latest_replay() -> bool:
		bookmarked = true
		return bookmark_result


class MockCrash:
	var providers: Array = []
	var user_actions: Array = []

	func register_state_provider(provider: Callable) -> void:
		providers.append(provider)

	func unregister_state_provider(provider: Callable) -> void:
		providers.erase(provider)

	func register_user_action(action: String, metadata: Dictionary = {}) -> void:
		user_actions.append({"action": action, "meta": metadata})


class MockAnalytics:
	var events: Array = []

	func log_event(name: String, params: Dictionary = {}) -> void:
		events.append({"name": name, "params": params})


class MockAchievements:
	var calls: Array = []

	func track(event_key: String, value: int = 1, _on_result := Callable()) -> void:
		calls.append(["track", event_key, value])

	func check_stats(_on_result := Callable()) -> void:
		calls.append(["check_stats"])


class MockSaves:
	var data: Dictionary = {}
	var last_played := ""

	func save_game(game_id: String, state: Dictionary, mark_played := false) -> void:
		data[game_id] = state
		if mark_played:
			last_played = game_id

	func clear_save(game_id: String) -> void:
		data.erase(game_id)

	func has_saved_game(game_id: String) -> bool:
		return data.has(game_id)

	func load_game(game_id: String) -> Dictionary:
		return data.get(game_id, {})


class MockStats:
	var counters: Dictionary = {}
	var records: Array = []

	func record(game_id: String, entry: Dictionary) -> void:
		records.append({"game": game_id, "entry": entry})

	func increment_counter(game_id: String, key: String, amount: int = 1) -> void:
		var full_key := game_id + "." + key
		counters[full_key] = counters.get(full_key, 0) + amount

	func set_counter(game_id: String, key: String, value: int) -> void:
		counters[game_id + "." + key] = value

	func get_counter(game_id: String, key: String) -> int:
		return counters.get(game_id + "." + key, 0)


class MockSound:
	var calls: Array = []

	func play_cue(cue: StringName) -> void:
		calls.append("play_cue:%s" % cue)

	func play_place() -> void:
		calls.append("play_place")

	func play_win() -> void:
		calls.append("play_win")

	func play_pencil() -> void:
		calls.append("play_pencil")

	func play_erase() -> void:
		calls.append("play_erase")

	func play_error() -> void:
		calls.append("play_error")

	func play_select() -> void:
		calls.append("play_select")

	func play_unit_complete() -> void:
		calls.append("play_unit_complete")


class MockHaptic:
	var calls: Array = []

	func vibrate_light() -> void:
		calls.append("vibrate_light")

	func vibrate_medium() -> void:
		calls.append("vibrate_medium")

	func vibrate_heavy() -> void:
		calls.append("vibrate_heavy")

	func vibrate_error() -> void:
		calls.append("vibrate_error")

	func vibrate_success() -> void:
		calls.append("vibrate_success")

	func stop() -> void:
		calls.append("stop")


# ---------------------------------------------------------------------------
# Minimal concrete GameScreen subclass for testing
# ---------------------------------------------------------------------------

class TestScreen extends "res://scripts/game_screen.gd":
	var game_id := "test_game"
	var initialized := true
	var last_navigated_menu := ""

	func _get_game_id() -> String:
		return game_id

	func _serialize_state() -> Dictionary:
		return {"dummy": true}

	func _is_initialized() -> bool:
		return initialized

	func navigate_to_menu(menu_scene: String) -> void:
		last_navigated_menu = menu_scene


# ---------------------------------------------------------------------------
# Test fixtures
# ---------------------------------------------------------------------------

var recorder: MockRecorder
var storage: MockStorage
var crash: MockCrash
var analytics: MockAnalytics
var achievements: MockAchievements
var saves: MockSaves
var stats: MockStats
var sound: MockSound
var haptic: MockHaptic
var screen: TestScreen
var _had_sudoku_rules := false
var _was_sudoku_registered := false
var _original_sudoku_rules: Dictionary = {}
var _original_pause_on_switch: bool


func before_each() -> void:
	_original_pause_on_switch = PlatformSettings.pause_on_app_switch
	_had_sudoku_rules = GameRulesRegistry._rules.has(SudokuMenuConfig.game_id)
	_was_sudoku_registered = GameRulesRegistry._registered.has(SudokuMenuConfig.game_id)
	_original_sudoku_rules = GameRulesRegistry._rules.get(
			SudokuMenuConfig.game_id, {}).duplicate(true)
	GameRulesRegistry.register_rules(SudokuMenuConfig.game_id, SudokuMenuConfig.game_rules)
	recorder = MockRecorder.new()
	storage = MockStorage.new()
	crash = MockCrash.new()
	analytics = MockAnalytics.new()
	achievements = MockAchievements.new()
	saves = MockSaves.new()
	stats = MockStats.new()
	sound = MockSound.new()
	haptic = MockHaptic.new()
	screen = TestScreen.new(
		recorder, storage, crash, analytics, achievements, saves, stats, sound, haptic
	)


func after_each() -> void:
	PlatformSettings.pause_on_app_switch = _original_pause_on_switch
	screen.free()
	if _had_sudoku_rules:
		GameRulesRegistry._rules[SudokuMenuConfig.game_id] = _original_sudoku_rules
	else:
		GameRulesRegistry._rules.erase(SudokuMenuConfig.game_id)
	if _was_sudoku_registered:
		GameRulesRegistry._registered[SudokuMenuConfig.game_id] = true
	else:
		GameRulesRegistry._registered.erase(SudokuMenuConfig.game_id)


# ---------------------------------------------------------------------------
# DI wiring — verify _init() stores the injected mocks
# ---------------------------------------------------------------------------

func test_init_stores_recorder() -> void:
	assert_eq(screen._recorder, recorder)


func test_init_stores_storage() -> void:
	assert_eq(screen._storage, storage)


func test_init_stores_crash() -> void:
	assert_eq(screen._crash, crash)


func test_init_stores_analytics() -> void:
	assert_eq(screen._analytics, analytics)


func test_init_stores_achievements() -> void:
	assert_eq(screen._achievements, achievements)


func test_init_stores_saves() -> void:
	assert_eq(screen._saves, saves)


func test_init_stores_stats() -> void:
	assert_eq(screen._stats, stats)


func test_init_stores_sound() -> void:
	assert_eq(screen._sound, sound)


func test_init_stores_haptic() -> void:
	assert_eq(screen._haptic, haptic)


# ---------------------------------------------------------------------------
# begin_session() — new game
# ---------------------------------------------------------------------------

func test_begin_session_new_starts_replay() -> void:
	screen.begin_session()
	assert_true(recorder.started)
	assert_eq(recorder.last_game_mode, "test_game")


func test_begin_session_new_sets_replay_id() -> void:
	screen.begin_session()
	assert_eq(screen.replay_id, "mock-replay-id")


func test_begin_session_new_registers_crash_action() -> void:
	screen.begin_session()
	var actions: Array = crash.user_actions.map(func(e: Dictionary) -> String: return e["action"])
	assert_true(actions.has("test_game_start_new_game"))


func test_begin_session_new_increments_general_games_played() -> void:
	screen.begin_session()
	assert_eq(stats.counters.get("general.games_played", 0), 1)


func test_begin_session_new_tracks_achievement() -> void:
	screen.begin_session()
	var tracked: Array = achievements.calls.filter(
		func(c: Array) -> bool: return c[0] == "track"
	)
	assert_eq(tracked.size(), 1)
	assert_eq(tracked[0][1], "general.game_started.test_game")


func test_begin_session_new_checks_achievements() -> void:
	screen.begin_session()
	var checked: Array = achievements.calls.filter(
		func(c: Array) -> bool: return c[0] == "check_stats"
	)
	assert_eq(checked.size(), 1)


func test_begin_session_new_flushes_replay() -> void:
	screen.begin_session()
	assert_true(recorder.flushed)


func test_begin_session_new_saves_progress() -> void:
	screen.begin_session()
	assert_true(saves.data.has("test_game"))
	assert_eq(saves.last_played, "test_game")


func test_begin_session_new_uses_preset_seed() -> void:
	screen.begin_session({}, 77742)
	assert_eq(screen.random_seed, 77742,
			"begin_session({}, preset_seed) must preserve preset_seed in random_seed")
	assert_eq(recorder.last_seed, 77742,
			"begin_session({}, preset_seed) must pass preset_seed to _recorder.start_session()")


func test_begin_session_resume_ignores_preset_seed() -> void:
	var saved_data := {"random_seed": 12345, "elapsed_time": 12.0, "replay_id": "old-id"}
	screen.begin_session(saved_data, 99999)
	assert_eq(screen.random_seed, 12345,
			"resume must restore saved random_seed instead of preset_seed")
	assert_eq(recorder.last_seed, 12345)


func test_begin_session_stops_when_setup_does_not_initialize() -> void:
	screen.initialized = false

	screen.begin_session()

	assert_push_error("setup failed to initialize game state")
	assert_false(recorder.started)
	assert_false(saves.data.has("test_game"))
	assert_eq(saves.last_played, "")
	assert_eq(stats.counters.get("general.games_played", 0), 0)


# ---------------------------------------------------------------------------
# begin_session() — resume
# ---------------------------------------------------------------------------

func test_begin_session_resume_restores_seed() -> void:
	var saved_data := {"random_seed": 12345, "elapsed_time": 30.0, "replay_id": "old-id"}
	screen.begin_session(saved_data)
	assert_eq(screen.random_seed, 12345)
	assert_eq(saves.last_played, "test_game")


func test_begin_session_resume_restores_elapsed_time() -> void:
	var saved_data := {"random_seed": 1, "elapsed_time": 99.5, "replay_id": ""}
	screen.begin_session(saved_data)
	assert_eq(screen.elapsed_time, 99.5)


func test_begin_session_resume_registers_resume_crash_action() -> void:
	var saved_data := {"random_seed": 1, "elapsed_time": 0.0, "replay_id": ""}
	screen.begin_session(saved_data)
	var actions: Array = crash.user_actions.map(func(e: Dictionary) -> String: return e["action"])
	assert_true(actions.has("test_game_resume_game"))


func test_begin_session_resume_does_not_increment_games_played() -> void:
	var saved_data := {"random_seed": 1, "elapsed_time": 0.0, "replay_id": ""}
	screen.begin_session(saved_data)
	assert_eq(stats.counters.get("general.games_played", 0), 0)


func test_begin_session_resume_starts_new_replay_when_none_active() -> void:
	var saved_data := {"random_seed": 1, "elapsed_time": 0.0, "replay_id": "old"}
	screen.begin_session(saved_data)
	assert_true(recorder.started)


func test_begin_session_resume_skips_replay_when_already_active() -> void:
	recorder.started = true
	var saved_data := {"random_seed": 1, "elapsed_time": 5.0, "replay_id": "existing"}
	screen.begin_session(saved_data)
	# replay_id should be kept from saved_data, not replaced
	assert_eq(screen.replay_id, "existing")


# ---------------------------------------------------------------------------
# save_progress()
# ---------------------------------------------------------------------------

func test_save_progress_delegates_to_saves() -> void:
	screen.save_progress()
	assert_true(saves.data.has("test_game"))


func test_save_progress_uses_serialized_state() -> void:
	screen.save_progress()
	assert_eq(saves.data["test_game"], {"dummy": true})


# ---------------------------------------------------------------------------
# clear_save()
# ---------------------------------------------------------------------------

func test_clear_save_delegates_to_saves() -> void:
	saves.data["test_game"] = {"dummy": true}
	screen.clear_save()
	assert_false(saves.data.has("test_game"))


# ---------------------------------------------------------------------------
# complete_session() & show_completion_dialog()
# ---------------------------------------------------------------------------

func test_complete_session_emits_events_saves_replay_and_clears_save() -> void:
	saves.data["test_game"] = {"dummy": true}
	screen.elapsed_time = 42.5

	var ended_events: Array = []
	var lb_events: Array = []
	var on_ended := func(gid: String, outcome: String, duration: float) -> void:
		ended_events.append([gid, outcome, duration])
	var on_lb := func(gid: String, mode: String, val: float, code: String) -> void:
		lb_events.append([gid, mode, val, code])
	GameEvents.game_ended.connect(on_ended)
	GameEvents.leaderboard_score_ready.connect(on_lb)

	screen.complete_session("win", 120, {"tier": 2}, "hard", 42.5)

	GameEvents.game_ended.disconnect(on_ended)
	GameEvents.leaderboard_score_ready.disconnect(on_lb)

	assert_eq(ended_events, [["test_game", "win", 42.5]],
			"complete_session must emit GameEvents.game_ended")
	assert_eq(lb_events, [["test_game", "hard", 42.5, ""]],
			"complete_session must emit leaderboard_score_ready when mode is non-empty")
	assert_true(recorder.finished, "complete_session must finish the active replay")
	assert_eq(recorder.last_outcome, "win")
	assert_eq(recorder.last_final_score, 120)
	assert_eq(recorder.last_elapsed, 42.5)
	assert_eq(recorder.last_final_state, {"tier": 2})
	assert_eq(storage.saved.size(), 1, "complete_session must persist the finished replay")
	assert_eq(storage.saved[0].get("outcome"), "win")
	assert_false(saves.data.has("test_game"), "complete_session must clear in-progress save")


func test_complete_session_omits_leaderboard_when_mode_empty() -> void:
	saves.data["test_game"] = {"dummy": true}
	screen.elapsed_time = 15.0

	var ended_events: Array = []
	var lb_events: Array = []
	var on_ended := func(gid: String, outcome: String, duration: float) -> void:
		ended_events.append([gid, outcome, duration])
	var on_lb := func(gid: String, mode: String, val: float, code: String) -> void:
		lb_events.append([gid, mode, val, code])
	GameEvents.game_ended.connect(on_ended)
	GameEvents.leaderboard_score_ready.connect(on_lb)

	screen.complete_session("game_over", 0, {"reason": "none"})

	GameEvents.game_ended.disconnect(on_ended)
	GameEvents.leaderboard_score_ready.disconnect(on_lb)

	assert_eq(ended_events, [["test_game", "game_over", 15.0]])
	assert_true(lb_events.is_empty(),
			"complete_session must not emit leaderboard_score_ready when mode is empty")
	assert_eq(storage.saved.size(), 1)
	assert_false(saves.data.has("test_game"))


func test_show_completion_dialog_play_again_invokes_callback_and_frees() -> void:
	var host := TestScreen.new(
		recorder, storage, crash, analytics, achievements, saves, stats, sound, haptic
	)
	host._suppress_auto_resume = true
	add_child_autofree(host)
	var played_again := {"called": false}

	var dialog := host.show_completion_dialog(
		"Victory!", "Solved in 00:12.00", Scenes.SUDOKU_MENU,
		func() -> void: played_again["called"] = true,
		"Rematch"
	)

	assert_not_null(dialog)
	assert_eq(dialog.title, "Victory!")
	assert_eq(dialog.dialog_text, "Solved in 00:12.00")
	assert_eq(dialog.ok_button_text, "Rematch")
	assert_eq(dialog.get_parent(), host)

	dialog.confirmed.emit()
	assert_true(played_again["called"], "confirmed must invoke on_play_again")
	assert_true(dialog.is_queued_for_deletion(), "confirmed must queue_free the dialog")


func test_show_completion_dialog_menu_navigates_and_frees() -> void:
	var host := TestScreen.new(
		recorder, storage, crash, analytics, achievements, saves, stats, sound, haptic
	)
	host._suppress_auto_resume = true
	add_child_autofree(host)

	var dialog := host.show_completion_dialog(
		"Done", "Great job!", Scenes.SHIKAKU_MENU, func() -> void: pass
	)

	for button: Button in dialog.find_children("*", "Button", true, false):
		if button.text == "Menu":
			button.pressed.emit()
	assert_eq(host.last_navigated_menu, Scenes.SHIKAKU_MENU,
			"menu action must call navigate_to_menu with menu_scene")
	assert_true(dialog.is_queued_for_deletion(), "menu action must queue_free the dialog")


func test_show_completion_dialog_bookmark_action_updates_text() -> void:
	var host := TestScreen.new(
		recorder, storage, crash, analytics, achievements, saves, stats, sound, haptic
	)
	host._suppress_auto_resume = true
	add_child_autofree(host)

	storage.bookmark_result = true
	var ok_dialog := host.show_completion_dialog(
		"Done", "Body", Scenes.CROWN_GRID_MENU, func() -> void: pass
	)
	for button: Button in ok_dialog.find_children("*", "Button", true, false):
		if button.text == "Save Replay":
			button.pressed.emit()
	assert_true(storage.bookmarked, "bookmark action must call _storage.bookmark_latest_replay()")
	assert_true(ok_dialog.dialog_text.contains("✓ Replay bookmarked!"),
			"successful bookmark must append confirmation text")
	var feedback_visible := false
	for label: Label in ok_dialog.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text.contains("Replay bookmarked!"):
			feedback_visible = true
	assert_true(feedback_visible, "The visible result, not just the native dialog text, must update")
	ok_dialog.hide()
	ok_dialog.free()

	storage.bookmarked = false
	storage.bookmark_result = false
	var fail_dialog := host.show_completion_dialog(
		"Done", "Body", Scenes.CROWN_GRID_MENU, func() -> void: pass
	)
	fail_dialog.custom_action.emit(&"bookmark")
	assert_true(storage.bookmarked)
	assert_true(fail_dialog.dialog_text.contains("✗ No replay to bookmark"),
			"failed bookmark must append failure text")
	fail_dialog.hide()
	fail_dialog.free()


func test_all_game_screen_scripts_compile() -> void:
	for entry in GameRegistry.ENTRIES:
		var path := "res://carom/scripts/carom_arena.gd" if entry.id == "carom" \
				else "res://scripts/%s/%s_game_screen.gd" % [entry.id, entry.id]
		var script := load(path) as GDScript
		assert_not_null(script, "%s should load" % path)
		if script:
			assert_true(script.can_instantiate(), "%s should compile" % path)


func test_eclipse_grid_rejection_placement_and_undo_have_distinct_feedback() -> void:
	var eclipse = load(Scenes.ECLIPSE_GRID_GAME).instantiate()
	eclipse._recorder = recorder
	eclipse._storage = storage
	eclipse._crash = crash
	eclipse._analytics = analytics
	eclipse._achievements = achievements
	eclipse._saves = saves
	eclipse._stats = stats
	eclipse._sound = sound
	eclipse._haptic = haptic
	eclipse._suppress_auto_resume = true
	add_child_autofree(eclipse)
	eclipse._save_adapter = null
	var model := EclipseGridLogic.new()
	model.init_new_game(4, 42)
	model.assistance_mode = EclipseGridLogic.ASSIST_STRICT
	eclipse.resume_game(model.serialize())
	var editable := -1
	for i in model.givens.size():
		if model.givens[i] == EclipseGridLogic.EMPTY and model.solution[i] == EclipseGridLogic.MINUS:
			editable = i
			break
	assert_gte(editable, 0)
	if editable < 0:
		return
	eclipse._on_cell_tapped(editable)
	assert_eq(sound.calls, ["play_error"])
	assert_eq(eclipse.logic.cells[editable], EclipseGridLogic.EMPTY)
	eclipse._on_cell_tapped(editable)
	assert_eq(sound.calls.back(), "play_place")
	assert_eq(eclipse.logic.cells[editable], EclipseGridLogic.MINUS)
	eclipse._on_undo()
	assert_eq(sound.calls.back(), "play_erase")
	assert_eq(eclipse.logic.cells[editable], EclipseGridLogic.EMPTY)


func test_killer_resume_restores_progress_and_pencil_marks_to_board() -> void:
	var puzzle: Array[int] = []
	puzzle.resize(81)
	puzzle.fill(0)
	puzzle[7] = 8
	var solution: Array[int] = []
	solution.resize(81)
	solution.fill(1)
	var current_grid: Array[int] = puzzle.duplicate()
	current_grid[2] = 3
	current_grid[80] = 9
	var saved_data := {
		"puzzle": puzzle,
		"solution": solution,
		"current_grid": current_grid,
		"pencil_marks": {"4": [2, 6]},
		"cell_colors": {},
		"difficulty": 2,
		"strikes": 1,
		"is_failed": false,
		"hints_used": 1,
		"is_killer": true,
		"killer_cages": [{"cells": [0, 1, 2], "sum": 10}],
		"elapsed_time": 923.0,
		"random_seed": 0,
		"generation_difficulty": 1,
		"replay_id": "existing",
		"rule_set": 3,
	}
	var sudoku = load(Scenes.SUDOKU_GAME).instantiate()
	sudoku._recorder = MockRecorder.new()
	sudoku._storage = MockStorage.new()
	sudoku._crash = MockCrash.new()
	sudoku._analytics = MockAnalytics.new()
	sudoku._achievements = MockAchievements.new()
	sudoku._saves = MockSaves.new()
	sudoku._stats = MockStats.new()
	sudoku._sound = MockSound.new()
	sudoku._haptic = MockHaptic.new()
	sudoku._suppress_auto_resume = true
	add_child_autofree(sudoku)
	sudoku._save_adapter = null

	sudoku.resume_game(saved_data)

	var header := {"game_mode": "sudoku", "seed": sudoku.random_seed, "initial_state": sudoku._get_initial_state()}
	assert_eq(PuzzleCode.from_replay({"header": header}).text(), "SUDOKU-1V3-0")
	assert_eq(sudoku.puzzle_code().text(), "SUDOKU-1V3-0")
	assert_eq(sudoku.logic.current_grid, current_grid,
			"resume must preserve the saved Killer grid")
	assert_eq(sudoku.board.cells[2].value, 3,
			"resume must render player-entered values")
	assert_eq(sudoku.board.cells[80].value, 9,
			"resume must finish rendering the entire board")
	assert_eq(sudoku.board.cells[4].pencil_marks, [2, 6],
			"resume must render saved pencil marks")


func test_evil_sudoku_win_submits_leaderboard_score() -> void:
	var sudoku := TestSudokuFailScreen.new(
		MockRecorder.new(), MockStorage.new(), MockCrash.new(), MockAnalytics.new(),
		MockAchievements.new(), MockSaves.new(), MockStats.new(), MockSound.new(), MockHaptic.new()
	)
	sudoku.logic = SudokuLogic.new(false, true)
	sudoku.difficulty = SudokuSolver.Difficulty.EVIL
	sudoku.rule_set = sudoku.RULE_SET_STANDARD
	sudoku.elapsed_time = 600.0
	var submissions: Array = []
	var capture := func(game_id: String, mode: String, value: float, code: String) -> void:
		submissions.append([game_id, mode, value, code])
	GameEvents.leaderboard_score_ready.connect(capture)

	sudoku._log_game_over_analytics(true)

	GameEvents.leaderboard_score_ready.disconnect(capture)
	assert_eq(submissions, [["sudoku", "evil", 600.0, ""]],
			"winning Evil Sudoku must submit to the Evil leaderboard")
	sudoku.free()


func test_anti_king_launch_generates_and_renders_puzzle() -> void:
	var sudoku = load(Scenes.SUDOKU_GAME).instantiate()
	sudoku._recorder = MockRecorder.new()
	sudoku._storage = MockStorage.new()
	sudoku._crash = MockCrash.new()
	sudoku._analytics = MockAnalytics.new()
	sudoku._achievements = MockAchievements.new()
	sudoku._saves = MockSaves.new()
	sudoku._stats = MockStats.new()
	sudoku._sound = MockSound.new()
	sudoku._haptic = MockHaptic.new()
	sudoku._suppress_auto_resume = true
	add_child_autofree(sudoku)
	sudoku._save_adapter = null
	var params := LaunchParams.new()
	params.option_value = SudokuSolver.Difficulty.MEDIUM
	params.rule_set = sudoku.RULE_SET_ANTI_KING

	sudoku.launch(params)

	assert_eq(sudoku.rule_set, sudoku.RULE_SET_ANTI_KING)
	assert_true(sudoku._is_initialized(), "Anti-King launch must initialize game logic")
	assert_eq(sudoku.board.get_current_grid(), sudoku.logic.puzzle,
			"Anti-King launch must render the generated puzzle")
	assert_true(sudoku.logic.puzzle.count(0) < 81,
			"Anti-King puzzle must contain visible givens")


# ---------------------------------------------------------------------------
# Generation-failure redirect: suppress auto-resume and ceremony
# ---------------------------------------------------------------------------

## Unsatisfiable constraint — every value at index 0 is illegal, so no
## valid 9x9 grid can be produced.  Used to force init_new_game() failure.
class BlockAllAtIndexConstraint extends SudokuConstraint:
	func is_valid(grid: Array[int], index: int, value: int) -> bool:
		return index != 0

	func get_id() -> String:
		return "block_all_0"


## SudokuGameScreen subclass that captures the abort-navigation call
## without touching SceneTransition / scene tree.
class TestSudokuFailScreen extends "res://scripts/sudoku/sudoku_game_screen.gd":
	var abort_called := false

	func _abort_generation_failure() -> void:
		abort_called = true


func test_suppress_auto_resume_flag_prevents_try_auto_resume() -> void:
	# Base-class guarantee: _suppress_auto_resume blocks _try_auto_resume.
	saves.data["test_game"] = {"dummy": true}
	screen._suppress_auto_resume = true
	screen.initialized = false

	screen._try_auto_resume()

	assert_false(screen._is_initialized(),
			"_try_auto_resume must not initialize the screen when _suppress_auto_resume is true")
	assert_true(saves.data.has("test_game") and saves.data["test_game"] == {"dummy": true},
			"_try_auto_resume must leave saved data untouched when suppressed")


func test_failed_generation_suppresses_auto_resume_and_no_ceremony() -> void:
	# Integration regression: launching through the real SudokuGameScreen /
	# SudokuLogic setup path with an unsatisfiable constraint must:
	#   • set _suppress_auto_resume so saved data cannot be auto-resumed, and
	#   • NOT run any session ceremony (no replay, stats, or save writes).
	# Saved game data is planted to prove _try_auto_resume won't pick it up.

	var mock_recorder := MockRecorder.new()
	var mock_saves := MockSaves.new()
	var mock_stats := MockStats.new()
	# Plant a saved game; _try_auto_resume would normally resume this.
	mock_saves.data["sudoku"] = {
		"difficulty": 0, "random_seed": 1, "elapsed_time": 5.0, "replay_id": "old"
	}

	var s := TestSudokuFailScreen.new(
		mock_recorder, MockStorage.new(), MockCrash.new(), MockAnalytics.new(),
		MockAchievements.new(), mock_saves, mock_stats, MockSound.new(), MockHaptic.new()
	)
	s.constraints = [BlockAllAtIndexConstraint.new()]

	# Trigger the real new-game path: begin_session → _setup_game → init_new_game fails.
	s.start_new_game(0)

	# begin_session() calls push_error after _setup_game() returns with _is_initialized() false.
	assert_push_error("setup failed to initialize game state")

	# No ceremony must have run.
	assert_false(mock_recorder.started,
			"replay must not be started after failed generation")
	assert_eq(mock_stats.counters.get("sudoku.games_started", 0), 0,
			"games_started stat must not be incremented after failed generation")
	assert_eq(mock_stats.counters.get("general.games_played", 0), 0,
			"general games_played stat must not be incremented after failed generation")

	# abort handler must have been triggered (menu redirect requested).
	assert_true(s.abort_called,
			"_abort_generation_failure must be called when generation fails")

	# auto-resume must be suppressed.
	assert_true(s._suppress_auto_resume,
			"_suppress_auto_resume must be true after a failed generation")

	# _try_auto_resume must not resume the planted save.
	s._try_auto_resume()
	assert_false(s._is_initialized(),
			"_try_auto_resume must not resume the game when suppressed after failed launch")

	s.free()


func test_lifecycle_transition_failed_generation_redirect() -> void:
	# Full lifecycle regression: the originating navigation runs through the
	# real SceneTransition._do_navigate() pipeline — fade-out tween, scene
	# attach + setup callback, 2-frame wait, fade-in tween, transition_completed
	# signal — not manually arranged state and a direct _fade_in() call.
	# Both the originating transition and the resulting redirect (to the Sudoku
	# menu) are then awaited to completion.
	#
	# _abort_generation_failure is connected CONNECT_ONE_SHOT | CONNECT_DEFERRED
	# in _setup_game: it fires in the NEXT idle step (not synchronously from
	# within the _fade_in() tween callback).  Calling navigate() synchronously
	# from inside a tween callback prevents the new redirect tween from being
	# processed by Godot; the deferred connection avoids that race.
	# One process-frame gap (below) lets the deferred abort fire so that the
	# redirect's is_transitioning flag is set before the second await.

	var mock_recorder := MockRecorder.new()
	var mock_saves := MockSaves.new()
	var mock_stats := MockStats.new()
	mock_saves.data["sudoku"] = FAILED_GENERATION_TEST_PLANTED_SAVE.duplicate()

	var screen_ref_holder := {"ref": null}

	# Save state for cleanup after both transitions. GUT does not guarantee that
	# current_scene is populated when tests run from the command line.
	var previous_scene := get_tree().current_scene
	var original_nav_stack := SceneTransition._nav_stack.duplicate()
	SceneTransition._nav_stack.clear()

	# If GUT has a current scene, protect it from the redirect's free_old path.
	SceneTransition.transition_completed.connect(func() -> void:
		SceneTransition._nav_stack.clear()
	, CONNECT_ONE_SHOT)

	# Use the real packed scene so @onready bindings and production _ready()
	# behavior are exercised. Dependencies are replaced before attachment.
	SceneTransition._do_navigate(
		func() -> Node:
			var s = load(Scenes.SUDOKU_GAME).instantiate()
			s._recorder = mock_recorder
			s._storage = MockStorage.new()
			s._crash = MockCrash.new()
			s._analytics = MockAnalytics.new()
			s._achievements = MockAchievements.new()
			s._saves = mock_saves
			s._stats = mock_stats
			s._sound = MockSound.new()
			s._haptic = MockHaptic.new()
			var test_constraints: Array[SudokuConstraint] = [BlockAllAtIndexConstraint.new()]
			s.constraints = test_constraints
			screen_ref_holder["ref"] = s
			return s,
		func(s) -> void:
			# Use MockSaves for the deferred auto-resume check instead of the
			# file-backed adapter cached by GameScreen._ready().
			s._save_adapter = null
			s.start_new_game(0),
		false
	)

	# Await the originating transition (fade-out → attach → 2-frame wait → fade-in).
	# When transition_completed fires: the protection handler (sync) clears nav_stack;
	# _abort_generation_failure is scheduled as deferred — it runs next idle step.
	await SceneTransition.transition_completed

	# begin_session() calls push_error after the failed _setup_game; consume it.
	assert_push_error("setup failed to initialize game state")

	assert_true(screen_ref_holder["ref"]._suppress_auto_resume,
			"_suppress_auto_resume must be set synchronously in _setup_game")
	assert_false(mock_recorder.started,
			"replay must not start before redirect completes")
	assert_eq(mock_stats.counters.get("general.games_played", 0), 0,
			"games_played must not be incremented before redirect completes")
	# Redirect has NOT started yet: _abort_generation_failure is deferred.
	assert_false(SceneTransition.is_transitioning,
			"redirect must not start synchronously — _abort_generation_failure is deferred")

	# One idle step for the deferred _abort_generation_failure to fire.
	# After this frame the production abort handler has called navigate(SUDOKU_MENU)
	# and the redirect transition is running.
	await get_tree().process_frame

	assert_true(SceneTransition.is_transitioning,
			"navigate(SUDOKU_MENU) must have started the redirect transition")

	# Await the redirect transition (fade-out → Sudoku menu loads → fade-in).
	await SceneTransition.transition_completed

	assert_false(mock_recorder.started,
			"replay must not start after redirect")
	assert_eq(mock_stats.counters.get("general.games_played", 0), 0,
			"games_played must remain 0 after redirect")
	assert_false(mock_recorder.flushed,
			"replay flush must not occur during failed launch")
	assert_eq(mock_saves.data.get("sudoku"), FAILED_GENERATION_TEST_PLANTED_SAVE,
			"planted save must be untouched — no resume or save write occurred")

	# CONNECT_ONE_SHOT: _abort_generation_failure was consumed on the deferred
	# first-transition emit.  After the redirect's fade-in, _transitioning is
	# false; a stale connected handler would call navigate() again (→ true).
	SceneTransition.transition_completed.emit()
	assert_false(SceneTransition.is_transitioning,
			"CONNECT_ONE_SHOT must prevent a second navigate() call on re-emit")

	# Restore test environment: the redirect loaded the Sudoku menu as current_scene.
	var loaded_menu := get_tree().current_scene
	if previous_scene and not previous_scene.is_inside_tree():
		get_tree().root.add_child(previous_scene)
	get_tree().current_scene = previous_scene
	if loaded_menu:
		loaded_menu.queue_free()
	SceneTransition._nav_stack = original_nav_stack


# ---------------------------------------------------------------------------
# Background Sudoku generation
# ---------------------------------------------------------------------------

## Instantiate the packed Sudoku scene with mocked services so @onready bindings
## resolve cleanly when added to the scene tree, while exercising the real
## production generation and _exit_tree() teardown paths.
func _create_thread_lifecycle_sudoku_screen():
	return _create_isolated_game_screen(Scenes.SUDOKU_GAME)


func _create_isolated_game_screen(path: String):
	var s = load(path).instantiate()
	s._recorder = MockRecorder.new()
	s._storage = MockStorage.new()
	s._crash = MockCrash.new()
	s._analytics = MockAnalytics.new()
	s._achievements = MockAchievements.new()
	s._saves = MockSaves.new()
	s._stats = MockStats.new()
	s._sound = MockSound.new()
	s._haptic = MockHaptic.new()
	s._suppress_auto_resume = true
	return s


func test_back_keeps_classic_puzzle_recordings_open_for_continue() -> void:
	for game_id in ["sudoku", "shikaku", "blockudoku", "number_path", "crown_grid"]:
		var config := GameRegistry.get_entry(game_id).menu_config
		var game = _create_isolated_game_screen(config.game_scene_path)
		add_child_autofree(game)
		game._save_adapter = null
		game.launch(config.build_launch_params(5 if game_id == "shikaku" else 0))
		await wait_until(game._is_initialized, 5.0)
		assert_true(game._is_initialized(), game_id)
		game.elapsed_time = 2.5
		game.get_node("%BackButton").pressed.emit()
		SceneTransition.cancel_transition()
		var saved: Dictionary = game._saves.load_game(game_id)
		assert_eq(saved.get("elapsed_time"), 2.5, game_id)
		assert_eq(saved.get("replay_id"), game.replay_id, game_id)
		assert_false(game._recorder.finished, game_id)
		assert_true(game._storage.saved.is_empty(), game_id)
		game.queue_free()


func test_mixed_sudoku_launch_resume_and_replay_keep_rules_and_clues() -> void:
	var settings_path := PlatformSettings.save_path
	PlatformSettings.save_path = "user://test_mixed_sudoku_settings.cfg"
	var menu = load(Scenes.SUDOKU_MENU).instantiate()
	add_child_autofree(menu)
	menu.get_node("%DifficultyButton").selected = 4
	menu._chess_rules.get_child(1).button_pressed = true
	for toggle in menu._extra_rules.get_children():
		toggle.button_pressed = true
	var params: LaunchParams = menu._build_launch_params(menu._get_current_option_value())
	assert_eq(params.rule_set, SudokuVariants.ANTI_KNIGHT | SudokuVariants.X | SudokuVariants.THERMO | SudokuVariants.KROPKI)
	assert_eq(params.option_value, SudokuSolver.Difficulty.EXPERT)
	var entries: Dictionary = menu._get_leaderboard_entries()
	var screen = _create_thread_lifecycle_sudoku_screen()
	add_child_autofree(screen)
	screen._save_adapter = null
	screen.launch(params)
	await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
	assert_true(screen._is_initialized())
	assert_eq(screen.logic.constraints.size(), 4)
	assert_eq(screen._get_help_topic(), "sudoku_variants")
	assert_eq(menu._get_help_topic(), screen._get_help_topic())
	assert_eq(screen._get_leaderboard_mode(), "antiknight_x_thermo_kropki_expert")
	assert_eq(entries.modes[entries.selected_index], screen._get_leaderboard_mode())
	var data: Dictionary = screen._serialize_state()
	assert_true(SudokuSaveAdapter.new()._can_resume_from(data))
	var resumed = _create_thread_lifecycle_sudoku_screen()
	add_child_autofree(resumed)
	resumed._save_adapter = null
	resumed.resume_game(data)
	assert_eq(resumed.logic.constraints.size(), 4)
	assert_eq(resumed.logic.variant_clues, screen.logic.variant_clues)
	assert_eq(resumed._get_leaderboard_mode(), screen._get_leaderboard_mode())
	var adapter := SudokuReplayAdapter.new()
	var state: Dictionary = JSON.parse_string(JSON.stringify(screen._get_initial_state()))
	var replay := adapter.setup_playback(state) as SudokuBoard
	add_child_autofree(replay)
	adapter.reset_to_state(state, replay)
	for board: SudokuBoard in [screen.board, resumed.board, replay]:
		assert_true(board.cells[40].show_diagonals)
		var tip: int = data.variant_clues.thermos[0].back()
		assert_ne(board.cells[tip].thermo_in, Vector2.ZERO)
		var dot: Array = data.variant_clues.dots[0]
		var horizontal: bool = dot[1] - dot[0] == 1
		assert_eq(board.cells[dot[0]].dots[SIDE_RIGHT if horizontal else SIDE_BOTTOM], dot[2])
		assert_eq(board.cells[dot[1]].dots[SIDE_LEFT if horizontal else SIDE_TOP], dot[2])
	menu._board_rules.get_child(2).button_pressed = true
	assert_true(menu._extra_rules.get_child(0).disabled)
	assert_eq(menu._build_launch_params(3).rule_set, SudokuVariants.MINI)
	menu._board_rules.get_child(1).button_pressed = true
	assert_eq(menu._build_launch_params(3).rule_set, SudokuVariants.KILLER)
	DirAccess.remove_absolute(PlatformSettings.save_path)
	PlatformSettings.save_path = settings_path


func test_mixed_sudoku_bests_are_separate_and_a_slower_finish_does_not_replace_them() -> void:
	var screen = _create_thread_lifecycle_sudoku_screen()
	add_child_autofree(screen)
	screen.rule_set = SudokuVariants.THERMO | SudokuVariants.X
	screen._record_sudoku_completion(1, 85.0, true, true)
	screen._record_sudoku_completion(1, 103.0, true, true)
	assert_eq(screen._get_best_time(1), 85.0)
	screen.rule_set = SudokuVariants.THERMO
	assert_eq(screen._get_best_time(1), -1.0)
	screen.rule_set = SudokuVariants.STANDARD
	assert_eq(screen._get_best_time(1), -1.0)


## Seconds to wait after starting the thread before triggering teardown.
## 50 ms is ample for any OS scheduler to switch to the new thread and for
## it to reach the first cancel_check poll inside the solver loops.
const THREAD_START_WAIT_SEC := 0.05

## Maximum ms _exit_tree() may block when joining a cooperatively-cancelled
## thread.  Cancellation is polled inside every backtracking recursion and
## removal loop, so the join should complete in a handful of ms; 200 ms
## provides a wide CI margin while still detecting any accidental regression
## to full-budget blocking.
const MAX_COOPERATIVE_TEARDOWN_MS := 200


func test_exit_tree_joins_killer_generation_thread_and_sets_cancelled() -> void:
	# Regression: removing the node from the tree (real tree teardown) must set
	# the cancellation flag and join the production generation thread (including
	# its solver loops) promptly via cooperative cancellation.
	var s = _create_thread_lifecycle_sudoku_screen()
	add_child(s)
	s._save_adapter = null
	# Flush the scene-instantiation frame so create_timer() below measures real
	# wait time instead of expiring immediately on the large initial frame delta.
	await wait_process_frames(1)
	var params := LaunchParams.new()
	params.rule_set = s.RULE_SET_KILLER
	s.launch(params)

	# Wait for the thread to be scheduled and reach the solver loops before
	# triggering teardown.
	await get_tree().create_timer(THREAD_START_WAIT_SEC).timeout

	var start_ms := Time.get_ticks_msec()
	remove_child(s)  # Triggers the real _exit_tree() notification path.
	var elapsed_ms := Time.get_ticks_msec() - start_ms

	assert_true(s._async_gen.is_cancelled(),
			"_exit_tree must set the cancellation flag")
	assert_false(s._async_gen.is_running(),
			"_exit_tree must join and clear the worker thread")
	assert_lt(elapsed_ms, MAX_COOPERATIVE_TEARDOWN_MS,
			"teardown must not block for the full generation budget (cooperative cancellation in solver loops)")
	s.free()


func test_exit_tree_sets_cancelled_flag_when_no_thread_running() -> void:
	# Removing the node from the tree must set the cancellation flag even when
	# no generation thread is active.
	var s = _create_thread_lifecycle_sudoku_screen()
	assert_false(s._async_gen.is_cancelled(), "flag must start false")
	assert_false(s._async_gen.is_running(), "worker must start idle")
	add_child(s)
	s._save_adapter = null

	remove_child(s)  # Triggers the real _exit_tree() notification path.

	assert_true(s._async_gen.is_cancelled(),
			"_exit_tree must set the cancellation flag when there is no thread")
	assert_false(s._async_gen.is_running(), "worker must remain idle")
	s.free()


func test_killer_generation_complete_is_noop_when_cancelled() -> void:
	# Regression: _on_generation_complete must not call begin_session()
	# or _abort_generation_failure() when the cancellation flag is set, guarding
	# against a deferred callback queued just before scene exit.
	var s := TestSudokuFailScreen.new(
		MockRecorder.new(), MockStorage.new(), MockCrash.new(), MockAnalytics.new(),
		MockAchievements.new(), MockSaves.new(), MockStats.new(), MockSound.new(), MockHaptic.new()
	)
	s._async_gen.cancel()

	# An empty result dict means no 81-cell puzzle array is present.
	# The normal (non-cancelled) path checks puzzle size and calls _abort_generation_failure.
	s._on_generation_complete({}, 0)

	assert_false(s.abort_called,
			"_abort_generation_failure must not run when generation is cancelled")
	s.free()


# ---------------------------------------------------------------------------
# Eclipse Grid: launch() suppresses deferred auto-resume
# ---------------------------------------------------------------------------

## EclipseGridGameScreen subclass that overrides _generate_puzzle to a noop,
## preventing actual puzzle generation and allowing synchronous test teardown.
class TestEclipseGridScreen extends "res://scripts/eclipse_grid/eclipse_grid_game_screen.gd":
	var gen_started := false

	func _generate_puzzle(_sz: int, _gen_seed: int, _is_cancelled: Callable) -> Dictionary:
		# Noop: prevents real EclipseGridGenerator from running in tests.
		# _suppress_auto_resume is verified before the thread finishes.
		gen_started = true
		return {}


func test_eclipse_grid_launch_suppresses_auto_resume() -> void:
	## Regression: EclipseGridGameScreen.launch() must set _suppress_auto_resume = true
	## before starting the background generation thread.
	##
	## Without this guard, GameScreen._try_auto_resume() (scheduled as a deferred
	## call after _ready()) can fire while generation runs in the background: it finds
	## the planted save, resumes it, and _on_generation_complete() later overwrites it
	## by calling begin_session() with fresh generation data.
	##
	## The fix mirrors Crown Grid: _suppress_auto_resume = true is the first line
	## executed in launch() after parameter validation.
	var mock_saves := MockSaves.new()
	# Plant a resumable save to prove _try_auto_resume cannot pick it up.
	mock_saves.data["eclipse_grid"] = {
		"schema_version": 1, "size": 4, "seed": 99,
		"givens": [], "cells": [], "solution": [],
		"h_relations": {}, "v_relations": {},
		"is_completed": false, "hints_used": 0,
		"assistance_mode": 0, "undo_stack": [], "redo_stack": [],
		"pre_rejection": {},
	}

	var s := TestEclipseGridScreen.new(
		MockRecorder.new(), MockStorage.new(), MockCrash.new(), MockAnalytics.new(),
		MockAchievements.new(), mock_saves, MockStats.new(), MockSound.new(), MockHaptic.new()
	)
	var params := LaunchParams.new()
	params.option_value = 6
	s.launch(params)

	# _suppress_auto_resume must be set before the thread is started.
	assert_true(s._suppress_auto_resume,
			"launch() must set _suppress_auto_resume = true before starting generation")

	# _try_auto_resume must not resume the planted save while generation is in progress.
	s._try_auto_resume()
	assert_false(s._is_initialized(),
			"_try_auto_resume must not resume saved game when _suppress_auto_resume is true")

	# Clean up: cancel and join the generation thread.
	s._async_gen.cancel()
	s.free()


func test_eclipse_grid_back_during_generation_does_not_save_invalid_state() -> void:
	## Regression: pressing Back while background generation is in progress must
	## cancel the thread and must NOT write a save entry with size=0.
	##
	## Without the _is_initialized() guard in _on_back(), _save_current_state() is
	## called before the game is set up (logic.size == 0), which writes an invalid
	## save.  The menu then reads the zero-size entry and shows a spurious
	## "Abandon Game" prompt for a session that was never started.
	var mock_saves := MockSaves.new()
	var s := TestEclipseGridScreen.new(
		MockRecorder.new(), MockStorage.new(), MockCrash.new(), MockAnalytics.new(),
		MockAchievements.new(), mock_saves, MockStats.new(), MockSound.new(), MockHaptic.new()
	)
	var params := LaunchParams.new()
	params.option_value = 4
	s.launch(params)

	assert_false(s._is_initialized(),
		"Game must not be initialized while generation is in progress")

	# Simulate pressing Back before generation completes.
	s._on_back()

	# No save must be written while logic is uninitialized.
	assert_false(mock_saves.has_saved_game("eclipse_grid"),
		"_on_back() during generation must not persist an invalid size=0 save")

	# Clean up the SceneTransition fade started by navigate().
	SceneTransition.cancel_transition()
	s.free()


# ---------------------------------------------------------------------------
# Timed puzzle helpers: toggle_pause_ui, record_timed_win, play_board_win_celebration
# ---------------------------------------------------------------------------

class OrderSpyAchievements:
	var stats_ref: MockStats
	var observed_extra_on_check: Array[int] = []

	func _init(p_stats: MockStats) -> void:
		stats_ref = p_stats

	func track(_event_key: String, _value: int = 1) -> void:
		pass

	func check_stats(_on_result := Callable()) -> void:
		observed_extra_on_check.append(stats_ref.get_counter("test_game", "wins_under_60s"))


class MockCelebrationBoard extends Control:
	var finishes := 0

	func play_solution() -> void:
		finishes += 1


func test_toggle_pause_ui_pauses_and_resumes_with_crash_action() -> void:
	var pause_btn := Button.new()
	pause_btn.text = "Pause"
	var board_ctrl := Control.new()
	board_ctrl.visible = true

	var paused := screen.toggle_pause_ui(false, pause_btn, board_ctrl, "test_pause_toggled")
	assert_true(paused)
	assert_eq(pause_btn.text, "Resume")
	assert_false(board_ctrl.visible)
	assert_eq(crash.user_actions.size(), 1)
	assert_eq(crash.user_actions[0], {"action": "test_pause_toggled", "meta": {"is_paused": true}})

	var resumed := screen.toggle_pause_ui(paused, pause_btn, board_ctrl, "test_pause_toggled")
	assert_false(resumed)
	assert_eq(pause_btn.text, "Pause")
	assert_true(board_ctrl.visible)
	assert_eq(crash.user_actions.size(), 2)
	assert_eq(crash.user_actions[1], {"action": "test_pause_toggled", "meta": {"is_paused": false}})

	pause_btn.free()
	board_ctrl.free()


func test_toggle_pause_ui_omits_crash_action_when_empty_and_handles_nulls() -> void:
	var paused := screen.toggle_pause_ui(false, null, null)
	assert_true(paused)
	assert_true(crash.user_actions.is_empty(),
			"toggle_pause_ui must not register a crash action when crash_action is empty")


func test_record_timed_win_first_win_sets_best_streaks_and_checks_achievements() -> void:
	screen.elapsed_time = 45.25
	var entry := {"type": "completion", "tier": 0, "time": 45.25}

	var is_new_best := screen.record_timed_win("best_t0", "completed_t0", entry)

	assert_true(is_new_best, "First win with no prior best must be a new best")
	assert_eq(stats.records.size(), 1)
	assert_eq(stats.records[0], {"game": "test_game", "entry": entry})
	assert_eq(stats.get_counter("test_game", "completed_t0"), 1)
	assert_eq(stats.get_counter("test_game", "best_t0"), 45250)
	assert_eq(stats.get_counter("test_game", "current_streak"), 1)
	assert_eq(stats.get_counter("test_game", "best_streak"), 1)
	assert_eq(stats.get_counter("general", "games_won"), 1)
	assert_eq(stats.get_counter("general", "current_win_streak"), 1)
	assert_eq(stats.get_counter("test_game", "games_won"), 1)
	assert_eq(achievements.calls, [["check_stats"]])


func test_record_timed_win_faster_win_replaces_best_and_advances_streak() -> void:
	stats.set_counter("test_game", "best_t0", 60000)
	stats.set_counter("test_game", "current_streak", 2)
	stats.set_counter("test_game", "best_streak", 2)
	screen.elapsed_time = 30.5

	var is_new_best := screen.record_timed_win("best_t0", "completed_t0", {"type": "completion", "time": 30.5})

	assert_true(is_new_best, "Faster win must return true for is_new_best")
	assert_eq(stats.get_counter("test_game", "best_t0"), 30500)
	assert_eq(stats.get_counter("test_game", "current_streak"), 3)
	assert_eq(stats.get_counter("test_game", "best_streak"), 3)


func test_record_timed_win_slower_win_preserves_best_and_best_streak() -> void:
	stats.set_counter("test_game", "best_t0", 30000)
	stats.set_counter("test_game", "current_streak", 1)
	stats.set_counter("test_game", "best_streak", 5)
	screen.elapsed_time = 45.0

	var is_new_best := screen.record_timed_win("best_t0", "completed_t0", {"type": "completion", "time": 45.0})

	assert_false(is_new_best, "Slower win must return false for is_new_best")
	assert_eq(stats.get_counter("test_game", "best_t0"), 30000,
			"Slower win must not overwrite existing best time")
	assert_eq(stats.get_counter("test_game", "current_streak"), 2)
	assert_eq(stats.get_counter("test_game", "best_streak"), 5,
			"Current streak below best_streak must not lower best_streak")


func test_record_timed_win_increments_extra_counters_before_checking_achievements() -> void:
	var spy := OrderSpyAchievements.new(stats)
	screen._achievements = spy
	screen.elapsed_time = 25.0

	screen.record_timed_win(
		"best_s5",
		"completed_s5",
		{"type": "completion", "grid_size": 5, "time": 25.0},
		["wins_under_60s", "bonus_flag"]
	)

	assert_eq(stats.get_counter("test_game", "wins_under_60s"), 1)
	assert_eq(stats.get_counter("test_game", "bonus_flag"), 1)
	assert_eq(spy.observed_extra_on_check, [1],
			"extra_counters must be incremented before _achievements.check_stats() runs")


func test_play_board_win_celebration_keeps_new_best_off_the_board() -> void:
	var board := MockCelebrationBoard.new()
	add_child_autofree(board)
	screen.play_board_win_celebration(board.play_solution, true)
	assert_eq(sound.calls, ["play_win"])
	assert_eq(haptic.calls, ["vibrate_success", "vibrate_medium"])
	assert_eq(board.finishes, 1)
	assert_eq(board.get_child_count(), 0)


func test_results_show_best_and_medals_even_after_saving_a_replay() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	var ink := Color("122755")
	var index := palette.add_custom_palette("Bright", Color.WHITE, ink, Color.BLACK, Color.MAROON)
	palette.active_custom_palette_index = index
	AppTheme.set_theme_mode("custom")
	var host := TestScreen.new(recorder, storage, crash, analytics, achievements, saves, stats, sound, haptic)
	host._suppress_auto_resume = true
	add_child_autofree(host)
	var board := MockCelebrationBoard.new()
	host.add_child(board)
	host.play_board_win_celebration(board.play_solution, true)
	host._collect_result_award(AchievementCatalog.DEFINITIONS.sudoku_no_errors)
	var dialog := host.show_completion_dialog("Solved", "00:42", "", Callable())
	dialog.custom_action.emit(&"bookmark")
	var label := dialog.find_child("NewBest", true, false) as Label
	assert_not_null(label)
	assert_gt(ThemePalette.contrast_ratio(label.get_theme_color("font_color"), label.get_theme_stylebox("normal").bg_color), 4.5)
	var labels := dialog.find_children("*", "Label", true, false).map(func(l: Label): return l.text)
	assert_eq(labels.count(AchievementCatalog.DEFINITIONS.sudoku_no_errors.title), 1)
	dialog.hide()
	dialog.queue_free()
	host.begin_session()
	assert_false(host._result_best)
	assert_true(host._result_awards.is_empty())
	palette.remove_custom_palette(index)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_play_board_win_celebration_respects_non_best_and_vibrate_flag() -> void:
	var board := MockCelebrationBoard.new()
	add_child_autofree(board)
	screen.play_board_win_celebration(board.play_solution, false)
	assert_eq(sound.calls, ["play_win"])
	assert_eq(haptic.calls, ["vibrate_success"])
	assert_false(screen._result_best)
	assert_eq(board.finishes, 1)

	# Eclipse Grid still gets the badge but no extra vibration.
	sound.calls.clear()
	haptic.calls.clear()
	screen.play_board_win_celebration(board.play_solution, true, false)

	assert_eq(sound.calls, ["play_win"])
	assert_eq(haptic.calls, ["vibrate_success"],
			"vibrate_new_best = false must skip vibrate_medium")
	assert_true(screen._result_best)
	assert_eq(board.finishes, 2)


func test_finish_sweep_respects_reduce_motion_and_does_not_restart_when_shown() -> void:
	var reduced := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	var board := GlassBoard.new()
	add_child_autofree(board)
	screen.play_board_win_celebration(board.play_solution, true)
	board._finish_motion._tweens[0].custom_step(0.09)
	assert_gt(board._finish_wave(0.0), board._finish_wave(1.0))
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_eq(board._finish_motion.progress(), 1.0)
	PlatformSettings.reduce_motion = false
	board.play_solution()
	board.hide()
	board.show()
	assert_eq(board._finish_motion.progress(), 1.0)
	PlatformSettings.reduce_motion = reduced
	PlatformSettings.settings_changed.emit()


# ---------------------------------------------------------------------------
# Timer display: 1Hz whole-second formatting & reactive show_timer visibility
# ---------------------------------------------------------------------------

func _make_timed_screen() -> TestScreen:
	var s := TestScreen.new(
		recorder, storage, crash, analytics, achievements, saves, stats, sound, haptic
	)
	var label := Label.new()
	label.name = "TimerLabel"
	s.add_child(label)
	label.owner = s
	label.unique_name_in_owner = true
	return s


func test_timer_updates_only_when_whole_second_changes() -> void:
	var saved_show := PlatformSettings.show_timer
	PlatformSettings.show_timer = true
	var timed := _make_timed_screen()
	add_child_autofree(timed)
	timed.begin_session()
	timed.start_timer()

	assert_true(timed.timer_label.visible)
	assert_eq(timed.timer_label.text, "00:00")

	# Sub-second ticks inside the same whole second must not reformat/reassign text.
	timed.timer_label.text = "SENTINEL"
	timed._process(0.3)
	timed._process(0.4)
	assert_almost_eq(timed.elapsed_time, 0.7, 0.001)
	assert_eq(timed.timer_label.text, "SENTINEL",
			"timer_label.text must not be reassigned while whole second is unchanged")

	# Crossing into second 1 must update text once.
	timed._process(0.4)
	assert_almost_eq(timed.elapsed_time, 1.1, 0.001)
	assert_eq(timed.timer_label.text, "00:01")

	# Subsequent sub-second tick in second 1 must not reassign text.
	timed.timer_label.text = "SENTINEL_2"
	timed._process(0.5)
	assert_eq(timed.timer_label.text, "SENTINEL_2")

	# Crossing into second 2 must update text again.
	timed._process(0.5)
	assert_eq(timed.timer_label.text, "00:02")

	PlatformSettings.show_timer = saved_show


func test_timer_visibility_updates_reactively_on_settings_and_tree_reentry() -> void:
	var saved_show := PlatformSettings.show_timer
	PlatformSettings.show_timer = true
	var timed := _make_timed_screen()
	add_child_autofree(timed)
	timed.begin_session()
	timed.start_timer()

	assert_true(timed.timer_label.visible)

	# Disabling show_timer hides the label immediately via settings_changed (no _process needed).
	PlatformSettings.show_timer = false
	PlatformSettings.settings_changed.emit()
	assert_false(timed.timer_label.visible)

	# Advancing time while hidden must not touch timer_label.text or visibility.
	timed.timer_label.text = "HIDDEN_SENTINEL"
	timed._process(12.3)
	assert_false(timed.timer_label.visible)
	assert_eq(timed.timer_label.text, "HIDDEN_SENTINEL")

	# Simulate SceneTransition.push() -> toggle setting in Settings -> pop() back into tree.
	remove_child(timed)
	PlatformSettings.show_timer = true
	PlatformSettings.settings_changed.emit()
	add_child(timed)

	assert_true(timed.timer_label.visible,
			"Re-entering tree after show_timer changed off-tree must sync visibility")
	assert_eq(timed.timer_label.text, "00:12",
			"Re-enabling show_timer must immediately display the current elapsed time")

	PlatformSettings.show_timer = saved_show


func test_timer_waits_for_first_move_and_handles_zero_vs_nonzero_resume() -> void:
	var saved_show := PlatformSettings.show_timer
	PlatformSettings.show_timer = true
	var timed := _make_timed_screen()
	add_child_autofree(timed)
	timed.begin_session()

	# Before any move, elapsed_time must remain 0 even as frames elapse.
	assert_false(timed.is_timer_started())
	timed._process(5.0)
	assert_almost_eq(timed.elapsed_time, 0.0, 0.001, "Timer must not advance before first move")
	assert_eq(timed.timer_label.text, "00:00")

	# Moves emitted for a different game_id must not start this screen's timer.
	GameEvents.move_made.emit("other_game", {"elapsed_time": 0.0})
	timed._process(3.0)
	assert_false(timed.is_timer_started())
	assert_almost_eq(timed.elapsed_time, 0.0, 0.001)

	# First move for this game starts the timer immediately.
	GameEvents.move_made.emit("test_game", {"elapsed_time": 0.0})
	assert_true(timed.is_timer_started())
	timed._process(2.5)
	assert_almost_eq(timed.elapsed_time, 2.5, 0.001)
	assert_eq(timed.timer_label.text, "00:02")

	# Resuming with elapsed_time == 0.0 (e.g. returning from Settings before first move)
	# must still wait for the first move.
	timed.begin_session({"random_seed": 7, "elapsed_time": 0.0, "replay_id": ""})
	assert_false(timed.is_timer_started())
	timed._process(4.0)
	assert_almost_eq(timed.elapsed_time, 0.0, 0.001)

	# Resuming with elapsed_time > 0.0 must resume ticking immediately.
	timed.begin_session({"random_seed": 7, "elapsed_time": 18.0, "replay_id": ""})
	assert_true(timed.is_timer_started())
	timed._process(2.2)
	assert_almost_eq(timed.elapsed_time, 20.2, 0.001)
	assert_eq(timed.timer_label.text, "00:20")

	PlatformSettings.show_timer = saved_show


func _mount_puzzle(scene_path: String) -> GameScreen:
	var game := load(scene_path).instantiate() as GameScreen
	game._recorder = recorder
	game._storage = storage
	game._crash = crash
	game._analytics = analytics
	game._achievements = achievements
	game._saves = saves
	game._stats = stats
	game._sound = sound
	game._haptic = haptic
	game._suppress_auto_resume = true
	add_child_autofree(game)
	game._save_adapter = null
	game.set_process(false)
	return game


func test_app_interruption_preserves_move_and_clock_until_explicit_resume() -> void:
	PlatformSettings.pause_on_app_switch = true
	var game := _mount_puzzle(Scenes.AQUARIUM_GAME)
	var store := preload("res://scripts/autoload/game_save_manager.gd").new()
	autofree(store)
	store.save_path = "user://test_interrupted_puzzle.cfg"
	store.clear_all()
	game._save_adapter = game._get_save_adapter()
	game._save_adapter._store = store
	game.start_new_game(5, 42)
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_false(store.has_saved_game("aquarium"), "Do not save during generation")
	await wait_until(game._is_initialized, 3.0)
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_false(game.is_paused, "An untouched board is still waiting for its first move")
	game.board.cell_tapped.emit(0)
	game._process(3.25)
	assert_eq(game.elapsed_time, 3.25)
	game.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	assert_false(game.is_paused, "Moving focus within the app is not an interruption")
	watch_signals(store)
	recorder.flushed = false
	sound.calls.clear()
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	game.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	game._process(30.0)
	assert_eq(game.elapsed_time, 3.25)
	assert_false(game.board.visible)
	assert_true(game.get_node("%Paused").visible)
	assert_eq(game.pause_button.text, "Resume")
	assert_true(game.undo_button.disabled)
	assert_true(sound.calls.is_empty())
	assert_signal_emit_count(store, "game_saved", 1)
	assert_true(recorder.flushed)
	var saved := game._save_adapter.restore_if_resumable()
	assert_eq(saved.get("elapsed_time"), 3.25)
	assert_eq(saved.get("levels"), game.logic.levels)
	assert_eq(saved.get("replay_frame_count"), 1)
	game.pause_button.pressed.emit()
	game._process(1.0)
	assert_true(game.board.visible)
	assert_eq(game.elapsed_time, 4.25)
	game.logic.is_completed = true
	game.clear_save()
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_false(game.is_paused)
	assert_false(store.has_saved_game("aquarium"))
	store.clear_all()


func test_app_interruption_reaches_the_puzzle_behind_settings() -> void:
	PlatformSettings.pause_on_app_switch = true
	const SettingsScreen := preload("res://scripts/settings_screen.gd")
	var previous_return := SettingsScreen.return_scene
	var game := _mount_puzzle(Scenes.PIPES_GAME)
	game.start_new_game(4, 1403)
	await wait_until(game._is_initialized, 3.0)
	game._on_tile_tapped(0, true)
	game._process(5.0)
	var previous := get_tree().current_scene
	game.reparent(get_tree().root)
	get_tree().current_scene = game
	game.get_node("%SettingsButton").pressed.emit()
	await SceneTransition.transition_completed
	assert_false(game.is_inside_tree())
	assert_false(game.is_paused, "Opening Settings alone must not pause the board")
	SceneTransition.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_eq(saves.load_game("pipes").elapsed_time, 5.0)
	SceneTransition.pop()
	await SceneTransition.transition_completed
	get_tree().current_scene = previous
	SettingsScreen.return_scene = previous_return
	game.reparent(self)
	assert_true(game.get_node("%Paused").is_visible_in_tree())
	assert_false(game.board.visible)
	game._process(7.0)
	assert_eq(game.elapsed_time, 5.0)
	game.pause_button.pressed.emit()
	assert_true(game.board.visible)
	game.pause_button.pressed.emit()
	recorder.flushed = false
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_true(game.is_paused, "An interruption must not undo a manual pause")
	assert_false(recorder.flushed)


func test_app_interruption_behind_a_guide_keeps_practice_private() -> void:
	PlatformSettings.pause_on_app_switch = true
	var game := _mount_puzzle(Scenes.PIPES_GAME)
	game.launch_practice(PuzzleCode.parse("PIPES-6W-42"), Scenes.GAME_PICKER)
	await wait_until(game._is_initialized, 3.0)
	game._on_tile_tapped(2, true)
	game._process(2.0)
	var guide := MicroTutorial.present(game, "pipes", Callable(), false)
	assert_false(game.is_paused)
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	guide.skip_tutorial()
	await wait_process_frames(1)
	assert_true(game.is_paused)
	game._process(9.0)
	assert_eq(game.elapsed_time, 2.0)
	assert_true(saves.data.is_empty())
	assert_false(recorder.flushed)
	assert_false(recorder.started)
	assert_true(recorder.inputs.is_empty())


func test_app_interruption_commits_first_nonogram_stroke_once(auto_pause = use_parameters([false, true])) -> void:
	PlatformSettings.pause_on_app_switch = auto_pause
	var game := _mount_puzzle(Scenes.NONOGRAMS_GAME)
	game.start_new_game(5, 0)
	await wait_until(game._is_initialized, 3.0)
	watch_signals(GameEvents)
	var board: NonogramsBoard = game.board
	var point := board.get_cell_rect(0, 0).get_center()
	board._gui_input(GutInputFactory.mouse_left_button_down(point))
	assert_true(DragEffect._suppressed)
	game.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	game.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_false(DragEffect._suppressed)
	assert_eq(game.is_paused, auto_pause)
	assert_signal_emit_count(GameEvents, "move_made", 1)
	var saved := saves.load_game("nonograms")
	assert_eq(saved.cells[0], NonogramsLogic.FILLED)
	assert_eq(saved.undo.size(), 1)
	if auto_pause:
		game.pause_button.pressed.emit()
	board._gui_input(GutInputFactory.mouse_left_button_up(point))
	game.undo_button.pressed.emit()
	assert_eq(game.logic.cells[0], NonogramsLogic.EMPTY)


func test_app_interruption_discards_an_uncommitted_first_islands_drag() -> void:
	var game := _mount_puzzle(Scenes.ISLANDS_GAME)
	game.start_new_game(5, 42)
	await wait_until(game._is_initialized, 3.0)
	var board: IslandsBoard = game.board
	var cell: int = game.logic.puzzle.clues.find(0)
	var point := board.cell_rect(cell % 5, cell / 5).get_center()
	board._gui_input(GutInputFactory.mouse_left_button_down(point))
	assert_eq(game.logic.cells[cell], IslandsLogic.SEA)
	game.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	board._gui_input(GutInputFactory.mouse_left_button_up(point))
	assert_eq(game.logic.cells[cell], IslandsLogic.EMPTY)
	assert_false(game.is_timer_started())
	assert_false(game.is_paused)
	assert_false(DragEffect._suppressed)


func test_app_interruption_across_native_puzzles() -> void:
	for entry in GameRegistry.ENTRIES:
		var config := entry.menu_config
		if not config or not config.has_save_support:
			continue
		var game := _mount_puzzle(config.game_scene_path)
		var option := 0 if config.option_values.is_empty() else config.option_values[0]
		if entry.id == "nonograms":
			game.start_new_game(option, 0)
		else:
			game.launch(config.build_launch_params(option))
		await wait_until(game._is_initialized, 5.0)
		assert_true(game._is_initialized(), entry.id)
		if not game._is_initialized():
			continue
		game.start_timer()
		PlatformSettings.pause_on_app_switch = false
		game._process(5.0)
		game.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		game.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		game.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		game.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		game._process(1.0)
		assert_true(game.board.visible, entry.id)
		assert_false(game.get_node("%Paused").visible, entry.id)
		assert_eq(game.elapsed_time, 6.0, entry.id)

		PlatformSettings.pause_on_app_switch = true
		game.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		game._process(20.0)
		assert_eq(game.elapsed_time, 6.0, entry.id)
		assert_eq(saves.load_game(entry.id).get("elapsed_time"), 6.0, entry.id)
		assert_false(game.board.visible, entry.id)
		var resume := game.get_node("%PauseButton") as Button
		assert_true(resume.is_visible_in_tree(), entry.id)
		assert_false(resume.disabled, entry.id)
		assert_eq(resume.text, "Resume", entry.id)
		resume.pressed.emit()
		assert_true(game.board.visible, entry.id)
		game._process(1.0)
		assert_eq(game.elapsed_time, 7.0, entry.id)
		remove_child(game)
		game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		add_child(game)
		assert_false(game.board.visible, entry.id)
		assert_true(game.get_node("%Paused").is_visible_in_tree(), entry.id)
		game.queue_free()
		await wait_process_frames(1)


func test_real_puzzle_screens_wait_for_first_move_across_move_paths() -> void:
	# Verify both GameEvents.move_made screens (Islands) and direct-recorder screens
	# (Aquarium, Crown Grid, Eclipse Grid, Number Path) hold at 0 until first move.
	var islands_screen := preload("res://scenes/islands_game.tscn").instantiate()
	islands_screen._recorder = recorder
	islands_screen._storage = storage
	add_child_autofree(islands_screen)
	islands_screen.start_new_game(5, 42)
	await wait_until(func() -> bool: return islands_screen._is_initialized(), 3.0)
	assert_true(islands_screen._is_initialized())
	islands_screen._process(4.0)
	assert_almost_eq(islands_screen.elapsed_time, 0.0, 0.001, "Islands must not tick before first move")
	islands_screen._on_hint()
	assert_true(islands_screen.is_timer_started(), "Islands first move/hint must start timer")
	islands_screen._process(1.5)
	assert_almost_eq(islands_screen.elapsed_time, 1.5, 0.001)

	var aquarium_screen := preload("res://scenes/aquarium_game.tscn").instantiate()
	aquarium_screen._recorder = recorder
	aquarium_screen._storage = storage
	add_child_autofree(aquarium_screen)
	aquarium_screen.start_new_game(5, 42)
	await wait_until(func() -> bool: return aquarium_screen._is_initialized(), 3.0)
	assert_true(aquarium_screen._is_initialized())
	aquarium_screen._process(4.0)
	assert_almost_eq(aquarium_screen.elapsed_time, 0.0, 0.001, "Aquarium must not tick before first move")
	aquarium_screen._on_cell_tapped(0)
	assert_true(aquarium_screen.is_timer_started(), "Aquarium first tap must start timer")
	aquarium_screen._process(1.5)
	assert_almost_eq(aquarium_screen.elapsed_time, 1.5, 0.001)

	var eclipse_screen := preload("res://scenes/eclipse_grid_game.tscn").instantiate()
	eclipse_screen._recorder = recorder
	eclipse_screen._storage = storage
	add_child_autofree(eclipse_screen)
	eclipse_screen.start_new_game(6)
	await wait_until(func() -> bool: return eclipse_screen._is_initialized(), 3.0)
	assert_true(eclipse_screen._is_initialized())
	eclipse_screen._process(4.0)
	assert_almost_eq(eclipse_screen.elapsed_time, 0.0, 0.001, "Eclipse Grid must not tick before first move")
	eclipse_screen._on_hint()
	assert_true(eclipse_screen.is_timer_started(), "Eclipse Grid first move must start timer")
	eclipse_screen._process(1.5)
	assert_almost_eq(eclipse_screen.elapsed_time, 1.5, 0.001)

	var crown_screen := preload("res://scenes/crown_grid_game.tscn").instantiate()
	crown_screen._recorder = recorder
	crown_screen._storage = storage
	add_child_autofree(crown_screen)
	crown_screen.start_new_game(0)
	await wait_until(func() -> bool: return crown_screen._is_initialized(), 3.0)
	assert_true(crown_screen._is_initialized())
	crown_screen._process(4.0)
	assert_almost_eq(crown_screen.elapsed_time, 0.0, 0.001, "Crown Grid must not tick before first move")
	crown_screen._on_cell_tapped(Vector2i(0, 0), false)
	assert_true(crown_screen.is_timer_started(), "Crown Grid first tap must start timer")
	crown_screen._process(1.5)
	assert_almost_eq(crown_screen.elapsed_time, 1.5, 0.001)

	var np_screen := preload("res://scenes/number_path_game.tscn").instantiate()
	np_screen._recorder = recorder
	np_screen._storage = storage
	add_child_autofree(np_screen)
	np_screen.start_new_game(0)
	await wait_until(func() -> bool: return np_screen._is_initialized(), 3.0)
	assert_true(np_screen._is_initialized())
	np_screen._process(4.0)
	assert_almost_eq(np_screen.elapsed_time, 0.0, 0.001, "Number Path must not tick before first move")
	np_screen._on_hint()
	assert_true(np_screen.is_timer_started(), "Number Path first move/hint must start timer")
	np_screen._process(1.5)
	assert_almost_eq(np_screen.elapsed_time, 1.5, 0.001)

