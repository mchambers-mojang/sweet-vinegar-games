extends GutTest

const ACHIEVEMENTS_SCENE := preload("res://scenes/achievements.tscn")
const _TEST_ACHIEVEMENTS_PATH := "user://test_achievements_screen.cfg"
const _TEST_GAME_STATS_PATH := "user://test_achievements_screen_stats.cfg"

var _original_achievements_path: String
var _original_achievements_store: Object
var _original_stats_path: String
var _original_presenter: UnlockPresenter


class SilentPresenter extends UnlockPresenter:
	func present_unlock(_definition: Dictionary) -> void:
		pass


func before_all() -> void:
	_original_achievements_path = AchievementEngine.save_path
	_original_achievements_store = AchievementEngine._store
	_original_stats_path = GameStatsManager.save_path
	AchievementEngine.save_path = _TEST_ACHIEVEMENTS_PATH
	AchievementEngine._store = null
	GameStatsManager.save_path = _TEST_GAME_STATS_PATH
	# Keep real unlock signals without starting toast tweens that outlive the test.
	_original_presenter = AchievementEngine.get_node("UnlockPresenter")
	AchievementEngine.remove_child(_original_presenter)
	var presenter := SilentPresenter.new()
	presenter.name = "UnlockPresenter"
	AchievementEngine.add_child(presenter)
	AchievementEngine._ensure_presenter()


func after_all() -> void:
	AchievementEngine.get_node("UnlockPresenter").free()
	AchievementEngine.add_child(_original_presenter)
	AchievementEngine._ensure_presenter()
	AchievementEngine.save_path = _original_achievements_path
	AchievementEngine._store = _original_achievements_store
	AchievementEngine._init_progress_defaults()
	AchievementEngine._load_progress()
	GameStatsManager.save_path = _original_stats_path
	GameStatsManager._load_all()
	if FileAccess.file_exists(_TEST_ACHIEVEMENTS_PATH):
		DirAccess.remove_absolute(_TEST_ACHIEVEMENTS_PATH)
	if FileAccess.file_exists(_TEST_GAME_STATS_PATH):
		DirAccess.remove_absolute(_TEST_GAME_STATS_PATH)


func before_each() -> void:
	GameRegistry.begin_hub_visit()
	GameStatsManager.clear_all()
	AchievementEngine.reset_all_progress()


func after_each() -> void:
	GameRegistry.begin_hub_visit()
	AchievementEngine.reset_all_progress()
	GameStatsManager.clear_all()


func _instantiate_screen() -> CollectionPage:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var screen := ACHIEVEMENTS_SCENE.instantiate() as CollectionPage
	viewport.add_child(screen)
	return screen


func _button(parent: Node, caption: String) -> Button:
	for button: Button in parent.find_children("*", "Button", true, false):
		if button.accessibility_name.begins_with(caption) or button.text == caption:
			return button
	fail_test("Button not found: %s" % caption)
	return null


func _labels(parent: Node) -> Array[String]:
	var texts: Array[String] = []
	for label: Label in parent.find_children("*", "Label", true, false):
		texts.append(label.text)
	return texts


func test_fresh_overview_offers_visible_starters_and_categories_in_hub_order() -> void:
	var screen := _instantiate_screen()
	var summary := screen.columns.get_child(0)
	var labels := _labels(summary)
	assert_has(labels, "START HERE")
	assert_has(labels, "Getting Started")
	assert_has(labels, "Dedicated Player")
	assert_eq(summary.find_children("*", "Button", true, false).size(), 2)
	var list := screen.find_child("Categories", true, false)
	var categories: Array[String] = []
	for button: Button in list.find_children("*", "Button", true, false):
		categories.append(button.accessibility_name.get_slice(",", 0))
	assert_eq(categories, ["General", "Minesweeper", "Pipes", "Islands", "Tents & Trees", "Harbor", "Calcudoku", "Bridges", "Slitherlink", "Skyscrapers",
			"Charge Grid", "Domino Weave", "Aquarium", "Akari", "Sudoku", "Shikaku", "Crown Grid",
			"Eclipse Grid", "Number Path", "Blockudoku"])
	var aquarium := _button(list, "Aquarium").get_parent()
	var thumb := aquarium.find_children("*", "TextureRect", true, false).front() as TextureRect
	assert_eq(thumb.texture, GameRegistry.get_entry("aquarium").cover)
	var total := 0
	for category in categories:
		_button(screen.columns, category + ",").pressed.emit()
		var awards := screen.find_child("AwardList", true, false)
		total += awards.find_children("*", "Button", true, false).size()
		assert_has(_labels(screen.columns), category)
		screen.back_button.pressed.emit()
		await wait_process_frames(1)
	assert_eq(total, _public_award_count())


func _public_award_count() -> int:
	return AchievementCatalog.DEFINITIONS.values().filter(
			func(award: Dictionary) -> bool: return award.category != "Nonograms").size()


func test_beta_progress_appears_in_suggestions_and_totals_only_when_revealed() -> void:
	GameStatsManager.set_counter("nonograms", "games_won", 1)
	GameStatsManager.set_counter("nonograms", "current_streak", 4)
	AchievementEngine.check_stats()
	var screen := _instantiate_screen()
	assert_does_not_have(_labels(screen.columns), "Pixel Perfect")
	assert_has(_labels(screen.columns), "START HERE")
	var banner := screen.find_child("TrophyBanner", true, false) as Control
	assert_eq(banner.accessibility_name, "0 of %d unlocked, 0 Gold, 0 Silver, 0 Bronze" % _public_award_count())

	GameRegistry.reveal_for_visit(GameRegistry.get_entry("nonograms"))
	var revealed := _instantiate_screen()
	assert_has(_labels(revealed.columns), "Pixel Perfect")
	assert_eq(_button(revealed.columns, "Nonograms,").accessibility_name, "Nonograms, 1 of 4 unlocked")
	var full_banner := revealed.find_child("TrophyBanner", true, false) as Control
	assert_eq(full_banner.accessibility_name, "1 of %d unlocked, 0 Gold, 0 Silver, 1 Bronze" % AchievementCatalog.DEFINITIONS.size())


func test_almost_there_ranks_fractional_progress_and_opens_details() -> void:
	GameStatsManager.set_counter("general", "games_played", 11)
	GameStatsManager.set_counter("general", "games_won", 6)
	GameStatsManager.set_counter("general", "current_win_streak", 4)
	GameStatsManager.set_counter("sudoku", "games_won", 7)
	AchievementEngine.check_stats()
	var screen := _instantiate_screen()
	var summary := screen.columns.get_child(0)
	var labels := _labels(summary)
	assert_has(labels, "ALMOST THERE")
	assert_has(labels, "On a Roll")
	assert_gt(labels.find("Sudoku Regular"), labels.find("On a Roll"))
	assert_does_not_have(labels, "Dedicated Player")
	assert_does_not_have(labels, "Getting Started")
	_button(summary, "Sudoku Regular").pressed.emit()
	var detail := screen.get_node("%Detail")
	assert_true(detail.visible)
	assert_has(_labels(detail), "Sudoku · Silver")
	assert_has(_labels(detail), "7 / 10")
	_button(detail, "Done").pressed.emit()
	assert_false(detail.visible)
	assert_eq(screen.columns.get_child_count(), 2)


func test_portrait_drag_scrolls_through_cards_without_activating_them() -> void:
	var screen := _instantiate_screen()
	var viewport := screen.get_viewport()
	await wait_process_frames(3)
	assert_eq(screen.columns.columns, 1)
	for caption in ["Getting Started,", "General,"]:
		var start := _button(screen.columns, caption)
		var motion := GutInputFactory.mouse_motion(start.get_global_rect().get_center())
		var before := screen.scroll.scroll_vertical
		viewport.push_input(motion, true)
		viewport.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion = GutInputFactory.mouse_relative_motion(Vector2(0, -25), motion)
		viewport.push_input(motion, true)
		viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
		await wait_process_frames(2)
		assert_gt(screen.scroll.scroll_vertical, before)
		assert_false(screen.get_node("%Detail").visible)
		assert_not_null(screen.find_child("Categories", true, false))
	viewport.size = Vector2i(1280, 800)
	await wait_process_frames(3)
	assert_eq(screen.columns.columns, 2)
	assert_eq(screen.columns.get_child(0).position.y, screen.columns.get_child(1).position.y)


func test_hidden_detail_reveals_after_prerequisite_and_tracks_live_unlocks() -> void:
	var screen := _instantiate_screen()
	await wait_process_frames(3)
	screen.scroll.scroll_vertical = 250
	var previous_position := screen.scroll.scroll_vertical
	_button(screen.columns, "Aquarium,").pressed.emit()
	await wait_process_frames(2)
	assert_eq(screen.scroll.scroll_vertical, 0)
	var labels := _labels(screen.columns)
	assert_gt(labels.find("Deep Water"), labels.find("First Splash"))
	assert_gt(labels.find("Hidden achievement"), labels.find("Deep Water"))
	assert_does_not_have(labels, "In the Flow")
	_button(screen.columns, "Hidden achievement").pressed.emit()
	var detail := screen.get_node("%Detail")
	assert_has(_labels(detail), "Keep playing to reveal this achievement.")
	assert_does_not_have(_labels(detail), "Solve five Aquarium puzzles in a row.")
	assert_eq(detail.find_children("*", "ProgressBar", true, false).size(), 0)

	GameStatsManager.set_counter("aquarium", "games_won", 1)
	GameStatsManager.set_counter("aquarium", "current_streak", 3)
	AchievementEngine.check_stats()
	await wait_process_frames(2)
	assert_has(_labels(screen.columns), "1 of 3 unlocked")
	assert_has(_labels(detail), "In the Flow")
	assert_has(_labels(detail), "3 / 5")
	GameStatsManager.set_counter("aquarium", "current_streak", 4)
	GameStatsManager.record("aquarium", {"completed": true})
	AchievementEngine.check_stats()
	await wait_process_frames(2)
	assert_has(_labels(detail), "4 / 5")
	GameStatsManager.set_counter("aquarium", "current_streak", 5)
	GameStatsManager.set_counter("aquarium", "completed_s7", 1)
	AchievementEngine.check_stats()
	await wait_process_frames(2)
	assert_has(_labels(screen.columns), "3 of 3 unlocked")
	assert_true(_labels(detail).any(func(text: String) -> bool: return text.begins_with("Unlocked · ")))
	assert_has(_labels(detail), "Solve five Aquarium puzzles in a row.")
	_button(detail, "Close").pressed.emit()
	assert_false(detail.visible)
	screen.back_button.pressed.emit()
	await wait_process_frames(3)
	assert_eq(screen.scroll.scroll_vertical, previous_position)
	var banner := screen.find_child("TrophyBanner", true, false) as Control
	assert_eq(banner.accessibility_name, "3 of %d unlocked, 1 Gold, 1 Silver, 1 Bronze" % _public_award_count())
	assert_eq(_button(screen.columns, "Aquarium,").accessibility_name, "Aquarium, 3 of 3 unlocked")


func test_ordered_categories_includes_unlisted_fallback_category() -> void:
	var screen := _instantiate_screen()
	var sample: Array[Dictionary] = [
		{"category": "Number Path"},
		{"category": "Bonus Pack"},
		{"category": "Alpha Extra"},
	]
	var ordered: Array[String] = screen._get_ordered_categories(sample)

	assert_eq(ordered, ["Number Path", "Alpha Extra", "Bonus Pack"],
			"Unregistered categories follow available games deterministically")
