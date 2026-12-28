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


func _sample_model(tier := 1) -> SlitherlinkLogic:
	var model := SlitherlinkLogic.from_puzzle({"clues": SlitherlinkGenerator.FALLBACK[tier]}, tier)
	assert_not_null(model)
	return model


func _make_board(model: SlitherlinkLogic = null, board_size := Vector2(360, 360)) -> SlitherlinkBoard:
	var board := SlitherlinkBoard.new()
	board.size = board_size
	add_child_autofree(board)
	if model != null:
		board.setup(model)
	return board


func _apply_theme_case(theme_name: String) -> void:
	match theme_name:
		"custom":
			var idx := AppTheme.palette.add_custom_palette(
				"SlitherlinkVisDark",
				Color(0.05, 0.02, 0.10),
				Color(2.0, 1.4, 0.0),
				Color(2.0, 0.2, 1.6),
				Color(2.2, 0.15, 0.15)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		"custom_light":
			var idx := AppTheme.palette.add_custom_palette(
				"SlitherlinkVisLight",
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


func test_chart_shader_mounts_on_tray_and_stays_idle_when_static() -> void:
	var board := _make_board()
	assert_eq(board._surface.shader, SlitherlinkBoard.CHART_SHADER)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())

	var model := _sample_model(1)
	board.setup(model)
	assert_true(board._tray.visible)
	assert_eq(board._tray.get_child_count(), 1)
	var glass := board._tray.get_child(0) as ColorRect
	assert_not_null(glass)
	assert_same(glass.material, board._surface)
	assert_eq(int(board._surface.get_shader_parameter("grid_size")), model.size)
	assert_false(board.is_processing(), "Static constellation chart must not run idle _process()")

	board.setup(null)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())


func test_all_five_themes_sync_uniforms_wcag_contrast_and_render_all_tiers() -> void:
	var expectations := {
		"neon": {"neon": true, "dark_mode": true, "uses_glow": true, "custom_palette": false},
		"dark": {"neon": false, "dark_mode": true, "uses_glow": false, "custom_palette": false},
		"light": {"neon": false, "dark_mode": false, "uses_glow": false, "custom_palette": false},
		"custom": {"neon": true, "dark_mode": true, "uses_glow": true, "custom_palette": true},
		"custom_light": {"neon": true, "dark_mode": false, "uses_glow": false, "custom_palette": true},
	}

	var board := _make_board(_sample_model(1))
	for theme_name: String in ["neon", "dark", "light", "custom", "custom_light"]:
		_apply_theme_case(theme_name)
		var exp: Dictionary = expectations[theme_name]
		assert_eq(bool(board._surface.get_shader_parameter("neon")), exp["neon"], theme_name + " neon uniform")
		assert_eq(bool(board._surface.get_shader_parameter("dark_mode")), exp["dark_mode"], theme_name + " dark_mode uniform")
		assert_eq(bool(board._surface.get_shader_parameter("uses_glow")), exp["uses_glow"], theme_name + " uses_glow uniform")
		assert_eq(bool(board._surface.get_shader_parameter("custom_palette")), exp["custom_palette"], theme_name + " custom_palette uniform")
		assert_eq(board.self_modulate, MenuStyle.content_tint(), theme_name + " content_tint")

		var pal := board._palette()
		if theme_name in ["light", "custom_light"]:
			assert_false(ThemePalette.is_dark_color(pal["chart_bg"]), "%s must use bright drafting vellum" % theme_name)
		else:
			assert_true(ThemePalette.is_dark_color(pal["chart_bg"]), "%s must use deep astral sky" % theme_name)

		var pairs := [
			["clue_pending", pal["clue_pending"]],
			["clue_met", pal["clue_met"]],
			["clue_conflict", pal["clue_conflict"]],
			["ribbon_core", pal["ribbon_core"]],
			["accent", pal["accent"]],
			["cross_ink", pal["cross_ink"]],
			["pin_idle_face", pal["pin_idle_face"]],
			["pin_active_face", pal["pin_active_face"]],
		]
		for pair: Array in pairs:
			var ratio := _effective_contrast(pair[1], pal["chart_bg"])
			assert_gte(ratio, 4.5, "%s %s contrast %.2f < 4.5" % [theme_name, pair[0], ratio])

		# Render all 4 grid tiers (4x4, 5x5, 7x7, 9x9 Expert) with ribbons, X marks, conflicts & hints.
		for tier in SlitherlinkLogic.SIZES.size():
			var model := _sample_model(tier)
			var placed := 0
			for e in model.edges.size():
				if model.solution[e] == SlitherlinkLogic.LINE and placed < 5:
					model.move(e, SlitherlinkLogic.LINE)
					placed += 1
				elif model.solution[e] == SlitherlinkLogic.EMPTY and e % 7 == 0:
					model.move(e, SlitherlinkLogic.CROSS)
			board.setup(model)
			assert_eq(int(board._surface.get_shader_parameter("grid_size")), model.size)
			var hint := model.hint_with_reason()
			board.refresh(int(hint.get("index", -1)), str(hint.get("reason", "")))
			board.queue_redraw()
			await wait_process_frames(1)


func test_stroke_trail_retracts_and_win_gleam_visits_every_edge_once() -> void:
	var model := _sample_model()
	var board := _make_board(model)
	var grid := board.grid_rect()
	var step := grid.size.x / (model.size + 1)
	var start := board._dot_position(0, grid, step)
	board.stroke_requested.connect(func(_path: Array[int]) -> void: pass)
	board._gui_input(GutInputFactory.mouse_left_button_down(start))
	board._extend_stroke(board._dot_position(2, grid, step))
	assert_eq(board._gleam, [1, 2])
	board._extend_stroke(board._dot_position(1, grid, step))
	assert_true(board._motion._tweens.is_empty())
	assert_eq(board._stroke_dots, [0, 1])
	board._cancel_stroke()
	model.values = model.solution.duplicate()
	board.refresh()
	board.play_solution()
	assert_eq(board._gleam.front(), board._gleam.back())
	var seen := {}
	for i in board._gleam.size() - 1:
		var edge := model.edge_between(board._gleam[i], board._gleam[i + 1])
		assert_eq(model.values[edge], SlitherlinkLogic.LINE)
		assert_false(seen.has(edge))
		seen[edge] = true
	assert_eq(seen.size(), model.solution.count(SlitherlinkLogic.LINE))


func test_reduce_motion_skips_and_cancels_hint_pulse_tween() -> void:
	var model := _sample_model(0)
	var board := _make_board(model)

	# With reduce_motion enabled, hint refresh skips pulse tween cleanly.
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	board.refresh(0, "Hint test")
	assert_null(board._hint_tween, "reduce_motion must skip hint pulse tween")
	assert_almost_eq(board._hint_pulse, 0.0, 0.0001)
	assert_false(board.is_processing())

	# With motion enabled, hint starts bounded pulse tween; reduce_motion kills it immediately.
	PlatformSettings.reduce_motion = false
	PlatformSettings.settings_changed.emit()
	board.refresh(0, "Hint test")
	assert_not_null(board._hint_tween)

	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_null(board._hint_tween)
	assert_almost_eq(board._hint_pulse, 0.0, 0.0001)
	assert_false(board.is_processing())


func test_replay_preview_disables_input_tweens_and_idle_processing() -> void:
	var model := _sample_model(1)
	var first_line := model.solution.find(SlitherlinkLogic.LINE)
	assert_gte(first_line, 0)
	model.move(first_line, SlitherlinkLogic.LINE)

	var adapter := SlitherlinkReplayAdapter.new()
	var saved := model.serialize()
	var preview := adapter.setup_playback(saved) as SlitherlinkBoard
	assert_not_null(preview)
	preview.size = Vector2(200, 200)
	add_child_autofree(preview)
	adapter.reset_to_state(saved, preview)

	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(preview.focus_mode, Control.FOCUS_NONE)
	assert_true(preview._tray.visible)
	assert_eq(preview._surface.shader, SlitherlinkBoard.CHART_SHADER)
	assert_false(preview.is_processing())

	# Highlighting in replay preview never spawns tweens.
	preview.refresh(first_line)
	assert_null(preview._hint_tween)
	assert_almost_eq(preview._hint_pulse, 0.0, 0.0001)

	# Input events are ignored safely in replay preview mode.
	var requests: Array = []
	preview.move_requested.connect(func(i: int, v: int) -> void: requests.append(Vector2i(i, v)))
	var grid := preview.grid_rect()
	var step := grid.size.x / (preview.logic.size + 1)
	var edge := preview.logic.edges[first_line]
	var mid := (preview._dot_position(edge.x, grid, step) + preview._dot_position(edge.y, grid, step)) * 0.5
	preview._gui_input(GutInputFactory.mouse_left_button_down(mid))
	preview._gui_input(GutInputFactory.mouse_left_button_up(mid))
	assert_true(requests.is_empty())
	assert_eq(preview.logic.values[first_line], SlitherlinkLogic.LINE)
	preview.queue_redraw()
	await wait_process_frames(1)
