class_name PipesBoard
extends GlassBoard

signal tile_tapped(index: int, lock_action: bool)

const WIN_ACCENT := Color("4df0ff")

var logic: PipesLogic
var _bold := MenuStyle.bold()
var _visual_angles := PackedFloat32Array()
var _tweens: Dictionary = {}
var _hint_index := -1
var _highlight := -1
var _pulse := 0.0
var _pulse_tween: Tween


func setup(model: PipesLogic) -> void:
	_clear_animations()
	logic = model
	_hint_index = -1
	_highlight = -1
	if logic != null:
		_visual_angles.resize(logic.puzzle.cell_count())
		_visual_angles.fill(0.0)
		_setup_tiles(logic.puzzle.size, logic.puzzle.size, Color("0c1e34"))
	else:
		_visual_angles.clear()
		_tray.hide()
	queue_redraw()


func _clear_animations() -> void:
	for tw: Tween in _tweens.values():
		if tw != null:
			tw.kill()
	_tweens.clear()
	if _pulse_tween != null:
		_pulse_tween.kill()
		_pulse_tween = null
	_pulse = 0.0


func set_hint_highlight(index: int) -> void:
	_hint_index = index
	queue_redraw()


func clear_hint_highlight() -> void:
	if _hint_index >= 0:
		_hint_index = -1
		queue_redraw()


func animate_tile(index: int, steps: int = 0, animate := true) -> void:
	if logic == null or index < 0 or index >= _visual_angles.size():
		queue_redraw()
		return
	if _pulse_tween != null:
		_pulse_tween.kill()
		_pulse_tween = null
	_highlight = index
	_pulse = 0.0
	if not animate or not is_inside_tree():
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
	, 1.0, 0.0, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	queue_redraw()


func cell_rect(index: int) -> Rect2:
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	return Rect2(grid.position + Vector2(index % n, index / n) * side, Vector2.ONE * side)


func _gui_input(event: InputEvent) -> void:
	if logic == null or logic.is_completed or event.device == InputEvent.DEVICE_ID_EMULATION:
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
	tile_tapped.emit(y * n + x, lock_action)
	accept_event()


func _is_dark_surface() -> bool:
	if AppTheme.palette.is_custom():
		return AppTheme.is_dark
	return AppTheme.is_dark or AppTheme.is_neon


func _tile_fill() -> Color:
	if AppTheme.palette.is_custom():
		var bg := AppTheme.get_color("background").clamp()
		var cell_bg := AppTheme.get_color("cell_background").clamp()
		if AppTheme.is_dark:
			return bg.lerp(cell_bg, 0.3).darkened(0.25)
		return bg.lerp(Color.WHITE, 0.55)
	return Color("0a1426") if _is_dark_surface() else Color("eef4fb")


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


func _draw() -> void:
	if logic == null:
		return
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	if side < 1.0:
		return

	var dark := _is_dark_surface()
	var glow := AppTheme.uses_glow()
	var tile_bg := _tile_fill()
	var seam := Color(1, 1, 1, 0.14) if dark else Color(0.08, 0.16, 0.28, 0.20)
	var pad := maxf(1.2, side * 0.038)

	var lock_col := _ensure_contrast(
		Color("c8dbf5") if dark else Color("2b3e58"),
		tile_bg,
		5.5
	)
	var locked_bg_ref := tile_bg.lerp(lock_col, 0.11 if dark else 0.08)
	var powered_col := _ensure_contrast(
		AppTheme.custom_color("text_primary", Color("4df0ff") if dark else Color("005ea8")),
		locked_bg_ref,
		5.5
	)
	var core_col := Color("f4ffff") if dark else Color("e8f6ff")
	if not dark and ThemePalette.contrast_ratio(core_col, powered_col) < 3.2:
		core_col = Color.WHITE
	var unpowered_col := _ensure_contrast(
		Color("8da6c8") if dark else Color("4a5d75"),
		locked_bg_ref,
		5.2
	)
	var error_col := _ensure_contrast(
		AppTheme.custom_color("text_error", Color("ff5c72") if dark else Color("c4162d")),
		locked_bg_ref,
		5.5
	)
	var sec_col := _ensure_contrast(
		AppTheme.custom_color("text_secondary", Color("ffe066") if dark else Color("9e4f00")),
		locked_bg_ref,
		5.5
	)
	var is_torus := logic.puzzle.is_torus()

	for i in logic.masks.size():
		var pos := grid.position + Vector2(i % n, i / n) * side
		var rect := Rect2(pos, Vector2.ONE * side)
		var inner := rect.grow(-pad)
		var center := rect.get_center()
		var is_locked := logic.locked[i] != 0
		var is_powered := logic.powered[i] != 0
		var is_cycle := logic.in_cycle[i] != 0
		var is_source := i == logic.puzzle.source_index

		# Tile base
		var bg := tile_bg
		if is_locked:
			bg = tile_bg.lerp(lock_col, 0.11 if dark else 0.08)
		elif is_cycle:
			bg = tile_bg.lerp(error_col, 0.14 if dark else 0.10)
		draw_rect(inner, bg, true)
		draw_rect(inner, seam, false, maxf(1.0, side * 0.025))

		# Conduit geometry (rotated smoothly around center).
		var angle := _visual_angles[i] if i < _visual_angles.size() else 0.0
		var mask := logic.masks[i]
		_draw_conduit(center, side, mask, angle, is_powered, is_cycle, is_source, glow, bg, powered_col, core_col, unpowered_col, error_col, sec_col)

		# Torus wrap-around portal ticks & chevrons along outer boundary conduits.
		if is_torus:
			_draw_torus_portals(i, n, center, side, mask, angle, is_powered, is_cycle, bg, powered_col, core_col, unpowered_col, error_col, sec_col, lock_col)

		# Locked tile corner clamps (non-color cue visible in monochrome).
		if is_locked:
			_draw_lock_clamps(inner, side, lock_col)

		# Cycle conflict warning frame + "!" marker (non-color cue).
		if is_cycle:
			draw_rect(inner.grow(-1.0), error_col, false, maxf(2.0, side * 0.06))
			var badge_sz := maxi(9, roundi(side * 0.25))
			draw_string(_bold, rect.position + Vector2(side * 0.72, side * 0.88), "!",
					HORIZONTAL_ALIGNMENT_LEFT, -1, badge_sz, error_col)

		# Hint double frame.
		if i == _hint_index:
			draw_rect(inner.grow(-1.0), sec_col, false, maxf(2.2, side * 0.07))
			draw_rect(inner.grow(-side * 0.11), Color(sec_col, 0.7), false, maxf(1.2, side * 0.035))

		# Recent interaction pulse.
		if i == _highlight and _pulse > 0.0:
			var pcol := Color.WHITE if dark else Color("0d1c33")
			draw_rect(inner.grow(-2.0), Color(pcol, _pulse * 0.75), false, maxf(1.8, side * 0.055))


func _draw_conduit(
	center: Vector2,
	side: float,
	mask: int,
	angle: float,
	is_powered: bool,
	is_cycle: bool,
	is_source: bool,
	glow: bool,
	tile_bg: Color,
	powered_col: Color,
	core_col: Color,
	unpowered_col: Color,
	error_col: Color,
	source_col: Color
) -> void:
	var arm_len := side * 0.50
	var endpoints: Array[Vector2] = []
	for d in PipesPuzzle.DIRS:
		if (mask & d) == 0:
			continue
		var dir_vec := _dir_vector(d).rotated(angle)
		endpoints.append(center + dir_vec * arm_len)

	var deg := endpoints.size()
	var main_col := error_col if is_cycle else (powered_col if is_powered else unpowered_col)

	if is_powered or is_cycle:
		# Thick double-core energized conduit (>2x thickness of unpowered + bright inner core for monochrome clarity).
		var outer_w := side * 0.27
		var core_w := side * 0.095
		if glow:
			var halo_w := side * 0.37
			for ep in endpoints:
				draw_line(center, ep, Color(main_col, 0.22), halo_w, true)
			draw_circle(center, halo_w * 0.52, Color(main_col, 0.22))
		for ep in endpoints:
			draw_line(center, ep, main_col, outer_w, true)
		draw_circle(center, outer_w * 0.50, main_col)
		# Crisp inner core line (dashed when in a cycle for non-color error differentiation).
		if is_cycle:
			for ep in endpoints:
				draw_dashed_line(center, ep, core_col, core_w, side * 0.11)
		else:
			for ep in endpoints:
				draw_line(center, ep, core_col, core_w, true)
			draw_circle(center, core_w * 0.55, core_col)
	else:
		# Thin single-stroke unpowered conduit (immediately distinguishable from double-core powered pipes in monochrome).
		var thin_w := side * 0.125
		for ep in endpoints:
			draw_line(center, ep, unpowered_col, thin_w, true)
		draw_circle(center, thin_w * 0.55, unpowered_col)

	# Degree-1 terminal node cap: solid glowing disc when powered vs hollow ring when unpowered.
	if deg == 1 and not is_source:
		if is_powered or is_cycle:
			draw_circle(center, side * 0.21, main_col)
			draw_circle(center, side * 0.09, core_col)
		else:
			draw_circle(center, side * 0.18, unpowered_col)
			draw_circle(center, side * 0.105, tile_bg)

	# Central power source reactor core (distinctive octagon + diamond).
	if is_source:
		var r := side * 0.30
		if glow:
			draw_circle(center, r * 1.25, Color(source_col, 0.26))
		var oct := PackedVector2Array()
		for k in 8:
			var a := PI * 0.125 + k * PI * 0.25
			oct.append(center + Vector2(cos(a), sin(a)) * r)
		draw_colored_polygon(oct, tile_bg)
		var ring := oct.duplicate()
		ring.append(oct[0])
		draw_polyline(ring, source_col, maxf(2.4, side * 0.085), true)
		var d_r := side * 0.16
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
		draw_colored_polygon(inner_diamond, core_col)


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
			# Small inward lip turns each jamb into a crisp portal gate bracket.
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


func _draw_lock_clamps(inner: Rect2, side: float, color: Color) -> void:
	var r := inner.grow(-side * 0.05)
	var leg := side * 0.15
	var w := maxf(1.8, side * 0.052)
	var tl := r.position
	var tr := Vector2(r.end.x, r.position.y)
	var bl := Vector2(r.position.x, r.end.y)
	var br := r.end
	draw_polyline(PackedVector2Array([tl + Vector2(0, leg), tl, tl + Vector2(leg, 0)]), color, w, true)
	draw_polyline(PackedVector2Array([tr + Vector2(-leg, 0), tr, tr + Vector2(0, leg)]), color, w, true)
	draw_polyline(PackedVector2Array([bl + Vector2(0, -leg), bl, bl + Vector2(leg, 0)]), color, w, true)
	draw_polyline(PackedVector2Array([br + Vector2(-leg, 0), br, br + Vector2(0, -leg)]), color, w, true)
	# Small solid rivet dot in top-left corner reinforces lock state clearly.
	draw_circle(tl + Vector2(side * 0.07, side * 0.07), maxf(1.8, side * 0.042), color)


static func _dir_vector(dir: int) -> Vector2:
	match dir:
		PipesPuzzle.NORTH: return Vector2.UP
		PipesPuzzle.EAST: return Vector2.RIGHT
		PipesPuzzle.SOUTH: return Vector2.DOWN
		PipesPuzzle.WEST: return Vector2.LEFT
	return Vector2.ZERO
