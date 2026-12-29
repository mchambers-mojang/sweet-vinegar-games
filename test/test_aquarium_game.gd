extends GutTest

const SaveStore := preload("res://scripts/autoload/game_save_manager.gd")
const ReplayStore := preload("res://scripts/autoload/replay_system.gd")
const StatsStore := preload("res://scripts/autoload/game_stats_manager.gd")


func after_each() -> void:
	PuzzlePrefetchCache.clear()


func test_save_rejects_inconsistent_history_invalid_tanks_and_solved_boards() -> void:
	var adapter := AquariumSaveAdapter.new()
	var logic := AquariumLogic.new()
	logic.setup(AquariumGenerator.generate(5, 42))
	logic.tap(0)
	var save := logic.serialize()
	save["random_seed"] = 42
	assert_true(adapter._can_resume_from(save))
	var corrupt := save.duplicate(true)
	corrupt["undo_stack"][0]["before"] = -1
	assert_false(adapter._can_resume_from(corrupt))
	corrupt = save.duplicate(true)
	corrupt["tanks"][0] = 99
	assert_false(adapter._can_resume_from(corrupt))
	corrupt = save.duplicate(true)
	corrupt["row_targets"].pop_back()
	assert_false(adapter._can_resume_from(corrupt))
	save["levels"] = AquariumSolver.solve(logic)[0]
	save["undo_stack"] = []
	assert_false(adapter._can_resume_from(save))


func test_taps_ignore_clues_and_emulated_mouse_events() -> void:
	var board := AquariumBoard.new()
	add_child_autofree(board)
	board.size = Vector2(358, 440)
	var logic := AquariumLogic.new()
	logic.setup(AquariumGenerator.generate(7, 1))
	board.setup(logic)
	var tapped := []
	board.cell_tapped.connect(func(index: int) -> void: tapped.append(index))
	var grid := board.grid_rect()
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = grid.position - Vector2(1, 0)
	board._gui_input(touch)
	touch.position = grid.position + Vector2(10, 10)
	board._gui_input(touch)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.device = InputEvent.DEVICE_ID_EMULATION
	click.position = touch.position
	board._gui_input(click)
	click.device = 0
	click.position = grid.end - Vector2(10, 10)
	board._gui_input(click)
	assert_eq(tapped, [0, 48])


func _assert_valid_swim_lane(model: AquariumLogic, tank: int, lane: Vector4) -> void:
	if lane.z == 0.0:
		return
	var left := int(lane.x)
	var row := int(lane.y)
	var width := int(lane.z)
	var species := int(lane.w)
	assert_gte(width, 1)
	assert_between(left, 0, model.size - 1)
	assert_between(left + width, 1, model.size)
	assert_between(row, 0, model.size - 1)
	for col in range(left, left + width):
		assert_eq(model.tanks[row * model.size + col], tank, "Swim lane must stay inside one tank pocket")
	assert_between(species, 0, AquariumBoard.SCHOOL_SPECIES)
	if species == AquariumBoard.SCHOOL_SPECIES:
		assert_gte(width, 2, "Schools require at least a 2-cell lane")


func test_swimming_lanes_stay_in_one_pocket_and_reset_with_the_puzzle() -> void:
	var board := AquariumBoard.new()
	add_child_autofree(board)
	var model := AquariumLogic.new()
	model.setup(AquariumGenerator.generate(5, 42))
	board.setup(model)
	var tank := model.tanks[0]
	var lanes_a: PackedVector4Array = board._surface.get_shader_parameter("swim_lanes_a")
	var lanes_b: PackedVector4Array = board._surface.get_shader_parameter("swim_lanes_b")
	assert_eq(lanes_a[tank].y, 1.0)
	assert_eq(lanes_a[tank].z, 1.0, "The two bottom pockets are separated by glass")
	assert_lt(int(lanes_a[tank].w), AquariumBoard.SCHOOL_SPECIES)
	assert_eq(Vector3(lanes_b[tank].x, lanes_b[tank].y, lanes_b[tank].z), Vector3(0, 0, 4), "Only the top is continuous")
	for t in model.levels.size():
		_assert_valid_swim_lane(model, t, lanes_a[t])
		_assert_valid_swim_lane(model, t, lanes_b[t])
	for t in range(model.levels.size(), lanes_a.size()):
		assert_eq(lanes_a[t], Vector4.ZERO)
		assert_eq(lanes_b[t], Vector4.ZERO)

	# Re-running setup on the same board keeps the same fish layout for resume/replay.
	var first_a := lanes_a.duplicate()
	var first_b := lanes_b.duplicate()
	board.setup(model)
	assert_eq(board._surface.get_shader_parameter("swim_lanes_a"), first_a)
	assert_eq(board._surface.get_shader_parameter("swim_lanes_b"), first_b)

	model.setup(AquariumGenerator.generate(7, 12))
	board.setup(model)
	model.setup(AquariumGenerator.generate(5, 12))
	board.setup(model)
	lanes_a = board._surface.get_shader_parameter("swim_lanes_a")
	lanes_b = board._surface.get_shader_parameter("swim_lanes_b")
	for t in model.levels.size():
		_assert_valid_swim_lane(model, t, lanes_a[t])
		_assert_valid_swim_lane(model, t, lanes_b[t])
	for t in range(model.levels.size(), lanes_a.size()):
		assert_eq(lanes_a[t], Vector4.ZERO, "Old lanes from larger puzzles must clear on setup")
		assert_eq(lanes_b[t], Vector4.ZERO, "Old lanes from larger puzzles must clear on setup")


func test_swimming_lanes_randomize_school_and_reef_layer_order() -> void:
	var board := AquariumBoard.new()
	add_child_autofree(board)
	var model := AquariumLogic.new()
	var reef_below_school := 0
	var school_below_reef := 0
	var two_reefs := 0
	var non_default_species := 0
	for puzzle_seed in range(1, 7):
		model.setup(AquariumGenerator.generate(7, puzzle_seed))
		board.setup(model)
		var lanes_a: PackedVector4Array = board._surface.get_shader_parameter("swim_lanes_a")
		var lanes_b: PackedVector4Array = board._surface.get_shader_parameter("swim_lanes_b")
		for t in model.levels.size():
			var a := lanes_a[t]
			var b := lanes_b[t]
			_assert_valid_swim_lane(model, t, a)
			_assert_valid_swim_lane(model, t, b)
			if a.z > 0.0 and b.z > 0.0:
				assert_gt(a.y, b.y, "Lane A is below Lane B")
				var a_school := int(a.w) == AquariumBoard.SCHOOL_SPECIES
				var b_school := int(b.w) == AquariumBoard.SCHOOL_SPECIES
				if not a_school and b_school:
					reef_below_school += 1
				elif a_school and not b_school:
					school_below_reef += 1
				elif not a_school and not b_school:
					assert_ne(int(a.w), int(b.w), "Two reef fish in one tank should use different species")
					two_reefs += 1
			if a.z > 0.0 and int(a.w) < AquariumBoard.SCHOOL_SPECIES and int(a.w) != t % AquariumBoard.REEF_SPECIES_COUNT:
				non_default_species += 1
	assert_gt(reef_below_school, 0, "Should still produce single reef fish below a school")
	assert_gt(school_below_reef, 0, "Should also produce a school below a single reef fish")
	assert_gt(two_reefs, 0, "Should also produce tanks with two different reef fish")
	assert_gt(non_default_species, 0, "Reef fish species should not always follow tank % 6")


func test_lap_leaves_the_tank_level_exact_and_stops_on_another_tap() -> void:
	var old_motion := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	var model := AquariumLogic.new()
	model.setup(AquariumGenerator.generate(5, 42))
	var board := AquariumBoard.new()
	add_child_autofree(board)
	board.setup(model)
	var tank := model.tap(0)
	board.update_level(tank)
	var first := board._tweens[tank]
	first.custom_step(0.50)
	assert_gt(board._laps[tank], 0.0)
	assert_eq(board._levels[tank], float(model.levels[tank]))
	model.tap(0)
	board.update_level(tank)
	assert_false(first.is_valid())
	assert_eq(board._laps[tank], 0.0)
	board.hide()
	assert_eq(board._levels[tank], float(model.levels[tank]))
	assert_null(board._tweens[tank])
	PlatformSettings.reduce_motion = old_motion


func test_splash_spans_the_tank_and_reverses_from_the_visible_waterline() -> void:
	var reduced := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	var model := AquariumLogic.new()
	model.setup(AquariumGenerator.generate(5, 42))
	var board := AquariumBoard.new()
	add_child_autofree(board)
	board.setup(model)
	# This tank has a four-cell top with two separated pockets underneath.
	var tank := model.tap(2)
	board.update_level(tank, true, 2)
	var rise := board._tweens[tank]
	rise.custom_step(0.22)
	var impact := board._impacts[tank]
	assert_eq(impact.x, 2.5)
	assert_eq(board._tap_rows[tank], 0.5)
	assert_eq(impact.z, 0.0)
	assert_eq(impact.w, 4.0)
	assert_gt(impact.y, 0.0)
	assert_gt(board._laps[tank], 0.0, "Spray starts during the rise")
	assert_gt(board._levels[tank], float(model.levels[tank]))
	var height := board._levels[tank]
	assert_eq(model.tap(0), tank)
	board.update_level(tank, true, 0)
	assert_false(rise.is_valid())
	assert_eq(board._levels[tank], height, "Reversing starts at the visible surface")
	assert_eq(board._impacts[tank].x, 0.5)
	assert_eq(board._impacts[tank].w, impact.w)
	assert_lt(board._impacts[tank].y, 0.0)
	var drain := board._tweens[tank]
	drain.custom_step(0.1)
	assert_gt(board._laps[tank], 0.0)
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_false(drain.is_valid())
	assert_eq(board._laps[tank], 0.0)
	assert_eq(board._levels[tank], float(model.levels[tank]))
	PlatformSettings.reduce_motion = reduced
	PlatformSettings.settings_changed.emit()


func test_replay_seek_interrupts_filling_and_shows_the_recorded_waterline() -> void:
	var playback := AquariumReplayAdapter.new()
	var initial := AquariumGenerator.generate(5, 12)
	var board := playback.setup_playback(initial) as AquariumBoard
	add_child_autofree(board)
	playback.reset_to_state(initial, board)
	var tank := board.logic.tanks[0]
	var empty := board.logic.levels[tank]
	var frame := {"input_event": {"type": "level_changed", "payload": {"tank": tank, "level": 0}}}
	playback.apply_frame(frame, board)
	assert_eq(board._tap_rows[tank], -1.0, "Replay levels do not invent a tap to startle fish")
	var rise := board._tweens[tank]
	rise.custom_step(0.1)
	var levels: PackedFloat32Array = board._surface.get_shader_parameter("levels")
	assert_between(levels[tank], 0.01, float(empty) - 0.01)

	frame["input_event"]["payload"]["level"] = 1
	playback.apply_frame(frame, board, true)
	assert_false(rise.is_valid())
	assert_eq(board._surface.get_shader_parameter("levels")[tank], 1.0)
	assert_eq(board._surface.get_shader_parameter("laps")[tank], 0.0)
	playback.reset_to_state(initial, board)
	assert_eq(board._surface.get_shader_parameter("levels")[tank], float(empty))


func _make_screen(scene: PackedScene, replays: ReplayStore, saves: AquariumSaveAdapter, stats: StatsStore) -> GameScreen:
	var screen := scene.instantiate() as GameScreen
	add_child_autofree(screen)
	screen._recorder = replays
	screen._storage = replays
	screen._save_adapter = saves
	screen._stats = stats
	return screen


func test_hub_menu_launch_resume_win_stats_and_replay_scrubbing(n = use_parameters([5, 7, 9, 11])) -> void:
	var entry := GameRegistry.get_entry("aquarium")
	var menu := (load(entry.menu_scene_path) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	var options := menu.get_node("%SizeButton") as MenuChoices
	var index := [5, 7, 9, 11].find(n)
	assert_gt(options.get_child_count(), index)
	if index >= options.get_child_count():
		return
	options.selected = index
	assert_eq(menu._get_current_option_value(), n)
	var entries := menu._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], str(n))
	assert_true(ResourceLoader.exists("res://assets/help/%s_help.tres" % menu._get_help_topic()))

	var saves := SaveStore.new()
	var replays := ReplayStore.new()
	var stats := StatsStore.new()
	autofree(saves)
	autofree(replays)
	autofree(stats)
	saves.save_path = "user://test_aquarium_saves.cfg"
	replays.active_replay_path = "user://test_aquarium_active.json"
	replays.replays_dir = "user://test_aquarium_replays"
	replays.index_path = "user://test_aquarium_index.json"
	stats.save_path = "user://test_aquarium_stats.cfg"
	var adapter := AquariumSaveAdapter.new(saves)
	var scene := load(menu._get_game_scene_path()) as PackedScene
	var screen := _make_screen(scene, replays, adapter, stats)
	screen.launch(menu._build_launch_params(menu._get_current_option_value()))
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	var board := screen.get_node("%AquariumBoard") as AquariumBoard
	assert_eq(board.logic.size, n)
	var ids: PackedInt32Array = board._surface.get_shader_parameter("tank_ids")
	assert_eq(Array(ids.slice(0, n * n)), board.logic.tanks)
	var initial := board.logic.board_state()
	screen.elapsed_time = 31.5
	board.cell_tapped.emit(0)
	var filled := board.logic.levels.duplicate()
	screen.get_node("%PauseButton").pressed.emit()
	board.cell_tapped.emit(0)
	assert_eq(board.logic.levels, filled)
	assert_true(screen.get_node("%UndoButton").disabled)
	screen.get_node("%PauseButton").pressed.emit()
	screen.get_node("%UndoButton").pressed.emit()
	assert_true(adapter.can_resume())

	var resumed := _make_screen(scene, replays, adapter, stats)
	resumed._try_auto_resume()
	assert_eq(resumed.elapsed_time, 31.5)
	assert_eq(resumed.random_seed, screen.random_seed)
	assert_eq(resumed.replay_id, screen.replay_id)
	board = resumed.get_node("%AquariumBoard") as AquariumBoard
	resumed.get_node("%RedoButton").pressed.emit()
	assert_eq(board.logic.levels, filled)
	resumed.get_node("%UndoButton").pressed.emit()
	var solution := AquariumSolver.solve(board.logic)[0]
	var submit_enabled := PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	for tank in solution.size():
		if solution[tank] < board.logic.levels[tank]:
			board.cell_tapped.emit(board.logic.tanks.find(tank, solution[tank] * n))
	PlayerIdentity.leaderboard_data_enabled = submit_enabled
	assert_true(board.logic.is_completed)
	assert_false(adapter.has_save())
	assert_eq(stats.get_counter("aquarium", "started_s%d" % n), 1)
	assert_eq(stats.get_counter("aquarium", "completed_s%d" % n), 1)
	assert_eq(stats.get_counter("aquarium", "best_s%d" % n), 31500)
	var stats_screen := (load(menu._get_stats_scene_path()) as PackedScene).instantiate() as GameStatsScreen
	stats_screen._stats = stats
	add_child_autofree(stats_screen)
	assert_eq(stats_screen.title_label.text, "Aquarium Statistics")

	var replay := replays.get_replay_by_id(resumed.replay_id)
	var playback := GameRegistry.create_replay_adapter("aquarium")
	var state := playback.get_initial_state(replay)
	var visual := playback.setup_playback(state) as AquariumBoard
	add_child_autofree(visual)
	playback.reset_to_state(state, visual)
	assert_eq(visual.logic.board_state(), initial)
	for frame in replay["frames"]:
		playback.apply_frame(frame, visual, true)
	assert_eq(visual.logic.levels, solution)
	playback.reset_to_state(state, visual)
	playback.apply_frame(replay["frames"][0], visual)
	assert_eq(visual.logic.levels, filled)
	playback.apply_frame(replay["frames"][1], visual)
	assert_eq(visual.logic.board_state(), initial)

	replays.delete_replay(resumed.replay_id)
	DirAccess.remove_absolute(replays.index_path)
	DirAccess.remove_absolute(replays.replays_dir)
	saves.clear_all()
	stats.clear_all()


func test_hint_button_explains_highlights_persists_replays_and_follows_palette() -> void:
	var saves := SaveStore.new()
	var replays := ReplayStore.new()
	var stats := StatsStore.new()
	autofree(saves)
	autofree(replays)
	autofree(stats)
	saves.save_path = "user://test_aquarium_hint_saves.cfg"
	replays.active_replay_path = "user://test_aquarium_hint_active.json"
	replays.replays_dir = "user://test_aquarium_hint_replays"
	replays.index_path = "user://test_aquarium_hint_index.json"
	stats.save_path = "user://test_aquarium_hint_stats.cfg"
	var adapter := AquariumSaveAdapter.new(saves)
	var scene := load(Scenes.AQUARIUM_GAME) as PackedScene
	var screen := _make_screen(scene, replays, adapter, stats)
	screen.start_new_game(5, 42)
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	var board := screen.get_node("%AquariumBoard") as AquariumBoard
	var hint_btn := screen.get_node("%HintButton") as Button
	var status := screen.get_node("%Status") as Label
	assert_true(hint_btn.visible)
	assert_false(hint_btn.disabled)

	hint_btn.pressed.emit()
	assert_eq(board.logic.hints_used, 1)
	assert_false(board.logic.last_hint_reason.is_empty())
	assert_eq(status.text, board.logic.last_hint_reason)
	assert_gte(board.highlight_tank, 0)

	# Pause disables hint button and ignores hint requests.
	screen.get_node("%PauseButton").pressed.emit()
	assert_true(hint_btn.disabled)
	screen._on_hint()
	assert_eq(board.logic.hints_used, 1)
	screen.get_node("%PauseButton").pressed.emit()
	assert_false(hint_btn.disabled)

	# Re-fire hint so status shows hint reason, then switch custom palette.
	hint_btn.pressed.emit()
	var expected_reason: String = board.logic.last_hint_reason
	assert_eq(status.text, expected_reason)
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	var secondary := Color(0.25, 1.3, 0.8)
	var idx := palette.add_custom_palette("Aquarium hint test", Color("101828"), Color(1.2, 1.0, 0.3), secondary, Color.RED)
	palette.active_custom_palette_index = idx
	AppTheme.set_theme_mode("custom")
	assert_eq(status.text, expected_reason)
	assert_eq(status.get_theme_color("font_color"), secondary.clamp())
	palette.remove_custom_palette(idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)

	# Save validates hints_used (accepts missing legacy field, rejects negative).
	var saved := adapter.restore_if_resumable()
	assert_eq(saved.get("hints_used"), 2)
	var legacy := saved.duplicate(true)
	legacy.erase("hints_used")
	assert_true(adapter._can_resume_from(legacy))
	var bad_hints := saved.duplicate(true)
	bad_hints["hints_used"] = -1
	assert_false(adapter._can_resume_from(bad_hints))

	# Undo clears hint highlight and resets status text; replay reproduces levels cleanly.
	var hinted_levels := board.logic.levels.duplicate()
	screen.get_node("%UndoButton").pressed.emit()
	assert_eq(board.highlight_tank, -1)
	assert_ne(status.text, expected_reason)
	screen.get_node("%RedoButton").pressed.emit()
	assert_eq(board.logic.levels, hinted_levels)

	var replay := replays.finish_session("abandoned", board.logic.history.undo_size(), 10.0, {})
	var playback := AquariumReplayAdapter.new()
	var visual := playback.setup_playback(replay["header"]["initial_state"]) as AquariumBoard
	add_child_autofree(visual)
	playback.reset_to_state(replay["header"]["initial_state"], visual)
	for frame in replay["frames"]:
		playback.apply_frame(frame, visual, true)
	assert_eq(visual.logic.levels, hinted_levels)

	DirAccess.remove_absolute(replays.active_replay_path)
	DirAccess.remove_absolute(replays.index_path)
	DirAccess.remove_absolute(replays.replays_dir)
	saves.clear_all()
	stats.clear_all()
