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


func _sample_anchors() -> Dictionary:
	return {
		Vector2i(1, 0): {"area": 6, "shape": ShikakuLogic.SHAPE_WIDE},
		Vector2i(0, 3): {"area": 6, "shape": ShikakuLogic.SHAPE_TALL},
		Vector2i(3, 1): {"area": 4, "shape": ShikakuLogic.SHAPE_SQUARE},
		Vector2i(3, 3): {"area": 0, "shape": ShikakuLogic.SHAPE_ANY},
		Vector2i(4, 4): {"area": 3, "shape": ShikakuLogic.SHAPE_ABSENT},
	}


func _make_board(preview := false) -> ShikakuBoard:
	var board := ShikakuBoard.new()
	board.size = Vector2(360, 360)
	if preview:
		board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child_autofree(board)
	board.setup(5, 5, _sample_anchors())
	return board


func _apply_theme_case(theme_name: String) -> void:
	match theme_name:
		"custom":
			var idx := AppTheme.palette.add_custom_palette(
				"ShikakuVisDark",
				Color(0.05, 0.02, 0.10),
				Color(2.0, 1.4, 0.0),
				Color(2.0, 0.2, 1.6),
				Color(2.2, 0.15, 0.15)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		"custom_light":
			var idx := AppTheme.palette.add_custom_palette(
				"ShikakuVisLight",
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


func test_acrylic_shader_mounts_on_tray_and_runs_zero_idle_process() -> void:
	var board := ShikakuBoard.new()
	board.size = Vector2(360, 360)
	add_child_autofree(board)
	assert_eq(board._surface.shader, ShikakuBoard.ACRYLIC_SHADER)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())

	board.setup(5, 5, _sample_anchors())
	assert_true(board._tray.visible)
	assert_eq(board._tray.get_child_count(), 1)
	var glass := board._tray.get_child(0) as ColorRect
	assert_not_null(glass)
	assert_same(glass.material, board._surface)
	assert_eq(board._surface.get_shader_parameter("dimensions"), Vector2(5, 5))
	assert_false(board.is_processing(), "ShikakuBoard must never run an idle _process loop")

	# Also verify set_script() instantiation path used by legacy board tests
	var scripted := Control.new()
	scripted.set_script(preload("res://scripts/shikaku/shikaku_board.gd"))
	scripted.size = Vector2(300, 300)
	add_child_autofree(scripted)
	scripted.setup(5, 5, _sample_anchors())
	assert_eq(scripted._surface.shader, ShikakuBoard.ACRYLIC_SHADER)
	assert_false(scripted.is_processing())


func test_all_five_themes_sync_shader_uniforms_and_wcag_anchor_contrast() -> void:
	var board := _make_board()
	# Add adjacent locked tiles + a wrong-flagged tile + live drag preview
	board.add_rect(Rect2i(0, 0, 3, 2))
	board.add_rect(Rect2i(0, 2, 2, 3))
	board.add_rect(Rect2i(3, 0, 2, 2))
	var wrong: Array[Rect2i] = []
	wrong.append(Rect2i(3, 0, 2, 2))
	board.refresh_error_state(wrong)
	board._dragging = true
	board._drag_preview = Rect2i(2, 2, 3, 2)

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

		# Uncovered anchor contrast against drafting substrate
		var substrate := board._substrate_sample_color()
		var uncovered_ink := board._anchor_ink(substrate, false, false)
		var sub_ratio := ThemePalette.contrast_ratio(_effective_color(uncovered_ink), _effective_color(substrate))
		assert_gte(sub_ratio, 4.5, "%s uncovered anchor contrast %.2f < 4.5" % [theme_name, sub_ratio])

		# Covered anchor contrast across all 8 frosted acrylic palette colors
		for p_idx in ShikakuBoard.PALETTE.size():
			var tile_bg := board._tile_fill_color(ShikakuBoard.PALETTE[p_idx], false)
			var tile_ink := board._anchor_ink(tile_bg, true, false)
			var tile_ratio := ThemePalette.contrast_ratio(_effective_color(tile_ink), _effective_color(tile_bg))
			assert_gte(tile_ratio, 4.5, "%s palette[%d] anchor contrast %.2f < 4.5" % [theme_name, p_idx, tile_ratio])

		# Wrong-placement tile anchor contrast
		var err_bg := board._tile_fill_color(ShikakuBoard.PALETTE[0], true)
		var err_ink := board._anchor_ink(err_bg, true, true)
		var err_ratio := ThemePalette.contrast_ratio(_effective_color(err_ink), _effective_color(err_bg))
		assert_gte(err_ratio, 4.5, "%s error tile anchor contrast %.2f < 4.5" % [theme_name, err_ratio])

		board.queue_redraw()
		await wait_process_frames(1)


func test_live_drag_preview_reports_overlap_and_exact_match_feedback() -> void:
	var board := _make_board()
	board.add_rect(Rect2i(0, 0, 3, 2))

	# Exact match on 2x2 Square anchor at (3,1) with area 4
	board._drag_preview = Rect2i(3, 0, 2, 2)
	var valid_state := board._preview_feedback_state()
	assert_false(bool(valid_state["overlaps"]))
	assert_true(bool(valid_state["valid_match"]))
	assert_eq(int(valid_state["area"]), 4)

	# Overlapping an existing placed tile flags overlap
	board._drag_preview = Rect2i(2, 0, 2, 2)
	var overlap_state := board._preview_feedback_state()
	assert_true(bool(overlap_state["overlaps"]))
	assert_false(bool(overlap_state["valid_match"]))


func test_perimeter_trace_skips_restored_rectangles_and_cancels_on_erase() -> void:
	var board := ShikakuBoard.new()
	board.size = Vector2(360, 360)
	add_child_autofree(board)
	board.setup(5, 5, {Vector2i.ZERO: 8, Vector2i(0, 2): 12}, ShikakuLogic.RULE_SET_PERIMETERS)
	board.add_rect(Rect2i(0, 0, 2, 2), false)
	assert_null(board._gleam_tween)
	board.add_rect(Rect2i(0, 2, 5, 1))
	var trace := board._gleam_tween
	trace.custom_step(0.25)
	assert_eq(board._gleam_index, 1)
	assert_gt(board._gleam_progress, 0.0)
	board.remove_rect(1)
	assert_false(trace.is_valid())
	assert_eq(board._gleam_index, -1)
	assert_eq(board.placed_rects, [Rect2i(0, 0, 2, 2)])


func test_reduce_motion_skips_and_cancels_gleam_and_win_flash() -> void:
	var board := _make_board()

	# With motion enabled, placing a tile starts a short bounded gleam tween
	PlatformSettings.reduce_motion = false
	board.add_rect(Rect2i(0, 0, 3, 2))
	assert_not_null(board._gleam_tween)
	assert_eq(board._gleam_index, 0)
	assert_false(board.is_processing())

	# Enabling reduce_motion cancels active gleam immediately
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_null(board._gleam_tween)
	assert_eq(board._gleam_index, -1)
	assert_almost_eq(board._gleam_progress, 0.0, 0.0001)

	# New placements under reduce_motion never spawn gleam tweens
	board.add_rect(Rect2i(0, 2, 2, 3))
	assert_null(board._gleam_tween)
	assert_eq(board._gleam_index, -1)

	# flash_all respects reduce_motion and leaves modulate untouched
	var orig_mod := board.modulate
	board.flash_all(Color.CYAN, 0.25)
	assert_eq(board.modulate, orig_mod)


func test_replay_preview_mounts_shader_ignores_input_and_skips_tweens() -> void:
	var adapter := ShikakuReplayAdapter.new()
	var initial := {
		"width": 5,
		"height": 5,
		"mode": ShikakuLogic.RULE_SET_SHAPES,
		"anchors": {
			"1,0": {"area": 6, "shape": ShikakuLogic.SHAPE_WIDE},
			"3,1": {"area": 4, "shape": ShikakuLogic.SHAPE_SQUARE},
		},
		"placed_rects": [{"x": 0, "y": 0, "w": 3, "h": 2}],
	}
	var preview := adapter.setup_playback(initial) as ShikakuBoard
	assert_not_null(preview)
	preview.size = Vector2(220, 220)
	add_child_autofree(preview)
	adapter.reset_to_state(initial, preview)

	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_true(preview._tray.visible)
	assert_eq(preview._surface.shader, ShikakuBoard.ACRYLIC_SHADER)
	assert_false(preview.is_processing())
	assert_null(preview._gleam_tween, "Replay preview must never start gleam tweens")

	var placed: Array = []
	var tapped: Array = []
	preview.rectangle_placed.connect(func(r: Rect2i) -> void: placed.append(r))
	preview.rectangle_tapped.connect(func(i: int) -> void: tapped.append(i))
	var c0 := preview.get_cell_center(0, 0)
	var c1 := preview.get_cell_center(3, 1)
	preview._gui_input(GutInputFactory.mouse_left_button_down(c0))
	preview._gui_input(GutInputFactory.mouse_left_button_down(c1))
	preview._gui_input(GutInputFactory.mouse_left_button_up(c1))
	assert_true(placed.is_empty())
	assert_true(tapped.is_empty())
	assert_false(preview._dragging)
	preview.queue_redraw()
	await wait_process_frames(1)
