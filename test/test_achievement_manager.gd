extends GutTest

const AchievementScript := preload("res://scripts/autoload/achievement_engine.gd")
const _TEST_ACHIEVEMENTS_PATH := "user://test_achievements.cfg"
const _TEST_GAME_STATS_PATH := "user://test_game_stats.cfg"

var achievements: Node
var _original_stats_path: String


func before_all() -> void:
	_original_stats_path = GameStatsManager.save_path
	GameStatsManager.save_path = _TEST_GAME_STATS_PATH


func after_all() -> void:
	GameStatsManager.save_path = _original_stats_path
	GameStatsManager._load_all()
	if FileAccess.file_exists(_TEST_ACHIEVEMENTS_PATH):
		DirAccess.remove_absolute(_TEST_ACHIEVEMENTS_PATH)
	if FileAccess.file_exists(_TEST_GAME_STATS_PATH):
		DirAccess.remove_absolute(_TEST_GAME_STATS_PATH)


func before_each() -> void:
	GameStatsManager.clear_all()
	achievements = Node.new()
	achievements.set_script(AchievementScript)
	achievements.save_path = _TEST_ACHIEVEMENTS_PATH
	add_child_autofree(achievements)
	achievements.reset_all_progress()


func after_each() -> void:
	if is_instance_valid(achievements):
		achievements.reset_all_progress()
	GameStatsManager.clear_all()
	var toast_layer: Node = get_tree().root.get_node_or_null("AchievementToastLayer")
	if toast_layer:
		toast_layer.queue_free()


func test_snapshot_includes_categories_with_general_first() -> void:
	var snapshot: Array[Dictionary] = achievements.get_achievement_snapshot()
	assert_eq(snapshot.size(), AchievementScript.ACHIEVEMENT_DEFINITIONS.size())

	var categories: Array[String] = []
	for achievement in snapshot:
		var category: String = str(achievement.get("category", ""))
		if not categories.has(category):
			categories.append(category)
	assert_eq(categories.front(), "General")
	assert_eq(categories.size(), AchievementCatalog.CATEGORY_ORDER.size())
	for i in categories.size():
		assert_eq(AchievementCatalog.CATEGORY_ORDER[categories[i]], i, categories[i])


func test_nonograms_unlock_is_saved_and_shows_a_toast_on_a_fresh_visit() -> void:
	GameRegistry.begin_hub_visit()
	GameStatsManager.increment_counter("nonograms", "games_won")
	achievements.check_stats()
	var saved := AchievementStore.new(_TEST_ACHIEVEMENTS_PATH).load_progress()
	assert_true(saved.nonograms_first_win.unlocked)
	var presenter := achievements.get_node("UnlockPresenter") as UnlockPresenter
	assert_not_null(presenter._toast_layer)


func test_result_medals_also_queue_one_toast_each_without_replacing_an_active_unlock() -> void:
	var medals: Array[String] = []
	var collect := func(award: Dictionary) -> void: medals.append(award.id)
	watch_signals(achievements)
	GameStatsManager.increment_counter("general", "games_played")
	achievements.check_stats()
	var presenter := achievements.get_node("UnlockPresenter") as UnlockPresenter
	var first := presenter._active_toast
	assert_not_null(first)
	GameStatsManager.increment_counter("charge_grid", "games_won")
	achievements.check_stats(collect)
	achievements.check_stats(collect)
	achievements.track("blockudoku.clear_count", 3, collect)
	assert_eq(medals, ["charge_grid_first_win", "blockudoku_clear_three"])
	assert_signal_emit_count(achievements, "platform_unlock_requested", 3)
	assert_same(presenter._active_toast, first)
	for id in medals:
		presenter._active_toast.dismissed.emit()
		await wait_process_frames(2)
		assert_not_null(presenter._active_toast)
		if not presenter._active_toast:
			return
		assert_eq(presenter._active_toast._definition.id, id)
	assert_true(presenter._toast_queue.is_empty())


func test_sudoku_win_tracking_unlocks_difficulty_and_time_achievements() -> void:
	GameStatsManager.increment_counter("general", "games_played")
	GameStatsManager.increment_counter("general", "games_won")
	GameStatsManager.increment_counter("general", "current_win_streak")
	GameStatsManager.increment_counter("sudoku", "games_won")
	GameStatsManager.increment_counter("sudoku", "perfect_wins")
	GameStatsManager.increment_counter("sudoku", "wins_under_300s")
	GameStatsManager.increment_counter("sudoku", "wins_under_180s")
	GameStatsManager.increment_counter("sudoku", "won_d3")
	GameStatsManager.increment_counter("sudoku", "won_d4")
	achievements.track("general.game_started.sudoku")
	achievements.check_stats()

	assert_true(bool(_get_achievement("first_game").get("unlocked", false)))
	assert_true(bool(_get_achievement("sudoku_no_errors").get("unlocked", false)))
	assert_true(bool(_get_achievement("sudoku_evil_win").get("unlocked", false)))
	assert_true(bool(_get_achievement("sudoku_under_5").get("unlocked", false)))
	assert_true(bool(_get_achievement("sudoku_under_3").get("unlocked", false)))
	assert_eq(int(_get_achievement("sudoku_10_wins").get("current_value", 0)), 1)


func test_hard_puzzle_rewards_require_the_matching_game_and_variant() -> void:
	GameStatsManager.increment_counter("crown_grid", "completed_t2")
	GameStatsManager.increment_counter("charge_grid", "games_won")
	achievements.check_stats()
	assert_true(_get_achievement("charge_grid_first_win").unlocked)
	assert_false(_get_achievement("charge_grid_hard_win").unlocked)
	assert_false(_get_achievement("crown_grid_double_hard").unlocked)

	GameStatsManager.increment_counter("charge_grid", "completed_t2")
	GameStatsManager.increment_counter("crown_grid", "completed_double_t2")
	achievements.check_stats()
	assert_true(_get_achievement("charge_grid_hard_win").unlocked)
	assert_true(_get_achievement("crown_grid_double_hard").unlocked)


func test_blockudoku_tracking_unlocks_score_and_clear_achievements() -> void:
	GameStatsManager.increment_counter("blockudoku", "games_completed")
	GameStatsManager.set_counter("blockudoku", "high_score", 1200)
	achievements.check_stats()

	GameStatsManager.increment_counter("blockudoku", "total_clears", 4)
	achievements.track("blockudoku.clear_count", 4)
	achievements.check_stats()
	GameStatsManager.increment_counter("blockudoku", "total_clears", 196)
	achievements.check_stats()

	assert_true(bool(_get_achievement("blockudoku_first_game").get("unlocked", false)))
	assert_true(bool(_get_achievement("blockudoku_score_100").get("unlocked", false)))
	assert_true(bool(_get_achievement("blockudoku_score_500").get("unlocked", false)))
	assert_true(bool(_get_achievement("blockudoku_score_1000").get("unlocked", false)))
	assert_true(bool(_get_achievement("blockudoku_clear_three").get("unlocked", false)))
	assert_true(bool(_get_achievement("blockudoku_clear_four").get("unlocked", false)))
	assert_true(bool(_get_achievement("blockudoku_50_clears").get("unlocked", false)))
	assert_true(bool(_get_achievement("blockudoku_200_clears").get("unlocked", false)))


func test_blockudoku_score_thresholds_do_not_unlock_below_required_high_score() -> void:
	GameStatsManager.set_counter("blockudoku", "high_score", 5)
	achievements.check_stats()

	assert_false(bool(_get_achievement("blockudoku_score_100").get("unlocked", false)))
	assert_false(bool(_get_achievement("blockudoku_score_500").get("unlocked", false)))
	assert_false(bool(_get_achievement("blockudoku_score_1000").get("unlocked", false)))


func test_shikaku_and_general_streaks_unlock_and_reset() -> void:
	for i in 10:
		GameStatsManager.increment_counter("general", "games_won")
		GameStatsManager.set_counter("general", "current_win_streak", i + 1)
		GameStatsManager.increment_counter("shikaku", "games_won")
		GameStatsManager.increment_counter("shikaku", "completed_s5")
		GameStatsManager.increment_counter("shikaku", "wins_under_60s")
		GameStatsManager.set_counter("shikaku", "current_streak", i + 1)
		achievements.check_stats()

	assert_true(bool(_get_achievement("streak_5").get("unlocked", false)))
	assert_true(bool(_get_achievement("shikaku_first_win").get("unlocked", false)))
	assert_true(bool(_get_achievement("shikaku_5x5_win").get("unlocked", false)))
	assert_true(bool(_get_achievement("shikaku_under_60").get("unlocked", false)))
	assert_true(bool(_get_achievement("shikaku_streak_5").get("unlocked", false)))

	GameStatsManager.set_counter("general", "current_win_streak", 0)
	achievements.check_stats()
	assert_eq(int(_get_achievement("streak_15").get("current_value", 0)), 0)


func _get_achievement(achievement_id: String) -> Dictionary:
	var snapshot: Array[Dictionary] = achievements.get_achievement_snapshot()
	for achievement in snapshot:
		if str(achievement.get("id", "")) == achievement_id:
			return achievement
	return {}
