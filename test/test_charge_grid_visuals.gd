extends GutTest

const SAMPLE_EASY: Array[int] = [-11, 5, 1, 0, 2, 4, 2, 5, 0, 1, 5, -14]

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


func _make_board(model: ChargeGridLogic = null, preview := false) -> ChargeGridBoard:
	var board := ChargeGridBoard.new()
	board.size = Vector2(360, 300)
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
				"ChargeVisDark",
				Color(0.05, 0.02, 0.10),
				Color(2.0, 1.4, 0.0),
				Color(2.0, 0.2, 1.6),
				Color(2.2, 0.15, 0.15)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		"custom_light":
			var idx := AppTheme.palette.add_custom_palette(
				"ChargeVisLight",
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


func test_pcb_shader_mounts_on_tray_and_syncs_cell_states() -> void:
	var board := _make_board()
	assert_eq(board._surface.shader, ChargeGridBoard.PCB_SHADER)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())

	var model := ChargeGridLogic.new(0, SAMPLE_EASY)
	board.setup(model)
	assert_true(board._tray.visible)
	assert_eq(board._tray.get_child_count(), 1)
	var glass := board._tray.get_child(0) as ColorRect
	assert_not_null(glass)
	assert_same(glass.material, board._surface)
	assert_eq(board._surface.get_shader_parameter("dimensions"), Vector2(4, 3))
	assert_false(board.is_processing())

	# Verify cell_states encoding: 0=hole, 1=spent, 2=chip, 3=battery.
	assert_eq(board._cell_states[0], 3, "Battery A should encode as 3")
	assert_eq(board._cell_states[11], 3, "Battery B should encode as 3")
	assert_eq(board._cell_states[1], 2, "Live chip should encode as 2")
	assert_eq(board._cell_states[3], 0, "Hole should encode as 0")

	# Delivering charge turns source cell into spent state (1).
	assert_true(model.move(1, 0))
	board.refresh(0)
	assert_eq(board._cell_states[1], 1, "Spent square should encode as 1")

	board.setup(null)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())


func test_all_five_palettes_sync_uniforms_and_meet_wcag_contrast() -> void:
	var model := ChargeGridLogic.new(0, SAMPLE_EASY)
	# Deliver partial charge to Battery A and create a spent dark square.
	assert_true(model.move(1, 0))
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
		var pairs := [
			["chip", pal["chip_ink"], pal["chip_face"]],
			["selected", pal["selected_ink"], pal["selected_face"]],
			["battery_a", pal["ink_a"], pal["pill_bg"]],
			["battery_b", pal["ink_b"], pal["pill_bg"]],
		]
		for pair: Array in pairs:
			var fg := _effective_color(pair[1])
			var bg := _effective_color(pair[2])
			var ratio := ThemePalette.contrast_ratio(fg, bg)
			assert_gte(ratio, 4.5, "%s %s contrast %.2f < 4.5" % [theme_name, pair[0], ratio])

		board.queue_redraw()
		await wait_process_frames(1)


func test_battery_readouts_keep_the_target_and_track_remaining_charge_through_history() -> void:
	var model := ChargeGridLogic.new(0, SAMPLE_EASY)
	var board := _make_board(model)
	assert_eq(board._battery_readout(0), PackedStringArray(["A", "11 left"]))
	assert_eq(board._battery_readout(11), PackedStringArray(["B", "14 left"]))
	assert_eq(board.accessibility_description, "Battery A: 11 left. Battery B: 14 left.")
	assert_true(model.move(1, 0))
	board.refresh(0)
	assert_eq(board._battery_readout(0), PackedStringArray(["A 11", "6 left"]))
	assert_string_contains(board.accessibility_description, "Battery A: target 11, 6 left")
	assert_true(model.move(5, 4))
	assert_true(model.move(4, 0))
	board.refresh(0)
	assert_eq(board._battery_readout(0), PackedStringArray(["A 11", "Full"]))
	assert_true(model.undo())
	board.refresh()
	assert_eq(board._battery_readout(0), PackedStringArray(["A 11", "6 left"]))
	assert_true(model.redo())
	assert_true(model.move(10, 11))
	board.refresh(11)
	assert_eq(board._battery_readout(11), PackedStringArray(["B 14", "9 left"]))
	assert_true(model.reset())
	board.refresh()
	assert_eq(board._battery_readout(11), PackedStringArray(["B", "14 left"]))


func test_battery_liquid_fill_tracks_delivery_and_respects_reduce_motion() -> void:
	var model := ChargeGridLogic.new(0, SAMPLE_EASY)
	var board := _make_board(model)
	assert_almost_eq(board._battery_fill_ratio(0), 0.0, 0.0001)
	assert_almost_eq(float(board._visual_fills[0]), 0.0, 0.0001)

	# Delivering 5 of 11 into Battery A starts smooth fill tween when motion is enabled.
	assert_true(model.move(1, 0))
	board.refresh(0)
	assert_almost_eq(board._battery_fill_ratio(0), 5.0 / 11.0, 0.001)
	assert_not_null(board._fill_tween, "Liquid fill should animate smoothly when motion is enabled")
	assert_not_null(board._tween, "Arrival pulse should run when motion is enabled")

	# Enabling reduce_motion kills active tweens and snaps fills immediately.
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_null(board._fill_tween)
	assert_null(board._tween)
	assert_almost_eq(float(board._visual_fills[0]), 5.0 / 11.0, 0.001)

	# Subsequent charge deliveries under reduce_motion snap instantly with zero tweens.
	assert_true(model.move(5, 4))
	board.refresh(4)
	assert_true(model.move(4, 0))
	board.refresh(0)
	assert_almost_eq(board._battery_fill_ratio(0), 1.0, 0.0001)
	assert_almost_eq(float(board._visual_fills[0]), 1.0, 0.0001)
	assert_null(board._fill_tween)
	assert_null(board._tween)


func test_replay_preview_safety_and_all_board_tiers() -> void:
	var model := ChargeGridLogic.new(0, SAMPLE_EASY)
	assert_true(model.move(1, 0))
	var adapter := ChargeGridReplayAdapter.new()
	var saved := model.serialize()
	var preview := adapter.setup_playback(saved) as ChargeGridBoard
	assert_not_null(preview)
	preview.size = Vector2(220, 180)
	add_child_autofree(preview)
	adapter.reset_to_state(saved, preview)

	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(preview._surface.shader, ChargeGridBoard.PCB_SHADER)
	assert_true(preview._tray.visible)
	assert_false(preview.is_processing())
	assert_null(preview._fill_tween)
	assert_null(preview._tween)
	assert_almost_eq(float(preview._visual_fills[0]), 5.0 / 11.0, 0.001)

	# Replay preview safely ignores pointer input.
	var moves: Array = []
	preview.move_requested.connect(func(s: int, t: int) -> void: moves.append(Vector2i(s, t)))
	preview._gui_input(GutInputFactory.mouse_left_button_down(preview.cell_rect(4).get_center()))
	preview._gui_input(GutInputFactory.mouse_left_button_up(preview.cell_rect(4).get_center()))
	assert_eq(preview.selected, -1)
	assert_true(moves.is_empty())

	# Render all three board tiers cleanly (4x3, 4x4, 5x4) including satisfied full batteries.
	for tier in ChargeGridLogic.SIZES.size():
		var gen := ChargeGridGenerator.generate(tier, 20 + tier)
		assert_not_null(gen)
		preview.setup(gen)
		for step in gen.route:
			gen.move(step.x, step.y)
		preview.refresh(gen.values.size() - 1)
		assert_almost_eq(float(preview._visual_fills[0]), 1.0, 0.0001)
		assert_almost_eq(float(preview._visual_fills[gen.values.size() - 1]), 1.0, 0.0001)
		assert_null(preview._fill_tween)
		assert_null(preview._tween)
		preview.queue_redraw()
		await wait_process_frames(1)
