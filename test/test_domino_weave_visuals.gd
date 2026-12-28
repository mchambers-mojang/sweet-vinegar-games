extends GutTest

const Clue := DominoWeaveSolver.Clue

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


func _sample_model() -> DominoWeaveLogic:
	# Exercises every clue kind (sum, less, more, same, distinct, free) plus matched & conflict states.
	var data := {
		"size": 7,
		"pieces": [[0, 0], [4, 5], [3, 4], [3, 6], [1, 1], [2, 5], [5, 5]],
		"placements": [[-1, -1], [-1, -1], [-1, -1], [-1, -1], [-1, -1], [-1, -1], [-1, -1]],
		"clues": [
			{"cells": [4, 9], "kind": "free", "target": 0},
			{"cells": [10, 15], "kind": "distinct", "target": 0},
			{"cells": [13], "kind": "more", "target": 4},
			{"cells": [2, 3], "kind": "sum", "target": 4},
			{"cells": [1], "kind": "sum", "target": 4},
			{"cells": [14], "kind": "less", "target": 3},
			{"cells": [16], "kind": "less", "target": 5},
			{"cells": [11, 12], "kind": "sum", "target": 3},
			{"cells": [17, 18], "kind": "sum", "target": 5},
		],
	}
	var model := DominoWeaveLogic.from_board_state(data)
	assert_not_null(model)
	# Place one tile cleanly and another in a deliberate clue conflict to test all medallion states.
	var first_step: Dictionary = model.steps[0]
	assert_gte(model.move(int(first_step["slot"]), first_step["cells"]), 0)
	var second_step: Dictionary = model.steps[1]
	var reversed_pair := Vector2i(second_step["cells"].y, second_step["cells"].x)
	model.move(int(second_step["slot"]), reversed_pair)
	return model


func _make_board(model: DominoWeaveLogic = null, preview := false) -> DominoWeaveBoard:
	var board := DominoWeaveBoard.new()
	board.size = Vector2(360, 460)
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
				"DominoTestDark",
				Color(0.05, 0.02, 0.10),
				Color(2.0, 1.4, 0.0),
				Color(2.0, 0.2, 1.6),
				Color(2.2, 0.15, 0.15)
			)
			AppTheme.palette.active_custom_palette_index = idx
			AppTheme.set_theme_mode("custom")
		"custom_light":
			var idx := AppTheme.palette.add_custom_palette(
				"DominoTestLight",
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
	var clamped := c.clamp()
	return Color(clamped.r * tint.r, clamped.g * tint.g, clamped.b * tint.b)


func test_felt_shader_mounts_on_tray_and_keeps_zero_idle_redraws() -> void:
	var board := _make_board()
	assert_eq(board._surface.shader, DominoWeaveBoard.FELT_SHADER)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())

	var model := _sample_model()
	board.setup(model)
	assert_true(board._tray.visible)
	assert_eq(board._tray.get_child_count(), 1)
	var glass := board._tray.get_child(0) as ColorRect
	assert_not_null(glass)
	assert_same(glass.material, board._surface)
	var dims: Vector2 = board._surface.get_shader_parameter("dimensions")
	assert_eq(dims, Vector2(DominoWeaveBoard.WIDTH, DominoWeaveSolver.rows(model.pieces.size())))
	assert_false(board.is_processing(), "Static felt surface must never spin _process while idle")

	board.setup(null)
	assert_false(board._tray.visible)
	assert_false(board.is_processing())
	assert_eq(board.selected, -1)


func test_all_five_palettes_sync_uniforms_avoid_bloom_and_meet_wcag_contrast() -> void:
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

		# Bloom safety: under uses_glow(), effective RGB stays strictly below ACES 0.8 HDR bloom threshold.
		if AppTheme.uses_glow():
			for key: String in ["tile_face", "tile_sheen", "selected_face", "blocked_face"]:
				var eff := _effective_color(pal[key])
				var peak := maxf(eff.r, maxf(eff.g, eff.b))
				assert_lt(peak, 0.75, "%s %s effective peak %.3f risks ACES bloom washout" % [theme_name, key, peak])

		# Tile pip contrast (also validates Rec. 709 monochrome luminance separation).
		var tile_pairs := [
			["tile", pal["tile_pip"], pal["tile_face"]],
			["selected", pal["selected_pip"], pal["selected_face"]],
			["blocked", pal["blocked_pip"], pal["blocked_face"]],
		]
		for pair: Array in tile_pairs:
			var ratio := ThemePalette.contrast_ratio(_effective_color(pair[1]), _effective_color(pair[2]))
			assert_gte(ratio, 4.5, "%s %s contrast %.2f < 4.5" % [theme_name, pair[0], ratio])

		# Sculpted recessed clue medallions across every region tint and every clue status.
		for tint_idx in DominoWeaveBoard.COLORS.size():
			var base_tint: Color = DominoWeaveBoard.COLORS[tint_idx]
			for state: int in [Clue.OPEN, Clue.MATCHED, Clue.CONFLICT]:
				var med := board._medallion_colors(base_tint, state, pal)
				var eff_fill := _effective_color(med["fill"])
				var eff_ink := _effective_color(med["ink"])
				var ratio := ThemePalette.contrast_ratio(eff_ink, eff_fill)
				assert_gte(ratio, 4.5, "%s medallion color=%d state=%d contrast %.2f < 4.5" % [theme_name, tint_idx, state, ratio])
				if AppTheme.uses_glow():
					var med_peak := maxf(eff_fill.r, maxf(eff_fill.g, eff_fill.b))
					assert_lt(med_peak, 0.75, "%s medallion peak %.3f risks ACES bloom washout" % [theme_name, med_peak])

		# Exercise full draw pass including selection, hint, blocked, and drag preview states.
		board.select_tile(0, 1)
		board.blocked_cell = 13
		board.queue_redraw()
		await wait_process_frames(1)

	# Adversarial mid-tone custom palette must still enforce WCAG >= 4.5:1 on tiles & medallions.
	var mid_idx := AppTheme.palette.add_custom_palette(
		"DominoTestMidGray",
		Color(0.12, 0.12, 0.14),
		Color(0.50, 0.50, 0.52),
		Color(0.52, 0.50, 0.48),
		Color(0.54, 0.46, 0.46)
	)
	AppTheme.palette.active_custom_palette_index = mid_idx
	AppTheme.set_theme_mode("custom")
	var mid_pal := board._palette()
	for state: int in [Clue.OPEN, Clue.MATCHED, Clue.CONFLICT]:
		var med := board._medallion_colors(Color(0.50, 0.50, 0.50), state, mid_pal)
		var ratio := ThemePalette.contrast_ratio(_effective_color(med["ink"]), _effective_color(med["fill"]))
		assert_gte(ratio, 4.5, "Adversarial mid-gray medallion state=%d contrast %.2f < 4.5" % [state, ratio])


func test_reduce_motion_skips_lift_tweens_and_cleans_up_on_toggle() -> void:
	var model := _sample_model()
	var board := _make_board(model)
	assert_false(board.is_processing())
	assert_false(bool(board._surface.get_shader_parameter("reduce_motion")))

	# With motion enabled, selecting a tile starts a bounded lift tween (still zero _process polling).
	board.select_tile(0)
	assert_between(board._lift_progress, 0.01, 0.99, "Selecting starts a lift rather than snapping up")
	board._motion._tweens[board.LIFT_TRACK].custom_step(0.03)
	assert_gt(board._lift_progress, 0.15)
	assert_false(board.is_processing())

	# Toggling reduce_motion via settings_changed immediately kills active tweens and freezes lift.
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_true(bool(board._surface.get_shader_parameter("reduce_motion")))
	assert_true(board._motion._tweens.is_empty(), "Enabling reduce_motion must clean up active lift tweens")
	assert_almost_eq(board._lift_progress, 1.0, 0.0001)
	assert_false(board.is_processing())

	# While reduce_motion is active, selecting another tile snaps immediately with zero tweens.
	board.select_tile(1)
	assert_true(board._motion._tweens.is_empty(), "reduce_motion must skip lift tweens on tile selection")
	assert_almost_eq(board._lift_progress, 1.0, 0.0001)

	# Deselecting resets lift to 0 cleanly.
	board.select_tile(-1)
	assert_true(board._motion._tweens.is_empty())
	assert_almost_eq(board._lift_progress, 0.0, 0.0001)


func test_replay_preview_mounts_felt_shader_disables_input_and_skips_tweens() -> void:
	PlatformSettings.reduce_motion = false
	var model := _sample_model()
	var adapter := DominoWeaveReplayAdapter.new()
	var initial := model.board_state()
	var preview := adapter.setup_playback(initial) as DominoWeaveBoard
	assert_not_null(preview)
	preview.size = Vector2(220, 280)
	add_child_autofree(preview)
	adapter.reset_to_state(initial, preview)

	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(preview._surface.shader, DominoWeaveBoard.FELT_SHADER)
	assert_true(preview._tray.visible)
	assert_false(preview.is_processing())

	# Replay preview never creates lift tweens even when reduce_motion is false.
	preview.select_tile(0)
	assert_true(preview._motion._tweens.is_empty(), "Replay preview must never spawn lift tweens")
	preview.select_tile(-1)

	# Pointer input is ignored cleanly in replay preview mode.
	var requests: Array = []
	preview.placement_requested.connect(func(slot: int, pair: Vector2i) -> void:
		requests.append({"slot": slot, "pair": pair})
	)
	var tray_center := preview.tray_rect(0).get_center()
	preview._gui_input(GutInputFactory.mouse_left_button_down(tray_center))
	preview._gui_input(GutInputFactory.mouse_left_button_up(tray_center))
	assert_true(requests.is_empty())
	assert_eq(preview.selected, -1)

	# Replay frame playback draws cleanly with zero errors or idle redraws.
	var frame := {
		"input_event": {
			"type": "tile_moved",
			"payload": {
				"slot": int(model.steps[0]["slot"]),
				"first": int(model.steps[0]["cells"].x),
				"second": int(model.steps[0]["cells"].y),
			},
		},
	}
	adapter.apply_frame(frame, preview, true)
	preview.queue_redraw()
	await wait_process_frames(1)
	assert_false(preview.is_processing())
	assert_true(preview._motion._tweens.is_empty())
