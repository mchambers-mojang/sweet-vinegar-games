extends GutTest

var _original_mode: String
var _original_custom_palettes: Array
var _original_custom_index: int
var _original_reduce_motion: bool


func before_each() -> void:
	_original_mode = AppTheme.palette.get_mode()
	_original_custom_palettes = AppTheme.palette.custom_palettes.duplicate(true)
	_original_custom_index = AppTheme.palette.active_custom_palette_index
	_original_reduce_motion = PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false


func after_each() -> void:
	PlatformSettings.reduce_motion = _original_reduce_motion
	AppTheme.palette.custom_palettes = _original_custom_palettes.duplicate(true)
	AppTheme.palette.active_custom_palette_index = _original_custom_index
	AppTheme.set_theme_mode(_original_mode)


func _sample_model(grid_size := 9, puzzle_seed := 101) -> MinesweeperLogic:
	var puzzle := MinesweeperGenerator.generate(grid_size, puzzle_seed)
	assert_not_null(puzzle)
	return MinesweeperLogic.new(puzzle)


func _make_board(model: MinesweeperLogic = null, board_size := Vector2(360, 360)) -> MinesweeperBoard:
	var board := MinesweeperBoard.new()
	board.size = board_size
	add_child_autofree(board)
	if model != null:
		board.setup(model)
	return board


func _apply_theme_case(theme_name: String) -> void:
	match theme_name:
		"custom":
			var idx := AppTheme.palette.add_custom_palette(
				"MinesweeperVisDark",
				Color(0.05, 0.02, 0.10),
				Color(2.0, 1.4, 0.0),
				Color(2.0, 0.2, 1.6),
				Color(2.2, 0.15, 0.15)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		"custom_light":
			var idx := AppTheme.palette.add_custom_palette(
				"MinesweeperVisLight",
				Color(0.96, 0.97, 0.99),
				Color(0.07, 0.16, 0.45),
				Color(0.42, 0.10, 0.56),
				Color(0.72, 0.06, 0.18)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		_:
			AppTheme.set_theme_mode(theme_name)


func _effective_contrast(a: Color, b: Color) -> float:
	var scale := 0.7 if AppTheme.uses_glow() else 1.0
	var l1 := a.clamp().srgb_to_linear().get_luminance() * scale
	var l2 := b.clamp().srgb_to_linear().get_luminance() * scale
	return (maxf(l1, l2) + 0.05) / (minf(l1, l2) + 0.05)


func test_precision_lens_inspects_without_repeating_press_actions() -> void:
	var original := PlatformSettings.precision_lens_enabled
	PlatformSettings.precision_lens_enabled = true
	var board := _make_board(_sample_model(9))
	var taps: Array = []
	board.cell_tapped.connect(func(i: int, flag: bool) -> void: taps.append([i, flag]))
	var touch := InputEventScreenTouch.new()
	touch.position = board.cell_rect(0).get_center()
	touch.pressed = true
	board._gui_input(touch)
	assert_null(board.get_node_or_null("PrecisionLens"))
	taps.clear()
	board.setup(_sample_model(12))
	touch.position = board.cell_rect(0).get_center()
	board._gui_input(touch)
	assert_eq(taps, [[0, false]])
	var lens := board.get_node("PrecisionLens") as ColorRect
	assert_true(lens.visible)
	var start := lens.position
	var drag := InputEventScreenDrag.new()
	drag.position = board.cell_rect(143).get_center()
	board._gui_input(drag)
	assert_ne(lens.position, start)
	assert_true(board.get_viewport_rect().encloses(lens.get_global_rect()))
	touch.pressed = false
	board._gui_input(touch)
	assert_false(lens.visible)
	assert_eq(taps, [[0, false]])
	assert_false(lens.is_processing())

	var pos := board.cell_rect(20).get_center()
	board._gui_input(GutInputFactory.new_mouse_button_event(pos, pos, true, MOUSE_BUTTON_RIGHT))
	assert_eq(taps.back(), [20, true])
	assert_true(lens.visible)
	board.hide()
	board.show()
	assert_false(lens.visible)
	board._gui_input(GutInputFactory.mouse_left_button_down(pos))
	board.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	assert_false(lens.visible)
	PlatformSettings.precision_lens_enabled = false
	board._gui_input(GutInputFactory.mouse_left_button_down(pos))
	assert_eq(taps.back(), [20, false])
	assert_false(lens.visible)
	PlatformSettings.precision_lens_enabled = original


func test_slate_shader_mounts_syncs_revealed_mask_and_stays_idle_when_static() -> void:
	var board := _make_board()
	assert_eq(board._surface.shader, MinesweeperBoard.SLATE_SHADER)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())

	var model := _sample_model(9, 101)
	board.setup(model)
	assert_true(board._tray.visible)
	assert_eq(board._tray.get_child_count(), 1)
	var glass := board._tray.get_child(0) as ColorRect
	assert_not_null(glass)
	assert_same(glass.material, board._surface)
	assert_eq(int(board._surface.get_shader_parameter("side")), 9)
	assert_false(board.is_processing(), "Static slate board must not run idle _process()")

	# Revealing opening pocket populates revealed_mask uniform cleanly.
	var res := model.reveal(model.puzzle.start_index)
	assert_true(bool(res.get("changed", false)))
	board.refresh(model.puzzle.start_index, false)
	var mask: PackedInt32Array = board._surface.get_shader_parameter("revealed_mask")
	assert_eq(mask.size(), MinesweeperBoard.MAX_CELLS)
	assert_eq(mask[model.puzzle.start_index], 1)

	# Exploding a mine marks its pocket with state 2.
	var mine_idx := model.puzzle.mines.find(1)
	assert_gte(mine_idx, 0)
	model.reveal(mine_idx)
	board.refresh(mine_idx, false)
	mask = board._surface.get_shader_parameter("revealed_mask")
	assert_eq(mask[mine_idx], 2)

	board.setup(null)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())


func test_all_five_themes_sync_uniforms_wcag_contrast_and_render_all_sizes() -> void:
	var expectations := {
		"neon": {"neon": true, "dark_mode": true, "uses_glow": true, "custom_palette": false},
		"dark": {"neon": false, "dark_mode": true, "uses_glow": false, "custom_palette": false},
		"light": {"neon": false, "dark_mode": false, "uses_glow": false, "custom_palette": false},
		"custom": {"neon": true, "dark_mode": true, "uses_glow": true, "custom_palette": true},
		"custom_light": {"neon": true, "dark_mode": false, "uses_glow": false, "custom_palette": true},
	}

	var board := _make_board(_sample_model(9, 101))
	for theme_name: String in ["neon", "dark", "light", "custom", "custom_light"]:
		_apply_theme_case(theme_name)
		var exp: Dictionary = expectations[theme_name]
		assert_eq(bool(board._surface.get_shader_parameter("neon")), exp["neon"], theme_name + " neon uniform")
		assert_eq(bool(board._surface.get_shader_parameter("dark_mode")), exp["dark_mode"], theme_name + " dark_mode uniform")
		assert_eq(bool(board._surface.get_shader_parameter("uses_glow")), exp["uses_glow"], theme_name + " uses_glow uniform")
		assert_eq(bool(board._surface.get_shader_parameter("custom_palette")), exp["custom_palette"], theme_name + " custom_palette uniform")
		assert_eq(board.self_modulate, MenuStyle.content_tint(), theme_name + " content_tint")

		var pal := board._palette()

		# Covered raised tiles must differ visibly in luminance from recessed revealed pockets (monochrome).
		var tile_sep := _effective_contrast(pal["hidden_face"], pal["revealed_face"])
		assert_gte(tile_sep, 1.35, "%s hidden vs revealed luminance separation %.2f too low" % [theme_name, tile_sep])

		# All 1-8 digits must exceed WCAG AA >= 4.5:1 on the recessed revealed face.
		for num in range(1, 9):
			var num_col := board._number_color(num, pal["revealed_face"])
			var ratio := _effective_contrast(num_col, pal["revealed_face"])
			assert_gte(ratio, 4.5, "%s digit %d contrast %.2f < 4.5" % [theme_name, num, ratio])

		# Flagstaff, crimson pennant, safe compass star, mines, error, and hints must clear WCAG AA.
		var pairs := [
			["brass_hi", pal["brass_hi"], pal["hidden_cap"]],
			["pennant", pal["pennant"], pal["hidden_cap"]],
			["safe_col", pal["safe_col"], pal["hidden_cap"]],
			["hint_hid", pal["hint_hid"], pal["hidden_cap"]],
			["mine_body", pal["mine_body"], pal["revealed_face"]],
			["error_col", pal["error_col"], pal["revealed_face"]],
			["hint_rev", pal["hint_rev"], pal["revealed_face"]],
		]
		for pair: Array in pairs:
			var ratio := _effective_contrast(pair[1], pair[2])
			assert_gte(ratio, 4.5, "%s %s contrast %.2f < 4.5" % [theme_name, pair[0], ratio])

		# Render across Quick (6x6), Classic (9x9), and Challenge (12x12) including opening, flags & hints.
		for sz: int in MinesweeperPuzzle.SIZES:
			var model := _sample_model(sz, 31 + sz)
			board.setup(model)
			board.queue_redraw()
			await wait_process_frames(1)
			model.reveal(model.puzzle.start_index)
			var hint := model.use_hint()
			if hint.has("hint"):
				var h: Dictionary = hint["hint"]
				board.set_hint_highlight(int(h.get("index", -1)), h.get("clues", PackedInt32Array()))
			board.refresh(model.puzzle.start_index, false)
			await wait_process_frames(1)


func test_flood_sinks_outward_without_delaying_the_reveal_or_undo() -> void:
	var model := _sample_model(9, 101)
	var board := _make_board(model)
	var origin := model.puzzle.start_index
	var revealed: PackedInt32Array = model.reveal(origin).changed_indices
	board.refresh(origin)
	assert_gt(revealed.size(), 1)
	var far := revealed[-1]
	assert_eq(model.cells[far], MinesweeperLogic.REVEALED)
	board._transition_tween.custom_step(0.055)
	assert_gt(board._reveal_progress(origin), board._reveal_progress(far))
	assert_true(model.undo().changed)
	board.refresh(origin)
	assert_eq(model.cells[far], MinesweeperLogic.HIDDEN)
	assert_eq(board._reveal_progress(far), 1.0)
	assert_null(board._transition_tween)


func test_reduce_motion_skips_and_cancels_transition_tweens() -> void:
	var model := _sample_model(6, 42)
	var board := _make_board(model)

	# With reduce_motion enabled, reveal/flag refresh spawns zero tweens and finalizes immediately.
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	model.reveal(model.puzzle.start_index)
	board.refresh(model.puzzle.start_index, true)
	assert_null(board._tween, "reduce_motion must skip highlight pulse tween")
	assert_null(board._transition_tween, "reduce_motion must skip reveal settle tween")
	assert_almost_eq(board._transition_progress, 1.0, 0.0001)
	assert_false(board.is_processing())

	# With motion enabled, a move starts bounded tweens; toggling reduce_motion stops them cleanly.
	PlatformSettings.reduce_motion = false
	PlatformSettings.settings_changed.emit()
	var hidden_idx := model.cells.find(MinesweeperLogic.HIDDEN)
	assert_gte(hidden_idx, 0)
	model.toggle_flag(hidden_idx)
	board.refresh(hidden_idx, true)
	assert_not_null(board._tween)
	assert_not_null(board._transition_tween)

	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_null(board._tween)
	assert_null(board._transition_tween)
	assert_almost_eq(board._transition_progress, 1.0, 0.0001)
	assert_false(board.is_processing())


func test_replay_preview_disables_input_tweens_and_idle_processing() -> void:
	var model := _sample_model(9, 101)
	model.reveal(model.puzzle.start_index)
	var adapter := MinesweeperReplayAdapter.new()
	var initial := model.board_state()
	var preview := adapter.setup_playback(initial) as MinesweeperBoard
	assert_not_null(preview)
	preview.size = Vector2(200, 200)
	add_child_autofree(preview)
	adapter.reset_to_state(initial, preview)

	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_true(preview._tray.visible)
	assert_eq(preview._surface.shader, MinesweeperBoard.SLATE_SHADER)
	assert_false(preview.is_processing())

	# Refreshing in replay preview mode never spawns tweens even when animate=true.
	var hidden_idx := preview.logic.cells.find(MinesweeperLogic.HIDDEN)
	assert_gte(hidden_idx, 0)
	preview.logic.toggle_flag(hidden_idx)
	preview.refresh(hidden_idx, true)
	assert_null(preview._tween)
	assert_null(preview._transition_tween)
	assert_almost_eq(preview._transition_progress, 1.0, 0.0001)

	# Direct input events are safely ignored in replay preview mode.
	var taps: Array = []
	preview.cell_tapped.connect(func(idx: int, flag: bool) -> void: taps.append([idx, flag]))
	var center := preview.cell_rect(hidden_idx).get_center()
	preview._gui_input(GutInputFactory.mouse_left_button_down(center))
	preview._gui_input(GutInputFactory.new_mouse_button_event(center, center, true, MOUSE_BUTTON_RIGHT))
	assert_true(taps.is_empty())
	preview.queue_redraw()
	await wait_process_frames(1)
