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
				"NumberPathVisDark",
				Color(0.05, 0.02, 0.10),
				Color(2.0, 1.4, 0.0),
				Color(2.0, 0.2, 1.6),
				Color(2.2, 0.15, 0.15)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		"custom_light":
			var idx := AppTheme.palette.add_custom_palette(
				"NumberPathVisLight",
				Color(0.96, 0.97, 0.99),
				Color(0.07, 0.16, 0.45),
				Color(0.42, 0.10, 0.56),
				Color(0.72, 0.06, 0.18)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		_:
			AppTheme.set_theme_mode(theme_name)


func _sample_checkpoints() -> Array[Dictionary]:
	return [
		{"x": 0, "y": 0, "n": 1},
		{"x": 2, "y": 0, "n": 2},
		{"x": 2, "y": 2, "n": 3},
		{"x": 4, "y": 4, "n": 4},
	]


func _sample_barriers() -> Array[Dictionary]:
	return [
		{"r": 0, "c": 1, "dir": NumberPathLogic.DIR_RIGHT},
		{"r": 1, "c": 0, "dir": NumberPathLogic.DIR_DOWN},
		{"r": 2, "c": 2, "dir": NumberPathLogic.DIR_RIGHT},
		{"r": 3, "c": 2, "dir": NumberPathLogic.DIR_DOWN},
	]


func _make_board(board_size := Vector2(360, 360), populate := true) -> NumberPathBoard:
	var board := NumberPathBoard.new()
	board.size = board_size
	add_child_autofree(board)
	if populate:
		board.setup(5, 5, _sample_checkpoints(), _sample_barriers())
		board.set_path([Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1)])
	return board


func test_surface_shader_mounts_on_tray_and_toggles_with_setup() -> void:
	var board := _make_board(Vector2(360, 360), false)
	assert_eq(board._surface.shader, NumberPathBoard.SURFACE_SHADER)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())

	board.setup(6, 6, _sample_checkpoints(), _sample_barriers())
	assert_true(board._tray.visible)
	assert_eq(board._tray.get_child_count(), 1)
	var glass := board._tray.get_child(0) as ColorRect
	assert_not_null(glass)
	assert_same(glass.material, board._surface)
	assert_eq(board._surface.get_shader_parameter("dimensions"), Vector2(6, 6))
	assert_false(board.is_processing(), "Static Number Path board must have zero idle redraws")

	board.setup(0, 0, [], [])
	assert_false(board._tray.visible)
	assert_false(board.is_processing())


func test_all_five_palettes_sync_shader_uniforms_and_visual_contrast() -> void:
	var board := _make_board()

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

		# Verify 3D wall extrusion tonal separation (bright chamfer cap vs shaded side wall).
		var vis := board._visual_palette()
		var cap_lum := (vis["wall_chamfer_hi"] as Color).srgb_to_linear().get_luminance()
		var side_lum := (vis["wall_side"] as Color).srgb_to_linear().get_luminance()
		assert_gt(cap_lum, side_lum, "%s 3D wall chamfer cap must be brighter than extruded side face" % theme_name)

		# Verify checkpoint contrast stays WCAG AAA across all 5 palettes (including custom_light).
		var pal_dict := {
			"cell_background": AppTheme.get_color("cell_background"),
			"text_primary": AppTheme.get_color("text_primary"),
		}
		if AppTheme.palette.is_custom():
			pal_dict["text_secondary"] = AppTheme.get_color("text_secondary")
		for visited: bool in [false, true]:
			var cols := NumberPathBoard.resolve_checkpoint_colors(visited, AppTheme.is_neon, AppTheme.is_dark, "auto", pal_dict)
			var ratio := ThemePalette.contrast_ratio(cols["text"], cols["fill"])
			assert_gte(ratio, 7.0, "%s visited=%s checkpoint contrast %.2f < 7.0" % [theme_name, str(visited), ratio])

		board.queue_redraw()
		await wait_process_frames(1)
		assert_false(board.is_processing(), "%s static board must not run _process" % theme_name)


func test_barrier_geometry_has_3d_extrusion_and_stays_inside_grid_bounds() -> void:
	var board := _make_board(Vector2(350, 350), true)
	var grid := board.grid_rect()
	var origin := board._get_grid_origin()
	var side := board._get_cell_size()

	for barrier: Dictionary in _sample_barriers():
		var g := board._barrier_geometry(origin, side, barrier)
		var base_rect: Rect2 = g["base_rect"]
		var cap_rect: Rect2 = g["cap_rect"]
		var shadow_off: Vector2 = g["shadow_off"]

		assert_lt(cap_rect.position.y, base_rect.position.y, "3D top cap must lift upward from base")
		assert_lt(cap_rect.position.x, base_rect.position.x, "3D top cap must lift toward upper-left light")
		assert_gt(shadow_off.x, 0.0, "Cast shadow must project rightward")
		assert_gt(shadow_off.y, 0.0, "Cast shadow must project downward")
		assert_true(grid.encloses(cap_rect), "Extruded top cap must stay strictly inside grid bounds")
		assert_true(grid.encloses(base_rect), "Barrier footprint must stay strictly inside grid bounds")


func test_checkpoint_ring_reverses_midway_and_restores_without_a_fresh_animation() -> void:
	var board := _make_board()
	board.set_path([Vector2i.ZERO, Vector2i.RIGHT], false)
	board.extend_path(Vector2i(2, 0))
	board._rings._tweens[2].custom_step(0.04)
	var closing := board._ring_fraction(2)
	assert_between(closing, 0.01, 0.99)
	board.truncate_path(2)
	assert_eq(board._ring_fraction(2), closing)
	board._rings._tweens[2].custom_step(0.04)
	assert_lt(board._ring_fraction(2), closing)
	board.set_path([Vector2i.ZERO, Vector2i.RIGHT, Vector2i(2, 0)], false)
	assert_eq(board._ring_fraction(2), 1.0)
	assert_true(board._rings._tweens.is_empty())


func test_active_head_pulse_only_processes_during_drag_and_respects_reduce_motion() -> void:
	var board := _make_board()
	assert_false(board.is_processing(), "Static board with path must have zero idle redraws")

	# Starting an interactive drag enables 30 Hz active head pulse.
	var head_pos := board.get_cell_center(2, 1)
	board._start_drag(head_pos)
	assert_true(board.is_processing(), "Active drag must animate glowing head pulse")
	assert_almost_eq(board._step_ripple, 1.0, 0.01)

	board._process(NumberPathBoard.PULSE_INTERVAL * 2.0)
	assert_gt(board._pulse_time, 0.05)
	assert_lt(board._step_ripple, 1.0)

	# Turning on reduce_motion immediately halts active pulse processing and resets phase.
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_false(board.is_processing(), "reduce_motion must halt active head pulse immediately")
	assert_almost_eq(board._pulse_time, 0.0, 0.0001)
	assert_almost_eq(board._step_ripple, 0.0, 0.0001)

	# flash_all also respects reduce_motion.
	var mod_before := board.modulate
	board.flash_all(Color.GOLD, 0.2)
	assert_eq(board.modulate, mod_before)

	# Re-enabling motion resumes pulse while dragging; ending drag returns to zero idle redraws.
	PlatformSettings.reduce_motion = false
	PlatformSettings.settings_changed.emit()
	assert_true(board.is_processing())

	board._end_drag()
	assert_false(board.is_processing(), "Ending drag must immediately stop idle redraws")
	assert_almost_eq(board._pulse_time, 0.0, 0.0001)


func test_replay_preview_disables_input_never_processes_and_renders_cleanly() -> void:
	var adapter := NumberPathReplayAdapter.new()
	var init_state := {
		"width": 5,
		"height": 5,
		"checkpoints": _sample_checkpoints(),
		"barriers": _sample_barriers(),
		"initial_path": [{"x": 0, "y": 0}, {"x": 1, "y": 0}],
	}
	var preview := adapter.setup_playback(init_state) as NumberPathBoard
	assert_not_null(preview)
	preview.size = Vector2(200, 200)
	add_child_autofree(preview)
	adapter.reset_to_state(init_state, preview)

	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(preview._surface.shader, NumberPathBoard.SURFACE_SHADER)
	assert_true(preview._tray.visible)
	assert_false(preview.is_processing())

	var started: Array[Vector2i] = []
	preview.path_drag_started.connect(func(c: Vector2i) -> void: started.append(c))
	var cell_pos := preview.get_cell_center(1, 0)
	preview._gui_input(GutInputFactory.mouse_left_button_down(cell_pos))
	assert_true(started.is_empty(), "Replay preview must ignore drag input")
	assert_false(preview.is_processing())

	var mod_before := preview.modulate
	preview.flash_all(Color.GOLD, 0.1)
	assert_eq(preview.modulate, mod_before, "Replay preview must skip flash_all modulation")

	adapter.apply_frame({"input_event": {"type": "path_extended", "payload": {"x": 2, "y": 0}}}, preview)
	assert_eq(preview._path.size(), 3)
	await wait_process_frames(1)
	assert_false(preview.is_processing())
