class_name ChargeGridBoard
extends GlassBoard

signal move_requested(source: int, target: int)
signal move_rejected
signal selection_changed

const PCB_SHADER := preload("res://scripts/charge_grid/charge_grid_pcb.gdshader")
const MAX_CELLS := 32
const FILL_DURATION := 0.30

const MINT := Color("78f4d6")
const GOLD := Color("ffda83")
const INK := Color("10203a")
const ICE := Color("f4fbff")

var logic: ChargeGridLogic
var selected := -1
var target := -1
var showing_hint := false
var notice := ""
var _pressed := -1
var _last_cell := -1
var _dragged := false
var _bold := MenuStyle.bold()
var _arrival := -1
var _departure := -1
var _transfer := 1.0
var _pulse := 0.0
var _tween: Tween
var _visual_fills: Dictionary = {}
var _fill_tween: Tween
var _cell_states := PackedInt32Array()


func _init() -> void:
	super(PCB_SHADER)
	_cell_states.resize(MAX_CELLS)
	set_process(false)


func _ready() -> void:
	super._ready()
	hidden.connect(_stop_motion)
	if not PlatformSettings.settings_changed.is_connected(_sync_settings):
		PlatformSettings.settings_changed.connect(_sync_settings)
	_sync_settings()


static func battery_color(first: bool) -> Color:
	return AppTheme.custom_color("text_primary", MINT) if first else AppTheme.custom_color("text_secondary", GOLD)


func _apply_glass_theme() -> void:
	super._apply_glass_theme()
	var dark := AppTheme.is_dark
	var frame: StyleBoxFlat
	if AppTheme.palette.is_custom():
		var bg := AppTheme.get_color("background").clamp()
		var rim := AppTheme.get_color("grid_line_thick").clamp() if dark else AppTheme.get_color("text_primary").clamp().lerp(bg, 0.45)
		frame = MenuStyle.panel(bg, 14, rim)
		frame.shadow_color = Color(rim, 0.18) if AppTheme.uses_glow() else Color("09101a38")
		frame.shadow_size = 12 if dark else 9
		frame.shadow_offset = Vector2.ZERO if AppTheme.uses_glow() else Vector2(0, 4)
	elif AppTheme.is_neon:
		var rim := AppTheme.get_color("grid_line_thick")
		frame = MenuStyle.panel(Color("081122"), 14, rim)
		frame.shadow_color = Color(rim.clamp(), 0.18)
		frame.shadow_size = 12
		frame.shadow_offset = Vector2.ZERO
	elif dark:
		frame = MenuStyle.panel(Color("0c1727"), 14, Color("6c563f"))
		frame.shadow_color = Color("040a1480")
		frame.shadow_size = 12
		frame.shadow_offset = Vector2(0, 5)
	else:
		frame = MenuStyle.panel(Color("d6dfe9"), 14, Color("8a7158"))
		frame.shadow_color = Color("1020322c")
		frame.shadow_size = 9
		frame.shadow_offset = Vector2(0, 4)
	frame.set_expand_margin_all(5)
	_tray.add_theme_stylebox_override("panel", frame)
	_sync_shader_uniforms()


func _sync_settings() -> void:
	if PlatformSettings.reduce_motion:
		_stop_motion()
	_sync_shader_uniforms()
	queue_redraw()


func _stop_motion() -> void:
	_clear_tweens()
	_snap_fills()
	queue_redraw()


func _sync_shader_uniforms() -> void:
	_surface.set_shader_parameter("dark_mode", AppTheme.is_dark)
	_surface.set_shader_parameter("uses_glow", AppTheme.uses_glow())
	if AppTheme.palette.is_custom():
		_surface.set_shader_parameter("paper", AppTheme.get_color("cell_background").clamp())
		_surface.set_shader_parameter("primary", AppTheme.get_color("text_primary").clamp())
		_surface.set_shader_parameter("secondary", AppTheme.get_color("text_secondary").clamp())


func _sync_pcb_state() -> void:
	_cell_states.fill(0)
	if logic != null:
		var count := mini(logic.values.size(), MAX_CELLS)
		for i in count:
			if logic.initial[i] < 0:
				_cell_states[i] = 3
			elif logic.values[i] > 0:
				_cell_states[i] = 2
			elif logic.initial[i] != 0:
				_cell_states[i] = 1
			else:
				_cell_states[i] = 0
	_surface.set_shader_parameter("cell_states", _cell_states)


func _clear_tweens() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null
	_pulse = 0.0
	_transfer = 1.0
	if _fill_tween != null:
		_fill_tween.kill()
		_fill_tween = null


func _battery_fill_ratio(cell: int) -> float:
	if logic == null or cell < 0 or cell >= logic.initial.size() or logic.initial[cell] >= 0:
		return 0.0
	var goal := -logic.initial[cell]
	var delivered := clampi(goal + logic.values[cell], 0, goal)
	return clampf(float(delivered) / float(maxi(1, goal)), 0.0, 1.0)


func _snap_fills() -> void:
	_visual_fills.clear()
	if logic == null or logic.values.is_empty():
		return
	var last := logic.values.size() - 1
	_visual_fills[0] = _battery_fill_ratio(0)
	_visual_fills[last] = _battery_fill_ratio(last)


func setup(model: ChargeGridLogic) -> void:
	_clear_tweens()
	logic = model
	if logic != null:
		_setup_tiles(logic.width, logic.height, Color("14243e"))
		_snap_fills()
	else:
		_visual_fills.clear()
		_tray.hide()
	_sync_shader_uniforms()
	_sync_pcb_state()
	refresh()


func refresh(arrived := -1, source := -1) -> void:
	clear_selection()
	_clear_tweens()
	_sync_pcb_state()
	_arrival = arrived
	_departure = source
	if logic == null:
		accessibility_description = ""
		queue_redraw()
		return

	accessibility_description = "Battery A: %s. Battery B: %s." % [
			_battery_description(0), _battery_description(logic.values.size() - 1)]
	var allow_motion := not PlatformSettings.reduce_motion \
			and mouse_filter != MOUSE_FILTER_IGNORE and is_visible_in_tree()

	if arrived >= 0 and allow_motion:
		_transfer = 0.0 if source >= 0 else 1.0
		_tween = create_tween()
		_tween.tween_method(func(t: float) -> void:
			_transfer = minf(1.0, t * 2.0) if source >= 0 else 1.0
			_pulse = sin(PI * t) if source >= 0 else (1.0 - t) * (1.0 - t)
			queue_redraw()
		, 0.0, 1.0, 0.23)
		_tween.tween_callback(func() -> void:
			_tween = null
		)

	var last := logic.values.size() - 1
	var target_a := _battery_fill_ratio(0)
	var target_b := _battery_fill_ratio(last)
	var start_a := float(_visual_fills.get(0, target_a))
	var start_b := float(_visual_fills.get(last, target_b))
	if allow_motion and (absf(target_a - start_a) > 0.001 or absf(target_b - start_b) > 0.001):
		_fill_tween = create_tween()
		_fill_tween.tween_method(func(t: float) -> void:
			_visual_fills[0] = lerpf(start_a, target_a, t)
			_visual_fills[last] = lerpf(start_b, target_b, t)
			queue_redraw()
		, 0.0, 1.0, FILL_DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_fill_tween.tween_callback(func() -> void:
			_visual_fills[0] = target_a
			_visual_fills[last] = target_b
			_fill_tween = null
			queue_redraw()
		)
	else:
		_visual_fills[0] = target_a
		_visual_fills[last] = target_b
	queue_redraw()


func clear_selection() -> void:
	_stop_tracking()
	_select(-1)


func show_hint() -> void:
	if logic.route.is_empty():
		return
	_stop_tracking()
	var step := logic.route[0]
	_select(step.x, step.y, true)


func _select(source: int, destination := -1, hint := false, message := "") -> void:
	selected = source
	target = destination
	showing_hint = hint
	notice = message
	queue_redraw()
	selection_changed.emit()


func cell_rect(cell: int) -> Rect2:
	var grid := grid_rect()
	var side := grid.size.x / logic.width
	return Rect2(grid.position + Vector2(cell % logic.width, cell / logic.width) * side, Vector2.ONE * side)


func _cell_at(pos: Vector2) -> int:
	var grid := grid_rect()
	if not grid.has_point(pos):
		return -1
	var local := (pos - grid.position) * logic.width / grid.size.x
	return int(local.y) * logic.width + int(local.x)


func _notification(what: int) -> void:
	if _lost_input_focus(what) and _pressed >= 0:
		clear_selection()
	elif what == NOTIFICATION_EXIT_TREE:
		_stop_tracking()
		_stop_motion()


func _stop_tracking() -> void:
	if _pressed >= 0:
		_pressed = -1
		DragEffect.unsuppress()


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or logic.dead_end or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event.index != 0:
			return
	elif event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	elif not event is InputEventMouseMotion:
		return
	var cell := _cell_at(event.position)
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if event.canceled:
			clear_selection()
		elif event.pressed and _pressed < 0 and cell >= 0:
			_pressed = cell
			_last_cell = cell
			_dragged = false
			DragEffect.suppress()
		elif not event.pressed and _pressed >= 0:
			_finish(cell)
	elif _pressed >= 0 and cell != _last_cell:
		_last_cell = cell
		_dragged = true
		if logic.values[_pressed] > 0:
			_preview(_pressed, cell)
	else:
		return
	accept_event()


func _finish(cell: int) -> void:
	var source := _pressed
	_stop_tracking()
	if cell < 0 or (_dragged and cell == source):
		clear_selection()
	elif cell != source:
		if logic.values[source] > 0:
			_send(source, cell)
		else:
			clear_selection()
	elif showing_hint or selected == -1:
		_start_at(cell)
	elif selected == cell:
		clear_selection()
	elif logic.beside(selected, cell) or logic.values[cell] <= 0:
		_send(selected, cell)
	else:
		_start_at(cell)


func _start_at(cell: int) -> void:
	if logic.values[cell] > 0:
		_select(cell)
	elif logic.initial[cell] < 0:
		_select(-1, -1, false, "Battery %s needs %d more. Start on a number." % [
				"A" if cell == 0 else "B", -logic.values[cell]])
		move_rejected.emit()
	else:
		_select(-1, -1, false, "Start on a number. Dark squares cannot carry charge.")
		move_rejected.emit()


func _send(source: int, destination: int) -> void:
	if logic.can_move(source, destination):
		move_requested.emit(source, destination)
	else:
		_preview(source, destination)
		move_rejected.emit()


func _preview(source: int, destination: int) -> void:
	if logic.can_move(source, destination):
		_select(source, destination)
	elif logic.beside(source, destination) and logic.initial[destination] < 0:
		_select(source, -1, false, "Battery %s can only take %d more." % [
				"A" if destination == 0 else "B", -logic.values[destination]])
	else:
		_select(source, -1, false, "Follow one wire to a neighbor. You cannot jump a gap.")


func move_text() -> String:
	var direction := "right" if target > selected else "left"
	if absi(target - selected) == logic.width:
		direction = "down" if target > selected else "up"
	var amount := logic.values[selected]
	var other := logic.values[target]
	if other > 0:
		return "Move %d %s onto %d to make %d." % [amount, direction, other, amount + other]
	return "Send %d %s into battery %s. %d left to fill." % [
			amount, direction, "A" if target == 0 else "B", -other - amount]


func _ensure_contrast(color: Color, surface: Color, min_ratio := 5.0) -> Color:
	var tint := 0.7 if AppTheme.uses_glow() else 1.0
	var c := color.clamp()
	var s := surface.clamp()
	var s_eff := Color(s.r * tint, s.g * tint, s.b * tint)
	if ThemePalette.contrast_ratio(Color(c.r * tint, c.g * tint, c.b * tint), s_eff) >= min_ratio:
		return c
	var target_col := Color.WHITE if ThemePalette.is_dark_color(s) else Color.BLACK
	for step in range(1, 13):
		var blended := c.lerp(target_col, float(step) / 12.0)
		var b_eff := Color(blended.r * tint, blended.g * tint, blended.b * tint)
		if ThemePalette.contrast_ratio(b_eff, s_eff) >= min_ratio:
			return blended
	return target_col


func _palette() -> Dictionary:
	var dark := AppTheme.is_dark
	var glow := AppTheme.uses_glow()
	var custom := AppTheme.palette.is_custom()

	var chip_face: Color
	var chip_rim: Color
	var chip_ink: Color
	var spent_fill: Color
	var spent_rim: Color
	var hole_dot: Color
	var trace_trench: Color
	var trace_copper: Color
	var trace_sheen: Color
	var spent_trace: Color
	var cap_metal: Color
	var cap_edge: Color
	var chamber_bg: Color
	var pill_bg: Color

	if custom:
		var paper := AppTheme.get_color("cell_background").clamp()
		var prim := AppTheme.get_color("text_primary").clamp()
		var sec := AppTheme.get_color("text_secondary").clamp()
		if dark:
			chip_face = paper.lerp(Color("1f3554"), 0.45).lightened(0.08)
			chip_rim = prim.lerp(Color("8db0cc"), 0.48)
			chip_ink = _ensure_contrast(ICE, chip_face, 6.0)
			spent_fill = paper.darkened(0.55)
			spent_rim = paper.lightened(0.10)
			hole_dot = paper.lightened(0.18)
			trace_trench = paper.darkened(0.68)
			trace_copper = sec.lerp(Color("c98d56"), 0.45)
			trace_sheen = trace_copper.lightened(0.32)
			spent_trace = paper.darkened(0.42)
			cap_metal = Color("52657b")
			cap_edge = Color("9ab1c7")
			chamber_bg = Color("0a1424")
			pill_bg = Color(0.05, 0.09, 0.17, 0.90)
		else:
			chip_face = paper.lerp(Color.WHITE, 0.72)
			chip_rim = prim.lerp(Color("455e78"), 0.55)
			chip_ink = _ensure_contrast(Color("0e1e36"), chip_face, 6.5)
			spent_fill = Color("4b5b6e").lerp(paper, 0.12)
			spent_rim = Color("2d3c4e")
			hole_dot = paper.darkened(0.32)
			trace_trench = paper.darkened(0.32)
			trace_copper = Color("a66b38").lerp(sec, 0.25)
			trace_sheen = trace_copper.lightened(0.34)
			spent_trace = Color("6b7a8c")
			cap_metal = Color("54687d")
			cap_edge = Color("2e4054")
			chamber_bg = Color("152438")
			pill_bg = Color(0.07, 0.13, 0.22, 0.92)
	elif dark:
		chip_face = Color("1c3452") if AppTheme.is_neon else Color("233d5d")
		chip_rim = Color("7fa8ca") if AppTheme.is_neon else Color("8cb2d1")
		chip_ink = ICE
		spent_fill = Color("0a1627")
		spent_rim = Color("2c4561")
		hole_dot = Color("3a5470")
		trace_trench = Color("07101f")
		trace_copper = Color("c98b53")
		trace_sheen = Color("f2c899")
		spent_trace = Color("1a2a3e")
		cap_metal = Color("576d85")
		cap_edge = Color("a6bfd6")
		chamber_bg = Color("0a1526")
		pill_bg = Color(0.05, 0.10, 0.18, 0.90)
	else:
		chip_face = Color("fbfdff")
		chip_rim = Color("496480")
		chip_ink = Color("0d1e38")
		spent_fill = Color("4d5f73")
		spent_rim = Color("2f3f52")
		hole_dot = Color("7d90a4")
		trace_trench = Color("6b7c8f")
		trace_copper = Color("ad6d36")
		trace_sheen = Color("e5b482")
		spent_trace = Color("6c7c8e")
		cap_metal = Color("5c7188")
		cap_edge = Color("2e4156")
		chamber_bg = Color("15253a")
		pill_bg = Color(0.07, 0.13, 0.23, 0.92)

	var accent := AppTheme.get_color("timer_text").clamp() if AppTheme.is_neon else (MINT if dark else Color("005ca6"))
	if custom:
		accent = AppTheme.get_color("text_primary").clamp()
	var selected_face := chip_face.lerp(accent, 0.24 if dark else 0.18)
	var selected_ink := _ensure_contrast(ICE if dark else Color("0c1c34"), selected_face, 6.0)
	var ring_target := ICE if dark else Color("102642")

	var tone_a := battery_color(true).clamp()
	var tone_b := battery_color(false).clamp()
	if not custom and not dark:
		tone_a = Color("108e77")
		tone_b = Color("c57c16")
	var ink_a := _ensure_contrast(tone_a.lightened(0.35), pill_bg, 6.0)
	var ink_b := _ensure_contrast(tone_b.lightened(0.35), pill_bg, 6.0)

	return {
		"dark": dark,
		"glow": glow,
		"chip_face": chip_face,
		"chip_rim": chip_rim,
		"chip_ink": chip_ink,
		"selected_face": selected_face,
		"selected_ink": selected_ink,
		"accent": accent,
		"ring_target": ring_target,
		"spent_fill": spent_fill,
		"spent_rim": spent_rim,
		"hole_dot": hole_dot,
		"trace_trench": trace_trench,
		"trace_copper": trace_copper,
		"trace_sheen": trace_sheen,
		"spent_trace": spent_trace,
		"cap_metal": cap_metal,
		"cap_edge": cap_edge,
		"chamber_bg": chamber_bg,
		"pill_bg": pill_bg,
		"tone_a": tone_a,
		"tone_b": tone_b,
		"ink_a": ink_a,
		"ink_b": ink_b,
	}


func _draw() -> void:
	if not logic or grid_rect().size.x < 5:
		return
	var side := cell_rect(0).size.x
	var pal := _palette()

	# 1. Etched PCB trace wires: cleanly darkened spent traces first, live copper traces on top.
	for cell in logic.values.size():
		if logic.initial[cell] == 0:
			continue
		for other: int in [cell + 1, cell + logic.width]:
			if not logic.beside(cell, other) or logic.initial[other] == 0:
				continue
			var live := logic.values[cell] != 0 and logic.values[other] != 0
			var start := cell_rect(cell).get_center()
			var end := cell_rect(other).get_center()
			if not live:
				draw_line(start, end, pal["spent_trace"], maxf(2.0, side * 0.056), true)
			else:
				var is_preview := (cell == selected and other == target) or (other == selected and cell == target)
				_draw_copper_trace(start, end, side, is_preview, pal)

	# 2. Seated ceramic chips, spent sockets, and beveled glass-tube battery terminals.
	for cell in logic.values.size():
		var inset := 0.105 - (_pulse * 0.055 if cell == _arrival else 0.0)
		var rect := cell_rect(cell).grow(-side * inset)
		if logic.initial[cell] < 0:
			_draw_battery_terminal(cell, rect.grow(side * 0.04), side, pal)
			var t := _finish_motion.progress()
			if t < 1.0:
				var contact := rect.grow(-side * 0.04)
				var beam := contact.end.y - contact.size.y * t
				for x in [contact.position.x, contact.end.x]:
					draw_circle(Vector2(x, beam), side * 0.063, Color(ICE, sin(PI * t)), true, -1, true)
		else:
			_draw_chip_node(cell, rect, pal)

	if _transfer < 1.0:
		var start := cell_rect(_departure).get_center()
		var end := cell_rect(_arrival).get_center()
		# Stop at the contact, leaving the updated digit legible throughout.
		var head := start.lerp(end, _transfer * 0.64)
		var tail := start.lerp(end, maxf(0.0, _transfer * 0.64 - 0.32))
		var color: Color = pal["accent"]
		draw_line(tail, head, Color(color, 0.55), side * 0.12, true)
		draw_line(tail, head, ICE, side * 0.045, true)
		draw_circle(head, side * 0.10, color, true, -1, true)
		draw_circle(head, side * 0.055, ICE, true, -1, true)

	# 3. Active move preview arrow.
	if target >= 0:
		_draw_arrow(cell_rect(selected).get_center(), cell_rect(target).get_center(), side, pal)


func _draw_copper_trace(start: Vector2, end: Vector2, side: float, highlighted: bool, pal: Dictionary) -> void:
	var dir := (end - start).normalized()
	var perp := Vector2(-dir.y, dir.x)
	var trench_w := maxf(4.0, side * 0.118)
	var wire_w := maxf(2.5, side * 0.062)
	var sheen_w := maxf(1.0, side * 0.020)
	var wire_col: Color = pal["accent"] if highlighted else pal["trace_copper"]
	var sheen_col: Color = ICE if highlighted else pal["trace_sheen"]

	draw_line(start, end, pal["trace_trench"], trench_w, true)
	draw_line(start, end, wire_col, wire_w, true)
	var sheen_off := perp * (wire_w * -0.22)
	draw_line(start + sheen_off, end + sheen_off, Color(sheen_col, 0.72), sheen_w, true)

	# Tiny soldered copper vias flanking the midpoint along the wire.
	var mid := (start + end) * 0.5
	var via_r := maxf(1.6, side * 0.032)
	draw_circle(mid, via_r + 1.0, pal["trace_trench"], true, -1, true)
	draw_circle(mid, via_r, wire_col, true, -1, true)


func _draw_chip_node(cell: int, rect: Rect2, pal: Dictionary) -> void:
	var side := rect.size.x
	var center := rect.get_center()
	var radius := maxi(4, roundi(side * 0.20))
	var value := logic.values[cell]

	if value == 0:
		if logic.initial[cell] != 0:
			# Spent dark square: recessed unpowered socket plate (unmistakably drained).
			var spent_box := MenuStyle.panel(pal["spent_fill"], radius, pal["spent_rim"])
			spent_box.set_border_width_all(maxi(1, roundi(side * 0.025)))
			draw_style_box(spent_box, rect)
			draw_circle(center, side * 0.085, Color(pal["spent_rim"], 0.45), true, -1, true)
			draw_circle(center, side * 0.042, pal["spent_fill"], true, -1, true)
		else:
			# Permanent hole: subtle flush solder-mask via.
			draw_circle(center, side * 0.052, pal["hole_dot"], true, -1, true)
		return

	var is_sel := cell == selected
	var fill: Color = pal["selected_face"] if is_sel else pal["chip_face"]
	var rim: Color = pal["accent"] if is_sel else pal["chip_rim"]
	var ink: Color = pal["selected_ink"] if is_sel else pal["chip_ink"]
	var dark: bool = pal["dark"]

	# Subtle metallic IC contact leads flanking the ceramic chip edges.
	var lead_w := maxf(2.0, side * 0.048)
	var lead_len := maxf(2.5, side * 0.075)
	var lead_col: Color = pal["trace_copper"]
	for oy: float in [0.32, 0.68]:
		var y_pos := rect.position.y + side * oy
		draw_line(Vector2(rect.position.x - lead_len * 0.65, y_pos), Vector2(rect.position.x + 1.0, y_pos), lead_col, lead_w, true)
		draw_line(Vector2(rect.end.x - 1.0, y_pos), Vector2(rect.end.x + lead_len * 0.65, y_pos), lead_col, lead_w, true)

	# Beveled metallic/ceramic chip body seated in the recessed socket.
	var box := MenuStyle.panel(fill, radius, rim)
	box.set_border_width_all(maxi(2, roundi(side * 0.042)))
	box.shadow_color = Color("040a1dc0") if dark else Color("1022383a")
	box.shadow_offset = Vector2.DOWN * side * 0.048
	box.shadow_size = maxi(2, roundi(side * 0.052))
	draw_style_box(box, rect)

	# Crisp top ceramic chamfer highlight + subtle bottom bevel shade.
	draw_line(
		rect.position + Vector2(0.20, 0.07) * side,
		rect.position + Vector2(0.80, 0.07) * side,
		Color(Color.WHITE, 0.28 if dark else 0.72),
		maxf(1.2, side * 0.028),
		true
	)
	draw_line(
		rect.position + Vector2(0.22, 0.93) * side,
		rect.position + Vector2(0.78, 0.93) * side,
		Color(Color.BLACK, 0.24 if dark else 0.12),
		maxf(1.0, side * 0.024),
		true
	)

	# Subtle metallic pin-1 orientation dot in top-right ceramic corner.
	draw_circle(rect.position + Vector2(0.84, 0.17) * side, maxf(1.5, side * 0.032), rim, true, -1, true)

	# Selection / valid neighbor highlight ring.
	if is_sel or cell == target or (not showing_hint and logic.can_move(selected, cell)):
		var active := is_sel or cell == target
		var ring_col: Color = pal["accent"] if is_sel else pal["ring_target"]
		var outline := MenuStyle.panel(Color.TRANSPARENT, radius + 3, ring_col)
		outline.set_border_width_all(maxi(1, roundi(side * (0.052 if active else 0.024))))
		draw_style_box(outline, rect.grow(side * 0.072))

	# Crisp centered numeral (WCAG >= 4.5:1 verified across all 5 palettes).
	var font_size := maxi(1, roundi(side * 0.48))
	var baseline_y := center.y + (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5
	draw_string(_bold, Vector2(rect.position.x, baseline_y), str(value),
			HORIZONTAL_ALIGNMENT_CENTER, side, font_size, ink)


func _battery_description(cell: int) -> String:
	var remaining := -logic.values[cell]
	if logic.values[cell] == logic.initial[cell]:
		return "%d left" % remaining
	return "target %d, %d left" % [-logic.initial[cell], remaining]


func _battery_readout(cell: int) -> PackedStringArray:
	var letter := "A" if cell == 0 else "B"
	var goal := -logic.initial[cell]
	var remaining := -logic.values[cell]
	if mouse_filter == MOUSE_FILTER_IGNORE:
		return [letter, "%d/%d" % [goal - remaining, goal]]
	if remaining == goal:
		return [letter, "%d left" % remaining]
	return ["%s %d" % [letter, goal], "%d left" % remaining if remaining else "Full"]


func _draw_battery_terminal(cell: int, rect: Rect2, cell_side: float, pal: Dictionary) -> void:
	var side := rect.size.x
	var is_a := cell == 0
	var tone: Color = pal["tone_a"] if is_a else pal["tone_b"]
	var pill_ink: Color = pal["ink_a"] if is_a else pal["ink_b"]
	var value := logic.values[cell]
	var is_full := value == 0
	var fill_ratio := clampf(float(_visual_fills.get(cell, _battery_fill_ratio(cell))), 0.0, 1.0)
	var glow: bool = pal["glow"]
	var dark: bool = pal["dark"]

	var cap_h := maxf(3.0, side * 0.095)
	var nub_w := side * 0.34
	var nub_h := maxf(2.5, side * 0.068)
	var tube_rect := Rect2(
		rect.position + Vector2(side * 0.04, cap_h * 0.85),
		Vector2(side * 0.92, side - cap_h * 1.65)
	)
	var tube_r := maxi(4, roundi(side * 0.16))

	# Subtle outer glow halo when full (strictly calm under uses_glow).
	if is_full:
		var halo_alpha := 0.24 if glow else 0.18
		var halo_box := MenuStyle.panel(Color(tone, halo_alpha), tube_r + 5)
		draw_style_box(halo_box, tube_rect.grow(side * 0.065))

	# Positive battery terminal nub + brushed metallic top & bottom end-caps.
	var nub_rect := Rect2(
		Vector2(rect.get_center().x - nub_w * 0.5, rect.position.y - nub_h * 0.35),
		Vector2(nub_w, nub_h + cap_h * 0.4)
	)
	var cap_col: Color = tone.lerp(pal["cap_edge"], 0.45) if is_full else pal["cap_metal"]
	var cap_border: Color = tone if is_full else pal["cap_edge"]
	draw_style_box(MenuStyle.panel(cap_col, maxi(2, roundi(side * 0.05)), cap_border), nub_rect)

	var top_cap := Rect2(Vector2(tube_rect.position.x + side * 0.04, rect.position.y + nub_h * 0.35), Vector2(tube_rect.size.x - side * 0.08, cap_h))
	var bot_cap := Rect2(Vector2(tube_rect.position.x + side * 0.04, tube_rect.end.y - cap_h * 0.25), Vector2(tube_rect.size.x - side * 0.08, cap_h))
	var cap_box := MenuStyle.panel(cap_col, maxi(2, roundi(side * 0.05)), cap_border)
	draw_style_box(cap_box, top_cap)
	draw_style_box(cap_box, bot_cap)

	# Beveled smoked-glass chamber body.
	var border_col: Color = tone if (is_full or cell == target) else pal["cap_edge"]
	var glass_box := MenuStyle.panel(pal["chamber_bg"], tube_r, border_col)
	glass_box.set_border_width_all(maxi(2, roundi(side * (0.052 if is_full else 0.038))))
	glass_box.shadow_color = Color("040a1dc8") if dark else Color("10223842")
	glass_box.shadow_offset = Vector2.DOWN * side * 0.045
	glass_box.shadow_size = maxi(2, roundi(side * 0.052))
	draw_style_box(glass_box, tube_rect)

	# Live liquid / plasma fill column rising proportionally inside the glass chamber.
	var pad := maxf(2.5, side * 0.055)
	var inner := tube_rect.grow(-pad)
	var inner_r := maxi(2, tube_r - roundi(pad))
	if fill_ratio > 0.005:
		var fill_h := maxf(3.0, inner.size.y * fill_ratio)
		var fill_rect := Rect2(
			Vector2(inner.position.x, inner.end.y - fill_h),
			Vector2(inner.size.x, fill_h)
		)
		var fill_deep := tone.darkened(0.20)
		var fill_box := MenuStyle.panel(fill_deep, inner_r)
		draw_style_box(fill_box, fill_rect)

		# Brighter upper plasma core body inside the liquid column.
		var core_h := maxf(2.0, fill_h * 0.72)
		var core_rect := Rect2(
			Vector2(inner.position.x + inner.size.x * 0.06, inner.end.y - fill_h),
			Vector2(inner.size.x * 0.88, core_h)
		)
		draw_style_box(MenuStyle.panel(tone, maxi(1, inner_r - 1)), core_rect)

		# Crisp luminous meniscus band across the live liquid surface (clear in monochrome!).
		if fill_ratio < 0.99:
			var men_y := fill_rect.position.y + 1.2
			draw_line(
				Vector2(inner.position.x + 2.0, men_y),
				Vector2(inner.end.x - 2.0, men_y),
				tone.lightened(0.55),
				maxf(1.8, side * 0.036),
				true
			)

	# Delicate internal glass calibration ticks along the right wall (25%, 50%, 75%).
	for frac: float in [0.25, 0.50, 0.75]:
		var ty := inner.end.y - inner.size.y * frac
		var tick_len := inner.size.x * (0.14 if is_equal_approx(frac, 0.50) else 0.09)
		draw_line(
			Vector2(inner.end.x - tick_len - 1.0, ty),
			Vector2(inner.end.x - 1.0, ty),
			Color(ICE, 0.36),
			maxf(1.0, side * 0.018),
			true
		)

	# Curved vertical glass specular highlights along left & right inner glass edges.
	var spec_x := inner.position.x + inner.size.x * 0.13
	draw_line(
		Vector2(spec_x, inner.position.y + inner.size.y * 0.10),
		Vector2(spec_x, inner.end.y - inner.size.y * 0.10),
		Color(Color.WHITE, 0.32 if is_full else 0.24),
		maxf(1.8, side * 0.045),
		true
	)
	var spec_r := inner.end.x - inner.size.x * 0.09
	draw_line(
		Vector2(spec_r, inner.position.y + inner.size.y * 0.14),
		Vector2(spec_r, inner.end.y - inner.size.y * 0.14),
		Color(Color.WHITE, 0.14),
		maxf(1.0, side * 0.020),
		true
	)

	# Valid destination / preview ring around the glass terminal.
	if cell == target or (not showing_hint and logic.can_move(selected, cell)):
		var active := cell == target
		var outline := MenuStyle.panel(Color.TRANSPARENT, tube_r + 3, pal["ring_target"])
		outline.set_border_width_all(maxi(1, roundi(cell_side * (0.048 if active else 0.022))))
		draw_style_box(outline, rect.grow(cell_side * 0.055))

	# Keep both lines on a dark plate, independent of the animated liquid level.
	var pill_h := tube_rect.size.y * 0.76
	var pill_w := tube_rect.size.x * 0.84
	var pill_center := tube_rect.get_center()
	var pill_rect := Rect2(pill_center - Vector2(pill_w, pill_h) * 0.5, Vector2(pill_w, pill_h))
	var pill_box := MenuStyle.panel(Color(pal["pill_bg"], 1.0), maxi(4, roundi(side * 0.11)), tone if is_full else Color(tone, 0.72))
	pill_box.set_border_width_all(maxi(1, roundi(side * (0.032 if is_full else 0.020))))
	draw_style_box(pill_box, pill_rect)

	var lines := _battery_readout(cell)
	for row in 2:
		var symbol_w := side * 0.17 if row == 0 else 0.0
		var width := pill_w - symbol_w - side * 0.08
		var px := maxi(1, roundi(side * (0.25 if row == 0 else 0.21)))
		while px > 1 and _bold.get_string_size(lines[row], HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
			px -= 1
		var center := pill_center + Vector2(symbol_w * 0.5, pill_h * (-0.21 if row == 0 else 0.21))
		if row == 0:
			_draw_symbol(Vector2(pill_rect.position.x + side * 0.13, center.y), side * 0.46, pill_ink, is_full)
		var baseline := center.y + (_bold.get_ascent(px) - _bold.get_descent(px)) * 0.5
		draw_string(_bold, Vector2(center.x - width * 0.5, baseline), lines[row],
				HORIZONTAL_ALIGNMENT_CENTER, width, px, pill_ink)


func _draw_symbol(center: Vector2, side: float, ink: Color, full: bool) -> void:
	if full:
		draw_polyline([center + Vector2(-0.13, 0) * side, center + Vector2(-0.04, 0.1) * side,
				center + Vector2(0.12, -0.11) * side], ink, maxf(1.8, side * 0.062), true)
	else:
		draw_set_transform(center, 0.0, Vector2.ONE * side)
		draw_colored_polygon([Vector2(0.055, -0.22), Vector2(-0.15, 0.035), Vector2(-0.035, 0.035),
				Vector2(-0.06, 0.22), Vector2(0.14, -0.045), Vector2(0.025, -0.045)], ink)
		draw_set_transform(Vector2.ZERO)


func _draw_arrow(start: Vector2, end: Vector2, side: float, pal: Dictionary) -> void:
	var center := (start + end) * 0.5
	var axis := (end - start).normalized() * side * 0.08
	draw_circle(center, side * 0.137, INK, true, -1, true)
	draw_circle(center, side * 0.121, ICE, true, -1, true)
	draw_line(center - axis, center + axis * 0.7, INK, side * 0.028, true)
	var wing := axis.orthogonal() * 0.75
	draw_polyline([center + wing, center + axis * 0.75, center - wing], INK, side * 0.028, true)
