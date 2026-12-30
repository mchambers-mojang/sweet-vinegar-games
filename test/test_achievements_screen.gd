extends GutTest

const ACHIEVEMENTS_SCENE := preload("res://scenes/achievements.tscn")
const _TEST_ACHIEVEMENTS_PATH := "user://test_achievements_screen.cfg"
const _TEST_GAME_STATS_PATH := "user://test_achievements_screen_stats.cfg"

var _original_achievements_path: String
var _original_achievements_store: Object
var _original_stats_path: String
var _original_presenter: UnlockPresenter


class SilentPresenter extends UnlockPresenter:
	func present_unlock(_definition: Dictionary, _on_result := Callable()) -> void:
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
	var expected: Array[String] = ["General"]
	for entry in GameRegistry.ENTRIES:
		if entry.unlock_rule.is_empty():
			expected.append(entry.title)
	assert_eq(categories, expected)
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
	assert_eq(total, AchievementCatalog.DEFINITIONS.size())


func test_nonograms_progress_appears_in_suggestions_and_totals_on_a_fresh_visit() -> void:
	GameStatsManager.set_counter("nonograms", "games_won", 1)
	GameStatsManager.set_counter("nonograms", "current_streak", 4)
	AchievementEngine.check_stats()
	var screen := _instantiate_screen()
	assert_has(_labels(screen.columns), "Pixel Perfect")
	assert_eq(_button(screen.columns, "Nonograms,").accessibility_name, "Nonograms, 1 of 4 unlocked")
	var banner := screen.find_child("TrophyBanner", true, false) as Control
	assert_eq(banner.accessibility_name, "1 of %d unlocked, 0 Gold, 0 Silver, 1 Bronze" % AchievementCatalog.DEFINITIONS.size())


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
	assert_eq(screen.get_node("%DetailCard").scale, Vector2.ONE, "A live refresh settles rather than replaying the entrance")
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
	assert_eq(screen.scroll.get_child(0).position.y, -float(previous_position),
			"The visible overview must already match the restored scrollbar before another drag")
	var banner := screen.find_child("TrophyBanner", true, false) as Control
	assert_eq(banner.accessibility_name, "3 of %d unlocked, 1 Gold, 1 Silver, 1 Bronze" % AchievementCatalog.DEFINITIONS.size())
	assert_eq(_button(screen.columns, "Aquarium,").accessibility_name, "Aquarium, 3 of 3 unlocked")


func test_back_from_a_short_category_keeps_the_visible_row_on_the_first_drag() -> void:
	var screen := _instantiate_screen()
	await wait_process_frames(4)
	var row := _button(screen.columns, "Aquarium,")
	screen.scroll.ensure_control_visible(row)
	await wait_process_frames(3)
	var y := row.global_position.y
	row.pressed.emit()
	await wait_process_frames(4)
	screen.back_button.pressed.emit()
	await wait_process_frames(4)
	row = _button(screen.columns, "Aquarium,")
	assert_almost_eq(row.global_position.y, y, 1.0)
	var vp := screen.get_viewport()
	var motion := GutInputFactory.mouse_motion(screen.scroll.get_global_rect().get_center())
	vp.push_input(motion, true)
	vp.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion = GutInputFactory.mouse_relative_motion(Vector2(0, -20), motion)
	vp.push_input(motion, true)
	vp.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	await wait_process_frames(2)
	assert_almost_eq(row.global_position.y, y - 20.0, 1.0)


func test_back_from_a_scrolled_category_restores_the_top_of_the_overview() -> void:
	var screen := _instantiate_screen()
	await wait_process_frames(3)
	_button(screen.columns, "General,").pressed.emit()
	await wait_process_frames(3)
	screen.scroll.scroll_vertical = 120
	await wait_process_frames(2)
	assert_gt(screen.scroll.scroll_vertical, 0)
	screen.back_button.pressed.emit()
	await wait_process_frames(3)
	assert_eq(screen.scroll.scroll_vertical, 0)
	assert_eq(screen.scroll.get_child(0).position.y, 0.0)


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


func test_long_details_fit_small_phones_and_keep_dismissal_reachable() -> void:
	var screen := _instantiate_screen()
	screen.get_viewport().size = Vector2i(320, 568)
	var award: Dictionary = AchievementEngine.get_achievement_snapshot().front()
	award.is_visible = true
	award.title = "An achievement with a long title that wraps across several lines"
	award.description = "Keep solving puzzles and exploring the Collection. ".repeat(12)
	screen._show_detail(award)
	await wait_process_frames(6)
	var detail := screen.get_node("%DetailCard") as Control
	assert_true(screen.get_viewport().get_visible_rect().encloses(detail.get_global_rect()))
	var scroll := screen.get_node("%DetailScroll") as ScrollContainer
	assert_gt(scroll.get_v_scroll_bar().max_value, scroll.size.y)
	var done := _button(detail, "Done")
	assert_true(detail.get_global_rect().encloses(done.get_global_rect()), "Dismissal stays outside the scrolling content")
	assert_false(scroll.get_global_rect().intersects(done.get_global_rect()))
	done.pressed.emit()
	assert_false(screen.get_node("%Detail").visible)


func test_reduced_motion_opens_details_without_scale_or_sparkle_animation() -> void:
	var reduced := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = true
	var screen := _instantiate_screen()
	var award: Dictionary = AchievementEngine.get_achievement_snapshot().front()
	award.unlocked = true
	screen._show_detail(award)
	assert_eq(screen.get_node("%DetailCard").scale, Vector2.ONE)
	assert_eq(screen.get_node("%DetailCard").modulate.a, 1.0)
	assert_null(screen._detail_tween)
	var banner := screen.find_child("TrophyBanner", true, false)
	assert_null(banner._reveal_tween)
	var medal := screen.get_node("%DetailContent").get_child(0)
	assert_null(medal._reveal_tween)
	PlatformSettings.reduce_motion = reduced
