class_name PipesBoard
extends GlassBoard

signal tile_tapped(index: int, lock_action: bool)

const CIRCUIT_SHADER := preload("res://scripts/pipes/pipes_circuit.gdshader")
const MAX_CELLS := 64
const SHIMMER_DURATION := 0.45

var logic: PipesLogic
var _bold := MenuStyle.bold()
var _visual_angles := PackedFloat32Array()
var _tweens: Dictionary = {}
var _hint_index := -1
var _highlight := -1
var _pulse := 0.0
var _pulse_tween: Tween
var _focus_cell := Vector2i.ZERO

var _prev_powered := PackedByteArray()
var _shimmer_tiles: Dictionary[int, int] = {}
var _wave_depth := 0
var _shimmer_progress := 0.0
var _shimmer_tween: Tween

var _powered_mask := PackedInt32Array()
var _locked_mask := PackedInt32Array()
var _cycle_mask := PackedInt32Array()


func _init() -> void:
	super(CIRCUIT_SHADER)
	_powered_mask.resize(MAX_CELLS)
	_locked_mask.resize(MAX_CELLS)
	_cycle_mask.resize(MAX_CELLS)
	set_process(false)


func _ready() -> void:
	super._ready()
	hidden.connect(_clear_animations)
	tree_exiting.connect(_clear_animations)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	if not PlatformSettings.settings_changed.is_connected(_sync_settings):
		PlatformSettings.settings_changed.connect(_sync_settings)
	_sync_settings()


func _apply_glass_theme() -> void:
	super._apply_glass_theme()
	var dark := _is_dark_surface()
	var frame: StyleBoxFlat
	if AppTheme.palette.is_custom():
		var bg := AppTheme.get_color("background").clamp()
		var rim := AppTheme.get_color("grid_line_thick").clamp() if dark else AppTheme.get_color("text_primary").clamp().lerp(bg, 0.45)
		frame = MenuStyle.panel(bg, 14, rim)
		frame.shadow_color = Color(rim, 0.18) if AppTheme.uses_glow() else Color("08101c38")
		frame.shadow_size = 12 if dark else 9
		frame.shadow_offset = Vector2.ZERO if AppTheme.uses_glow() else Vector2(0, 4)
	elif AppTheme.is_neon:
		var rim := AppTheme.get_color("grid_line_thick")
		frame = MenuStyle.panel(Color("070f1d"), 14, rim)
		frame.shadow_color = Color(rim.clamp(), 0.18)
		frame.shadow_size = 12
		frame.shadow_offset = Vector2.ZERO
	elif dark:
		frame = MenuStyle.panel(Color("0c1421"), 14, Color("3c526e"))
		frame.shadow_color = Color("040a1478")
		frame.shadow_size = 12
		frame.shadow_offset = Vector2(0, 5)
	else:
		frame = MenuStyle.panel(Color("d6e0ec"), 14, Color("7b90a8"))
		frame.shadow_color = Color("1022382c")
		frame.shadow_size = 9
		frame.shadow_offset = Vector2(0, 4)
	frame.set_expand_margin_all(5)
	_tray.add_theme_stylebox_override("panel", frame)
	_sync_shader_uniforms()


func _sync_settings() -> void:
	if PlatformSettings.reduce_motion:
		_clear_animations()
	_sync_shader_uniforms()
	queue_redraw()


func _sync_shader_uniforms() -> void:
	var dark := _is_dark_surface()
	_surface.set_shader_parameter("dark_mode", dark)
	_surface.set_shader_parameter("uses_glow", AppTheme.uses_glow())
	if AppTheme.palette.is_custom():
		_surface.set_shader_parameter("paper", AppTheme.get_color("cell_background").clamp())
		_surface.set_shader_parameter("primary", AppTheme.get_color("text_primary").clamp())
		_surface.set_shader_parameter("secondary", AppTheme.get_color("text_secondary").clamp())
		_surface.set_shader_parameter("error_color", AppTheme.get_color("text_error").clamp())
	else:
		_surface.set_shader_parameter("error_color", Color("ff5c72") if dark else Color("c4162d"))


func _sync_shader_state() -> void:
	_powered_mask.fill(0)
	_locked_mask.fill(0)
	_cycle_mask.fill(0)
	var second_source := Vector2(-1, -1)
	if logic == null:
		_surface.set_shader_parameter("source_cell", Vector2(-1.0, -1.0))
	else:
		var n := logic.puzzle.size
		var src := logic.puzzle.source_index
		_surface.set_shader_parameter("source_cell", Vector2(float(src % n), float(src / n)))
		if logic.puzzle.is_split():
			var src_b := logic.puzzle.source_b_index
			second_source = Vector2(src_b % n, src_b / n)
		var count := mini(logic.masks.size(), MAX_CELLS)
		for i in count:
			_powered_mask[i] = 1 if logic.powered[i] != 0 else 0
			_locked_mask[i] = 1 if logic.locked[i] != 0 else 0
			_cycle_mask[i] = 1 if logic.in_cycle[i] != 0 or logic.powered[i] == PipesPuzzle.SHORT else 0
	_surface.set_shader_parameter("second_source_cell", second_source)
	_surface.set_shader_parameter("powered_mask", _powered_mask)
	_surface.set_shader_parameter("locked_mask", _locked_mask)
	_surface.set_shader_parameter("cycle_mask", _cycle_mask)


func setup(model: PipesLogic) -> void:
	_clear_animations()
	logic = model
	_hint_index = -1
	_highlight = -1
	_focus_cell = Vector2i.ZERO
	focus_mode = FOCUS_ALL if logic != null and mouse_filter != MOUSE_FILTER_IGNORE else FOCUS_NONE
	if logic != null:
		_visual_angles.resize(logic.puzzle.cell_count())
		_visual_angles.fill(0.0)
		_prev_powered = logic.powered.duplicate()
		_setup_tiles(logic.puzzle.size, logic.puzzle.size, Color("0c1e34"))
	else:
		_visual_angles.clear()
		_prev_powered.clear()
		_tray.hide()
	_sync_shader_uniforms()
	_sync_shader_state()
	queue_redraw()


func _clear_animations() -> void:
	_visual_angles.fill(0.0)
	for tw: Tween in _tweens.values():
		if tw != null:
			tw.kill()
	_tweens.clear()
	if _pulse_tween != null:
		_pulse_tween.kill()
		_pulse_tween = null
	_pulse = 0.0
	_stop_current()
	queue_redraw()


func _stop_current() -> void:
	if _shimmer_tween != null:
		_shimmer_tween.kill()
		_shimmer_tween = null
	_shimmer_progress = 0.0
	_shimmer_tiles.clear()
	_wave_depth = 0


func play_solution() -> void:
	if PlatformSettings.reduce_motion or not is_visible_in_tree() or mouse_filter == MOUSE_FILTER_IGNORE:
		return
	_stop_current()
	_route_current(true)
	_play_current(SHIMMER_DURATION)


func _route_current(whole_network := false) -> void:
	# Start at the supplies for a solve, or the junctions with live wires for a turn.
	var queue: Array[int] = []
	for i in logic.powered.size():
		var source := i == logic.puzzle.source_index or i == logic.puzzle.source_b_index
		if logic.powered[i] != 0 and (source if whole_network else _prev_powered[i] != 0):
			queue.append(i)
			if whole_network:
				_shimmer_tiles[i] = 0
	var cursor := 0
	while cursor < queue.size():
		var cell := queue[cursor]
		cursor += 1
		for d in PipesPuzzle.DIRS:
			if not (logic.masks[cell] & d):
				continue
			var nb := PipesPuzzle.neighbor_index(cell, d, logic.puzzle.size, logic.puzzle.is_torus())
			if nb < 0 or (not whole_network and _prev_powered[nb]) or _shimmer_tiles.has(nb) \
					or not (logic.masks[nb] & PipesPuzzle.opposite(d)):
				continue
			_wave_depth = int(_shimmer_tiles.get(cell, 0)) + 1
			_shimmer_tiles[nb] = _wave_depth
			queue.append(nb)


func set_hint_highlight(index: int) -> void:
	_hint_index = index
	queue_redraw()


func clear_hint_highlight() -> void:
	if _hint_index >= 0:
		_hint_index = -1
		queue_redraw()


func animate_tile(index: int, steps: int = 0, animate := true) -> void:
	if logic == null or index < 0 or index >= _visual_angles.size():
		_sync_shader_state()
		queue_redraw()
		return
	_stop_current()
	var allow_motion := animate and not PlatformSettings.reduce_motion \
			and mouse_filter != MOUSE_FILTER_IGNORE and is_visible_in_tree()
	if allow_motion and logic.powered != _prev_powered:
		_route_current()
	_prev_powered = logic.powered.duplicate()
	_sync_shader_state()

	if _pulse_tween != null:
		_pulse_tween.kill()
		_pulse_tween = null
	_highlight = index
	_pulse = 0.0

	if not allow_motion:
		if _tweens.has(index) and _tweens[index] != null:
			(_tweens[index] as Tween).kill()
			_tweens.erase(index)
		_visual_angles[index] = 0.0
		queue_redraw()
		return

	if steps != 0:
		var delta := -float(steps) * (PI * 0.5)
		while delta > PI:
			delta -= TAU
		while delta < -PI:
			delta += TAU
		var start_angle := _visual_angles[index] + delta
		_visual_angles[index] = start_angle
		if _tweens.has(index) and _tweens[index] != null:
			(_tweens[index] as Tween).kill()
		var tw := create_tween()
		_tweens[index] = tw
		tw.tween_method(func(a: float) -> void:
			if index < _visual_angles.size():
				_visual_angles[index] = a
				queue_redraw()
		, start_angle, 0.0, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func() -> void:
			_tweens.erase(index)
		)

	_pulse_tween = create_tween()
	_pulse_tween.tween_method(func(v: float) -> void:
		_pulse = v
		queue_redraw()
	, 1.0, 0.0, 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_pulse_tween.tween_callback(func() -> void:
		_pulse_tween = null
	)

	_play_current(minf(SHIMMER_DURATION, 0.16 + 0.045 * _wave_depth))
	queue_redraw()


func _play_current(duration: float) -> void:
	if not _shimmer_tiles.is_empty():
		_shimmer_progress = 1.0
		_shimmer_tween = create_tween()
		_shimmer_tween.tween_method(func(v: float) -> void:
			_shimmer_progress = v
			queue_redraw()
		, 1.0, 0.0, duration)
		_shimmer_tween.tween_callback(func() -> void:
			_shimmer_tiles.clear()
			_wave_depth = 0
			_shimmer_progress = 0.0
			_shimmer_tween = null
			queue_redraw()
		)


func cell_rect(index: int) -> Rect2:
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	return Rect2(grid.position + Vector2(index % n, index / n) * side, Vector2.ONE * side)


func _gui_input(event: InputEvent) -> void:
	if logic == null or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventKey:
		if not has_focus() or not event.pressed or event.alt_pressed \
				or event.ctrl_pressed or event.meta_pressed:
			return
		var n := logic.puzzle.size
		var wrap := logic.puzzle.is_torus()
		match event.keycode:
			KEY_LEFT, KEY_A:
				_focus_cell.x = (_focus_cell.x - 1 + n) % n if wrap else maxi(0, _focus_cell.x - 1)
			KEY_RIGHT, KEY_D:
				_focus_cell.x = (_focus_cell.x + 1) % n if wrap else mini(n - 1, _focus_cell.x + 1)
			KEY_UP, KEY_W:
				_focus_cell.y = (_focus_cell.y - 1 + n) % n if wrap else maxi(0, _focus_cell.y - 1)
			KEY_DOWN, KEY_S:
				_focus_cell.y = (_focus_cell.y + 1) % n if wrap else mini(n - 1, _focus_cell.y + 1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				tile_tapped.emit(_focus_cell.y * n + _focus_cell.x, event.shift_pressed)
			KEY_L:
				tile_tapped.emit(_focus_cell.y * n + _focus_cell.x, true)
			_:
				return
		queue_redraw()
		accept_event()
		return

	var lock_action := false
	if event is InputEventScreenTouch:
		if not event.pressed or event.index != 0:
			return
	elif event is InputEventMouseButton:
		if not event.pressed or not (event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
			return
		lock_action = event.button_index == MOUSE_BUTTON_RIGHT
	else:
		return
	var grid := grid_rect()
	if not grid.has_point(event.position):
		return
	var n := logic.puzzle.size
	var local: Vector2 = (event.position - grid.position) * n / grid.size.x
	var x := clampi(int(local.x), 0, n - 1)
	var y := clampi(int(local.y), 0, n - 1)
	_focus_cell = Vector2i(x, y)
	tile_tapped.emit(y * n + x, lock_action)
	accept_event()


func _is_dark_surface() -> bool:
	if AppTheme.palette.is_custom():
		return AppTheme.is_dark
	return AppTheme.is_dark or AppTheme.is_neon


func _tile_fill() -> Color:
	if AppTheme.palette.is_custom():
		var paper := AppTheme.get_color("cell_background").clamp()
		if AppTheme.is_dark:
			var clamped := Color(minf(paper.r, 0.20), minf(paper.g, 0.20), minf(paper.b, 0.20))
			return Color(clamped.r * 0.86 + 0.020, clamped.g * 0.86 + 0.028, clamped.b * 0.86 + 0.044)
		return paper.lerp(Color.WHITE, 0.49)
	if AppTheme.is_neon:
		return Color(0.046, 0.082, 0.140)
	return Color(0.072, 0.112, 0.176) if _is_dark_surface() else Color(0.935, 0.955, 0.980)


func _ensure_contrast(color: Color, surface: Color, min_ratio := 5.0) -> Color:
	var tint := 0.7 if AppTheme.uses_glow() else 1.0
	var c := color.clamp()
	var s := surface.clamp()
	var s_eff := Color(s.r * tint, s.g * tint, s.b * tint)
	if ThemePalette.contrast_ratio(Color(c.r * tint, c.g * tint, c.b * tint), s_eff) >= min_ratio:
		return c
	var target := Color.WHITE if ThemePalette.is_dark_color(s) else Color.BLACK
	for step in range(1, 13):
		var blended := c.lerp(target, float(step) / 12.0)
		var b_eff := Color(blended.r * tint, blended.g * tint, blended.b * tint)
		if ThemePalette.contrast_ratio(b_eff, s_eff) >= min_ratio:
			return blended
	return target


func _palette() -> Dictionary:
	var dark := _is_dark_surface()
	var tile_bg := _tile_fill()
	var lock_col := _ensure_contrast(
		Color("c6dbf4") if dark else Color("283b54"),
		tile_bg,
		5.5
	)
	var locked_bg_ref := tile_bg.lerp(lock_col, 0.11 if dark else 0.08)
	var powered_col := _ensure_contrast(
		AppTheme.custom_color("text_primary", Color("45dceb") if dark else Color("005ca6")),
		locked_bg_ref,
		5.5
	)
	var core_col := Color("e6fcff") if dark else Color("e6f6ff")
	if not dark and ThemePalette.contrast_ratio(core_col, powered_col) < 3.0:
		core_col = Color.WHITE
	var error_col := _ensure_contrast(
		AppTheme.custom_color("text_error", Color("ff5c72") if dark else Color("c4162d")),
		locked_bg_ref,
		5.5
	)
	var sec_col := _ensure_contrast(
		AppTheme.custom_color("text_secondary", Color("f5d26a") if dark else Color("9e4f00")),
		locked_bg_ref,
		5.5
	)
	var power_b := _ensure_contrast(
		AppTheme.custom_color("text_secondary", Color("ff841e") if dark else Color("b34600")),
		locked_bg_ref,
		4.5
	)
	var sleeve_col := Color("162438") if dark else Color("1c2d42")
	var sleeve_rim := Color("36506e") if dark else Color("435b77")
	var unlit_sleeve := Color("1c2c40") if dark else Color("77899f")
	var unlit_core := Color("3d5572") if dark else Color("bac7d6")
	var shadow_col := Color(0.0, 0.01, 0.04, 0.36 if dark else 0.18)
	var focus_col := _ensure_contrast(
		AppTheme.custom_color("text_secondary", Color("ffe066") if dark else Color("005ea8")),
		tile_bg,
		5.5
	)
	return {
		"dark": dark,
		"glow": AppTheme.uses_glow(),
		"tile_bg": tile_bg,
		"lock_col": lock_col,
		"powered_col": powered_col,
		"power_b": power_b,
		"core_col": core_col,
		"error_col": error_col,
		"sec_col": sec_col,
		"sleeve_col": sleeve_col,
		"sleeve_rim": sleeve_rim,
		"unlit_sleeve": unlit_sleeve,
		"unlit_core": unlit_core,
		"shadow_col": shadow_col,
		"focus_col": focus_col,
	}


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
	var glow: bool = pal["glow"]
	var tile_bg: Color = pal["tile_bg"]
	var lock_col: Color = pal["lock_col"]
	var powered_col: Color = pal["powered_col"]
	var power_b: Color = pal["power_b"]
	var core_col: Color = pal["core_col"]
	var error_col: Color = pal["error_col"]
	var sec_col: Color = pal["sec_col"]
	var sleeve_col: Color = pal["sleeve_col"]
	var sleeve_rim: Color = pal["sleeve_rim"]
	var unlit_sleeve: Color = pal["unlit_sleeve"]
	var unlit_core: Color = pal["unlit_core"]
	var shadow_col: Color = pal["shadow_col"]
	var focus_col: Color = pal["focus_col"]

	var pad := maxf(1.4, side * 0.044)
	var is_torus := logic.puzzle.is_torus()
	var split := logic.puzzle.is_split()
	var wave := (1.0 - _shimmer_progress) * (_wave_depth + 1.0)

	for i in logic.masks.size():
		var pos := grid.position + Vector2(i % n, i / n) * side
		var rect := Rect2(pos, Vector2.ONE * side)
		var inner := rect.grow(-pad)
		var center := rect.get_center()
		var is_locked := logic.locked[i] != 0
		var is_powered := logic.powered[i] != 0
		var conflict := logic.in_cycle[i] != 0 or logic.powered[i] == PipesPuzzle.SHORT
		var source_b := i == logic.puzzle.source_b_index
		var is_source := i == logic.puzzle.source_index or source_b
		var powered_by_b := logic.powered[i] == PipesPuzzle.POWER_B
		var source_col := sec_col
		var source_label := ""
		if split and is_source:
			source_col = power_b if source_b else powered_col
			source_label = "B" if source_b else "A"

		var shimmer := 0.0
		var filament := core_col
		if _shimmer_tiles.has(i) and not conflict:
			var phase := wave - _shimmer_tiles[i]
			shimmer = maxf(0.0, 1.0 - absf(phase))
			filament = sleeve_col.lerp(core_col, smoothstep(-0.45, 0.0, phase))

		var bg := tile_bg
		if is_locked:
			bg = tile_bg.lerp(lock_col, 0.10 if dark else 0.07)
		elif conflict:
			bg = tile_bg.lerp(error_col, 0.14 if dark else 0.10)

		# Sculpted metallic conduit geometry (rotated smoothly around center).
		var angle := _visual_angles[i] if i < _visual_angles.size() else 0.0
		var mask := logic.masks[i]
		_draw_conduit(
			center, side, mask, angle, is_powered, conflict, is_source, glow, dark, shimmer,
			bg, sleeve_col, sleeve_rim, unlit_sleeve, unlit_core, shadow_col,
			power_b if powered_by_b else powered_col, filament, error_col, source_col, source_label
		)
		if _shimmer_progress > 0.0 and is_powered and not conflict:
			_draw_current(i, center, side, angle, wave, power_b if powered_by_b else powered_col)

		# Torus wrap-around portal ticks & chevrons along outer boundary conduits.
		if is_torus:
			_draw_torus_portals(
				i, n, center, side, mask, angle, is_powered, conflict, bg,
				powered_col, core_col, unlit_sleeve, error_col, sec_col, lock_col
			)

		# Crisp metallic corner lock clasps (non-color cue visible in monochrome).
		if is_locked:
			_draw_lock_clamps(inner, side, lock_col, sleeve_col)

		# A short circuit or closed loop needs a non-color cue too.
		if conflict:
			var err_box := MenuStyle.panel(Color.TRANSPARENT, maxi(3, roundi(side * 0.10)), error_col)
			err_box.set_border_width_all(maxi(2, roundi(side * 0.052)))
			draw_style_box(err_box, inner.grow(-0.5))
			var badge_sz := maxi(9, roundi(side * 0.24))
			draw_string(_bold, rect.position + Vector2(side * 0.72, side * 0.88), "!",
					HORIZONTAL_ALIGNMENT_LEFT, -1, badge_sz, error_col)

		# Hint double rounded frame hugging the recessed tile pocket.
		if i == _hint_index:
			var hint_r := maxi(3, roundi(side * 0.10))
			var outer_hint := MenuStyle.panel(Color.TRANSPARENT, hint_r, sec_col)
			outer_hint.set_border_width_all(maxi(2, roundi(side * 0.054)))
			draw_style_box(outer_hint, inner.grow(-0.5))
			var inner_hint := MenuStyle.panel(Color.TRANSPARENT, maxi(2, hint_r - 2), Color(sec_col, 0.65))
			inner_hint.set_border_width_all(maxi(1, roundi(side * 0.026)))
			draw_style_box(inner_hint, inner.grow(-side * 0.095))

		# Subtle tap feedback ring.
		if i == _highlight and _pulse > 0.0:
			var pcol := Color.WHITE if dark else Color("0d1c33")
			var pulse_box := MenuStyle.panel(Color.TRANSPARENT, maxi(3, roundi(side * 0.10)), Color(pcol, _pulse * 0.55))
			pulse_box.set_border_width_all(maxi(1, roundi(side * 0.042)))
			draw_style_box(pulse_box, inner.grow(-1.5))

	# Keyboard focus ring when navigated via keyboard.
	if has_focus() and mouse_filter != MOUSE_FILTER_IGNORE and not logic.is_completed:
		var fc := Vector2i(clampi(_focus_cell.x, 0, n - 1), clampi(_focus_cell.y, 0, n - 1))
		var focus_rect := cell_rect(fc.y * n + fc.x).grow(-pad * 0.7)
		_draw_tile_ring(focus_rect, side, focus_col, tile_bg)


func _draw_current(index: int, center: Vector2, side: float, angle: float, wave: float, color: Color) -> void:
	var depth: int = _shimmer_tiles.get(index, 0)
	for d in PipesPuzzle.DIRS:
		if not (logic.masks[index] & d):
			continue
		var nb := PipesPuzzle.neighbor_index(index, d, logic.puzzle.size, logic.puzzle.is_torus())
		if nb < 0 or not (logic.masks[nb] & PipesPuzzle.opposite(d)):
			continue
		var other: int = _shimmer_tiles.get(nb, 0)
		if other == depth:
			continue
		# Each arm owns half the trip. Wrap ports never draw across the board.
		var rim := center + _dir_vector(d).rotated(angle) * side * 0.5
		var a := center if other > depth else rim
		var b := rim if other > depth else center
		var head := (wave - depth) * 2.0 + (1.0 if other < depth else 0.0)
		var tail := head - 1.4
		if head <= 0 or tail >= 1:
			continue
		var start := a.lerp(b, maxf(0, tail))
		var end := a.lerp(b, minf(1, head))
		draw_line(start, end, Color(color, 0.52), side * 0.24, true)
		draw_line(start, end, Color.WHITE, side * 0.10, true)
		if head <= 1:
			draw_circle(end, side * 0.09, Color.WHITE, true, -1, true)


func _draw_conduit(
	center: Vector2,
	side: float,
	mask: int,
	angle: float,
	is_powered: bool,
	is_cycle: bool,
	is_source: bool,
	glow: bool,
	dark: bool,
	shimmer: float,
	tile_bg: Color,
	sleeve_col: Color,
	sleeve_rim: Color,
	unlit_sleeve: Color,
	unlit_core: Color,
	shadow_col: Color,
	powered_col: Color,
	core_col: Color,
	error_col: Color,
	source_col: Color,
	source_label: String
) -> void:
	var arm_len := side * 0.50
	var endpoints: Array[Vector2] = []
	for d in PipesPuzzle.DIRS:
		if (mask & d) == 0:
			continue
		var dir_vec := _dir_vector(d).rotated(angle)
		endpoints.append(center + dir_vec * arm_len)

	var deg := endpoints.size()
	var main_col := error_col if is_cycle else powered_col
	var drop := Vector2(0.0, maxf(1.0, side * 0.030))

	if is_powered or is_cycle:
		var casing_w := side * 0.305
		var rim_w := casing_w + maxf(1.2, side * 0.026)
		var chan_w := side * 0.172
		var core_w := side * 0.068

		# Calm grounded drop shadow underneath the metallic conduit casing.
		for ep in endpoints:
			draw_line(center + drop, ep + drop, shadow_col, casing_w, true)
		draw_circle(center + drop, casing_w * 0.50, shadow_col)

		# Subtle outer soft halo ONLY when glow is active (kept very calm for 8x8 clarity).
		if glow:
			var halo_w := side * 0.38
			var halo_alpha := 0.13 + shimmer * 0.16
			for ep in endpoints:
				draw_line(center, ep, Color(main_col, halo_alpha), halo_w, true)
			draw_circle(center, halo_w * 0.50, Color(main_col, halo_alpha))

		# Sculpted dark metallic conduit sleeve + quiet brushed bezel rim.
		if dark:
			for ep in endpoints:
				draw_line(center, ep, Color(sleeve_rim, 0.55), rim_w, true)
			draw_circle(center, rim_w * 0.50, Color(sleeve_rim, 0.55))
		for ep in endpoints:
			draw_line(center, ep, sleeve_col, casing_w, true)
		draw_circle(center, casing_w * 0.52, sleeve_col)

		for ep in endpoints:
			draw_line(center, ep, main_col, chan_w, true)
		draw_circle(center, chan_w * 0.52, main_col)

		# Crisp steady inner core filament (dashed when in a cycle for non-color differentiation).
		if is_cycle:
			for ep in endpoints:
				draw_dashed_line(center, ep, core_col, core_w, side * 0.11)
		else:
			for ep in endpoints:
				draw_line(center, ep, core_col, core_w, true)
			draw_circle(center, core_w * 0.58, core_col)

		# One-shot gentle connection shimmer ONLY on newly energized tiles after a rotation.
		if shimmer > 0.001 and not is_cycle:
			var sh_col := Color(core_col, shimmer * 0.44)
			var sh_w := chan_w * (0.95 + shimmer * 0.25)
			for ep in endpoints:
				draw_line(center, ep, sh_col, sh_w, true)
			draw_circle(center, chan_w * 0.62, sh_col)
	else:
		# Clearly recessed, narrower, dimmer unpowered conduit sleeve (unambiguous in monochrome).
		var sleeve_w := side * 0.178
		var groove_w := side * 0.072
		for ep in endpoints:
			draw_line(center + drop * 0.6, ep + drop * 0.6, Color(shadow_col, shadow_col.a * 0.65), sleeve_w, true)
		for ep in endpoints:
			draw_line(center, ep, unlit_sleeve, sleeve_w, true)
		draw_circle(center, sleeve_w * 0.52, unlit_sleeve)
		for ep in endpoints:
			draw_line(center, ep, unlit_core, groove_w, true)
		draw_circle(center, groove_w * 0.52, unlit_core)

	# Degree-1 terminal node cap: sculpted metallic lamp lens when powered vs hollow socket when unlit.
	if deg == 1 and not is_source:
		if is_powered or is_cycle:
			draw_circle(center + drop, side * 0.225, shadow_col)
			draw_circle(center, side * 0.225, sleeve_col)
			draw_circle(center, side * 0.165, main_col)
			draw_circle(center, side * 0.080, core_col)
			if shimmer > 0.001 and not is_cycle:
				draw_circle(center, side * 0.20, Color(core_col, shimmer * 0.36))
		else:
			draw_circle(center, side * 0.175, unlit_sleeve)
			draw_circle(center, side * 0.100, tile_bg)
			draw_circle(center, side * 0.042, unlit_core)

	# Keep the same reactor casing; only the center identifies the source in Split Circuit.
	if is_source:
		var r := side * 0.305
		if glow:
			draw_circle(center, r * 1.24, Color(source_col, 0.18))
		var oct := PackedVector2Array()
		var oct_shadow := PackedVector2Array()
		for k in 8:
			var a := PI * 0.125 + k * PI * 0.25
			var pt := center + Vector2(cos(a), sin(a)) * r
			oct.append(pt)
			oct_shadow.append(pt + drop)
		draw_colored_polygon(oct_shadow, shadow_col)
		var hub_chamber := sleeve_col if dark else Color("fbfdff")
		draw_colored_polygon(oct, hub_chamber)
		var ring := oct.duplicate()
		ring.append(oct[0])
		if not dark:
			draw_polyline(ring, sleeve_col, maxf(3.4, side * 0.105), true)
		draw_polyline(ring, source_col, maxf(2.2, side * 0.072), true)
		if not source_label.is_empty():
			var font_size := maxi(5, roundi(side * 0.33))
			var baseline := (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5
			draw_string(_bold, center + Vector2(-side * 0.5, baseline), source_label,
					HORIZONTAL_ALIGNMENT_CENTER, side, font_size, core_col if dark else sleeve_col)
			return
		var d_r := side * (0.155 if dark else 0.168)
		var diamond := PackedVector2Array([
			center + Vector2(0, -d_r),
			center + Vector2(d_r, 0),
			center + Vector2(0, d_r),
			center + Vector2(-d_r, 0),
		])
		draw_colored_polygon(diamond, source_col)
		var inner_r := d_r * 0.48
		var inner_diamond := PackedVector2Array([
			center + Vector2(0, -inner_r),
			center + Vector2(inner_r, 0),
			center + Vector2(0, inner_r),
			center + Vector2(-inner_r, 0),
		])
		draw_colored_polygon(inner_diamond, core_col if dark else Color.WHITE)


func _draw_torus_portals(
	index: int,
	n: int,
	center: Vector2,
	side: float,
	mask: int,
	angle: float,
	is_powered: bool,
	is_cycle: bool,
	tile_bg: Color,
	powered_col: Color,
	core_col: Color,
	unpowered_col: Color,
	error_col: Color,
	sec_col: Color,
	lock_col: Color
) -> void:
	for d in PipesPuzzle.DIRS:
		if not PipesPuzzle.is_border_edge(index, d, n):
			continue
		var dir_v := _dir_vector(d)
		var perp_v := Vector2(-dir_v.y, dir_v.x)
		var edge_mid := center + dir_v * (side * 0.48)

		# Subtle twin notch marks on every outer Torus boundary slot so wrap-around
		# rules are unmistakable at a glance, even without an active conduit facing the rim.
		var passive_w := maxf(1.3, side * 0.036)
		var passive_col := Color(lock_col, 0.42)
		var has_arm := (mask & d) != 0 and absf(angle) < 0.25
		if not has_arm:
			var notch_off := side * 0.11
			var notch_len := side * 0.06
			for sign_v: float in [-1.0, 1.0]:
				var p0: Vector2 = edge_mid + perp_v * (sign_v * notch_off)
				draw_line(p0, p0 - dir_v * notch_len, passive_col, passive_w, true)
			continue

		var nb := PipesPuzzle.neighbor_index(index, d, n, true)
		var matched := nb >= 0 and (logic.masks[nb] & PipesPuzzle.opposite(d)) != 0
		var edge_in_cycle := is_cycle and nb >= 0 and logic.cycle_edges.has(PipesLogic.edge_key(index, nb))

		# High-contrast flanking portal jamb ticks sitting on tile_bg outside the conduit arm.
		var jamb_col := error_col if edge_in_cycle else (sec_col if matched else (powered_col if is_powered else lock_col))
		jamb_col = _ensure_contrast(jamb_col, tile_bg, 6.2)
		var jamb_offset := side * 0.225
		var jamb_len := side * (0.14 if matched else 0.095)
		var jamb_w := maxf(2.0, side * 0.058)
		for sign_v: float in [-1.0, 1.0]:
			var outer_pt: Vector2 = edge_mid + perp_v * (sign_v * jamb_offset)
			var inner_pt: Vector2 = outer_pt - dir_v * jamb_len
			draw_line(outer_pt, inner_pt, jamb_col, jamb_w, true)
			if matched:
				draw_line(outer_pt, outer_pt - perp_v * (sign_v * side * 0.055), jamb_col, jamb_w, true)

		# Outward portal chevron(s) right over the conduit edge with a contrasting backing stroke
		# so both linked (double chevron >>) and open (single chevron >) portals stay razor-sharp
		# across all 5 palettes and in Rec. 709 monochrome.
		var chev_col := core_col if (is_powered or edge_in_cycle) else jamb_col
		var chev_half := side * 0.135
		var chev_depth := side * 0.098
		var chev_w := maxf(2.0, side * 0.056)
		var back_w := chev_w + maxf(2.2, side * 0.06)
		var offsets: PackedFloat32Array = PackedFloat32Array([0.035, 0.155]) if matched else PackedFloat32Array([0.055])
		for off: float in offsets:
			var tip := edge_mid - dir_v * (side * off)
			var left_wing := tip - dir_v * chev_depth + perp_v * chev_half
			var right_wing := tip - dir_v * chev_depth - perp_v * chev_half
			var pts := PackedVector2Array([left_wing, tip, right_wing])
			draw_polyline(pts, tile_bg, back_w, true)
			draw_polyline(pts, chev_col, chev_w, true)


func _draw_lock_clamps(inner: Rect2, side: float, color: Color, backing: Color) -> void:
	var r := inner.grow(-side * 0.045)
	var leg := side * 0.155
	var w := maxf(1.8, side * 0.050)
	var back_w := w + maxf(1.6, side * 0.038)
	var tl := r.position
	var tr := Vector2(r.end.x, r.position.y)
	var bl := Vector2(r.position.x, r.end.y)
	var br := r.end
	var corners: Array[PackedVector2Array] = [
		PackedVector2Array([tl + Vector2(0, leg), tl, tl + Vector2(leg, 0)]),
		PackedVector2Array([tr + Vector2(-leg, 0), tr, tr + Vector2(0, leg)]),
		PackedVector2Array([bl + Vector2(0, -leg), bl, bl + Vector2(leg, 0)]),
		PackedVector2Array([br + Vector2(-leg, 0), br, br + Vector2(0, -leg)]),
	]
	for pts in corners:
		draw_polyline(pts, Color(backing, 0.72), back_w, true)
		draw_polyline(pts, color, w, true)
	# Crisp metallic lock pin in top-left clasp reinforces locked state in monochrome.
	var pin := tl + Vector2(side * 0.072, side * 0.072)
	draw_circle(pin, maxf(2.2, side * 0.050), Color(backing, 0.85))
	draw_circle(pin, maxf(1.5, side * 0.034), color)


static func _dir_vector(dir: int) -> Vector2:
	match dir:
		PipesPuzzle.NORTH: return Vector2.UP
		PipesPuzzle.EAST: return Vector2.RIGHT
		PipesPuzzle.SOUTH: return Vector2.DOWN
		PipesPuzzle.WEST: return Vector2.LEFT
	return Vector2.ZERO
