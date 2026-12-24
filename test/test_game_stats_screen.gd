extends GutTest

## Unit and scene tests for GameStatsScreen and the concrete puzzle stats screens.
## Uses an injected MockStatsStore so global GameStatsManager state is never mutated.


class MockStatsStore:
	var counters: Dictionary = {}
	var histories: Dictionary = {}
	var cleared_games: Array[String] = []

	func set_counter(game_id: String, key: String, value: int) -> void:
		if not counters.has(game_id):
			counters[game_id] = {}
		counters[game_id][key] = value

	func get_counter(game_id: String, key: String) -> int:
		if not counters.has(game_id):
			return 0
		return int(counters[game_id].get(key, 0))

	func record(game_id: String, entry: Variant) -> void:
		if not histories.has(game_id):
			histories[game_id] = []
		histories[game_id].append(entry)

	func get_history(game_id: String) -> Array:
		if not histories.has(game_id):
			return []
		return (histories[game_id] as Array).duplicate()

	func clear(game_id: String) -> void:
		cleared_games.append(game_id)
		counters[game_id] = {}
		histories[game_id] = []


class StubStatsScreen extends GameStatsScreen:
	var test_game_id: String = "test_game"
	var test_display_name: String = "Test Game"
	var test_menu_path: String = "res://scenes/game_picker.tscn"
	var populate_count: int = 0
	var populate_callback: Callable = Callable()

	func _get_game_id() -> String:
		return test_game_id

	func _get_display_name() -> String:
		return test_display_name

	func _get_menu_scene_path() -> String:
		return test_menu_path

	func _populate_stats() -> void:
		populate_count += 1
		if populate_callback.is_valid():
			populate_callback.call(self)
		else:
			_add_overall_section()


const BlockudokuStatsScript := preload("res://scripts/blockudoku/blockudoku_stats_screen.gd")
const CrownGridStatsScript := preload("res://scripts/crown_grid/crown_grid_stats_screen.gd")
const DominoWeaveStatsScript := preload("res://scripts/domino_weave/domino_weave_stats_screen.gd")
const EclipseGridStatsScript := preload("res://scripts/eclipse_grid/eclipse_grid_stats_screen.gd")
const NumberPathStatsScript := preload("res://scripts/number_path/number_path_stats_screen.gd")
const ShikakuStatsScript := preload("res://scripts/shikaku/shikaku_stats_screen.gd")
const SudokuStatsScript := preload("res://scripts/sudoku/sudoku_stats_screen.gd")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _attach_synthetic_stats_list(screen: GameStatsScreen) -> VBoxContainer:
	var back := Button.new()
	back.name = "BackButton"
	screen.add_child(back)
	back.owner = screen
	back.unique_name_in_owner = true

	var vbox := VBoxContainer.new()
	vbox.name = "StatsList"
	screen.add_child(vbox)
	vbox.owner = screen
	vbox.unique_name_in_owner = true
	screen.stats_list = vbox
	return vbox


func _collect_stat_rows(list: VBoxContainer) -> Array:
	var rows: Array = []
	for child in list.get_children():
		if child is HBoxContainer and child.get_child_count() == 2:
			var k := child.get_child(0) as Label
			var v := child.get_child(1) as Label
			if k and v:
				rows.append([k.text, v.text])
	return rows


func _collect_headers(list: VBoxContainer) -> Array[String]:
	var headers: Array[String] = []
	for child in list.get_children():
		if child is Label:
			headers.append(child.text)
	return headers


func _find_row_value(rows: Array, label_text: String) -> String:
	for pair in rows:
		if pair[0] == label_text:
			return pair[1]
	return ""


func _mount_stats_screen(screen_script: GDScript, mock_stats: MockStatsStore) -> GameStatsScreen:
	var screen := screen_script.new(mock_stats) as GameStatsScreen
	assert_not_null(screen, "Script must extend GameStatsScreen")
	_attach_synthetic_stats_list(screen)
	add_child_autofree(screen)
	return screen


# ---------------------------------------------------------------------------
# Dependency injection & virtual defaults
# ---------------------------------------------------------------------------

func test_default_stats_dependency_is_game_stats_manager() -> void:
	var screen := GameStatsScreen.new()
	assert_eq(screen._stats, GameStatsManager)
	screen.free()


func test_injected_stats_dependency_is_used() -> void:
	var mock := MockStatsStore.new()
	var screen := GameStatsScreen.new(mock)
	assert_eq(screen._stats, mock)
	screen.free()


# ---------------------------------------------------------------------------
# _compute_average
# ---------------------------------------------------------------------------

func test_compute_average_empty_returns_negative_one() -> void:
	var screen := GameStatsScreen.new(MockStatsStore.new())
	assert_eq(screen._compute_average([]), -1.0)
	screen.free()


func test_compute_average_single_and_multiple_values() -> void:
	var screen := GameStatsScreen.new(MockStatsStore.new())
	assert_almost_eq(screen._compute_average([42.5]), 42.5, 0.001)
	assert_almost_eq(screen._compute_average([10.0, 20.0, 30.0]), 20.0, 0.001)
	assert_almost_eq(screen._compute_average([10, 20.5]), 15.25, 0.001)
	screen.free()


# ---------------------------------------------------------------------------
# _get_filtered_time_history
# ---------------------------------------------------------------------------

func test_get_filtered_time_history_filters_and_ignores_invalid_entries() -> void:
	var mock := MockStatsStore.new()
	mock.record("test_game", {"tier": 0, "time": 30.5})
	mock.record("test_game", {"tier": 1, "time": 90.0})
	mock.record("test_game", {"tier": 0})  # missing time
	mock.record("test_game", "not_a_dict")
	mock.record("test_game", {"tier": 0, "time": 45.0})
	mock.record("other_game", {"tier": 0, "time": 12.0})

	var screen := StubStatsScreen.new(mock)
	var filtered := screen._get_filtered_time_history(func(e: Dictionary) -> bool:
		return e.get("tier") == 0
	)
	assert_eq(filtered, [30.5, 45.0])
	screen.free()


# ---------------------------------------------------------------------------
# UI builders: overall section & timed bucket section
# ---------------------------------------------------------------------------

func test_overall_section_renders_counters_and_reset_button() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("test_game", "games_started", 14)
	mock.set_counter("test_game", "current_streak", 3)
	mock.set_counter("test_game", "best_streak", 7)

	var screen := StubStatsScreen.new(mock)
	var vbox := _attach_synthetic_stats_list(screen)
	screen._build_stats_ui()

	var headers := _collect_headers(vbox)
	assert_eq(headers, ["Overall"])

	var rows := _collect_stat_rows(vbox)
	assert_eq(rows, [
		["Total Games", "14"],
		["Current Streak", "3"],
		["Best Streak", "7"],
	])

	var last_child := vbox.get_child(vbox.get_child_count() - 1) as Button
	assert_not_null(last_child, "Last child in stats_list must be the reset button")
	assert_eq(last_child.text, "Reset All Statistics")
	screen.free()


func test_timed_bucket_section_empty_omits_graph_and_abandoned() -> void:
	var mock := MockStatsStore.new()
	var screen := StubStatsScreen.new(mock)
	screen.populate_callback = func(s: StubStatsScreen) -> void:
		s._add_timed_bucket_section("Easy", 0, [], 0, 0)
	var vbox := _attach_synthetic_stats_list(screen)
	screen._build_stats_ui()

	var rows := _collect_stat_rows(vbox)
	assert_eq(rows, [
		["Best Time", "--"],
		["Average Time", "--"],
		["Started / Completed", "0 / 0"],
		["Completion Rate", "0%"],
	])

	# No time graph should be added when history is empty
	var graph_script := preload("res://scripts/ui/time_history_graph.gd")
	var graph_count := 0
	for child in vbox.get_children():
		if child.get_script() == graph_script:
			graph_count += 1
	assert_eq(graph_count, 0)
	screen.free()


func test_timed_bucket_section_populated_with_abandoned_extra_rows_and_subheader() -> void:
	var mock := MockStatsStore.new()
	var screen := StubStatsScreen.new(mock)
	screen.populate_callback = func(s: StubStatsScreen) -> void:
		s._add_timed_bucket_section(
			"5×5",
			65430,
			[60.0, 90.0],
			4,
			3,
			1,
			[["Strict W/L", "2 / 1"]],
			true
		)
	var vbox := _attach_synthetic_stats_list(screen)
	screen._build_stats_ui()

	var subheader := vbox.get_child(0) as Label
	assert_not_null(subheader)
	assert_eq(subheader.text, "5×5")
	assert_eq(subheader.get_theme_font_size("font_size"), 16)

	var rows := _collect_stat_rows(vbox)
	assert_eq(rows, [
		["Best Time", "01:05.43"],
		["Average Time", "01:15.00"],
		["Started / Completed", "4 / 3"],
		["Abandoned", "1"],
		["Strict W/L", "2 / 1"],
		["Completion Rate", "75%"],
	])

	var graph_script := preload("res://scripts/ui/time_history_graph.gd")
	var graph_count := 0
	for child in vbox.get_children():
		if child.get_script() == graph_script:
			graph_count += 1
	assert_eq(graph_count, 1)
	screen.free()


# ---------------------------------------------------------------------------
# Reset flow via injected store
# ---------------------------------------------------------------------------

func test_reset_confirmation_clears_injected_store_and_rebuilds_ui() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("test_game", "games_started", 9)
	mock.set_counter("test_game", "current_streak", 4)
	mock.set_counter("test_game", "best_streak", 6)
	mock.set_counter("other_game", "games_started", 99)

	var screen := StubStatsScreen.new(mock)
	var vbox := _attach_synthetic_stats_list(screen)
	add_child_autofree(screen)

	assert_eq(screen.populate_count, 1)
	assert_eq(_find_row_value(_collect_stat_rows(vbox), "Total Games"), "9")

	# Trigger reset dialog and verify its text includes display name
	screen._on_reset_pressed()
	var dialog: ConfirmationDialog = null
	for child in screen.get_children():
		if child is ConfirmationDialog:
			dialog = child
			break
	assert_not_null(dialog, "Pressing reset must open a ConfirmationDialog")
	assert_true(dialog.dialog_text.contains("Test Game"),
		"Confirmation dialog should name the game being reset")

	# Confirm reset and verify injected store cleared + UI rebuilt
	dialog.confirmed.emit()
	await get_tree().process_frame

	assert_eq(mock.cleared_games, ["test_game"])
	assert_eq(mock.get_counter("other_game", "games_started"), 99,
		"Resetting one game must not touch another game's counters")
	assert_eq(screen.populate_count, 2, "UI must rebuild after reset confirmation")
	assert_eq(_find_row_value(_collect_stat_rows(vbox), "Total Games"), "0")
	assert_eq(_find_row_value(_collect_stat_rows(vbox), "Current Streak"), "0")
	assert_eq(_find_row_value(_collect_stat_rows(vbox), "Best Streak"), "0")


# ---------------------------------------------------------------------------
# Concrete stats screens — instantiated against isolated mock store
# ---------------------------------------------------------------------------

func test_blockudoku_stats_screen_renders_with_mock_stats() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("blockudoku", "games_played", 4)
	mock.set_counter("blockudoku", "high_score", 420)
	mock.set_counter("blockudoku", "best_turns", 35)
	mock.set_counter("blockudoku", "total_score", 1000)
	mock.set_counter("blockudoku", "total_turns", 80)
	mock.set_counter("blockudoku", "total_clears", 22)
	mock.record("blockudoku", {"score": 200})
	mock.record("blockudoku", {"score": 420})

	var screen := _mount_stats_screen(BlockudokuStatsScript, mock)
	assert_eq(screen._get_game_id(), "blockudoku")
	assert_eq(screen._get_display_name(), "Blockudoku")
	assert_eq(screen._get_menu_scene_path(), Scenes.BLOCKUDOKU_MENU)

	var rows := _collect_stat_rows(screen.stats_list)
	assert_eq(_find_row_value(rows, "Games Played"), "4")
	assert_eq(_find_row_value(rows, "High Score"), "420")
	assert_eq(_find_row_value(rows, "Best Turns"), "35")
	assert_eq(_find_row_value(rows, "Average Turns"), "20.0")
	assert_eq(_find_row_value(rows, "Total Score"), "1000")
	assert_eq(_find_row_value(rows, "Total Turns"), "80")
	assert_eq(_find_row_value(rows, "Total Lines Cleared"), "22")
	assert_eq(_find_row_value(rows, "Average Score"), "310.0")

	var score_graph_script := preload("res://scripts/blockudoku/score_history_graph.gd")
	var has_score_graph := false
	for child in screen.stats_list.get_children():
		if child.get_script() == score_graph_script:
			has_score_graph = true
			break
	assert_true(has_score_graph, "Blockudoku stats must render ScoreHistoryGraph when scores exist")


func test_blockudoku_stats_screen_empty_history_shows_placeholder() -> void:
	var mock := MockStatsStore.new()
	var screen := _mount_stats_screen(BlockudokuStatsScript, mock)
	var rows := _collect_stat_rows(screen.stats_list)
	assert_eq(_find_row_value(rows, "Best Turns"), "--")
	assert_eq(_find_row_value(rows, "Average Turns"), "--")
	assert_eq(_find_row_value(rows, "Average Score"), "--")
	assert_eq(_find_row_value(rows, "History"), "No completed games yet")


func test_crown_grid_stats_screen_renders_with_mock_stats() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("crown_grid", "games_started", 5)
	mock.set_counter("crown_grid", "best_t0", 42500)
	mock.set_counter("crown_grid", "started_t0", 5)
	mock.set_counter("crown_grid", "completed_t0", 4)
	mock.record("crown_grid", {"tier": 0, "time": 42.5})
	mock.set_counter("crown_grid", "best_double_t0", 96000)
	mock.record("crown_grid", {"tier": 0, "rule_set": CrownGridLogic.RULE_DOUBLE, "time": 96.0})

	var screen := _mount_stats_screen(CrownGridStatsScript, mock)
	assert_eq(screen._get_game_id(), "crown_grid")
	assert_eq(screen._get_display_name(), "Crown Grid")
	assert_eq(screen._get_menu_scene_path(), Scenes.CROWN_GRID_MENU)

	var headers := _collect_headers(screen.stats_list)
	assert_eq(headers, ["Overall", "Classic Easy (6×6)", "Classic Medium (7×7)",
			"Classic Hard (8×8)", "Classic Expert (9×9)", "Double Crown Easy (8×8)",
			"Double Crown Medium (9×9)", "Double Crown Hard (10×10)"])

	var rows := _collect_stat_rows(screen.stats_list)
	assert_eq(_find_row_value(rows, "Total Games"), "5")
	assert_eq(_find_row_value(rows, "Best Time"), "00:42.50")
	assert_eq(_find_row_value(rows, "Average Time"), "00:42.50")
	assert_has(rows, ["Best Time", "01:36.00"])
	assert_has(rows, ["Average Time", "01:36.00"])


func test_domino_weave_stats_group_times_and_counts_by_tray_size() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("domino_weave", "best_s6", 26500)
	mock.set_counter("domino_weave", "started_s6", 3)
	mock.set_counter("domino_weave", "completed_s6", 2)
	mock.set_counter("domino_weave", "abandoned_s6", 1)
	mock.record("domino_weave", {"size": 8, "time": 90.0})
	mock.record("domino_weave", {"size": 6, "time": 26.5})
	mock.record("domino_weave", {"size": 6, "time": 33.5})

	var screen := _mount_stats_screen(DominoWeaveStatsScript, mock)
	assert_eq(screen._get_menu_scene_path(), Scenes.DOMINO_WEAVE_MENU)
	assert_eq(_collect_headers(screen.stats_list),
			["Overall", "6 tiles", "8 tiles", "9 tiles", "10 tiles", "11 tiles", "12 tiles"])
	var rows := _collect_stat_rows(screen.stats_list)
	assert_eq(_find_row_value(rows, "Best Time"), "00:26.50")
	assert_eq(_find_row_value(rows, "Average Time"), "00:30.00")
	assert_eq(_find_row_value(rows, "Started / Completed"), "3 / 2")
	assert_eq(_find_row_value(rows, "Abandoned"), "1")


func test_eclipse_grid_stats_screen_renders_with_mock_stats() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("eclipse_grid", "games_started", 3)
	mock.set_counter("eclipse_grid", "best_s4", 19000)
	mock.set_counter("eclipse_grid", "started_s4", 3)
	mock.set_counter("eclipse_grid", "completed_s4", 3)
	mock.record("eclipse_grid", {"size": 4, "time": 19.0})

	var screen := _mount_stats_screen(EclipseGridStatsScript, mock)
	assert_eq(screen._get_game_id(), "eclipse_grid")
	assert_eq(screen._get_display_name(), "Eclipse Grid")
	assert_eq(screen._get_menu_scene_path(), Scenes.ECLIPSE_GRID_MENU)

	var headers := _collect_headers(screen.stats_list)
	assert_eq(headers, ["Overall", "Easy 4×4", "Medium 6×6", "Hard 8×8", "Expert 10×10"])

	var rows := _collect_stat_rows(screen.stats_list)
	assert_eq(_find_row_value(rows, "Total Games"), "3")
	assert_eq(_find_row_value(rows, "Best Time"), "00:19.00")


func test_number_path_stats_screen_renders_with_mock_stats() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("number_path", "games_started", 6)
	mock.set_counter("number_path", "best_easy", 30000)
	mock.set_counter("number_path", "started_easy", 6)
	mock.set_counter("number_path", "completed_easy", 4)
	mock.set_counter("number_path", "abandoned_0", 2)
	mock.record("number_path", {"tier": NumberPathLogic.TIER_EASY, "time": 30.0})

	var screen := _mount_stats_screen(NumberPathStatsScript, mock)
	assert_eq(screen._get_game_id(), "number_path")
	assert_eq(screen._get_display_name(), "Number Path")
	assert_eq(screen._get_menu_scene_path(), Scenes.NUMBER_PATH_MENU)

	var headers := _collect_headers(screen.stats_list)
	assert_eq(headers, ["Overall", "Easy (5×5)", "Medium (6×6)", "Hard (7×7)", "Expert (8×8)"])

	var rows := _collect_stat_rows(screen.stats_list)
	assert_eq(_find_row_value(rows, "Total Games"), "6")
	assert_eq(_find_row_value(rows, "Abandoned"), "2")


func test_shikaku_stats_screen_renders_with_mock_stats() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("shikaku", "games_started", 2)
	mock.set_counter("shikaku", "best_s5", 25000)
	mock.set_counter("shikaku", "started_s5", 1)
	mock.set_counter("shikaku", "completed_s5", 1)
	mock.set_counter("shikaku", "best_shapes_s5", 40000)
	mock.set_counter("shikaku", "started_shapes_s5", 1)
	mock.set_counter("shikaku", "completed_shapes_s5", 1)
	mock.record("shikaku", {"grid_size": 5, "time": 25.0, "mode": ShikakuLogic.RULE_SET_STANDARD})
	mock.record("shikaku", {"grid_size": 5, "time": 40.0, "mode": ShikakuLogic.RULE_SET_SHAPES})

	var screen := _mount_stats_screen(ShikakuStatsScript, mock)
	assert_eq(screen._get_game_id(), "shikaku")
	assert_eq(screen._get_display_name(), "Shikaku")
	assert_eq(screen._get_menu_scene_path(), Scenes.SHIKAKU_MENU)

	var headers := _collect_headers(screen.stats_list)
	assert_true(headers.has("Overall"))
	assert_true(headers.has("Standard"))
	assert_true(headers.has("Shapes"))
	# 3 major headers (Overall, Standard, Shapes) + 6 sizes * 2 modes = 15 labels
	assert_eq(headers.size(), 15)


func test_sudoku_stats_screen_renders_with_mock_stats() -> void:
	var mock := MockStatsStore.new()
	mock.set_counter("sudoku", "games_started", 7)
	mock.set_counter("sudoku", "best_d0", 120000)
	mock.set_counter("sudoku", "started_d0", 5)
	mock.set_counter("sudoku", "completed_d0", 4)
	mock.set_counter("sudoku", "abandoned_d0", 1)
	mock.set_counter("sudoku", "won_d0", 3)
	mock.set_counter("sudoku", "lost_d0", 1)
	mock.set_counter("sudoku", "best_mini", 55000)
	mock.set_counter("sudoku", "completed_mini", 2)
	mock.record("sudoku", {"difficulty": 0, "time": 120.0, "rule_set": 0})
	mock.record("sudoku", {"difficulty": 0, "time": 55.0, "rule_set": 4})

	var screen := _mount_stats_screen(SudokuStatsScript, mock)
	assert_eq(screen._get_game_id(), "sudoku")
	assert_eq(screen._get_display_name(), "Sudoku")
	assert_eq(screen._get_menu_scene_path(), Scenes.SUDOKU_MENU)

	var headers := _collect_headers(screen.stats_list)
	assert_eq(headers, ["Overall", "Easy", "Medium", "Hard", "Expert", "Evil", "Mini 6×6"])

	var rows := _collect_stat_rows(screen.stats_list)
	assert_eq(_find_row_value(rows, "Strict W/L"), "3 / 1")
	assert_eq(_find_row_value(rows, "Completed"), "2")


func test_all_packed_stats_scenes_set_title_label_from_display_name() -> void:
	var expected := {
		Scenes.SUDOKU_STATS: "Sudoku Statistics",
		Scenes.BLOCKUDOKU_STATS: "Blockudoku Statistics",
		Scenes.SHIKAKU_STATS: "Shikaku Statistics",
		Scenes.CROWN_GRID_STATS: "Crown Grid Statistics",
		Scenes.ECLIPSE_GRID_STATS: "Eclipse Grid Statistics",
		Scenes.NUMBER_PATH_STATS: "Number Path Statistics",
		Scenes.AKARI_STATS: "Akari Statistics",
		Scenes.AQUARIUM_STATS: "Aquarium Statistics",
		Scenes.DOMINO_WEAVE_STATS: "Domino Weave Statistics",
		Scenes.CHARGE_GRID_STATS: "Charge Grid Statistics",
	}
	for scene_path in expected.keys():
		var packed := load(scene_path) as PackedScene
		assert_not_null(packed, "%s must load as PackedScene" % scene_path)
		var inst := packed.instantiate() as GameStatsScreen
		assert_not_null(inst, "%s must instantiate as GameStatsScreen" % scene_path)
		inst._stats = MockStatsStore.new()
		add_child_autofree(inst)
		var title := inst.get_node_or_null("%Title") as Label
		assert_not_null(title, "%s must expose %%Title Label" % scene_path)
		assert_eq(title.text, expected[scene_path],
				"%s %%Title.text must be set from _get_display_name()" % scene_path)
