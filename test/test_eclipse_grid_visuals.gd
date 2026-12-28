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


func _apply_theme_case(theme_name: String) -> void:
	match theme_name:
		"custom":
			var idx := AppTheme.palette.add_custom_palette(
				"EclipseVisDark",
				Color(0.05, 0.02, 0.10),
				Color(2.0, 1.4, 0.0),
				Color(2.0, 0.2, 1.6),
				Color(2.2, 0.15, 0.15)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		"custom_light":
			var idx := AppTheme.palette.add_custom_palette(
				"EclipseVisLight",
				Color(0.96, 0.97, 0.99),
				Color(0.07, 0.16, 0.45),
				Color(0.42, 0.10, 0.56),
				Color(0.72, 0.06, 0.18)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		_:
			AppTheme.set_theme_mode(theme_name)


func _make_board(board_size := Vector2(360, 360), populate := true) -> EclipseGridBoard:
	var board := EclipseGridBoard.new()
	board.size = board_size
	add_child_autofree(board)
	if populate:
		var givens: Array[int] = [
			EclipseGridBoard.PLUS, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.MINUS,
			EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY,
			EclipseGridBoard.EMPTY, EclipseGridBoard.MINUS, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY,
			EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.PLUS, EclipseGridBoard.EMPTY,
		]
		var cells := givens.duplicate()
		cells[1] = EclipseGridBoard.PLUS
		cells[5] = EclipseGridBoard.MINUS
		var h_rels := {Vector2i(0, 0): EclipseGridBoard.EQ, Vector2i(1, 2): EclipseGridBoard.NEQ}
		var v_rels := {Vector2i(1, 0): EclipseGridBoard.NEQ, Vector2i(2, 2): EclipseGridBoard.EQ}
		board.setup(4, givens, cells, h_rels, v_rels)
	return board


func _effective_color(c: Color) -> Color:
	var tint := MenuStyle.content_tint()
	return Color(c.r * tint.r, c.g * tint.g, c.b * tint.b)


func test_observatory_shader_mounts_on_tray_and_toggles_with_setup() -> void:
	var board := _make_board(Vector2(360, 360), false)
	assert_eq(board._surface.shader, EclipseGridBoard.OBSERVATORY_SHADER)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())

	var givens: Array[int] = []
	givens.resize(36)
	givens.fill(EclipseGridBoard.EMPTY)
	givens[0] = EclipseGridBoard.PLUS
	givens[7] = EclipseGridBoard.MINUS
	board.setup(6, givens, givens.duplicate(), {Vector2i(0, 0): EclipseGridBoard.EQ}, {})

	assert_true(board._tray.visible)
	assert_eq(board._tray.get_child_count(), 1)
	var glass := board._tray.get_child(0) as ColorRect
	assert_not_null(glass)
	assert_same(glass.material, board._surface)
	assert_eq(board._surface.get_shader_parameter("dimensions"), Vector2(6, 6))
	assert_false(board.is_processing(), "Observatory board must never incur idle redraws")

	board.setup(0, [], [], {}, {})
	assert_false(board._tray.visible)
	assert_false(board.is_processing())


func test_all_five_palettes_sync_shader_uniforms_and_clasp_wcag_contrast() -> void:
	var board := _make_board()
	var broken: Array[Array] = [[0, 1, true], [1, 5, false]]
	board.update_errors([0, 1])
	board.update_error_relations(broken)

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
		assert_eq(bool(board._surface.get_shader_parameter("neon")), exp["neon"], theme_name + " neon uniform")
		assert_eq(bool(board._surface.get_shader_parameter("dark_mode")), exp["dark_mode"], theme_name + " dark_mode uniform")
		assert_eq(bool(board._surface.get_shader_parameter("uses_glow")), exp["uses_glow"], theme_name + " uses_glow uniform")
		assert_eq(bool(board._surface.get_shader_parameter("custom_palette")), exp["custom_palette"], theme_name + " custom_palette uniform")
		assert_eq(board.self_modulate, MenuStyle.content_tint(), theme_name + " content_tint")

		var pal := board._palette()
		var clasp_ratio := ThemePalette.contrast_ratio(
			_effective_color(pal["clasp_ink"]),
			_effective_color(pal["clasp_face"])
		)
		assert_gte(clasp_ratio, 4.5, "%s normal clasp contrast %.2f < 4.5" % [theme_name, clasp_ratio])

		var broken_ratio := ThemePalette.contrast_ratio(
			_effective_color(pal["clasp_broken_ink"]),
			_effective_color(pal["clasp_broken_face"])
		)
		assert_gte(broken_ratio, 4.5, "%s broken clasp contrast %.2f < 4.5" % [theme_name, broken_ratio])

		board.queue_redraw()
		await wait_process_frames(1)
		assert_false(board.is_processing(), "%s must remain static with zero idle redraws" % theme_name)


func test_sculpted_token_and_clasp_geometry_are_well_formed_at_all_sizes() -> void:
	for cs: float in [35.0, 56.0, 90.0]:
		var center := Vector2(100.0, 100.0)
		var sun_poly := EclipseGridBoard._build_sunburst_polygon(center, cs * 0.22, cs * 0.325, cs * 0.370)
		assert_eq(sun_poly.size(), 16, "Sunburst must have 8 alternating rays and valleys")

		var moon := EclipseGridBoard._build_crescent_geometry(
			center, cs * 0.340, cs * 0.275, Vector2(cs * 0.145, -cs * 0.105), 24
		)
		var moon_poly: PackedVector2Array = moon["polygon"]
		assert_gt(moon_poly.size(), 30, "Crescent moon must form a smooth closed polygon")
		assert_gt((moon["outer_arc"] as PackedVector2Array).size(), 10)
		assert_gt((moon["inner_arc"] as PackedVector2Array).size(), 10)

		var star := EclipseGridBoard._build_four_point_star(center, cs * 0.095, cs * 0.028)
		assert_eq(star.size(), 8, "Observatory star must have 4 points and 4 inner valleys")

		var alert_oct := EclipseGridBoard._build_octagon(center, cs * 0.22)
		assert_eq(alert_oct.size(), 8, "Broken relation alert clasp must form a crisp octagon")


func test_coin_retargets_mid_flip_without_delaying_cell_text_or_erase() -> void:
	var board := _make_board()
	var values := board.cells.duplicate()
	values[1] = board.MINUS
	board.update_cells(values)
	assert_string_contains(board._cell_accessible_text(1), "moon")
	board._motion._tweens[1].custom_step(0.045)
	var pose := board._coin_pose(1)
	assert_between(pose.x, 0.01, 0.99)
	values[1] = board.EMPTY
	board.update_cells(values)
	assert_eq(board._coin_pose(1), pose)
	assert_eq(board.cells[1], board.EMPTY)
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_eq(board._coin_pose(1), Vector2.ZERO)
	assert_true(board._motion._tweens.is_empty())


func test_reduce_motion_skips_win_flash_and_keeps_zero_idle_redraws() -> void:
	var board := _make_board()
	assert_false(board.is_processing())

	PlatformSettings.reduce_motion = true
	var before_mod := board.modulate
	board.flash_all(Color.GOLD, 0.25)
	assert_eq(board.modulate, before_mod, "reduce_motion must skip win flash modulation")
	assert_false(board.is_processing())

	PlatformSettings.reduce_motion = false
	board.flash_all(Color.GOLD, 0.05)
	assert_ne(board.modulate, before_mod, "Win flash modulates board when motion is enabled")
	assert_false(board.is_processing())


func test_replay_preview_disables_input_mounts_shader_and_renders_cleanly() -> void:
	var adapter := EclipseGridReplayAdapter.new()
	var init_state := {
		"size": 4,
		"givens": [
			EclipseGridBoard.PLUS, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.MINUS,
			EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY,
			EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY,
			EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY, EclipseGridBoard.EMPTY,
		],
		"h_relations": {"0,0": EclipseGridBoard.EQ},
		"v_relations": {"0,1": EclipseGridBoard.NEQ},
	}
	var preview := adapter.setup_playback(init_state) as EclipseGridBoard
	assert_not_null(preview)
	preview.size = Vector2(200, 200)
	add_child_autofree(preview)
	adapter.reset_to_state(init_state, preview)

	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(preview._surface.shader, EclipseGridBoard.OBSERVATORY_SHADER)
	assert_true(preview._tray.visible)
	assert_false(preview.is_processing())

	var tapped: Array[int] = []
	preview.cell_tapped.connect(func(idx: int) -> void: tapped.append(idx))
	var cell_center := preview.get_cell_rect(1, 0).get_center()
	preview._gui_input(GutInputFactory.mouse_left_button_down(cell_center))
	assert_true(tapped.is_empty(), "Replay preview must ignore pointer input")

	var mod_before := preview.modulate
	preview.flash_all(Color.GOLD, 0.1)
	assert_eq(preview.modulate, mod_before, "Replay preview must ignore flash_all modulation")

	adapter.apply_frame({"input_event": {"type": "glyph_changed", "payload": {"index": 1, "new_value": EclipseGridBoard.MINUS}}}, preview)
	assert_eq(preview.cells[1], EclipseGridBoard.MINUS)
	await wait_process_frames(1)
	assert_false(preview.is_processing())
