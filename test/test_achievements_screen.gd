extends GutTest

const ACHIEVEMENTS_SCENE := preload("res://scenes/achievements.tscn")
const _TEST_ACHIEVEMENTS_PATH := "user://test_achievements_screen.cfg"
const _TEST_GAME_STATS_PATH := "user://test_achievements_screen_stats.cfg"

var _original_achievements_path: String
var _original_achievements_store: Object
var _original_stats_path: String


func before_all() -> void:
	_original_achievements_path = AchievementEngine.save_path
	_original_achievements_store = AchievementEngine._store
	_original_stats_path = GameStatsManager.save_path
	AchievementEngine.save_path = _TEST_ACHIEVEMENTS_PATH
	AchievementEngine._store = null
	GameStatsManager.save_path = _TEST_GAME_STATS_PATH


func after_all() -> void:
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
	GameStatsManager.clear_all()
	AchievementEngine.reset_all_progress()


func after_each() -> void:
	AchievementEngine.reset_all_progress()
	GameStatsManager.clear_all()
	var toast_layer: Node = get_tree().root.get_node_or_null("AchievementToastLayer")
	if toast_layer:
		toast_layer.queue_free()


func _instantiate_screen() -> Control:
	var screen := ACHIEVEMENTS_SCENE.instantiate() as Control
	add_child_autofree(screen)
	return screen


func _extract_sections(screen: Control) -> Array[Dictionary]:
	var list := screen.achievements_list as VBoxContainer
	var children: Array[Node] = list.get_children()
	var sections: Array[Dictionary] = []
	var i := 0
	while i + 1 < children.size():
		var header := children[i] as Button
		var section_margin := children[i + 1] as MarginContainer
		if header != null and section_margin != null:
			sections.append({
				"header": header,
				"margin": section_margin,
				"category": _category_from_header(header.text),
			})
			i += 2
		else:
			i += 1
	return sections


func _category_from_header(header_text: String) -> String:
	var trimmed := header_text.trim_prefix("▼ ").trim_prefix("▶ ")
	var paren_idx := trimmed.rfind(" (")
	if paren_idx >= 0:
		return trimmed.substr(0, paren_idx)
	return trimmed


func test_renders_all_categories_in_catalog_order() -> void:
	var screen := _instantiate_screen()
	var sections := _extract_sections(screen)

	var expected_categories: Array[String] = [
		"General",
		"Sudoku",
		"Blockudoku",
		"Shikaku",
		"Crown Grid",
		"Eclipse Grid",
		"Number Path",
		"Akari",
		"Aquarium",
	]
	var rendered_categories: Array[String] = []
	var total_rows := 0
	for section in sections:
		rendered_categories.append(str(section["category"]))
		var header := section["header"] as Button
		var margin := section["margin"] as MarginContainer
		assert_true(header.text.begins_with("▼ "),
				"%s should default to expanded indicator" % section["category"])
		assert_true(margin.visible,
				"%s section container should default to visible" % section["category"])
		var section_box := margin.get_child(0) as VBoxContainer
		assert_not_null(section_box)
		total_rows += section_box.get_child_count()

	assert_eq(rendered_categories, expected_categories,
			"AchievementsScreen must render all categories in AchievementCatalog.CATEGORY_ORDER")
	assert_eq(total_rows, AchievementCatalog.DEFINITIONS.size(),
			"Every catalog achievement must be rendered across the category sections")


func test_collapse_and_expand_category_sections() -> void:
	var screen := _instantiate_screen()

	var crown_header: Button = null
	for section in _extract_sections(screen):
		if section["category"] == "Crown Grid":
			crown_header = section["header"] as Button
			break
	assert_not_null(crown_header, "Crown Grid header button must exist")

	# Collapse Crown Grid via its header button
	crown_header.pressed.emit()
	var after_collapse := _extract_sections(screen)
	var crown_collapsed_header: Button = null
	for section in after_collapse:
		var header := section["header"] as Button
		var margin := section["margin"] as MarginContainer
		if section["category"] == "Crown Grid":
			crown_collapsed_header = header
			assert_true(header.text.begins_with("▶ Crown Grid ("),
					"Collapsed header must show ▶ indicator")
			assert_false(margin.visible,
					"Collapsed section container must be hidden")
		else:
			assert_true(margin.visible,
					"Collapsing Crown Grid must not affect %s" % section["category"])

	assert_not_null(crown_collapsed_header)
	# Expand Crown Grid again via its new header button
	crown_collapsed_header.pressed.emit()
	for section in _extract_sections(screen):
		if section["category"] == "Crown Grid":
			var header := section["header"] as Button
			var margin := section["margin"] as MarginContainer
			assert_true(header.text.begins_with("▼ Crown Grid ("),
					"Re-expanded header must show ▼ indicator")
			assert_true(margin.visible,
					"Re-expanded section container must be visible")

	await wait_process_frames(1)


func test_ordered_categories_includes_unlisted_fallback_category() -> void:
	var screen := _instantiate_screen()
	var sample: Array[Dictionary] = [
		{"category": "Number Path"},
		{"category": "Bonus Pack"},
		{"category": "Alpha Extra"},
	]
	var ordered: Array[String] = screen._get_ordered_categories(sample)

	var expected: Array[String] = [
		"General",
		"Sudoku",
		"Blockudoku",
		"Shikaku",
		"Crown Grid",
		"Eclipse Grid",
		"Number Path",
		"Akari",
		"Aquarium",
		"Alpha Extra",
		"Bonus Pack",
	]
	assert_eq(ordered, expected,
			"Catalog categories stay in CATEGORY_ORDER with extra categories appended deterministically")


func test_sort_achievements_uses_catalog_tier_order() -> void:
	var screen := _instantiate_screen()
	var items: Array[Dictionary] = [
		{"id": "g_1", "tier": "Gold"},
		{"id": "b_2", "tier": "Bronze"},
		{"id": "s_1", "tier": "Silver"},
		{"id": "b_1", "tier": "Bronze"},
	]
	screen._sort_achievements(items)

	var ids := items.map(func(item: Dictionary) -> String: return str(item["id"]))
	assert_eq(ids, ["b_1", "b_2", "s_1", "g_1"],
			"Achievements must sort by AchievementCatalog.TIER_ORDER then id")
