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


func _make_board(model: PipesLogic = null, preview := false) -> PipesBoard:
	var board := PipesBoard.new()
	board.size = Vector2(360, 360)
	if preview:
		board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child_autofree(board)
	if model != null:
		board.setup(model)
	return board


func _apply_theme_case(theme_name: String) -> void:
	match theme_name:
		"custom":
			var idx := AppTheme.palette.add_custom_palette(
				"PipesVisDark",
				Color(0.05, 0.02, 0.10),
				Color(2.0, 1.4, 0.0),
				Color(2.0, 0.2, 1.6),
				Color(2.2, 0.15, 0.15)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		"custom_light":
			var idx := AppTheme.palette.add_custom_palette(
				"PipesVisLight",
				Color(0.96, 0.97, 0.99),
				Color(0.07, 0.16, 0.45),
				Color(0.42, 0.10, 0.56),
				Color(0.72, 0.06, 0.18)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		_:
			AppTheme.set_theme_mode(theme_name)


func _effective_color(c: Color) -> Color:
	var tint := MenuStyle.content_tint()
	return Color(c.r * tint.r, c.g * tint.g, c.b * tint.b)


func test_circuit_shader_mounts_on_tray_and_runs_zero_idle_process() -> void:
	var board := _make_board()
	assert_eq(board._surface.shader, PipesBoard.CIRCUIT_SHADER)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())

	var puzzle := PipesGenerator.generate(6, 202)
	var model := PipesLogic.new(puzzle)
	board.setup(model)
	assert_true(board._tray.visible)
	assert_eq(board._tray.get_child_count(), 1)
	var glass := board._tray.get_child(0) as ColorRect
	assert_not_null(glass)
	assert_same(glass.material, board._surface)
	assert_eq(board._surface.get_shader_parameter("dimensions"), Vector2(6, 6))
	var src := puzzle.source_index
	assert_eq(board._surface.get_shader_parameter("source_cell"), Vector2(src % 6, src / 6))
	assert_false(board.is_processing(), "PipesBoard must never run idle _process redraws")

	board.setup(null)
	assert_false(board._tray.visible)
	assert_eq(board._surface.get_shader_parameter("source_cell"), Vector2(-1, -1))
	assert_false(board.is_processing())


func test_all_five_palettes_sync_uniforms_and_meet_wcag_contrast() -> void:
	var model := PipesLogic.new(PipesGenerator.generate(8, 303))
	var board := _make_board(model)

	var expectations := {
		"neon": {"neon": true, "dark_mode": true, "uses_glow": true, "custom_palette": false},
		"dark": {"neon": false, "dark_mode": true, "uses_glow": false, "custom_palette": false},
		"light": {"neon": false, "dark_mode": false, "uses_glow": false, "custom_palette": false},
		"custom": {"neon": true, "dark_mode": true, "uses_glow": true, "custom_palette": true},
		"custom_light": {"neon": true, "dark_mode": false, "uses_glow": false, "custom_palette": true},
	}

	for theme_name: String in ["neon", "dark", "light", "custom", "custom_light"]:
		_apply_theme_case(theme_name)
		var exp: Dictionary = expectations[theme_name]
		assert_eq(bool(board._surface.get_shader_parameter("neon")), exp["neon"], theme_name + " neon")
		assert_eq(bool(board._surface.get_shader_parameter("dark_mode")), exp["dark_mode"], theme_name + " dark_mode")
		assert_eq(bool(board._surface.get_shader_parameter("uses_glow")), exp["uses_glow"], theme_name + " uses_glow")
		assert_eq(bool(board._surface.get_shader_parameter("custom_palette")), exp["custom_palette"], theme_name + " custom_palette")
		assert_eq(board.self_modulate, MenuStyle.content_tint(), theme_name + " content_tint")

		var pal := board._palette()
		var bg := _effective_color(pal["tile_bg"])
		for role: String in ["powered_col", "power_b", "lock_col", "error_col", "sec_col", "focus_col"]:
			var fg := _effective_color(pal[role])
			var ratio := ThemePalette.contrast_ratio(fg, bg)
			assert_gte(ratio, 4.5, "%s %s contrast %.2f < 4.5" % [theme_name, role, ratio])

		board.queue_redraw()
		await wait_process_frames(1)


func test_current_forks_and_crosses_a_wrap_port_in_route_order_then_stops_on_undo() -> void:
	# 0 feeds a fork at 1. One arm turns north at 2 to wrap to 14; the other bends at 5.
	var masks := PackedByteArray()
	masks.resize(16)
	masks[0] = PipesPuzzle.EAST
	masks[1] = PipesPuzzle.WEST | PipesPuzzle.SOUTH | PipesPuzzle.EAST
	masks[2] = PipesPuzzle.WEST | PipesPuzzle.NORTH
	masks[14] = PipesPuzzle.SOUTH
	masks[5] = PipesPuzzle.NORTH | PipesPuzzle.EAST
	masks[6] = PipesPuzzle.WEST
	var start := masks.duplicate()
	start[1] = PipesPuzzle.rotate_mask(masks[1], 3)
	var model := PipesLogic.new(PipesPuzzle.new(4, 0, masks, start, PipesPuzzle.RULE_TORUS))
	var board := _make_board(model)
	model.rotate(1)
	board.animate_tile(1, 1)
	assert_eq(board._shimmer_tiles, {1: 1, 2: 2, 5: 2, 14: 3, 6: 3})
	board.play_solution()
	assert_eq(board._shimmer_tiles, {0: 0, 1: 1, 2: 2, 5: 2, 14: 3, 6: 3})
	model.undo()
	board.animate_tile(1, -1)
	assert_true(board._shimmer_tiles.is_empty())
	assert_null(board._shimmer_tween)


func test_one_shot_shimmer_targets_only_newly_energized_tiles_and_respects_reduce_motion() -> void:
	# Build a deterministic 4x4 puzzle and pick a non-source tile whose 1-click CCW rotation disconnects it.
	var sol := PipesGenerator._build_fallback_tree(4, 5)
	var target_idx := -1
	var cur := sol.duplicate()
	for i in sol.size():
		if i == 5:
			continue
		var candidate := sol.duplicate()
		candidate[i] = PipesPuzzle.rotate_mask(sol[i], 3)
		var probe := PipesLogic.new(PipesPuzzle.new(4, 5, sol, candidate))
		if probe.powered[i] == 0:
			target_idx = i
			cur = candidate
			break
	assert_gte(target_idx, 0, "Expected at least one tile that disconnects on a 1-click CCW turn")
	var puzzle := PipesPuzzle.new(4, 5, sol, cur)
	var model := PipesLogic.new(puzzle)
	var already_powered: Array[int] = []
	for i in model.powered.size():
		if model.powered[i] != 0:
			already_powered.append(i)
	assert_eq(model.powered[target_idx], 0)

	var board := _make_board(model)
	assert_false(board.is_processing())

	# Rotate target tile CW with motion enabled: shimmer triggers ONLY on newly energized tiles.
	var res := model.rotate(target_idx, 1)
	assert_true(res.get("changed", false))
	assert_eq(model.powered[target_idx], 1)
	board.animate_tile(target_idx, 1, true)
	assert_true(board._shimmer_tiles.has(target_idx), "Newly energized tile must receive connection shimmer")
	for old_idx in already_powered:
		assert_false(board._shimmer_tiles.has(old_idx), "Already-powered tile %d must not shimmer" % old_idx)
	assert_not_null(board._shimmer_tween)
	assert_false(board.is_processing(), "Shimmer uses bounded Tween, never idle _process")

	# Turning on reduce_motion kills active tweens immediately and clears shimmer.
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_null(board._shimmer_tween)
	assert_true(board._shimmer_tiles.is_empty())
	assert_almost_eq(board._shimmer_progress, 0.0, 0.0001)
	assert_true(board._tweens.is_empty())

	# Rotating again under reduce_motion skips shimmer and rotation tweens completely.
	model.rotate(target_idx, 3)
	board.animate_tile(target_idx, 3, true)
	model.rotate(target_idx, 1)
	board.animate_tile(target_idx, 1, true)
	assert_null(board._shimmer_tween)
	assert_true(board._shimmer_tiles.is_empty())
	assert_true(board._tweens.is_empty())
	assert_almost_eq(board._visual_angles[target_idx], 0.0, 0.0001)


func test_torus_mode_keyboard_focus_and_replay_preview_safety() -> void:
	# Torus mode across 4x4, 6x6, 8x8 renders cleanly and wraps keyboard focus.
	var torus_puzzle := PipesGenerator.generate(6, 202, Callable(), PipesPuzzle.RULE_TORUS)
	var torus_model := PipesLogic.new(torus_puzzle)
	torus_model.toggle_lock(0)
	var board := _make_board(torus_model)
	assert_eq(board.focus_mode, Control.FOCUS_ALL)

	board.grab_focus()
	board._focus_cell = Vector2i(0, 0)
	var left_key := InputEventKey.new()
	left_key.keycode = KEY_LEFT
	left_key.pressed = true
	board._gui_input(left_key)
	assert_eq(board._focus_cell, Vector2i(5, 0), "Torus keyboard focus wraps across left/right edges")

	var tapped: Array = []
	board.tile_tapped.connect(func(idx: int, lock_action: bool) -> void: tapped.append([idx, lock_action]))
	var space_key := InputEventKey.new()
	space_key.keycode = KEY_SPACE
	space_key.pressed = true
	board._gui_input(space_key)
	assert_eq(tapped.size(), 1)
	assert_eq(tapped[0], [5, false])

	board.set_hint_highlight(2)
	board.queue_redraw()
	await wait_process_frames(1)

	# Replay preview (MOUSE_FILTER_IGNORE) disables focus, ignores taps, and never animates.
	var adapter := PipesReplayAdapter.new()
	var saved := torus_model.board_state()
	var preview := adapter.setup_playback(saved) as PipesBoard
	assert_not_null(preview)
	preview.size = Vector2(220, 220)
	add_child_autofree(preview)
	adapter.reset_to_state(saved, preview)

	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(preview.focus_mode, Control.FOCUS_NONE)
	assert_eq(preview._surface.shader, PipesBoard.CIRCUIT_SHADER)
	assert_true(preview._tray.visible)
	assert_false(preview.is_processing())

	var preview_taps: Array = []
	preview.tile_tapped.connect(func(idx: int, _lock: bool) -> void: preview_taps.append(idx))
	var click := GutInputFactory.mouse_left_button_down(preview.cell_rect(1).get_center())
	preview._gui_input(click)
	assert_true(preview_taps.is_empty(), "Replay preview must ignore pointer input")

	preview.animate_tile(1, 1, true)
	assert_true(preview._tweens.is_empty(), "Replay preview must never spawn rotation tweens")
	assert_null(preview._shimmer_tween, "Replay preview must never spawn shimmer tweens")
