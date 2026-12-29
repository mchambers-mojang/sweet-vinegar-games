extends GutTest

var _orig_mode: String
var _orig_custom_index: int
var _orig_custom_palettes: Array
var _orig_shake: bool
var _orig_shockwave: bool
var _orig_particles: bool
var _orig_ripples: bool


func before_each() -> void:
	_orig_mode = AppTheme.palette.get_mode()
	_orig_custom_index = AppTheme.palette.active_custom_palette_index
	_orig_custom_palettes = AppTheme.palette.custom_palettes.duplicate(true)
	_orig_shake = PlatformSettings.screen_shake_enabled
	_orig_shockwave = PlatformSettings.shockwave_enabled
	_orig_particles = PlatformSettings.particle_effects_enabled
	_orig_ripples = PlatformSettings.touch_ripples_enabled


func after_each() -> void:
	PlatformSettings.screen_shake_enabled = _orig_shake
	PlatformSettings.shockwave_enabled = _orig_shockwave
	PlatformSettings.particle_effects_enabled = _orig_particles
	PlatformSettings.touch_ripples_enabled = _orig_ripples
	AppTheme.palette.custom_palettes = _orig_custom_palettes.duplicate(true)
	AppTheme.palette.active_custom_palette_index = _orig_custom_index
	AppTheme.set_theme_mode(_orig_mode)


func _make_board(board_size: Vector2, preview := false) -> SkyscrapersBoard:
	var board := SkyscrapersBoard.new()
	board.size = board_size
	if preview:
		board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child_autofree(board)
	return board


func _apply_theme_variant(theme_name: String) -> void:
	if theme_name == "custom":
		var idx := AppTheme.palette.add_custom_palette(
			"SkyscrapersVisDark",
			Color(0.05, 0.02, 0.10),
			Color(2.0, 1.4, 0.0),
			Color(2.0, 0.2, 1.6),
			Color(2.2, 0.15, 0.15)
		)
		AppTheme.palette.active_custom_palette_index = idx
		AppTheme.set_theme_mode("custom")
	elif theme_name == "custom_light":
		var idx := AppTheme.palette.add_custom_palette(
			"SkyscrapersVisLight",
			Color(0.96, 0.97, 0.99),
			Color(0.07, 0.16, 0.45),
			Color(0.42, 0.10, 0.56),
			Color(0.72, 0.06, 0.18)
		)
		AppTheme.palette.active_custom_palette_index = idx
		AppTheme.set_theme_mode("custom")
	else:
		AppTheme.set_theme_mode(theme_name)


func _populate_showcase_board(tier: int, puzzle_seed: int) -> SkyscrapersLogic:
	var game := SkyscrapersGenerator.generate(tier, puzzle_seed)
	assert_not_null(game)
	var n := game.n
	# Place one tower of every height 1..N plus a duplicate conflict and candidate notes.
	for h in range(1, n + 1):
		var target := game.solution.find(h)
		if target >= 0 and game.values[target] == 0 and game.initial[target] == 0:
			game.move(target, h)
	# Introduce a duplicate conflict in row 0 if an editable cell exists.
	var existing_h := 0
	var conflict_cell := -1
	for c in n:
		if game.values[c] > 0:
			existing_h = game.values[c]
		elif game.initial[c] == 0 and conflict_cell < 0:
			conflict_cell = c
	if existing_h > 0 and conflict_cell >= 0:
		game.move(conflict_cell, existing_h)
	# Add pencil-mark notes to an empty editable cell.
	for i in game.values.size():
		if game.values[i] == 0 and game.initial[i] == 0:
			game.toggle_note(i, 1)
			game.toggle_note(i, n)
			break
	return game


func test_tower_geometry_scales_monotonically_and_stays_inside_cell_footprint() -> void:
	for board_cfg in [
		{"size": Vector2(360, 360), "preview": false},
		{"size": Vector2(480, 480), "preview": false},
		{"size": Vector2(180, 180), "preview": true},
	]:
		var board := _make_board(board_cfg.size, board_cfg.preview)
		for tier in SkyscrapersLogic.SIZES.size():
			var game := SkyscrapersGenerator.generate(tier, 17 + tier)
			board.setup(game)
			var city := board._city_rect()
			var side := city.size.x / game.n
			var cell_rect := Rect2(city.position, Vector2.ONE * side)
			var prev_roof_y := INF
			var prev_facade_h := -1.0
			var prev_shadow_len := -1.0
			var prev_bands := 0
			for h in range(1, game.n + 1):
				var geom := board._tower_geometry(cell_rect, h, game.n, 1.0)
				var plot: Rect2 = geom.plot
				var safe: Rect2 = geom.safe
				var roof: Rect2 = geom.roof_rect
				var facade: Rect2 = geom.facade_rect
				var shadow_poly: PackedVector2Array = geom.shadow_poly
				var shadow_offset: Vector2 = geom.shadow_offset
				var bands: int = geom.window_bands

				assert_true(cell_rect.encloses(roof), "Roof must stay inside cell for %dx%d h=%d" % [game.n, game.n, h])
				assert_true(plot.encloses(roof), "Roof must stay inside cell plot for %dx%d h=%d" % [game.n, game.n, h])
				assert_true(safe.encloses(roof.grow(-0.01)), "Roof must stay clear of cell border for %dx%d h=%d" % [game.n, game.n, h])
				assert_true(plot.encloses(facade), "Facade must stay inside cell plot for %dx%d h=%d" % [game.n, game.n, h])
				assert_almost_eq(facade.position.y, roof.end.y, 0.05, "Facade must connect flush under rooftop")
				for pt in shadow_poly:
					assert_true(plot.has_point(pt), "Shadow vertex must remain strictly inside cell plot")
				assert_lt(roof.position.y, prev_roof_y, "Taller tower must lift higher (%dx%d h=%d)" % [game.n, game.n, h])
				assert_gt(facade.size.y, prev_facade_h, "Taller tower must expose taller facade (%dx%d h=%d)" % [game.n, game.n, h])
				assert_gt(shadow_offset.length(), prev_shadow_len, "Taller tower must cast longer shadow (%dx%d h=%d)" % [game.n, game.n, h])
				assert_gt(bands, prev_bands, "Window band count must scale with height for monochrome clarity")
				assert_eq(bands, h)

				prev_roof_y = roof.position.y
				prev_facade_h = facade.size.y
				prev_shadow_len = shadow_offset.length()
				prev_bands = bands


func test_all_five_themes_preserve_wcag_contrast_and_render_all_board_sizes() -> void:
	var themes: Array[String] = ["neon", "dark", "light", "custom", "custom_light"]
	for theme_name: String in themes:
		_apply_theme_variant(theme_name)
		var expected_glow: bool = theme_name in ["neon", "custom"]
		assert_eq(AppTheme.uses_glow(), expected_glow, "uses_glow mismatch on theme %s" % theme_name)
		var board := _make_board(Vector2(360, 360))
		assert_eq(board._is_light_tray(), theme_name == "custom_light")
		var base := board._cell_base_colors()
		if theme_name == "custom_light":
			assert_false(ThemePalette.is_dark_color(base.fill), "custom_light must use a light plaza tile")
		else:
			assert_true(ThemePalette.is_dark_color(base.fill), "%s must use a dark plaza tile" % theme_name)

		var error_color := AppTheme.custom_color("text_error", SkyscrapersBoard.ERROR)
		var error_surface := board._ensure_readable_surface(error_color, 5.8)
		assert_gte(
			ThemePalette.contrast_ratio(error_surface.ink, error_surface.fill),
			4.5,
			"Conflict rooftop must maintain >= 4.5:1 contrast on %s" % theme_name
		)

		for tier in SkyscrapersLogic.SIZES.size():
			var game := _populate_showcase_board(tier, 31 + tier)
			board.setup(game)
			for h in range(1, game.n + 1):
				var norm := float(h - 1) / float(maxi(1, game.n - 1))
				var tinted := SkyscrapersBoard.PALETTE[h].darkened(lerpf(0.06, 0.0, norm)).lightened(lerpf(0.0, 0.10, norm))
				var surface := board._ensure_readable_surface(tinted, 5.8)
				assert_gte(
					ThemePalette.contrast_ratio(surface.ink, surface.fill),
					4.5,
					"Tower height %d rooftop must meet WCAG AA on %s" % [h, theme_name]
				)
			var hint := game.hint_with_reason()
			board.refresh(int(hint.get("index", -1)), str(hint.get("reason", "")))
			board.set_notes_mode(true)
			board.queue_redraw()
			await wait_process_frames(1)
			board.set_notes_mode(false)
			board.queue_redraw()
			await wait_process_frames(1)


func test_sightline_is_available_immediately_and_release_cancels_the_sweep() -> void:
	PlatformSettings.reduce_motion = false
	var city := SkyscrapersGenerator.generate(1, 42)
	var board := _make_board(Vector2(360, 360))
	board.setup(city)
	var index := 0
	while not city.clues[index]:
		index += 1
	board._show_sightline(index)
	assert_eq(board._view_states, city.sightline(index))
	assert_true(board._view_states.has(SkyscrapersLogic.Visibility.UNKNOWN))
	assert_lt(board._sweep.progress(), 1.0)
	board._clear_sightline()
	assert_true(board._view_states.is_empty())
	assert_eq(board._sweep.progress(), 1.0)
	PlatformSettings.reduce_motion = true
	board._show_sightline(index)
	assert_eq(board._view_states, city.sightline(index))
	assert_eq(board._sweep.progress(), 1.0)


func test_reduce_motion_skips_rise_tweens_and_active_tweens_clean_up() -> void:
	var game := SkyscrapersGenerator.generate(0, 7)
	var board := _make_board(Vector2(420, 420))
	board.setup(game)
	var editable := game.initial.find(0)
	assert_gte(editable, 0)

	# With reduce_motion enabled, placing a tower completes instantaneously with zero tweens.
	PlatformSettings.reduce_motion = true
	assert_true(PlatformSettings.reduce_motion)
	assert_true(game.move(editable, 3))
	board.refresh()
	assert_true(board._rise_tweens.is_empty(), "reduce_motion must skip rise tweens")
	assert_true(board._rise_progress.is_empty(), "reduce_motion must render final height immediately")

	# With motion enabled, placing a tower starts a bounded rise tween and erasing/resetting clears it.
	PlatformSettings.reduce_motion = false
	assert_false(PlatformSettings.reduce_motion)
	assert_true(game.move(editable, 4))
	board.refresh()
	assert_true(board._rise_tweens.has(editable), "Placement should start a tower-rise tween when motion is enabled")
	assert_between(float(board._rise_progress.get(editable, 0.0)), 0.0, 1.0)

	# Erasing to 0 clears the active rise tween cleanly.
	assert_true(game.move(editable, 0))
	board.refresh()
	assert_false(board._rise_tweens.has(editable))
	assert_false(board._rise_progress.has(editable))

	# Starting a tween then calling setup() cleans up all tweens immediately.
	assert_true(game.move(editable, 2))
	board.refresh()
	assert_true(board._rise_tweens.has(editable))
	board.setup(game)
	assert_true(board._rise_tweens.is_empty())
	assert_true(board._rise_progress.is_empty())


func test_locked_towers_notes_conflicts_and_replay_preview_safety() -> void:
	PlatformSettings.reduce_motion = false
	var game := _populate_showcase_board(0, 12)
	var locked_idx := -1
	for i in game.initial.size():
		if game.initial[i] != 0:
			locked_idx = i
			break
	assert_gte(locked_idx, 0, "Starter 4x4 must include locked starting towers")

	# Interactive board rejects tapping locked tower with text_error notice.
	var board := _make_board(Vector2(480, 480))
	board.setup(game)
	var city := board._city_rect()
	var side := city.size.x / game.n
	var tap := InputEventScreenTouch.new()
	tap.pressed = true
	tap.position = city.position + Vector2(locked_idx % game.n + 0.5, locked_idx / game.n + 0.5) * side
	board._gui_input(tap)
	assert_eq(board._selected, -1)
	assert_eq(board.notice_role, "text_error")

	# Replay preview (MOUSE_FILTER_IGNORE) never animates tweens, ignores input, and renders all sizes cleanly.
	var preview := _make_board(Vector2(200, 200), true)
	for tier in SkyscrapersLogic.SIZES.size():
		var model := _populate_showcase_board(tier, 55 + tier)
		preview.setup(model)
		assert_eq(preview._selected, -1)
		var cell := model.values.find(0)
		if cell >= 0 and model.initial[cell] == 0:
			model.move(cell, model.n)
			preview.refresh()
		assert_true(preview._rise_tweens.is_empty(), "Replay preview must never spawn rise tweens")
		assert_true(preview._rise_progress.is_empty())
		preview.queue_redraw()
		await wait_process_frames(1)
