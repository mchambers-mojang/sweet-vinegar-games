class_name MinesweeperBoard
extends GlassBoard

signal cell_tapped(index: int, flag_action: bool)
signal reveal_held(index: int)

const SLATE_SHADER := preload("res://scripts/minesweeper/minesweeper_slate.gdshader")
const MAX_CELLS := 144
const HOLD_MS := 450
const TOUCH_SLOP := 10.0

const DARK_NUMBERS := {
	1: Color("78d8ff"),
	2: Color("72f5a8"),
	3: Color("ff9494"),
	4: Color("cdb4ff"),
	5: Color("ffd166"),
	6: Color("6ff7ef"),
	7: Color("ffa6ec"),
	8: Color("f6f9ff"),
}

const LIGHT_NUMBERS := {
	1: Color("0a48a8"),
	2: Color("0b6333"),
	3: Color("a81422"),
	4: Color("4c1d95"),
	5: Color("7d3c00"),
	6: Color("005a63"),
	7: Color("7d1558"),
	8: Color("1a2230"),
}

var logic: MinesweeperLogic
var tap_to_flag := false
var _bold := MenuStyle.bold()
var _highlight := -1
var _hint_target := -1
var _hint_clues := PackedInt32Array()
var _pulse := 0.0
var _tween: Tween
var _transition_progress := 1.0
var _transition_tween: Tween
var _reveal_delays: Dictionary[int, float] = {}
var _recent_flags := PackedInt32Array()
var _prev_cells := PackedByteArray()
var _revealed_mask := PackedInt32Array()
var _lens := PrecisionLens.new()
var _lens_button := MOUSE_BUTTON_NONE
var _touch_id := -1
var _touch_origin := Vector2.ZERO
var _touch_start_ms := 0
var _pressed_cell := -1


func _init() -> void:
	super(SLATE_SHADER)
	_revealed_mask.resize(MAX_CELLS)


func _ready() -> void:
	super._ready()
	hidden.connect(_kill_tweens)
	set_process(false)
	set_process_input(false)
	_connect_settings()
	_sync_settings()


func _enter_tree() -> void:
	_connect_settings()


func _exit_tree() -> void:
	_reset_input()
	_kill_tweens()
	if is_instance_valid(PlatformSettings) and PlatformSettings.settings_changed.is_connected(_sync_settings):
		PlatformSettings.settings_changed.disconnect(_sync_settings)


func _connect_settings() -> void:
	if is_instance_valid(PlatformSettings) and not PlatformSettings.settings_changed.is_connected(_sync_settings):
		PlatformSettings.settings_changed.connect(_sync_settings)


func sync_touch_controls() -> void:
	_reset_input()
	tap_to_flag = bool(GameRulesRegistry.get_rule("minesweeper", "tap_to_flag", false)) \
			and not bool(GameRulesRegistry.get_rule("minesweeper", "no_flag_mode", false))


func _apply_glass_theme() -> void:
	super._apply_glass_theme()
	var frame: StyleBoxFlat
	if AppTheme.palette.is_custom():
		var bg := AppTheme.get_color("background").clamp()
		var rim := AppTheme.get_color("grid_line_thick").clamp()
		if AppTheme.is_dark:
			frame = MenuStyle.panel(bg.darkened(0.18), 14, rim)
			frame.shadow_color = Color(rim, 0.22)
			frame.shadow_size = 12
			frame.shadow_offset = Vector2.ZERO
		else:
			frame = MenuStyle.panel(bg.darkened(0.06), 14, rim)
			frame.shadow_color = Color(0.06, 0.10, 0.18, 0.18)
			frame.shadow_size = 10
			frame.shadow_offset = Vector2(0, 4)
	elif AppTheme.is_neon:
		var rim := AppTheme.get_color("grid_line_thick")
		frame = MenuStyle.panel(Color("0a1122"), 14, rim)
		frame.shadow_color = Color(rim.clamp(), 0.22)
		frame.shadow_size = 12
		frame.shadow_offset = Vector2.ZERO
	elif AppTheme.is_dark:
		frame = MenuStyle.panel(Color("101726"), 14, Color("a58852"))
		frame.shadow_color = Color("03060f88")
		frame.shadow_size = 12
		frame.shadow_offset = Vector2(0, 5)
	else:
		frame = MenuStyle.panel(Color("d6dfeb"), 14, Color("6c7e96"))
		frame.shadow_color = Color("101c2e30")
		frame.shadow_size = 10
		frame.shadow_offset = Vector2(0, 4)
	frame.set_expand_margin_all(5)
	_tray.add_theme_stylebox_override("panel", frame)
	_sync_shader_uniforms()


func _sync_settings() -> void:
	if not PlatformSettings.precision_lens_enabled:
		_dismiss_lens()
	if PlatformSettings.reduce_motion or mouse_filter == MOUSE_FILTER_IGNORE:
		_kill_tweens()
	_sync_shader_uniforms()
	queue_redraw()


func _sync_shader_uniforms() -> void:
	_surface.set_shader_parameter("dark_mode", AppTheme.is_dark)
	_surface.set_shader_parameter("uses_glow", AppTheme.uses_glow())
	if AppTheme.palette.is_custom():
		_surface.set_shader_parameter("paper", AppTheme.get_color("cell_background").clamp())
		_surface.set_shader_parameter("primary", AppTheme.get_color("text_primary").clamp())
		_surface.set_shader_parameter("secondary", AppTheme.get_color("text_secondary").clamp())
	if logic != null:
		_surface.set_shader_parameter("side", logic.puzzle.size)
		_sync_revealed_mask()


func _sync_revealed_mask() -> void:
	_revealed_mask.fill(0)
	if logic != null:
		var count := mini(logic.cells.size(), MAX_CELLS)
		for i in count:
			var st := logic.cells[i]
			var is_mine := logic.puzzle.mines[i] != 0
			if st == MinesweeperLogic.REVEALED or (logic.is_failed and is_mine and st != MinesweeperLogic.FLAGGED):
				_revealed_mask[i] = 2 if i == logic.exploded_index else 1
	_surface.set_shader_parameter("revealed_mask", _revealed_mask)


func _kill_tweens() -> void:
	if _tween:
		_tween.kill()
		_tween = null
	if _transition_tween:
		_transition_tween.kill()
		_transition_tween = null
	_pulse = 0.0
	_transition_progress = 1.0
	_reveal_delays.clear()
	_recent_flags.clear()
	queue_redraw()


func setup(model: MinesweeperLogic) -> void:
	_reset_input()
	_kill_tweens()
	logic = model
	_hint_target = -1
	_hint_clues = PackedInt32Array()
	if logic != null:
		_prev_cells = logic.cells.duplicate()
		_setup_tiles(logic.puzzle.size, logic.puzzle.size, Color("14243e"))
		_sync_shader_uniforms()
	else:
		_prev_cells = PackedByteArray()
		_revealed_mask.fill(0)
		_surface.set_shader_parameter("revealed_mask", _revealed_mask)
		_tray.hide()
	refresh(-1, false)


func set_hint_highlight(target_index: int, clues: PackedInt32Array) -> void:
	_hint_target = target_index
	_hint_clues = clues.duplicate()
	queue_redraw()


func clear_hint_highlight() -> void:
	if _hint_target >= 0 or not _hint_clues.is_empty():
		_hint_target = -1
		_hint_clues = PackedInt32Array()
		queue_redraw()


func refresh(index := -1, animate := true) -> void:
	if logic == null or logic.is_game_over():
		_reset_input()
	else:
		_cancel_press()
	_kill_tweens()
	_highlight = index
	var allow_motion := animate and is_visible_in_tree() \
			and not PlatformSettings.reduce_motion and mouse_filter != MOUSE_FILTER_IGNORE
	if logic != null:
		if allow_motion and _prev_cells.size() == logic.cells.size():
			var n := logic.puzzle.size
			var origin := Vector2(index % n, index / n)
			var reach := 5.0
			for i in logic.cells.size():
				var was := _prev_cells[i]
				var now := logic.cells[i]
				if was != now:
					if now == MinesweeperLogic.REVEALED:
						var distance := origin.distance_to(Vector2(i % n, i / n)) if index >= 0 else 0.0
						_reveal_delays[i] = distance
						reach = maxf(reach, distance)
					elif now == MinesweeperLogic.FLAGGED:
						_recent_flags.append(i)
			# One clock for the entire flood, regardless of how far it spreads.
			for i in _reveal_delays:
				_reveal_delays[i] *= 0.56 / reach
		_prev_cells = logic.cells.duplicate()
		_sync_revealed_mask()

	if allow_motion:
		if index >= 0:
			_tween = create_tween()
			_tween.tween_method(func(v: float) -> void:
				_pulse = v
				queue_redraw()
			, 1.0, 0.0, 0.38).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if not _reveal_delays.is_empty() or not _recent_flags.is_empty():
			_transition_progress = 0.0
			_transition_tween = create_tween()
			_transition_tween.tween_method(func(v: float) -> void:
				_transition_progress = v
				queue_redraw()
			, 0.0, 1.0, 0.22)
			_transition_tween.tween_callback(func() -> void:
				_reveal_delays.clear()
				_recent_flags.clear()
				_transition_progress = 1.0
				_transition_tween = null
			)
	queue_redraw()


func _reveal_progress(index: int) -> float:
	if not _reveal_delays.has(index):
		return 1.0
	return smoothstep(0.0, 0.44, _transition_progress - _reveal_delays[index])


func cell_rect(index: int) -> Rect2:
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	return Rect2(grid.position + Vector2(index % n, index / n) * side, Vector2.ONE * side)


func _notification(what: int) -> void:
	if _lost_input_focus(what) or what == NOTIFICATION_RESIZED \
			or what == NOTIFICATION_PAUSED \
			or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		_reset_input()


func _reset_input() -> void:
	_touch_id = -1
	_cancel_press()
	_dismiss_lens()


func _cancel_press() -> void:
	if _pressed_cell < 0:
		return
	_pressed_cell = -1
	set_process(false)
	set_process_input(false)
	queue_redraw()


func _input(event: InputEvent) -> void:
	# A second contact may land on a control outside the board. Cancel without
	# handing it the first finger's pending move or swallowing the control's input.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch and event.pressed and event.index != _touch_id:
		_cancel_press()
		_dismiss_lens()
	elif event is InputEventMouseButton and event.pressed:
		_reset_input()


func _process(_delta: float) -> void:
	if SceneTransition.is_transitioning or mouse_filter == MOUSE_FILTER_IGNORE:
		_reset_input()
	elif Time.get_ticks_msec() - _touch_start_ms >= HOLD_MS:
		_resolve_press(true)
	elif logic.cells[_pressed_cell] == MinesweeperLogic.HIDDEN:
		queue_redraw()


func _resolve_press(held: bool) -> void:
	var index := _pressed_cell
	# Keep ownership for lens inspection, but consume the move before emitting.
	_cancel_press()
	if held:
		if logic.cells[index] == MinesweeperLogic.HIDDEN:
			reveal_held.emit(index)
	else:
		cell_tapped.emit(index, logic.cells[index] != MinesweeperLogic.REVEALED)


func _gesture_input(event: InputEvent) -> void:
	var pos: Vector2 = event.position
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		if _touch_id >= 0 or not grid_rect().has_point(pos):
			return
		_touch_id = event.index
		_touch_origin = pos
		_touch_start_ms = Time.get_ticks_msec()
		_pressed_cell = _cell_at(pos)
		set_process(true)
		set_process_input(true)
		queue_redraw()
		_show_lens(_pressed_cell, MOUSE_BUTTON_NONE)
		accept_event()
		return
	if event.index != _touch_id:
		return
	accept_event()
	# Check release too: not every device sends a final drag before lifting.
	if _pressed_cell >= 0 and (not cell_rect(_pressed_cell).has_point(pos) \
			or pos.distance_to(_touch_origin) > TOUCH_SLOP):
		_cancel_press()
	if event is InputEventScreenDrag:
		if _lens.is_active():
			_show_lens(_cell_at(pos), MOUSE_BUTTON_NONE)
		return
	if _pressed_cell >= 0 and not event.canceled and not SceneTransition.is_transitioning:
		# A release can arrive between the threshold and the next frame.
		_resolve_press(Time.get_ticks_msec() - _touch_start_ms >= HOLD_MS)
	_reset_input()


func _cell_at(pos: Vector2) -> int:
	var grid := grid_rect()
	var n := logic.puzzle.size
	var local := (pos - grid.position) * n / grid.size.x
	var x := clampi(int(local.x), 0, n - 1)
	var y := clampi(int(local.y), 0, n - 1)
	return y * n + x


func _show_lens(index: int, button: MouseButton) -> void:
	if logic.puzzle.size == 12 and PlatformSettings.precision_lens_enabled and not logic.is_game_over():
		_lens_button = button
		_lens.show_cell(self, cell_rect(index))
		if _lens.is_active():
			DragEffect.suppress()


func _dismiss_lens() -> void:
	if _lens.is_active():
		_lens.dismiss()
		_lens_button = MOUSE_BUTTON_NONE
		DragEffect.unsuppress()


func _gui_input(event: InputEvent) -> void:
	if logic == null or logic.is_game_over() or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var button := MOUSE_BUTTON_NONE
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if tap_to_flag:
			_gesture_input(event)
			return
		if event.index != 0:
			return
	elif event is InputEventMouseButton:
		if not (event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
			return
		button = event.button_index
	elif event is InputEventMouseMotion:
		if _lens_button == MOUSE_BUTTON_NONE:
			return
		button = _lens_button
	else:
		return
	var motion := event is InputEventScreenDrag or event is InputEventMouseMotion
	if motion:
		if not _lens.is_active() or button != _lens_button:
			return
	elif not event.pressed or event.canceled:
		if button == _lens_button:
			_dismiss_lens()
		return
	if not motion and not grid_rect().has_point(event.position):
		return
	var index := _cell_at(event.position)
	if not motion:
		cell_tapped.emit(index, button == MOUSE_BUTTON_RIGHT)
	_show_lens(index, button)
	accept_event()


func _is_dark_surface() -> bool:
	if AppTheme.palette.is_custom():
		return AppTheme.is_dark
	return AppTheme.is_dark or AppTheme.is_neon


func _revealed_fill() -> Color:
	if AppTheme.palette.is_custom():
		var paper := AppTheme.get_color("cell_background").clamp()
		if AppTheme.is_dark:
			var base := Color(minf(paper.r, 0.22), minf(paper.g, 0.22), minf(paper.b, 0.22))
			return Color(base.r * 0.58 + 0.008, base.g * 0.58 + 0.010, base.b * 0.58 + 0.018)
		var light_base := Color(clampf(paper.r, 0.75, 0.99), clampf(paper.g, 0.75, 0.99), clampf(paper.b, 0.75, 0.99))
		return light_base.lerp(Color(0.985, 0.990, 0.995), 0.42)
	if AppTheme.is_neon:
		return Color(0.038, 0.062, 0.122)
	if AppTheme.is_dark:
		return Color(0.058, 0.084, 0.142)
	return Color(0.942, 0.956, 0.976)


func _hidden_fill() -> Color:
	if AppTheme.palette.is_custom():
		var bg := AppTheme.get_color("background").clamp()
		var ink := MenuStyle.on_accent(bg)
		return bg.lerp(ink, 0.19 if AppTheme.is_dark else 0.20)
	if AppTheme.is_neon:
		return Color("26395c")
	if AppTheme.is_dark:
		return Color("2b3e5e")
	return Color("b8c7dc")


func _effective_contrast(a: Color, b: Color) -> float:
	var scale := 0.7 if AppTheme.uses_glow() else 1.0
	var l1 := a.clamp().srgb_to_linear().get_luminance() * scale
	var l2 := b.clamp().srgb_to_linear().get_luminance() * scale
	return (maxf(l1, l2) + 0.05) / (minf(l1, l2) + 0.05)


func _ensure_contrast(color: Color, surface: Color, min_ratio := 5.5) -> Color:
	var c := color.clamp()
	var s := surface.clamp()
	if _effective_contrast(c, s) >= min_ratio:
		return c
	var target := Color.WHITE if ThemePalette.is_dark_color(s) else Color.BLACK
	for step in range(1, 17):
		var blended := c.lerp(target, float(step) / 16.0)
		if _effective_contrast(blended, s) >= min_ratio:
			return blended
	return target


func _palette() -> Dictionary:
	var dark := _is_dark_surface()
	var rev_face := _revealed_fill()
	var hid_face := _hidden_fill()
	var hid_cap := hid_face.lightened(0.042 if dark else 0.060)
	var hid_edge := hid_face.darkened(0.34 if dark else 0.24)
	var brass_seed := Color("ffe398") if dark else Color("3c270b")
	var pennant_seed := Color("ff475e") if dark else Color("a60e24")
	var safe_seed := Color("ffd478") if dark else Color("7d4800")
	var err_seed := Color("ff6b7f") if dark else Color("b51228")
	var hint_seed := Color("6bf5e2") if dark else Color("00665e")

	if AppTheme.palette.is_custom():
		brass_seed = AppTheme.custom_color("text_primary", brass_seed)
		pennant_seed = AppTheme.custom_color("text_error", pennant_seed)
		safe_seed = AppTheme.custom_color("text_secondary", safe_seed)
		err_seed = AppTheme.custom_color("text_error", err_seed)
		hint_seed = AppTheme.custom_color("text_secondary", hint_seed)

	var brass_hi := _ensure_contrast(brass_seed, hid_cap, 6.0 if dark else 6.2)
	var brass_mid := brass_hi.darkened(0.18) if dark else Color("9c6f22")
	var brass_lo := Color("1a140c") if dark else Color("241706")
	var pennant := _ensure_contrast(pennant_seed, hid_cap, 4.6 if dark else 5.5)
	var pennant_hi := pennant.lightened(0.28) if dark else pennant.darkened(0.24)
	var safe_col := _ensure_contrast(safe_seed, hid_cap, 5.4)
	var error_col := _ensure_contrast(err_seed, rev_face, 5.4)
	var hint_rev := _ensure_contrast(hint_seed, rev_face, 5.4)
	var hint_hid := _ensure_contrast(hint_seed, hid_cap, 5.0)
	var mine_body := _ensure_contrast(Color("dfe8f7") if dark else Color("1c2536"), rev_face, 6.5)
	var mine_dome := mine_body.lightened(0.22) if dark else mine_body.lightened(0.28)
	var mine_rivet := _ensure_contrast(Color("ffd98a") if dark else Color("d8b266"), mine_body, 2.2)

	return {
		"dark": dark,
		"revealed_face": rev_face,
		"hidden_face": hid_face,
		"hidden_cap": hid_cap,
		"hidden_edge": hid_edge,
		"hidden_shadow": Color(0.01, 0.02, 0.06, 0.52) if dark else Color(0.10, 0.16, 0.26, 0.28),
		"bevel_hi": Color(0.84, 0.92, 1.00, 0.44 if dark else 0.86),
		"bevel_lo": Color(0.01, 0.03, 0.08, 0.62 if dark else 0.34),
		"seam": Color(1, 1, 1, 0.10) if dark else Color(0.12, 0.20, 0.32, 0.16),
		"brass_hi": brass_hi,
		"brass_mid": brass_mid,
		"brass_lo": brass_lo,
		"pennant": pennant,
		"pennant_hi": pennant_hi,
		"safe_col": safe_col,
		"error_col": error_col,
		"hint_rev": hint_rev,
		"hint_hid": hint_hid,
		"mine_body": mine_body,
		"mine_dome": mine_dome,
		"mine_rivet": mine_rivet,
	}


func _number_color(num: int, surface: Color) -> Color:
	var dark := _is_dark_surface()
	if AppTheme.palette.is_custom():
		var base: Color
		if num <= 2:
			base = AppTheme.custom_color("text_primary", DARK_NUMBERS[num] if dark else LIGHT_NUMBERS[num])
		elif num <= 4:
			base = AppTheme.custom_color("text_secondary", DARK_NUMBERS[num] if dark else LIGHT_NUMBERS[num])
		else:
			base = AppTheme.custom_color("text_error", DARK_NUMBERS[num] if dark else LIGHT_NUMBERS[num])
		return _ensure_contrast(base, surface, 6.0)
	var fallback: Color = DARK_NUMBERS.get(num, Color.WHITE) if dark else LIGHT_NUMBERS.get(num, Color.BLACK)
	return _ensure_contrast(fallback, surface, 5.8)


func _draw() -> void:
	if logic == null:
		return
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	if side < 1.0:
		return

	var pal := _palette()
	var dark: bool = pal["dark"]
	var rev_fill: Color = pal["revealed_face"]
	var hid_fill: Color = pal["hidden_face"]
	var error_col: Color = pal["error_col"]
	var pad := maxf(1.2, side * 0.048)

	for i in logic.cells.size():
		var pos := grid.position + Vector2(i % n, i / n) * side
		var rect := Rect2(pos, Vector2.ONE * side)
		var inner := rect.grow(-pad)
		var center := rect.get_center()
		var st := logic.cells[i]
		var is_mine := logic.puzzle.mines[i] != 0

		if st == MinesweeperLogic.REVEALED or (logic.is_failed and is_mine and st != MinesweeperLogic.FLAGGED):
			var surface := rev_fill
			var reveal := _reveal_progress(i)
			if i == logic.exploded_index:
				surface = error_col.lerp(rev_fill, 0.42)
				draw_rect(inner, Color(error_col, 0.28), true)
				draw_rect(inner, error_col, false, maxf(1.5, side * 0.045))
			elif reveal < 1.0:
				var press_rect := inner.grow(-side * 0.13 * reveal)
				press_rect.position.y += side * 0.09 * reveal
				surface = hid_fill.lerp(rev_fill, reveal)
				_draw_raised_tile(press_rect, side, pal, 1.0 - reveal)

			if is_mine:
				_draw_mine(center, side, i == logic.exploded_index, surface, pal)
			else:
				var num := logic.puzzle.counts[i]
				if num > 0:
					var pop := lerpf(0.88, 1.0, reveal)
					_draw_number(i, rect, num, surface, error_col, pop)
		else:
			_draw_raised_tile(inner, side, pal)

			if is_mine:
				var secured := _finish_wave(float(i % n + i / n) / (2 * n - 2))
				if secured > 0.0:
					_draw_corner_brackets(inner.grow(-side * 0.055), Color(Color.WHITE, secured), side * 0.065, side * 0.25)
			if st == MinesweeperLogic.FLAGGED:
				var flag_scale := lerpf(0.86, 1.0, BoardMotion.ease_out(_transition_progress)) if _recent_flags.has(i) else 1.0
				_draw_flag(center, side * flag_scale, pal)
				if logic.is_failed and not is_mine:
					_draw_wrong_flag_slash(center, side, error_col, hid_fill)
			elif logic.revealed_count == 0 and i == logic.puzzle.start_index:
				_draw_safe_marker(inner, center, side, pal)

		# Hint clue framing (source clues that justified the logical hint).
		if _hint_clues.has(i):
			var hc: Color = pal["hint_rev"] if st == MinesweeperLogic.REVEALED else pal["hint_hid"]
			_draw_corner_brackets(inner.grow(-side * 0.04), hc, maxf(2.0, side * 0.065), side * 0.24)

		# Active hint target ring (non-color double frame kept cleanly along tile perimeter).
		if i == _hint_target:
			var ht: Color = pal["hint_rev"] if st == MinesweeperLogic.REVEALED else pal["hint_hid"]
			draw_rect(inner.grow(-0.5), ht, false, maxf(2.0, side * 0.068))
			draw_rect(inner.grow(-side * 0.085), Color(ht, 0.72), false, maxf(1.1, side * 0.030))

		# Recent move pulse ring.
		if i == _highlight and _pulse > 0.0:
			var pcol := Color.WHITE if dark else Color("0e1e36")
			draw_rect(inner.grow(-2.0), Color(pcol, _pulse * 0.82), false, maxf(2.0, side * 0.058))

	if _pressed_cell >= 0:
		var state := logic.cells[_pressed_cell]
		var ink: Color = pal["hint_rev"] if state == MinesweeperLogic.REVEALED else pal["hint_hid"]
		_draw_tile_ring(cell_rect(_pressed_cell).grow(-pad), side, ink, pal["hidden_edge"])
		if state == MinesweeperLogic.HIDDEN:
			# Keep progress visible outside the finger and magnified cell.
			var width := minf(grid.size.x * 0.5, 180.0)
			var start := Vector2(grid.get_center().x - width * 0.5, grid.end.y + 14.0)
			var progress := clampf(float(Time.get_ticks_msec() - _touch_start_ms) / HOLD_MS, 0.0, 1.0)
			var fill := MenuStyle.ink()
			draw_line(start, start + Vector2.RIGHT * width, Color(fill, 0.25), 5.0)
			draw_line(start, start + Vector2.RIGHT * width * progress, fill, 5.0)


func _draw_raised_tile(inner: Rect2, side: float, pal: Dictionary, lift := 1.0) -> void:
	var shadow_off := Vector2(maxf(1.0, side * 0.042), maxf(1.2, side * 0.052)) * lift
	var shadow_rect := Rect2(inner.position + shadow_off, inner.size)
	var shadow: Color = pal["hidden_shadow"]
	draw_rect(shadow_rect, Color(shadow, shadow.a * lift), true)

	# Sculpted outer tile slab.
	draw_rect(inner, Color(pal["hidden_face"], lift), true)

	# Crisp mitered 3D bevels (top + left lit specular; bottom + right deep carved shade).
	var bw := clampf(side * 0.095, 1.8, 4.2) * maxf(lift, 0.15)
	var tl := inner.position
	var tr := Vector2(inner.end.x, inner.position.y)
	var bl := Vector2(inner.position.x, inner.end.y)
	var br := inner.end
	var itl := tl + Vector2(bw, bw)
	var itr := tr + Vector2(-bw, bw)
	var ibl := bl + Vector2(bw, -bw)
	var ibr := br + Vector2(-bw, -bw)

	var hi: Color = pal["bevel_hi"]
	var lo: Color = pal["bevel_lo"]
	hi.a *= lift
	lo.a *= lift
	draw_colored_polygon(PackedVector2Array([tl, tr, itr, itl]), hi)
	draw_colored_polygon(PackedVector2Array([tl, itl, ibl, bl]), Color(hi, hi.a * 0.76))
	draw_colored_polygon(PackedVector2Array([bl, ibl, ibr, br]), lo)
	draw_colored_polygon(PackedVector2Array([tr, br, ibr, itr]), Color(lo, lo.a * 0.82))

	# Quiet lifted ceramic/slate center plateau + delicate hairline specular glint.
	var plateau := Rect2(itl, ibr - itl)
	if plateau.size.x > 2.0 and plateau.size.y > 2.0:
		var cap: Color = pal["hidden_cap"]
		draw_rect(plateau, Color(cap, cap.a * lift), true)
		var glint_a := Color(hi.r, hi.g, hi.b, hi.a * 0.55)
		draw_line(itl + Vector2(0.5, 0.5), itr + Vector2(-0.5, 0.5), glint_a, 1.0, true)

	# Outer crisp stone chamfer outline so adjacent tiles read distinctly in monochrome.
	draw_rect(inner, Color(pal["hidden_edge"], 0.72 * lift), false, maxf(1.0, side * 0.024))


func _draw_number(index: int, rect: Rect2, num: int, surface: Color, error_col: Color, scale_factor := 1.0) -> void:
	var side := rect.size.x
	var color := _number_color(num, surface)
	var font_size := maxi(10, roundi(side * 0.56 * scale_factor))
	var ascent := _bold.get_ascent(font_size)
	var descent := _bold.get_descent(font_size)
	var text_pos := rect.position + Vector2(0.0, side * 0.5 + (ascent - descent) * 0.48)
	draw_string(_bold, text_pos, str(num), HORIZONTAL_ALIGNMENT_CENTER, side, font_size, color)

	if logic.conflicts[index] != 0:
		var bw := maxf(2.0, side * 0.065)
		draw_rect(rect.grow(-side * 0.07), error_col, false, bw)
		var badge_size := maxi(8, roundi(side * 0.28))
		draw_string(_bold, rect.position + Vector2(side * 0.70, side * 0.34), "!",
				HORIZONTAL_ALIGNMENT_LEFT, -1, badge_size, error_col)
	elif logic.is_clue_satisfied(index):
		# Engraved brass/ink underline tick marks clues whose mines are all flagged.
		var y := rect.position.y + side * 0.84
		var x0 := rect.position.x + side * 0.28
		var x1 := rect.position.x + side * 0.72
		draw_line(Vector2(x0, y), Vector2(x1, y), Color(color, 0.82), maxf(1.6, side * 0.055), true)
		var cap_r := maxf(1.1, side * 0.028)
		draw_circle(Vector2(x0, y), cap_r, Color(color, 0.85))
		draw_circle(Vector2(x1, y), cap_r, Color(color, 0.85))
	elif num >= 4:
		# High-threat corner pip adds a subtle non-color shape cue.
		var pip := rect.position + Vector2(side * 0.80, side * 0.22)
		var r := maxf(2.0, side * 0.065)
		draw_colored_polygon(PackedVector2Array([
			pip + Vector2(0.0, -r),
			pip + Vector2(r, 0.0),
			pip + Vector2(0.0, r),
			pip + Vector2(-r, 0.0),
		]), Color(color, 0.88))


func _draw_flag(center: Vector2, side: float, pal: Dictionary) -> void:
	var brass_hi: Color = pal["brass_hi"]
	var brass_mid: Color = pal["brass_mid"]
	var brass_lo: Color = pal["brass_lo"]
	var pennant: Color = pal["pennant"]
	var pennant_hi: Color = pal["pennant_hi"]
	var dark: bool = pal["dark"]

	var pole_x := center.x - side * 0.105
	var top := Vector2(pole_x, center.y - side * 0.25)
	var bottom := Vector2(pole_x, center.y + side * 0.24)
	var pw := maxf(2.0, side * 0.062)

	# Grounded recessed shadow under brass base & staff.
	var sh_off := Vector2(side * 0.028, side * 0.038)
	var sh_col := Color(0.0, 0.0, 0.0, 0.34 if dark else 0.18)
	draw_line(
		Vector2(center.x - side * 0.20, bottom.y) + sh_off,
		Vector2(center.x + side * 0.16, bottom.y) + sh_off,
		sh_col, pw * 1.4, true
	)

	# Tiered sculpted brass pedestal base.
	var base_w := side * 0.38
	var base_h := maxf(2.2, side * 0.074)
	var base_rect := Rect2(Vector2(center.x - base_w * 0.54, bottom.y - base_h * 0.35), Vector2(base_w, base_h))
	draw_rect(base_rect.grow(0.7), brass_lo, true)
	draw_rect(base_rect, brass_mid, true)
	draw_line(
		base_rect.position + Vector2(1.0, 0.7),
		Vector2(base_rect.end.x - 1.0, base_rect.position.y + 0.7),
		brass_hi, maxf(1.1, side * 0.030), true
	)
	var collar_rect := Rect2(
		Vector2(pole_x - side * 0.085, base_rect.position.y - base_h * 0.55),
		Vector2(side * 0.17, base_h * 0.62)
	)
	draw_rect(collar_rect, brass_hi, true)

	# Sculpted crimson pennant with upper cloth highlight & crisp metallic trim.
	var p_top := top + Vector2(pw * 0.35, -side * 0.01)
	var p_tip := Vector2(center.x + side * 0.27, center.y - side * 0.105)
	var p_bot := Vector2(pole_x + pw * 0.35, center.y + side * 0.045)
	var p_mid := p_top.lerp(p_bot, 0.46)
	var p_fold := p_mid.lerp(p_tip, 0.72)

	var shadow_pennant := PackedVector2Array([p_top + sh_off, p_tip + sh_off, p_bot + sh_off])
	draw_colored_polygon(shadow_pennant, sh_col)

	var body_poly := PackedVector2Array([p_top, p_tip, p_bot])
	draw_colored_polygon(body_poly, pennant)
	draw_colored_polygon(PackedVector2Array([p_top, p_tip, p_fold, p_mid]), Color(pennant_hi, 0.48 if dark else 0.30))
	draw_polyline(PackedVector2Array([p_top, p_tip, p_bot, p_top]), brass_hi, maxf(1.2, side * 0.034), true)

	# Metallic brass flagstaff + spherical brass finial orb.
	draw_line(top, bottom, brass_lo, pw * 1.45, true)
	draw_line(top, bottom, brass_hi, pw * 0.88, true)
	var finial_r := maxf(1.8, side * 0.060)
	draw_circle(top, finial_r + 0.7, brass_lo, true, -1, true)
	draw_circle(top, finial_r, brass_hi, true, -1, true)
	draw_circle(top + Vector2(-finial_r * 0.3, -finial_r * 0.3), finial_r * 0.35, Color.WHITE if dark else brass_mid, true, -1, true)


func _draw_wrong_flag_slash(center: Vector2, side: float, error_col: Color, surface: Color) -> void:
	var d := Vector2.ONE * side * 0.28
	var outline := MenuStyle.on_accent(error_col) if ThemePalette.contrast_ratio(error_col, surface) < 4.5 else surface
	var w := maxf(2.0, side * 0.075)
	for pair in [[center - d, center + d], [center + Vector2(-d.x, d.y), center + Vector2(d.x, -d.y)]]:
		draw_line(pair[0], pair[1], outline, w * 1.7, true)
		draw_line(pair[0], pair[1], error_col, w, true)


func _draw_mine(center: Vector2, side: float, exploded: bool, surface: Color, pal: Dictionary) -> void:
	var dark: bool = pal["dark"]
	var error_col: Color = pal["error_col"]
	var body := _ensure_contrast(pal["mine_body"], surface, 6.5)
	var rim_dark := Color("0a0e18") if dark else Color("0d1320")
	var dome: Color = pal["mine_dome"]
	var rivet: Color = pal["mine_rivet"]

	var core_r := side * 0.23
	var spike_len := side * 0.35
	var sw := maxf(1.8, side * 0.065)

	if exploded:
		draw_circle(center, side * 0.40, Color(error_col, 0.34), true, -1, true)
		draw_circle(center, side * 0.40, body, false, maxf(1.6, side * 0.052), true)

	# Grounded drop shadow inside the recessed pocket.
	var sh_off := Vector2(side * 0.032, side * 0.042)
	draw_circle(center + sh_off, core_r * 1.06, Color(0.0, 0.0, 0.0, 0.36 if dark else 0.20), true, -1, true)

	# 8 machined detonation horns with rounded tip caps.
	var tip_r := maxf(1.1, side * 0.032)
	for k in 8:
		var ang := k * PI * 0.25
		var dir := Vector2(cos(ang), sin(ang))
		var p0 := center + dir * (core_r * 0.65)
		var p1 := center + dir * spike_len
		draw_line(p0, p1, rim_dark, sw * 1.38, true)
		draw_line(p0, p1, body, sw * 0.85, true)
		draw_circle(p1, tip_r, dome, true, -1, true)

	# Riveted spherical casing with metallic dome shading & crisp crescent specular glint.
	draw_circle(center, core_r + maxf(0.8, side * 0.022), rim_dark, true, -1, true)
	draw_circle(center, core_r, body, true, -1, true)
	draw_circle(center + Vector2(-core_r * 0.14, -core_r * 0.14), core_r * 0.72, Color(dome, 0.48), true, -1, true)
	draw_circle(center + Vector2(-core_r * 0.34, -core_r * 0.34), core_r * 0.25, surface if dark else Color("f4f8ff"), true, -1, true)

	# 4 precision brass/steel casing rivets + recessed center boss.
	var rivet_orbit := core_r * 0.56
	var rivet_r := maxf(1.0, side * 0.028)
	for k in 4:
		var ang := PI * 0.25 + k * PI * 0.5
		var rpos := center + Vector2(cos(ang), sin(ang)) * rivet_orbit
		draw_circle(rpos, rivet_r, rivet, true, -1, true)
	draw_circle(center, maxf(1.5, core_r * 0.22), rim_dark, false, maxf(1.0, side * 0.024), true)


func _draw_safe_marker(inner: Rect2, center: Vector2, side: float, pal: Dictionary) -> void:
	var color: Color = pal["safe_col"]
	var dark: bool = pal["dark"]
	var outline := Color("181208") if dark else Color("fff8eb")

	if AppTheme.uses_glow():
		draw_circle(center, side * 0.31, Color(color, 0.16), true, -1, true)

	# Engraved brass compass bezel ring & corner survey ticks.
	_draw_corner_brackets(inner.grow(-side * 0.095), Color(color, 0.88), maxf(1.6, side * 0.052), side * 0.20)
	var ring_r := side * 0.31
	draw_circle(center, ring_r, Color(color, 0.52), false, maxf(1.1, side * 0.028), true)

	# Warm luminous 8-point compass star (4 primary cardinal needles + 4 secondary diagonal points).
	var outer := side * 0.27
	var diag := side * 0.15
	var waist := side * 0.072
	var pts := PackedVector2Array()
	for k in 16:
		var ang := -PI * 0.5 + k * PI * 0.125
		var r: float
		if k % 4 == 0:
			r = outer
		elif k % 4 == 2:
			r = diag
		else:
			r = waist
		pts.append(center + Vector2(cos(ang), sin(ang)) * r)

	draw_colored_polygon(pts, color)
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, Color(outline, 0.72), maxf(1.0, side * 0.026), true)
	draw_circle(center, maxf(1.6, side * 0.052), outline, true, -1, true)
	draw_circle(center, maxf(1.0, side * 0.030), Color.WHITE if dark else color, true, -1, true)


func _draw_corner_brackets(rect: Rect2, color: Color, width: float, leg: float) -> void:
	var tl := rect.position
	var tr := Vector2(rect.end.x, rect.position.y)
	var bl := Vector2(rect.position.x, rect.end.y)
	var br := rect.end
	draw_polyline(PackedVector2Array([tl + Vector2(0, leg), tl, tl + Vector2(leg, 0)]), color, width, true)
	draw_polyline(PackedVector2Array([tr + Vector2(-leg, 0), tr, tr + Vector2(0, leg)]), color, width, true)
	draw_polyline(PackedVector2Array([bl + Vector2(0, -leg), bl, bl + Vector2(leg, 0)]), color, width, true)
	draw_polyline(PackedVector2Array([br + Vector2(-leg, 0), br, br + Vector2(0, -leg)]), color, width, true)
