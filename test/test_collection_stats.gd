extends GutTest

const COLLECTION_STATS_SCENE := preload("res://scenes/collection_stats.tscn")
const GAME_PICKER_SCENE := preload("res://scenes/game_picker.tscn")
const _TimeHistoryGraph := preload("res://scripts/ui/time_history_graph.gd")
const _TEST_SETTINGS_PATH := "user://test_collection_stats_settings.cfg"

var _orig_settings_path: String
var _orig_mode: String
var _orig_palettes: Array
var _orig_palette_index: int
var _mounted_nodes: Array[Node] = []


class MockStatsStore:
	signal stats_recorded(game_id: String)
	signal stats_cleared(game_id: String)

	var counters: Dictionary = {}
	var histories: Dictionary = {}

	func set_counter(game_id: String, key: String, value: int) -> void:
		if not counters.has(game_id):
			counters[game_id] = {}
		counters[game_id][key] = value

	func get_counter(game_id: String, key: String) -> int:
		if not counters.has(game_id):
			return 0
		return int(counters[game_id].get(key, 0))

	func get_counters(game_id: String) -> Dictionary:
		if not counters.has(game_id):
			return {}
		return (counters[game_id] as Dictionary).duplicate()

	func record(game_id: String, entry: Variant) -> void:
		if not histories.has(game_id):
			histories[game_id] = []
		histories[game_id].append(entry)
		stats_recorded.emit(game_id)

	func get_history(game_id: String) -> Array:
		if not histories.has(game_id):
			return []
		return (histories[game_id] as Array).duplicate()

	func clear(game_id: String) -> void:
		counters[game_id] = {}
		histories[game_id] = []
		stats_cleared.emit(game_id)


func before_each() -> void:
	_orig_settings_path = PlatformSettings.save_path
	_orig_mode = AppTheme.palette.get_mode()
	_orig_palettes = AppTheme.palette.custom_palettes.duplicate(true)
	_orig_palette_index = AppTheme.palette.active_custom_palette_index
	if FileAccess.file_exists(_TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(_TEST_SETTINGS_PATH)
	PlatformSettings.save_path = _TEST_SETTINGS_PATH


func after_each() -> void:
	for node in _mounted_nodes:
		if is_instance_valid(node):
			node.free()
	_mounted_nodes.clear()
	AppTheme.palette.custom_palettes = _orig_palettes.duplicate(true)
	AppTheme.palette.active_custom_palette_index = _orig_palette_index
	if AppTheme.palette.get_mode() != _orig_mode:
		AppTheme.set_theme_mode(_orig_mode)
	PlatformSettings.save_path = _orig_settings_path
	if FileAccess.file_exists(_TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(_TEST_SETTINGS_PATH)


func _mount_screen(mock: MockStatsStore, vp_size := Vector2i(390, 844), nav_fn := Callable()) -> CollectionStatsScreen:
	var viewport := SubViewport.new()
	viewport.size = vp_size
	add_child(viewport)
	_mounted_nodes.append(viewport)
	var screen := COLLECTION_STATS_SCENE.instantiate() as CollectionStatsScreen
	screen._stats = mock
	if nav_fn.is_valid():
		screen._navigate_fn = nav_fn
	viewport.add_child(screen)
	return screen


func _populated_mock() -> MockStatsStore:
	var mock := MockStatsStore.new()

	# Sudoku: timed puzzle, not hintless-tracked
	mock.set_counter("sudoku", "games_started", 10)
	mock.set_counter("sudoku", "games_won", 8)
	mock.set_counter("sudoku", "best_streak", 5)
	mock.set_counter("sudoku", "best_d0", 45000)
	mock.record("sudoku", {"type": "completion", "difficulty": 0, "rule_set": 0, "time": 45.0})
	mock.record("sudoku", {"type": "completion", "difficulty": 1, "rule_set": 0, "time": 65.0})

	# Minesweeper: timed puzzle, hintless-tracked
	mock.set_counter("minesweeper", "games_started", 6)
	mock.set_counter("minesweeper", "games_won", 4)
	mock.set_counter("minesweeper", "unassisted_wins", 3)
	mock.set_counter("minesweeper", "best_streak", 4)
	mock.set_counter("minesweeper", "best_s6", 28500)
	mock.record("minesweeper", {"type": "completion", "size": 6, "time": 32.0, "hints_used": 1})
	mock.record("minesweeper", {"type": "completion", "size": 6, "time": 28.5, "hints_used": 0})

	# Akari: timed puzzle, hintless-tracked with 0 unassisted wins (must count in denominator)
	mock.set_counter("akari", "games_started", 2)
	mock.set_counter("akari", "games_won", 2)
	mock.set_counter("akari", "best_streak", 2)
	mock.record("akari", {"type": "completion", "size": 7, "time": 50.0, "hints_used": 2})
	mock.record("akari", {"type": "completion", "size": 7, "time": 40.0, "hints_used": 1})

	# Blockudoku: score-based game (best_turns must never be treated as a solve time)
	mock.set_counter("blockudoku", "games_played", 5)
	mock.set_counter("blockudoku", "games_completed", 4)
	mock.set_counter("blockudoku", "high_score", 420)
	mock.set_counter("blockudoku", "best_turns", 35)
	mock.record("blockudoku", {"type": "game_over", "score": 300, "turns": 22})
	mock.record("blockudoku", {"type": "game_over", "score": 420, "turns": 35})

	# Carom remains excluded from public collection totals.
	mock.set_counter("carom", "games_started", 99)
	mock.set_counter("carom", "games_won", 99)

	return mock


func _labels(root: Node) -> Array[String]:
	var out: Array[String] = []
	for lbl: Label in root.find_children("*", "Label", true, false):
		out.append(lbl.text)
	return out


func _composited_surface_color(node: Node, base_bg: Color) -> Color:
	var ancestors: Array[PanelContainer] = []
	var cur: Node = node.get_parent()
	while cur != null:
		if cur is PanelContainer:
			ancestors.append(cur as PanelContainer)
		if cur is CollectionPage:
			break
		cur = cur.get_parent()
	ancestors.reverse()
	var surface := base_bg
	for panel in ancestors:
		if panel is CollectionPage:
			continue
		var box := panel.get_theme_stylebox("panel")
		if box is StyleBoxFlat:
			var fill := (box as StyleBoxFlat).bg_color
			if fill.a > 0.0:
				surface = surface.blend(fill)
	return surface


func test_empty_state_renders_zero_headline_and_browse_cta() -> void:
	var nav_calls: Array[String] = []
	var mock := MockStatsStore.new()
	var screen := _mount_screen(mock, Vector2i(390, 844), func(path: String, _setup: Callable) -> void:
		nav_calls.append(path)
	)
	await wait_process_frames(2)

	var summary := screen.get_summary()
	assert_eq(summary["total_solved"], 0)
	assert_eq(summary["total_started"], 0)
	assert_lt(float(summary["completion_rate"]), 0.0)
	assert_lt(float(summary["hintless_rate"]), 0.0)
	assert_eq(summary["best_streak"], 0)
	assert_true((summary["games"] as Array).is_empty())

	var texts := _labels(screen.columns)
	assert_has(texts, "No puzzles completed yet")
	assert_has(texts, "Puzzles Solved")
	assert_has(texts, "Games Started")
	assert_has(texts, "--")

	assert_null(screen.find_child("SolveTimeGraph", true, false),
		"Empty state must not render a solve-time graph")

	var cta := screen.find_child("BrowseGamesButton", true, false) as Button
	assert_not_null(cta, "Empty state must render Browse Games CTA")
	assert_gte(cta.custom_minimum_size.y, 44.0)
	cta.pressed.emit()
	assert_eq(nav_calls, [Scenes.GAME_PICKER])


func test_multi_game_aggregation_computes_accurate_totals_rates_and_rankings() -> void:
	var mock := _populated_mock()
	var screen := _mount_screen(mock)
	await wait_process_frames(2)

	var s := screen.get_summary()
	assert_eq(s["total_solved"], 14, "Total solved sums public puzzle wins only")
	assert_eq(s["total_started"], 23, "Total started sums public games_started and Blockudoku games_played")
	assert_eq(s["total_completed"], 18)
	assert_almost_eq(float(s["completion_rate"]), 18.0 / 23.0 * 100.0, 0.01)
	assert_almost_eq(float(s["total_solve_time"]), 260.5, 0.01)
	assert_eq(s["timed_solve_count"], 6)
	assert_eq(s["hintless_wins"], 3)
	assert_eq(s["hintless_tracked_wins"], 6,
		"Hintless denominator includes tracked games even at 0 unassisted wins, excluding untracked games")
	assert_almost_eq(float(s["hintless_rate"]), 50.0, 0.01)
	assert_eq(s["best_streak"], 5)
	assert_eq(s["best_streak_game"], "Sudoku")

	var games: Array = s["games"]
	var ranked_ids: Array[String] = []
	for g in games:
		ranked_ids.append(str(g["id"]))
	assert_eq(ranked_ids, ["sudoku", "minesweeper", "akari", "blockudoku"])

	assert_eq(games[0]["summary_text"], "Best 00:45 · Last 01:05")
	assert_eq(games[1]["summary_text"], "Best 00:28")
	assert_eq(games[3]["summary_text"], "High 420 pts")

	var texts := _labels(screen.columns)
	assert_has(texts, "14")
	assert_has(texts, "23")
	assert_has(texts, "78%")
	assert_has(texts, "04:20")
	assert_has(texts, "50%")
	assert_has(texts, "5")

	var graph := screen.find_child("SolveTimeGraph", true, false)
	assert_not_null(graph, "Populated timed history must render _TimeHistoryGraph")
	assert_eq(graph.get_script(), _TimeHistoryGraph)
	var timeline := screen.find_child("RecentTimeline", true, false)
	assert_not_null(timeline)
	assert_gt(timeline.get_child_count(), 0)


func test_recent_solves_distinguish_variants_from_legacy_games_of_the_same_size() -> void:
	var mock := MockStatsStore.new()
	for id in ["pipes", "shikaku"]:
		mock.set_counter(id, "games_won", 2)
	mock.record("pipes", {"type": "completion", "time": 30.0, "size": 6})
	mock.record("pipes", {"type": "completion", "time": 35.0, "size": 6, "rule_set": PipesPuzzle.RULE_SPLIT, "hints_used": 1})
	mock.record("shikaku", {"type": "completion", "time": 40.0, "grid_size": 7})
	mock.record("shikaku", {"type": "completion", "time": 45.0, "grid_size": 7, "mode": ShikakuLogic.RULE_SET_PERIMETERS})
	var screen := _mount_screen(mock)
	await wait_process_frames(2)
	var details: Array[String] = []
	for solve in screen.get_summary().recent_solves:
		details.append(solve.detail)
	assert_has(details, "6×6")
	assert_has(details, "Split Circuit 6×6 · 1 hint")
	assert_has(details, "7×7")
	assert_has(details, "Perimeters 7×7")


func test_nonograms_progress_counts_in_collection_stats() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("nonograms", "games_started", 15)
	mock.set_counter("nonograms", "games_won", 12)
	mock.set_counter("nonograms", "unassisted_wins", 9)
	mock.record("nonograms", {"type": "completion", "size": 10, "time": 99.0, "hints_used": 0})
	var screen := _mount_screen(mock)
	var summary := screen.get_summary()
	assert_eq(summary.total_started, 15)
	assert_eq(summary.total_solved, 12)
	assert_eq(summary.hintless_wins, 9)
	assert_eq(summary.total_solve_time, 99.0)
	assert_not_null(screen.find_child("GameRow_nonograms", true, false))


func test_legacy_completed_buckets_started_only_games_and_hour_formatting() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("shikaku", "games_started", 4)
	mock.set_counter("shikaku", "completed_s5", 2)
	mock.set_counter("shikaku", "completed_shapes_s5", 1)
	mock.set_counter("bridges", "games_started", 2)

	var screen := _mount_screen(mock)
	await wait_process_frames(2)

	var s := screen.get_summary()
	assert_eq(s["total_solved"], 3, "Falls back to completed_* buckets when games_won is absent")
	assert_eq(s["total_started"], 6)
	assert_eq(CollectionStatsScreen.format_total_time(3725.0), "1h 02m")
	assert_eq(CollectionStatsScreen.format_total_time(0.0), "--")

	var texts := _labels(screen.columns)
	assert_has(texts, "No recent solves yet")
	assert_has(texts, "2 started · No wins yet")


func test_row_navigation_opens_game_stats_and_sets_return_scene() -> void:
	var nav_calls: Array[Dictionary] = []
	var mock := _populated_mock()
	var screen := _mount_screen(mock, Vector2i(390, 844), func(path: String, setup: Callable) -> void:
		nav_calls.append({"path": path, "setup": setup})
	)
	await wait_process_frames(2)

	var sudoku_row := screen.find_child("GameRow_sudoku", true, false) as Button
	var blockudoku_row := screen.find_child("GameRow_blockudoku", true, false) as Button
	assert_not_null(sudoku_row)
	assert_not_null(blockudoku_row)
	assert_gte(sudoku_row.get_parent().custom_minimum_size.y, 44.0)

	sudoku_row.pressed.emit()
	blockudoku_row.pressed.emit()

	assert_eq(nav_calls.size(), 2)
	assert_eq(nav_calls[0]["path"], GameRegistry.get_entry("sudoku").stats_scene_path)
	assert_eq(nav_calls[0]["path"], Scenes.SUDOKU_STATS)
	assert_eq(nav_calls[1]["path"], GameRegistry.get_entry("blockudoku").stats_scene_path)
	assert_eq(nav_calls[1]["path"], Scenes.BLOCKUDOKU_STATS)

	# Verify setup callback configures GameStatsScreen.return_scene back to Collection Stats
	var dest := load(Scenes.SUDOKU_STATS).instantiate() as GameStatsScreen
	dest._stats = MockStatsStore.new()
	add_child(dest)
	_mounted_nodes.append(dest)
	(nav_calls[0]["setup"] as Callable).call(dest)
	assert_eq(dest.return_scene, Scenes.COLLECTION_STATS)

	# Back button returns to Hub
	screen.back_button.pressed.emit()
	assert_eq(nav_calls[-1]["path"], Scenes.GAME_PICKER)


func test_hub_tabs_expose_stats_and_fit_portrait_viewport_with_accessible_targets() -> void:
	var mock := _populated_mock()
	var screen := _mount_screen(mock, Vector2i(390, 844))
	await wait_process_frames(3)

	var footer := screen.get_node("%Footer") as HBoxContainer
	assert_true(footer.visible)
	var stats_tab := footer.get_node("StatsButton") as Button
	assert_not_null(stats_tab)
	assert_true(stats_tab.button_pressed, "Stats tab must be active on CollectionStatsScreen")

	for tab: Button in footer.get_children():
		var rect := tab.get_global_rect()
		assert_gte(rect.size.x, 44.0, "Tab %s width >= 44px" % tab.name)
		assert_gte(rect.size.y, 44.0, "Tab %s height >= 44px" % tab.name)
		assert_lte(rect.end.x, 390.5, "Tab %s must fit within 390px portrait width" % tab.name)
		assert_lte(rect.end.y, 844.5, "Tab %s must fit within 844px portrait height" % tab.name)

	# Verify Hub also exposes StatsButton in Footer
	var hub_vp := SubViewport.new()
	hub_vp.size = Vector2i(390, 844)
	add_child(hub_vp)
	_mounted_nodes.append(hub_vp)
	var was_setup := PlayerIdentity.is_setup_complete
	PlayerIdentity.is_setup_complete = true
	var hub := GAME_PICKER_SCENE.instantiate()
	hub_vp.add_child(hub)
	PlayerIdentity.is_setup_complete = was_setup
	await wait_process_frames(2)
	assert_not_null(hub.stats_button)
	assert_gte(hub.stats_button.get_global_rect().size.y, 44.0)


func test_menu_scroll_mouse_filter_pass_and_portrait_drag_scrolling() -> void:
	var mock := _populated_mock()
	# Populate extra public games so content overflows portrait height cleanly
	for gid in ["pipes", "islands", "tents", "calcudoku", "bridges", "slitherlink", "skyscrapers", "crown_grid"]:
		mock.set_counter(gid, "games_started", 3)
		mock.set_counter(gid, "games_won", 2)
		mock.set_counter(gid, "best_streak", 2)
		mock.record(gid, {"type": "completion", "size": 5, "time": 35.0})

	var nav_calls: Array[String] = []
	var screen := _mount_screen(mock, Vector2i(390, 844), func(path: String, _setup: Callable) -> void:
		nav_calls.append(path)
	)
	var viewport := screen.get_viewport()
	await wait_process_frames(4)

	# Verify every nested PanelContainer, Button, and ProgressBar allows drags to reach MenuScroll
	for panel: PanelContainer in screen.columns.find_children("*", "PanelContainer", true, false):
		assert_eq(panel.mouse_filter, Control.MOUSE_FILTER_PASS,
			"PanelContainer %s must use MOUSE_FILTER_PASS" % panel.name)
	for btn: Button in screen.columns.find_children("*", "Button", true, false):
		assert_eq(btn.mouse_filter, Control.MOUSE_FILTER_PASS,
			"Button %s must use MOUSE_FILTER_PASS" % btn.name)
	for bar: ProgressBar in screen.columns.find_children("*", "ProgressBar", true, false):
		assert_ne(bar.mouse_filter, Control.MOUSE_FILTER_STOP,
			"ProgressBar must not block MenuScroll drags")

	var headline := screen.find_child("HeadlineCard", true, false) as Control
	var motion := GutInputFactory.mouse_motion(headline.get_global_rect().get_center())
	var before := screen.scroll.scroll_vertical
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion = GutInputFactory.mouse_relative_motion(Vector2(0, -140), motion)
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	await wait_process_frames(2)

	assert_gt(screen.scroll.scroll_vertical, before, "Dragging across HeadlineCard must scroll MenuScroll")
	assert_true(nav_calls.is_empty(), "Dragging must not accidentally trigger navigation")

	# Also drag starting directly on a clickable FavoriteGames row button
	var row_btn := screen.find_child("GameRow_sudoku", true, false) as Button
	screen.scroll.ensure_control_visible(row_btn)
	await wait_process_frames(2)
	var before_row := screen.scroll.scroll_vertical
	var row_motion := GutInputFactory.mouse_motion(row_btn.get_global_rect().get_center())
	viewport.push_input(row_motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(row_motion.position), true)
	row_motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	row_motion = GutInputFactory.mouse_relative_motion(Vector2(0, -60), row_motion)
	viewport.push_input(row_motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(row_motion.position), true)
	await wait_process_frames(2)

	assert_gt(screen.scroll.scroll_vertical, before_row, "Dragging across a game row button must scroll MenuScroll")
	assert_true(nav_calls.is_empty(), "Dragging across a game row button must cancel pending click")


func test_responsive_layout_at_portrait_390x844_and_desktop_1280x844() -> void:
	var mock := _populated_mock()
	var screen := _mount_screen(mock, Vector2i(390, 844))
	var viewport := screen.get_viewport()
	await wait_process_frames(3)

	assert_eq(screen.columns.columns, 1, "Portrait 390x844 must stack into 1 column")
	var col0 := screen.columns.get_child(0) as Control
	var col1 := screen.columns.get_child(1) as Control
	assert_gt(col1.position.y, col0.position.y, "Secondary column must flow below primary on portrait")

	viewport.size = Vector2i(1280, 844)
	await wait_process_frames(4)

	assert_eq(screen.columns.columns, 2, "Desktop 1280x844 must reflow into 2 columns")
	assert_almost_eq(col0.position.y, col1.position.y, 1.0, "Columns align vertically on desktop")
	assert_gt(col1.position.x, col0.position.x, "Secondary column sits to the right on desktop")


func test_live_switching_all_five_palettes_maintains_wcag_aa_text_contrast() -> void:
	var mock := _populated_mock()
	var screen := _mount_screen(mock, Vector2i(390, 844))
	var empty_screen := _mount_screen(MockStatsStore.new(), Vector2i(390, 844))
	await wait_process_frames(2)

	var dark_custom_idx := AppTheme.palette.add_custom_palette(
		"TestDarkCustom",
		Color(0.05, 0.02, 0.10),
		Color(2.0, 1.4, 0.0),
		Color(2.0, 0.2, 1.6),
		Color(2.2, 0.15, 0.15)
	)
	var light_custom_idx := AppTheme.palette.add_custom_palette(
		"TestLightCustom",
		Color(0.96, 0.97, 0.99),
		Color(0.07, 0.16, 0.45),
		Color(0.42, 0.10, 0.56),
		Color(0.72, 0.06, 0.18)
	)

	var palettes := [
		{"name": "neon", "mode": "neon", "custom_idx": -1, "expect_sky": true, "expect_glow": true},
		{"name": "dark", "mode": "dark", "custom_idx": -1, "expect_sky": false, "expect_glow": false},
		{"name": "light", "mode": "light", "custom_idx": -1, "expect_sky": false, "expect_glow": false},
		{"name": "dark_custom", "mode": "custom", "custom_idx": dark_custom_idx, "expect_sky": false, "expect_glow": true},
		{"name": "light_custom", "mode": "custom", "custom_idx": light_custom_idx, "expect_sky": false, "expect_glow": false},
	]

	for pal in palettes:
		if int(pal["custom_idx"]) >= 0:
			AppTheme.palette.active_custom_palette_index = int(pal["custom_idx"])
		AppTheme.set_theme_mode(str(pal["mode"]))
		await wait_process_frames(2)

		assert_eq(AppTheme.uses_glow(), bool(pal["expect_glow"]), "%s glow state" % pal["name"])

		for target_screen: CollectionStatsScreen in [screen, empty_screen]:
			var bg := MenuStyle.background()
			var root_box := target_screen.get_theme_stylebox("panel") as StyleBoxFlat
			assert_eq(root_box.bg_color, bg, "%s background matches MenuStyle" % pal["name"])
			assert_eq(target_screen.get_node("Sky").visible, bool(pal["expect_sky"]),
				"%s sky visibility" % pal["name"])
			assert_eq(target_screen.get_node("MarginContainer").modulate, MenuStyle.content_tint(),
				"%s content tint matches MenuStyle" % pal["name"])

			# Verify WCAG AA >= 4.5:1 for page title and every visible Label under columns
			var checked_labels := 0
			var all_labels: Array[Label] = [target_screen.title_label]
			for lbl: Label in target_screen.columns.find_children("*", "Label", true, false):
				all_labels.append(lbl)
			for lbl in all_labels:
				if not lbl.visible or lbl.text.strip_edges().is_empty():
					continue
				checked_labels += 1
				var fg := lbl.get_theme_color("font_color").clamp()
				var surface := _composited_surface_color(lbl, bg)
				var ratio := ThemePalette.contrast_ratio(fg, surface)
				assert_gte(ratio, 4.5,
					"Palette '%s' label '%s' contrast %.2f < 4.5 (fg=%s on surface=%s)" % [
						pal["name"], lbl.text, ratio, fg, surface
					])
			assert_gt(checked_labels, 5, "Must validate rendered labels for %s" % pal["name"])

		# Also verify primary CTA button contrast in empty state
		var cta := empty_screen.find_child("BrowseGamesButton", true, false) as Button
		var cta_bg := (cta.get_theme_stylebox("normal") as StyleBoxFlat).bg_color.clamp()
		var cta_fg := cta.get_theme_color("font_color").clamp()
		assert_gte(ThemePalette.contrast_ratio(cta_fg, cta_bg), 4.5,
			"Palette '%s' BrowseGamesButton contrast must be >= 4.5" % pal["name"])
