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


func _sample_model() -> BridgesLogic:
	var model := BridgesLogic.from_puzzle({"clues": BridgesGenerator.RESERVE[1]}, 1)
	assert_not_null(model)
	return model


func _make_board(model: BridgesLogic = null) -> BridgesBoard:
	var board := BridgesBoard.new()
	board.size = Vector2(360, 360)
	add_child_autofree(board)
	if model != null:
		board.setup(model)
	return board


func _apply_theme_case(theme_name: String) -> void:
	match theme_name:
		"custom":
			var idx := AppTheme.palette.add_custom_palette(
				"BridgesTestDark",
				Color(0.05, 0.02, 0.10),
				Color(2.0, 1.4, 0.0),
				Color(2.0, 0.2, 1.6),
				Color(2.2, 0.15, 0.15)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		"custom_light":
			var idx := AppTheme.palette.add_custom_palette(
				"BridgesTestLight",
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


func test_harbour_shader_mounts_on_tray_and_toggles_with_setup() -> void:
	var board := _make_board()
	assert_eq(board._surface.shader, BridgesBoard.HARBOUR_SHADER)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())

	var model := _sample_model()
	board.setup(model)
	assert_true(board._tray.visible)
	assert_eq(board._tray.get_child_count(), 1)
	var glass := board._tray.get_child(0) as ColorRect
	assert_not_null(glass)
	assert_same(glass.material, board._surface)
	assert_eq(int(board._surface.get_shader_parameter("side")), model.side)

	board.setup(null)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())


func test_all_five_themes_sync_shader_uniforms_and_wcag_contrast() -> void:
	var model := _sample_model()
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
		assert_eq(bool(board._surface.get_shader_parameter("neon")), exp["neon"], theme_name + " neon uniform")
		assert_eq(bool(board._surface.get_shader_parameter("dark_mode")), exp["dark_mode"], theme_name + " dark_mode uniform")
		assert_eq(bool(board._surface.get_shader_parameter("uses_glow")), exp["uses_glow"], theme_name + " uses_glow uniform")
		assert_eq(bool(board._surface.get_shader_parameter("custom_palette")), exp["custom_palette"], theme_name + " custom_palette uniform")
		assert_eq(board.self_modulate, MenuStyle.content_tint(), theme_name + " content_tint")

		var pal := board._palette()
		var pairs := [
			["pier", pal["pier_ink"], pal["pier_face"]],
			["satisfied", pal["satisfied_ink"], pal["satisfied_face"]],
			["selected", pal["selected_ink"], pal["selected_face"]],
			["badge", pal["badge_fg"], pal["badge_bg"]],
		]
		for pair: Array in pairs:
			var fg: Color = _effective_color(pair[1])
			var bg: Color = _effective_color(pair[2])
			var ratio := ThemePalette.contrast_ratio(fg, bg)
			assert_gte(ratio, 4.5, "%s %s contrast %.2f < 4.5" % [theme_name, pair[0], ratio])


func test_bridge_grows_from_touched_shore_and_reverses_a_split_in_place() -> void:
	var model := _sample_model()
	var board := _make_board(model)
	var route := model.solution.find(2)
	assert_gte(route, 0)
	var pair := model.routes[route]
	board.move_requested.connect(func(i: int, value: int) -> void:
		assert_true(model.move(i, value))
		board.refresh()
	)
	board._island(pair.y)
	board._island(pair.x)
	board._motion._tweens[route].custom_step(0.04)
	var span := board._span_pose(route)
	assert_between(span.x, 0.01, 0.99)
	assert_eq(span.y, 1.0)
	board._cycle(route)
	assert_eq(board._span_pose(route), span)
	board._motion._tweens[route].custom_step(0.05)
	var split := board._span_pose(route)
	assert_between(split.z, 0.01, 0.99)
	board._cycle(route)
	assert_eq(model.values[route], 0)
	assert_eq(board._span_pose(route), split)
	board._motion._tweens[route].custom_step(0.2)
	assert_eq(board._span_pose(route), Vector3(1, 1, 0))
	model.values = model.solution.duplicate()
	board.refresh()
	board.play_solution()
	assert_false(board._hops.has(-1), "The win wave reaches every island")


func test_reduce_motion_halts_idle_animation_and_freezes_water() -> void:
	var model := _sample_model()
	var board := _make_board(model)
	assert_true(board.is_processing())
	assert_true(bool(board._surface.get_shader_parameter("animate_water")))

	# Sub-interval delta does not push uniform until 30 Hz interval elapses.
	board._process(0.01)
	assert_almost_eq(float(board._surface.get_shader_parameter("water_time")), 0.0, 0.0001)
	board._process(BridgesBoard.ANIMATION_INTERVAL)
	var advanced := float(board._surface.get_shader_parameter("water_time"))
	assert_gt(advanced, 0.03)

	# Turning on reduce_motion via settings_changed halts processing and freezes water.
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_false(board.is_processing())
	assert_false(bool(board._surface.get_shader_parameter("animate_water")))
	assert_almost_eq(float(board._surface.get_shader_parameter("water_time")), 0.0, 0.0001)

	# Even if _process is invoked manually while reduce_motion is on, time does not advance.
	var frozen_anim := board._anim_time
	board._process(0.1)
	assert_almost_eq(board._anim_time, frozen_anim, 0.0001)
	assert_false(board.is_processing())

	# Pausing/hiding also stops idle redraws; showing resumes when motion is enabled.
	PlatformSettings.reduce_motion = false
	PlatformSettings.settings_changed.emit()
	assert_true(board.is_processing())
	board.hide()
	assert_false(board.is_processing())
	board.show()
	assert_true(board.is_processing())


func test_replay_preview_disables_input_and_idle_water_processing() -> void:
	var model := _sample_model()
	model.move(0, 1)
	var adapter := BridgesReplayAdapter.new()
	var saved := model.serialize()
	var preview := adapter.setup_playback(saved) as BridgesBoard
	assert_not_null(preview)
	preview.size = Vector2(220, 220)
	add_child_autofree(preview)
	adapter.reset_to_state(saved, preview)

	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(preview.focus_mode, Control.FOCUS_NONE)
	assert_true(preview._tray.visible)
	assert_eq(preview._surface.shader, BridgesBoard.HARBOUR_SHADER)
	assert_false(preview.is_processing())
	assert_false(bool(preview._surface.get_shader_parameter("animate_water")))
	assert_almost_eq(float(preview._surface.get_shader_parameter("water_time")), 0.0, 0.0001)

	# Input events are ignored safely in replay preview mode.
	var requests: Array = []
	preview.move_requested.connect(func(i: int, v: int) -> void: requests.append(Vector2i(i, v)))
	var center := preview._center(0, preview.grid_rect())
	preview._gui_input(GutInputFactory.mouse_left_button_down(center))
	preview._gui_input(GutInputFactory.mouse_left_button_up(center))
	assert_true(requests.is_empty())
	assert_eq(preview.logic.values[0], 1)


func test_blocked_route_sets_conflict_highlight_and_refresh_clears_it() -> void:
	var model := BridgesLogic.from_puzzle({"clues": BridgesGenerator.RESERVE[0]}, 0)
	assert_not_null(model)
	# Route 5 crosses route 3 in RESERVE[0].
	assert_true(model.move(5, 1))
	var board := _make_board(model)
	board._cycle(3)
	assert_eq(board._conflict_route, 3)
	assert_eq(board.notice_role, "text_error")
	board.refresh()
	assert_eq(board._conflict_route, -1)
