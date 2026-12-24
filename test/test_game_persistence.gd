extends GutTest

## Tests for the unified GameSaveManager and GameStatsManager

const _TEST_SAVES_PATH := "user://test_game_saves.cfg"
const _TEST_STATS_PATH := "user://test_game_stats.cfg"

var save_mgr: Node
var stats_mgr: Node


func after_all() -> void:
	if FileAccess.file_exists(_TEST_SAVES_PATH):
		DirAccess.remove_absolute(_TEST_SAVES_PATH)
	if FileAccess.file_exists(_TEST_STATS_PATH):
		DirAccess.remove_absolute(_TEST_STATS_PATH)


func before_each() -> void:
	save_mgr = load("res://scripts/autoload/game_save_manager.gd").new()
	stats_mgr = load("res://scripts/autoload/game_stats_manager.gd").new()
	save_mgr.save_path = _TEST_SAVES_PATH
	stats_mgr.save_path = _TEST_STATS_PATH
	add_child_autofree(save_mgr)
	add_child_autofree(stats_mgr)
	# Clean slate for each test
	save_mgr.clear_all()
	stats_mgr.clear_all()


# --- GameSaveManager Tests ---

func test_has_saved_game_returns_false_when_empty() -> void:
	assert_false(save_mgr.has_saved_game("test_game"))


func test_save_and_load_round_trip() -> void:
	var data := {"score": 42, "name": "test", "nested": {"key": "value"}}
	save_mgr.save_game("test_game", data)
	assert_true(save_mgr.has_saved_game("test_game"))
	var loaded: Dictionary = save_mgr.load_game("test_game")
	assert_eq(loaded["score"], 42)
	assert_eq(loaded["name"], "test")
	assert_eq(loaded["nested"], {"key": "value"})


func test_save_multiple_games_independently() -> void:
	save_mgr.save_game("game_a", {"val": 1})
	save_mgr.save_game("game_b", {"val": 2})
	assert_eq(save_mgr.load_game("game_a")["val"], 1)
	assert_eq(save_mgr.load_game("game_b")["val"], 2)


func test_clear_save_removes_only_target() -> void:
	save_mgr.save_game("game_a", {"val": 1})
	save_mgr.save_game("game_b", {"val": 2})
	save_mgr.clear_save("game_a")
	assert_false(save_mgr.has_saved_game("game_a"))
	assert_true(save_mgr.has_saved_game("game_b"))


func test_last_played_survives_reload_but_never_falls_back_to_an_older_save() -> void:
	save_mgr.save_game("game_a", {"val": 1}, true)
	save_mgr.save_game("game_b", {"val": 2}, true)
	save_mgr.save_game("game_a", {"val": 3})
	var reopened := preload("res://scripts/autoload/game_save_manager.gd").new()
	autofree(reopened)
	reopened.save_path = _TEST_SAVES_PATH
	assert_eq(reopened.get_last_played(), "game_b")
	reopened.clear_save("game_b")
	assert_eq(reopened.get_last_played(), "")
	assert_eq(reopened.load_game("game_a"), {"val": 3})


func test_quitting_another_game_keeps_resume_and_starting_a_non_saving_game_hides_it() -> void:
	save_mgr.save_game("game_a", {"val": 1})
	assert_eq(save_mgr.get_last_played(), "", "Untracked saves do not imply play order")
	save_mgr.save_game("game_b", {"val": 2}, true)
	save_mgr.clear_save("game_a")
	assert_eq(save_mgr.get_last_played(), "game_b")
	save_mgr.clear_last_played()
	assert_eq(save_mgr.get_last_played(), "")
	assert_true(save_mgr.has_saved_game("game_b"))


func test_load_nonexistent_returns_empty() -> void:
	var loaded: Dictionary = save_mgr.load_game("nonexistent")
	assert_eq(loaded, {})


func test_save_overwrites_previous() -> void:
	save_mgr.save_game("game_a", {"old_key": "old_val"})
	save_mgr.save_game("game_a", {"new_key": "new_val"})
	var loaded: Dictionary = save_mgr.load_game("game_a")
	assert_false(loaded.has("old_key"))
	assert_eq(loaded["new_key"], "new_val")


func test_write_and_read_raw_section_preserves_explicit_version() -> void:
	save_mgr.write_raw_section("raw_game", {"score": 77, "_version": 999}, 3)
	var raw: Dictionary = save_mgr.read_raw_section("raw_game")
	assert_eq(int(raw.get(GameSaveManager.VERSION_KEY, -1)), 3,
		"Explicit version parameter must be authoritative over caller VERSION_KEY")
	assert_eq(raw["score"], 77)


func test_read_raw_section_missing_and_corrupted_return_empty() -> void:
	assert_eq(save_mgr.read_raw_section("missing_game"), {})
	var f := FileAccess.open(save_mgr.save_path, FileAccess.WRITE)
	if f:
		f.store_string("CORRUPT PAYLOAD !!!")
		f.close()
	assert_eq(save_mgr.read_raw_section("any_game"), {})


func test_game_save_manager_emits_signals_for_save_load_clear() -> void:
	var saved_ids: Array[String] = []
	var loaded_ids: Array[String] = []
	var cleared_ids: Array[String] = []
	save_mgr.game_saved.connect(func(gid: String) -> void: saved_ids.append(gid))
	save_mgr.game_loaded.connect(func(gid: String) -> void: loaded_ids.append(gid))
	save_mgr.game_cleared.connect(func(gid: String) -> void: cleared_ids.append(gid))

	save_mgr.write_raw_section("sig_game", {"k": 1}, 2)
	save_mgr.read_raw_section("sig_game")
	save_mgr.clear_save("sig_game")

	assert_eq(saved_ids, ["sig_game"])
	assert_eq(loaded_ids, ["sig_game"])
	assert_eq(cleared_ids, ["sig_game"])


# --- GameStatsManager Tests ---

func test_record_and_get_history() -> void:
	stats_mgr.record("sudoku", {"time": 120.5, "difficulty": 2})
	stats_mgr.record("sudoku", {"time": 95.0, "difficulty": 2})
	var history: Array = stats_mgr.get_history("sudoku")
	assert_eq(history.size(), 2)
	assert_eq(history[0]["time"], 120.5)
	assert_eq(history[1]["time"], 95.0)


func test_history_capped_at_limit() -> void:
	for i in range(35):
		stats_mgr.record("test_game", {"index": i})
	var history: Array = stats_mgr.get_history("test_game")
	assert_eq(history.size(), 30)
	# Should have last 30 entries (indices 5-34)
	assert_eq(history[0]["index"], 5)
	assert_eq(history[29]["index"], 34)


func test_increment_counter() -> void:
	stats_mgr.increment_counter("game_a", "plays")
	stats_mgr.increment_counter("game_a", "plays")
	stats_mgr.increment_counter("game_a", "plays", 3)
	assert_eq(stats_mgr.get_counter("game_a", "plays"), 5)


func test_set_counter() -> void:
	stats_mgr.set_counter("game_a", "best_streak", 7)
	assert_eq(stats_mgr.get_counter("game_a", "best_streak"), 7)
	stats_mgr.set_counter("game_a", "best_streak", 12)
	assert_eq(stats_mgr.get_counter("game_a", "best_streak"), 12)


func test_get_counter_default_zero() -> void:
	assert_eq(stats_mgr.get_counter("nonexistent", "something"), 0)


func test_get_counters_returns_all() -> void:
	stats_mgr.increment_counter("game_a", "wins", 3)
	stats_mgr.increment_counter("game_a", "losses", 1)
	var counters: Dictionary = stats_mgr.get_counters("game_a")
	assert_eq(counters["wins"], 3)
	assert_eq(counters["losses"], 1)


func test_clear_removes_game_data() -> void:
	stats_mgr.record("game_a", {"score": 100})
	stats_mgr.increment_counter("game_a", "plays")
	stats_mgr.clear("game_a")
	assert_eq(stats_mgr.get_history("game_a"), [])
	assert_eq(stats_mgr.get_counter("game_a", "plays"), 0)


func test_games_are_independent() -> void:
	stats_mgr.record("game_a", {"val": 1})
	stats_mgr.record("game_b", {"val": 2})
	stats_mgr.increment_counter("game_a", "x", 5)
	assert_eq(stats_mgr.get_history("game_a").size(), 1)
	assert_eq(stats_mgr.get_history("game_b").size(), 1)
	assert_eq(stats_mgr.get_counter("game_b", "x"), 0)


func test_clear_all_removes_everything() -> void:
	stats_mgr.record("game_a", {"val": 1})
	stats_mgr.record("game_b", {"val": 2})
	stats_mgr.clear_all()
	assert_eq(stats_mgr.get_history("game_a"), [])
	assert_eq(stats_mgr.get_history("game_b"), [])
