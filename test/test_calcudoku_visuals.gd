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


func _sample_model(n: int = 5) -> CalcudokuLogic:
	var fb := CalcudokuGenerator._raw_fallback(n)
	var model := CalcudokuLogic.new()
	assert_true(model.setup(n, fb["cages"], fb["solution"]))
	var sol: PackedInt32Array = fb["solution"]
	# Satisfy cage 0 cleanly
	for idx: int in model.cages[0]["cells"]:
		model.set_value(idx, sol[idx], false)
	# Add a duplicate conflict and pencil notes
	if n >= 5:
		model.set_value(10, 2, false)
		model.set_value(11, 2, false)
		model.toggle_note(12, 1)
		model.toggle_note(12, 3)
		model.toggle_note(12, n)
	return model


func _make_board(model: CalcudokuLogic = null, board_size := Vector2(360, 440)) -> CalcudokuBoard:
	var board := CalcudokuBoard.new()
	board.size = board_size
	add_child_autofree(board)
	if model != null:
		board.setup(model)
	return board


func test_notes_fan_back_out_on_undo_and_never_linger_after_reduce_motion() -> void:
	var model := _sample_model()
	var board := _make_board(model)
	var mask := model.notes[12]
	assert_true(model.set_value(12, 3).changed)
	board.refresh(12)
	assert_eq(model.notes[12], 0)
	assert_eq(board._fold.poses[12].mask, mask)
	board._fold._tweens[12].custom_step(0.08)
	var mid := board._fold.poses[12].amount
	assert_between(mid, 0.01, 0.99)
	assert_true(model.undo().changed)
	board.refresh(12)
	assert_eq(model.notes[12], mask)
	assert_eq(board._fold.poses[12].amount, mid)
	board._fold._tweens[12].custom_step(0.04)
	assert_lt(board._fold.poses[12].amount, mid)
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_true(board._fold.poses.is_empty())
	assert_true(model.redo().changed)
	board.refresh(12)
	assert_true(board._fold.poses.is_empty())
	assert_eq(model.values[12], 3)


func _apply_theme_case(theme_name: String) -> void:
	match theme_name:
		"custom":
			var idx := AppTheme.palette.add_custom_palette(
				"CalcudokuVisDark",
				Color(0.05, 0.02, 0.10),
				Color(2.0, 1.4, 0.0),
				Color(2.0, 0.2, 1.6),
				Color(2.2, 0.15, 0.15)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		"custom_light":
			var idx := AppTheme.palette.add_custom_palette(
				"CalcudokuVisLight",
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


func test_glass_shader_mounts_on_tray_and_toggles_with_setup() -> void:
	var board := _make_board()
	assert_eq(board._surface.shader, CalcudokuBoard.GLASS_SHADER)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())

	var model := _sample_model(5)
	board.setup(model)
	assert_true(board._tray.visible)
	assert_eq(board._tray.get_child_count(), 1)
	var glass := board._tray.get_child(0) as ColorRect
	assert_not_null(glass)
	assert_same(glass.material, board._surface)
	assert_eq(int(board._surface.get_shader_parameter("side")), 5)
	assert_false(board.is_processing(), "CalcudokuBoard must never run an idle _process loop")

	board.setup(null)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())


func test_adjacent_cages_never_share_glass_tint_across_all_sizes() -> void:
	var board := _make_board()
	for n: int in CalcudokuLogic.SIZES:
		var model := _sample_model(n)
		board.setup(model)
		var colors: PackedInt32Array = board._resolved_cage_colors
		assert_eq(colors.size(), model.cages.size())
		for r in n:
			for c in n:
				var idx := r * n + c
				var ci := model.cell_to_cage[idx]
				if c + 1 < n:
					var cj := model.cell_to_cage[idx + 1]
					if ci != cj:
						assert_ne(colors[ci], colors[cj], "%dx%d horizontal neighbors share tint" % [n, n])
				if r + 1 < n:
					var ck := model.cell_to_cage[idx + n]
					if ci != ck:
						assert_ne(colors[ci], colors[ck], "%dx%d vertical neighbors share tint" % [n, n])


func test_recessed_operation_badges_clear_digits_and_notes_including_7x7_expert() -> void:
	var board := _make_board(null, Vector2(358, 430))
	for n: int in CalcudokuLogic.SIZES:
		var model := _sample_model(n)
		board.setup(model)
		var grid := board.grid_rect()
		var side := grid.size.x / float(n)
		var cage_w := clampf(side * 0.064, 2.8, 4.6)
		var digit_px := clampi(roundi(side * 0.44), 13, 40)
		var digit_half_h := (board._bold.get_ascent(digit_px) + board._bold.get_descent(digit_px)) * 0.36
		for ci in model.cages.size():
			var cage: Dictionary = model.cages[ci]
			var top_idx: int = int(cage["cells"][0])
			var r := top_idx / n
			var c := top_idx % n
			var cell_rect := Rect2(grid.position + Vector2(c, r) * side, Vector2.ONE * side)
			var layout := board._clue_badge_layout(
				cell_rect.position, side, cage_w, int(cage["target"]), str(cage["op"]), model.cage_state[ci]
			)
			var pill: Rect2 = layout["rect"]
			assert_true(cell_rect.encloses(pill), "%dx%d pill must stay inside anchor cell" % [n, n])
			var digit_top := cell_rect.position.y + side * 0.60 - digit_half_h
			assert_lt(pill.end.y, digit_top, "%dx%d pill must not collide with placed digit" % [n, n])
			var notes_rect := board._notes_area_rect(cell_rect, true, float(layout["bottom_rel"]))
			assert_gte(notes_rect.position.y, pill.end.y, "%dx%d notes area must sit below pill" % [n, n])
			assert_true(cell_rect.encloses(notes_rect), "%dx%d notes area must stay inside cell" % [n, n])


func test_all_five_themes_sync_shader_uniforms_and_wcag_contrast() -> void:
	var model := _sample_model(5)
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

		var dark := board._is_dark_surface()
		for tint_idx in 4:
			var bg := board._cage_fill(tint_idx)
			var pill_bg := bg.darkened(0.36 if dark else 0.085)
			var checks := [
				["digit", board._digit_color(false, false, bg), bg],
				["digit_err", board._digit_color(true, false, bg), bg],
				["note", board._note_color(bg), bg],
				["clue", board._clue_color(CalcudokuLogic.CAGE_INCOMPLETE, pill_bg), pill_bg],
				["clue_sat", board._clue_color(CalcudokuLogic.CAGE_SATISFIED, pill_bg), pill_bg],
				["clue_err", board._clue_color(CalcudokuLogic.CAGE_ERROR, pill_bg), pill_bg],
				["op_glyph", board._op_glyph_color(CalcudokuLogic.CAGE_INCOMPLETE, pill_bg), pill_bg],
			]
			for item: Array in checks:
				var ratio := ThemePalette.contrast_ratio(_effective_color(item[1]), _effective_color(item[2]))
				assert_gte(ratio, 4.5, "%s tint %d %s contrast %.2f < 4.5" % [theme_name, tint_idx, item[0], ratio])

		board.queue_redraw()
		await wait_process_frames(1)


func test_reduce_motion_skips_and_cancels_pulse_tweens_with_zero_idle_redraws() -> void:
	var model := _sample_model(4)
	var board := _make_board(model)
	assert_false(board.is_processing())

	# Motion enabled -> refresh creates a bounded pulse tween
	PlatformSettings.reduce_motion = false
	board.refresh(0)
	assert_not_null(board._tween)
	assert_gt(board._pulse, 0.0)
	assert_false(board.is_processing())

	# Enabling reduce_motion via settings_changed cancels active pulse immediately
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_null(board._tween)
	assert_almost_eq(board._pulse, 0.0, 0.0001)

	# Subsequent refresh under reduce_motion does not spawn a tween
	board.refresh(1)
	assert_null(board._tween)
	assert_almost_eq(board._pulse, 0.0, 0.0001)
	assert_false(board.is_processing())


func test_replay_preview_mounts_shader_ignores_input_and_skips_tweens() -> void:
	var model := _sample_model(5)
	var adapter := CalcudokuReplayAdapter.new()
	var state := model.board_state()
	var preview := adapter.setup_playback(state) as CalcudokuBoard
	assert_not_null(preview)
	preview.size = Vector2(210, 210)
	add_child_autofree(preview)
	adapter.reset_to_state(state, preview)

	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(preview.focus_mode, Control.FOCUS_NONE)
	assert_eq(preview.selected, -1)
	assert_true(preview._tray.visible)
	assert_eq(preview._surface.shader, CalcudokuBoard.GLASS_SHADER)
	assert_false(preview.is_processing())

	preview.refresh(2)
	assert_null(preview._tween, "Replay preview must never start pulse tweens")
	assert_almost_eq(preview._pulse, 0.0, 0.0001)

	var entered: Array = []
	preview.digit_entered.connect(func(idx: int, d: int) -> void: entered.append(Vector2i(idx, d)))
	var center := preview.grid_rect().get_center()
	preview._gui_input(GutInputFactory.mouse_left_button_down(center))
	preview._gui_input(GutInputFactory.mouse_left_button_up(center))
	assert_true(entered.is_empty())
	assert_eq(preview.selected, -1)
	preview.queue_redraw()
	await wait_process_frames(1)
