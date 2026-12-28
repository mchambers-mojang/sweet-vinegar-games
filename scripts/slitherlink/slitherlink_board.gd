class_name SlitherlinkBoard
extends DeductionBoard

signal stroke_requested(dots: Array[int])

const CHART_SHADER := preload("res://scripts/slitherlink/slitherlink_chart.gdshader")
const GOLD := Color("ffcf80")
const ERROR := Color("ff899f")
const MINT := Color("6af4d5")

var logic: SlitherlinkLogic:
	get:
		return puzzle as SlitherlinkLogic

var _bold := MenuStyle.bold()
var _hint_pulse := 0.0
var _hint_tween: Tween
var _stroke_dots: Array[int] = []
var _stroke_edges: Array[int] = []
var _touch_stroke := false
var _last_point := Vector2.ZERO
var _tap_edge := -1
var _motion := BoardMotion.new(self)
var _gleam: Array[int] = []
var _trail_edge := -1


func _init() -> void:
	super(CHART_SHADER)
	set_process(false)


func _ready() -> void:
	super._ready()
	hidden.connect(_cancel_stroke)
	_connect_settings()
	_sync_settings()


func _notification(what: int) -> void:
	if _lost_input_focus(what) or what == NOTIFICATION_EXIT_TREE:
		_cancel_stroke()


func _enter_tree() -> void:
	_connect_settings()


func _exit_tree() -> void:
	_kill_hint_tween()
	if is_instance_valid(PlatformSettings) and PlatformSettings.settings_changed.is_connected(_sync_settings):
		PlatformSettings.settings_changed.disconnect(_sync_settings)


func _connect_settings() -> void:
	if is_instance_valid(PlatformSettings) and not PlatformSettings.settings_changed.is_connected(_sync_settings):
		PlatformSettings.settings_changed.connect(_sync_settings)


func _kill_hint_tween() -> void:
	if _hint_tween:
		_hint_tween.kill()
		_hint_tween = null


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
			frame = MenuStyle.panel(bg.darkened(0.05), 14, rim)
			frame.shadow_color = Color(0.06, 0.12, 0.24, 0.16)
			frame.shadow_size = 10
			frame.shadow_offset = Vector2(0, 4)
	elif AppTheme.is_neon:
		var rim := AppTheme.get_color("grid_line_thick")
		frame = MenuStyle.panel(Color("070c1e"), 14, rim)
		frame.shadow_color = Color(rim.clamp(), 0.22)
		frame.shadow_size = 12
		frame.shadow_offset = Vector2.ZERO
	elif AppTheme.is_dark:
		frame = MenuStyle.panel(Color("0b1126"), 14, Color("7282b8"))
		frame.shadow_color = Color("04071780")
		frame.shadow_size = 12
		frame.shadow_offset = Vector2(0, 5)
	else:
		frame = MenuStyle.panel(Color("dde7f4"), 14, Color("4a658f"))
		frame.shadow_color = Color("10203a28")
		frame.shadow_size = 10
		frame.shadow_offset = Vector2(0, 4)
	frame.set_expand_margin_all(5)
	_tray.add_theme_stylebox_override("panel", frame)
	_sync_chart_uniforms()


func _sync_settings() -> void:
	if PlatformSettings.reduce_motion or mouse_filter == MOUSE_FILTER_IGNORE:
		_kill_hint_tween()
		_hint_pulse = 0.0
	_sync_chart_uniforms()
	queue_redraw()


func _sync_chart_uniforms() -> void:
	_surface.set_shader_parameter("dark_mode", AppTheme.is_dark)
	_surface.set_shader_parameter("uses_glow", AppTheme.uses_glow())
	if AppTheme.palette.is_custom():
		_surface.set_shader_parameter("paper", AppTheme.get_color("cell_background").clamp())
		_surface.set_shader_parameter("primary", AppTheme.get_color("text_primary").clamp())
		_surface.set_shader_parameter("secondary", AppTheme.get_color("text_secondary").clamp())
	if logic != null:
		_surface.set_shader_parameter("grid_size", logic.size)


func setup(model: DeductionPuzzle) -> void:
	_motion.clear()
	_gleam.clear()
	_trail_edge = -1
	_kill_hint_tween()
	_hint_pulse = 0.0
	_tray.visible = model != null
	if model:
		# One uninterrupted astronomical blueprint pane; dotted tracks form the grid.
		_setup_tiles(1, 1, Color("1d2450"))
	super(model)
	_sync_chart_uniforms()


func refresh(highlight_index := -1, hint_reason := "") -> void:
	_cancel_stroke()
	if _trail_edge >= 0 and logic.values[_trail_edge] != SlitherlinkLogic.LINE:
		_motion.clear()
		_trail_edge = -1
	_kill_hint_tween()
	_hint_pulse = 0.0
	super(highlight_index, hint_reason)
	if highlight >= 0 and is_inside_tree() \
			and not PlatformSettings.reduce_motion \
			and mouse_filter != MOUSE_FILTER_IGNORE:
		_hint_tween = create_tween()
		_hint_tween.tween_method(func(v: float) -> void:
			_hint_pulse = v
			queue_redraw()
		, 1.0, 0.0, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or not is_visible_in_tree() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventKey:
		handle_link_key(event, _cycle)
		return
	var touch := event is InputEventScreenTouch or event is InputEventScreenDrag
	if touch:
		if event.index != 0:
			return
	elif event is InputEventMouseButton:
		if event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			return
	elif event is not InputEventMouseMotion:
		return
	if not _stroke_dots.is_empty() and _touch_stroke != touch:
		return
	if event is InputEventMouseMotion or event is InputEventScreenDrag:
		if not _stroke_dots.is_empty():
			_extend_stroke(event.position)
			accept_event()
		return
	var cross: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT
	if cross and not _stroke_dots.is_empty():
		return
	accept_event()
	if event.canceled:
		_cancel_stroke()
	elif event.pressed:
		_cancel_stroke()
		var dot := _dot_at(event.position)
		var edge := _edge_at(event.position)
		if not cross and dot >= 0 and stroke_requested.has_connections():
			_touch_stroke = touch
			_stroke_dots = [dot]
			_last_point = event.position
			_tap_edge = edge
			DragEffect.suppress()
			queue_redraw()
		elif edge >= 0:
			_cycle(edge, cross)
		else:
			set_notice("Drag from a dot or tap between two dots.")
	elif not _stroke_dots.is_empty():
		_extend_stroke(event.position)
		var path := _stroke_dots
		var tap := _tap_edge
		_cancel_stroke()
		if path.size() > 1:
			stroke_requested.emit(path)
		elif tap >= 0 and _edge_at(event.position) == tap:
			_cycle(tap)


func _cancel_stroke() -> void:
	if _stroke_dots.is_empty():
		return
	_stroke_dots = []
	_stroke_edges.clear()
	DragEffect.unsuppress()
	queue_redraw()


func _dot_at(point: Vector2) -> int:
	var grid := grid_rect()
	if not grid.has_point(point):
		return -1
	var width := logic.size + 1
	var pos := (point - grid.position) * width / grid.size.x - Vector2.ONE * 0.5
	var nearest := pos.round()
	if pos.distance_to(nearest) > 0.35:
		return -1
	return int(nearest.y) * width + int(nearest.x)


func _extend_stroke(point: Vector2) -> void:
	# Sample the actual pointer segment so fast swipes don't skip dots or invent diagonal turns.
	var step := grid_rect().size.x / (logic.size + 1)
	var samples := clampi(ceili(_last_point.distance_to(point) / maxf(step * 0.25, 1.0)), 1, 64)
	for i in range(1, samples + 1):
		var dot := _dot_at(_last_point.lerp(point, float(i) / samples))
		if dot < 0 or dot == _stroke_dots.back():
			continue
		_tap_edge = -1
		var edge := logic.edge_between(_stroke_dots.back(), dot)
		if edge < 0:
			continue
		if not _stroke_edges.is_empty() and edge == _stroke_edges.back():
			_stroke_edges.pop_back()
			_stroke_dots.pop_back()
			_motion.clear()
			_trail_edge = -1
		elif not _stroke_edges.has(edge):
			_trail(edge, _stroke_dots.back(), dot)
			_stroke_edges.append(edge)
			_stroke_dots.append(dot)
		queue_redraw()
	_last_point = point


func _cycle(index: int, cross := false) -> void:
	var value := logic.values[index]
	if cross:
		value = SlitherlinkLogic.EMPTY if value == SlitherlinkLogic.CROSS else SlitherlinkLogic.CROSS
	else:
		value = SlitherlinkLogic.CROSS if value == SlitherlinkLogic.LINE else value + 1
	if value == SlitherlinkLogic.LINE:
		var edge := logic.edges[index]
		_trail(index, edge.x, edge.y)
	move_requested.emit(index, value)


func _trail(index: int, a: int, b: int) -> void:
	_trail_edge = index
	_gleam = [a, b]
	_motion.play(0.105)


func play_solution() -> void:
	var first := logic.values.find(SlitherlinkLogic.LINE)
	if first < 0:
		return
	# Each dot on a solved loop has exactly one way out besides the incoming edge.
	var edge := _trail_edge if _trail_edge >= 0 else first
	var dot := _gleam[0] if _trail_edge >= 0 else logic.edges[first].x
	_trail_edge = -1
	_gleam = [dot]
	for i in logic.values.count(SlitherlinkLogic.LINE):
		var pair := logic.edges[edge]
		dot = pair.y if dot == pair.x else pair.x
		_gleam.append(dot)
		for next in logic.dots[dot]:
			if next != edge and logic.values[next] == SlitherlinkLogic.LINE:
				edge = next
				break
	_motion.play(0.46)


func _draw_gleam(grid: Rect2, step: float, pal: Dictionary) -> void:
	var length := _gleam.size() - 1
	var tail := maxf(0.65, length * 0.16)
	var head := _motion.progress() * (length + tail)
	for i in range(maxi(0, floori(head - tail)), mini(length, ceili(head))):
		var a := _dot_position(_gleam[i], grid, step)
		var b := _dot_position(_gleam[i + 1], grid, step)
		var start := a.lerp(b, maxf(0.0, head - tail - i))
		var end := a.lerp(b, minf(1.0, head - i))
		draw_line(start, end, Color(pal["accent"], 0.62), step * 0.19, true)
		draw_line(start, end, Color.WHITE, maxf(1.5, step * 0.065), true)
		if i == floori(head):
			draw_circle(end, step * 0.125, pal["accent"], true, -1, true)
			draw_circle(end, step * 0.074, Color.WHITE, true, -1, true)


func _dot_position(dot: int, grid: Rect2, step: float) -> Vector2:
	var width := logic.size + 1
	return grid.position + Vector2(dot % width + 0.5, dot / width + 0.5) * step


func _edge_at(point: Vector2) -> int:
	var grid := grid_rect()
	var step := grid.size.x / (logic.size + 1)
	var nearest := -1
	var distance := step * 0.44
	for i in logic.edges.size():
		var edge := logic.edges[i]
		var a := _dot_position(edge.x, grid, step)
		var b := _dot_position(edge.y, grid, step)
		var gap := point.distance_to((a + b) * 0.5)
		if gap < distance:
			distance = gap
			nearest = i
	return nearest


func _is_dark_chart() -> bool:
	if AppTheme.palette.is_custom():
		return AppTheme.is_dark
	return AppTheme.is_dark or AppTheme.is_neon


func _chart_surface() -> Color:
	if AppTheme.palette.is_custom():
		var paper := AppTheme.get_color("cell_background").clamp()
		var primary := AppTheme.get_color("text_primary").clamp()
		if AppTheme.is_dark:
			var base := Color(minf(paper.r, 0.20), minf(paper.g, 0.20), minf(paper.b, 0.20))
			return Color(
				base.r * 1.12 + lerpf(0.018, primary.r * 0.09, 0.45),
				base.g * 1.12 + lerpf(0.024, primary.g * 0.09, 0.45),
				base.b * 1.12 + lerpf(0.055, primary.b * 0.09, 0.45)
			).clamp()
		var lbase := Color(clampf(paper.r, 0.82, 0.99), clampf(paper.g, 0.82, 0.99), clampf(paper.b, 0.82, 0.99))
		return lbase.lerp(Color(0.985, 0.990, 0.998), 0.36)
	if AppTheme.is_neon:
		return Color(0.058, 0.088, 0.205)
	if AppTheme.is_dark:
		return Color(0.082, 0.118, 0.242)
	return Color(0.945, 0.960, 0.984)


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
	var dark := _is_dark_chart()
	var chart_bg := _chart_surface()

	var pending_seed := Color("eef2ff") if dark else Color("142442")
	var met_seed := MINT if dark else Color("086350")
	var conflict_seed := ERROR if dark else Color("b31530")
	var ribbon_seed := Color("d4beff") if dark else Color("2444a6")
	var accent_seed := GOLD if dark else Color("945400")
	var cross_seed := Color("f49ac8") if dark else Color("a61d55")
	var guide_seed := Color("8d9fd4") if dark else Color("4d668f")

	if AppTheme.palette.is_custom():
		pending_seed = AppTheme.custom_color("text_primary", pending_seed)
		met_seed = AppTheme.custom_color("text_secondary", met_seed)
		conflict_seed = AppTheme.custom_color("text_error", conflict_seed)
		ribbon_seed = AppTheme.custom_color("text_secondary", ribbon_seed)
		accent_seed = AppTheme.custom_color("text_secondary", accent_seed)
		cross_seed = AppTheme.custom_color("text_error", cross_seed)
		guide_seed = AppTheme.custom_color("text_primary", guide_seed)

	var clue_pending := _ensure_contrast(pending_seed, chart_bg, 6.0)
	var clue_met := _ensure_contrast(met_seed, chart_bg, 5.6)
	var clue_conflict := _ensure_contrast(conflict_seed, chart_bg, 5.5)
	var ribbon_core := _ensure_contrast(ribbon_seed, chart_bg, 5.4)
	var accent := _ensure_contrast(accent_seed, chart_bg, 5.4)
	var cross_ink := _ensure_contrast(cross_seed, chart_bg, 5.2)

	var ribbon_casing := ribbon_core.darkened(0.46) if dark else ribbon_core.darkened(0.38)
	var ribbon_glint := ribbon_core.lightened(0.45) if dark else ribbon_core.lightened(0.50)
	var ribbon_aura := Color(ribbon_core, 0.24 if AppTheme.uses_glow() else (0.28 if dark else 0.20))

	var pin_idle_face := _ensure_contrast(Color("b6c5e0") if dark else Color("304466"), chart_bg, 4.6)
	var pin_active_face := _ensure_contrast(Color("f4f7ff") if dark else Color("11203d"), chart_bg, 6.4)
	var pin_rim := Color("090f24") if dark else Color("ffffff")
	var pin_glint := Color.WHITE if dark else Color("d8e8ff")

	return {
		"dark": dark,
		"chart_bg": chart_bg,
		"clue_pending": clue_pending,
		"clue_met": clue_met,
		"clue_met_halo": Color(clue_met, 0.14 if dark else 0.11),
		"clue_conflict": clue_conflict,
		"clue_conflict_halo": Color(clue_conflict, 0.18 if dark else 0.13),
		"ribbon_core": ribbon_core,
		"ribbon_casing": ribbon_casing,
		"ribbon_glint": ribbon_glint,
		"ribbon_aura": ribbon_aura,
		"ribbon_shadow": Color(0.01, 0.02, 0.08, 0.45) if dark else Color(0.08, 0.14, 0.28, 0.18),
		"accent": accent,
		"accent_casing": accent.darkened(0.42),
		"accent_glint": accent.lightened(0.45),
		"accent_aura": Color(accent, 0.26 if AppTheme.uses_glow() else 0.30),
		"guide_track": Color(guide_seed.clamp(), 0.46 if dark else 0.50),
		"cross_ink": cross_ink,
		"cross_cutout": Color(chart_bg, 0.92),
		"pin_idle_face": pin_idle_face,
		"pin_active_face": pin_active_face,
		"pin_rim": pin_rim,
		"pin_glint": pin_glint,
		"pin_conflict": clue_conflict,
	}


func _draw() -> void:
	if not logic:
		return
	var grid := grid_rect()
	var step := grid.size.x / (logic.size + 1)
	if step < 1.0:
		return

	var pal := _palette()
	var dot_radius := maxf(step * 0.095, 3.0)
	var preview := logic.values
	if not _stroke_edges.is_empty():
		preview = preview.duplicate()
		for edge in _stroke_edges:
			preview[edge] = SlitherlinkLogic.LINE

	# Precompute incident LINE counts so connected ribbons & active pinheads energize smoothly.
	var dot_degrees := PackedInt32Array()
	dot_degrees.resize(logic.dots.size())
	for i in logic.edges.size():
		if preview[i] == SlitherlinkLogic.LINE:
			var e := logic.edges[i]
			dot_degrees[e.x] += 1
			dot_degrees[e.y] += 1

	# Pass 1: Dotted guide tracks & X marks on non-LINE edges.
	for i in logic.edges.size():
		if preview[i] != SlitherlinkLogic.LINE:
			var edge := logic.edges[i]
			_draw_guide_edge(i, _dot_position(edge.x, grid, step), _dot_position(edge.y, grid, step), step, dot_radius, pal)

	# Pass 2: Clues with crisp satisfied-halo/underline & conflict warning cues.
	for cell in logic.clues.size():
		if logic.clues[cell] != SlitherlinkLogic.BLANK:
			var center := grid.position + Vector2(cell % logic.size + 1, cell / logic.size + 1) * step
			_draw_clue(cell, center, step, pal)

	# Pass 3: Luminous beveled constellation ribbons for LINE edges.
	for i in logic.edges.size():
		if preview[i] == SlitherlinkLogic.LINE:
			var edge := logic.edges[i]
			var energized := logic.is_completed or i == highlight \
					or dot_degrees[edge.x] >= 2 or dot_degrees[edge.y] >= 2
			_draw_ribbon_edge(i, _dot_position(edge.x, grid, step), _dot_position(edge.y, grid, step), step, energized, pal)
	if _motion.progress() < 1.0 and (_trail_edge < 0 or preview[_trail_edge] == SlitherlinkLogic.LINE):
		_draw_gleam(grid, step, pal)

	# Pass 4: Sculpted machined metallic pinheads capping every grid dot.
	for dot in logic.dots.size():
		var center := _dot_position(dot, grid, step)
		_draw_pinhead(center, dot_radius, step, dot_degrees[dot], logic.dot_conflict(dot), pal)
		if not _stroke_dots.is_empty() and dot == _stroke_dots.back():
			draw_circle(center, step * 0.22, pal["accent"], false, maxf(1.8, step * 0.045), true)

	# Pass 5: Crisp non-color hint & keyboard-focus target reticle (visible even on empty edges).
	for i in logic.edges.size():
		var is_hint := i == highlight
		var is_kbd := i == keyboard_link and has_focus(true) and not logic.is_completed
		if is_hint or is_kbd:
			var edge := logic.edges[i]
			var mid := (_dot_position(edge.x, grid, step) + _dot_position(edge.y, grid, step)) * 0.5
			_draw_edge_reticle(mid, step, is_hint, pal)


func _draw_guide_edge(index: int, a: Vector2, b: Vector2, step: float, dot_radius: float, pal: Dictionary) -> void:
	var dir := (b - a).normalized()
	var inset := minf(dot_radius * 1.25, step * 0.24)
	var p0 := a + dir * inset
	var p1 := b - dir * inset
	var is_hint := index == highlight
	var guide: Color = pal["accent"] if is_hint else pal["guide_track"]
	var width := maxf(step * (0.048 if is_hint else 0.030), 1.8 if is_hint else 1.2)
	var dash := maxf(step * 0.068, 2.4)
	draw_dashed_line(p0, p1, guide, width, dash, true, true)

	if logic.values[index] == SlitherlinkLogic.CROSS:
		var center := (a + b) * 0.5
		_draw_cross_mark(center, step, pal)


func _draw_cross_mark(center: Vector2, step: float, pal: Dictionary) -> void:
	var arm := maxf(step * 0.115, 3.3)
	var d1 := Vector2(arm, arm)
	var d2 := Vector2(arm, -arm)
	var strokes := PackedVector2Array([center - d1, center + d1, center - d2, center + d2])
	var w := maxf(step * 0.056, 1.9)
	# Subtle cutout backing keeps the X razor-sharp over the dashed track.
	draw_multiline(strokes, pal["cross_cutout"], w * 2.0, true)
	draw_multiline(strokes, pal["cross_ink"], w, true)


func _draw_ribbon_edge(index: int, a: Vector2, b: Vector2, step: float, energized: bool, pal: Dictionary) -> void:
	var is_hint := index == highlight or _stroke_edges.has(index)
	var core: Color = pal["accent"] if is_hint else pal["ribbon_core"]
	var casing: Color = pal["accent_casing"] if is_hint else pal["ribbon_casing"]
	var glint: Color = pal["accent_glint"] if is_hint else pal["ribbon_glint"]
	var aura: Color = pal["accent_aura"] if is_hint else pal["ribbon_aura"]

	var w_core := maxf(step * 0.098, 2.8)
	var w_casing := maxf(step * 0.150, 4.2)
	var w_glint := maxf(step * 0.032, 1.1)

	# Grounded drop shadow so the ribbon hovers cleanly over the blueprint plate.
	var sh_off := Vector2(maxf(0.8, step * 0.022), maxf(1.2, step * 0.036))
	draw_line(a + sh_off, b + sh_off, pal["ribbon_shadow"], w_casing, true)

	# Calm outer constellation aura when connected/energized (below Neon bloom threshold).
	if energized:
		var aura_w := maxf(step * 0.24, 7.0)
		draw_line(a, b, aura, aura_w, true)

	# Sculpted beveled ribbon: outer dark/contrasting casing -> luminous body -> crisp inner specular thread.
	draw_line(a, b, casing, w_casing, true)
	draw_line(a, b, core, w_core, true)
	var perp := (b - a).normalized().orthogonal()
	var glint_shift := perp * (-w_core * 0.16)
	draw_line(a + glint_shift, b + glint_shift, Color(glint, 0.86), w_glint, true)


func _draw_pinhead(center: Vector2, radius: float, step: float, degree: int, bad: bool, pal: Dictionary) -> void:
	var dark: bool = pal["dark"]
	var sh_off := Vector2(maxf(0.8, step * 0.024), maxf(1.0, step * 0.034))
	draw_circle(center + sh_off, radius * 1.08, Color(0.0, 0.0, 0.0, 0.38 if dark else 0.20), true, -1, true)

	var face: Color
	if bad:
		face = pal["pin_conflict"]
	elif degree > 0:
		face = pal["pin_active_face"]
	else:
		face = pal["pin_idle_face"]

	# Outer machined collar ring + metallic dome + top-left specular glint.
	draw_circle(center, radius + maxf(1.0, radius * 0.26), pal["pin_rim"], true, -1, true)
	draw_circle(center, radius, face, true, -1, true)
	var glint_r := maxf(0.9, radius * 0.34)
	var glint_pos := center + Vector2(-radius * 0.30, -radius * 0.30)
	draw_circle(glint_pos, glint_r, pal["pin_glint"], true, -1, true)

	if bad:
		var err: Color = pal["pin_conflict"]
		var ring_w := maxf(step * 0.042, 1.6)
		draw_circle(center, maxf(step * 0.165, radius * 1.85), err, false, ring_w, true)
		draw_circle(center, maxf(step * 0.225, radius * 2.45), Color(err, 0.72), false, maxf(1.1, ring_w * 0.65), true)


func _draw_edge_reticle(mid: Vector2, step: float, is_hint: bool, pal: Dictionary) -> void:
	var accent: Color = pal["accent"]
	var expand := _hint_pulse * step * 0.06 if is_hint else 0.0
	var r := maxf(step * 0.175, 5.8) + expand
	var w := maxf(step * 0.040, 1.6)
	# Contrasting backing ring + sharp accent reticle + 4 precision drafting ticks.
	draw_circle(mid, r, Color(pal["chart_bg"], 0.85), false, w * 1.85, true)
	draw_circle(mid, r, accent, false, w, true)
	var tick_in := r + maxf(1.0, step * 0.025)
	var tick_out := r + maxf(3.0, step * 0.085)
	for dir: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		draw_line(mid + dir * tick_in, mid + dir * tick_out, accent, maxf(1.2, w * 0.75), true)


func _draw_clue(cell: int, center: Vector2, step: float, pal: Dictionary) -> void:
	var check := logic.clue_check(cell)
	var ink: Color = pal["clue_pending"]
	var font_size := maxi(10, roundi(step * 0.46))

	if check == SlitherlinkLogic.Check.CONFLICT:
		ink = pal["clue_conflict"]
		var badge_r := step * 0.30
		draw_circle(center, badge_r, pal["clue_conflict_halo"], true, -1, true)
		draw_circle(center, badge_r, Color(ink, 0.78), false, maxf(step * 0.032, 1.2), true)
		draw_string(_bold, center + Vector2(0.18, -0.06) * step, "!", HORIZONTAL_ALIGNMENT_LEFT,
				-1, maxi(8, roundi(step * 0.30)), ink)
	elif check == SlitherlinkLogic.Check.MET:
		ink = pal["clue_met"]
		# Subtle luminous satisfied halo + crisp architectural underline bar with end caps.
		draw_circle(center, step * 0.29, pal["clue_met_halo"], true, -1, true)
		var uy := center.y + step * 0.27
		var half := step * 0.175
		var uw := maxf(step * 0.044, 1.6)
		draw_line(Vector2(center.x - half, uy), Vector2(center.x + half, uy), ink, uw, true)
		var cap := maxf(1.1, step * 0.026)
		draw_circle(Vector2(center.x - half, uy), cap, ink, true, -1, true)
		draw_circle(Vector2(center.x + half, uy), cap, ink, true, -1, true)

	var baseline := (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.48
	draw_string(_bold, center + Vector2(-step * 0.5, baseline), str(logic.clues[cell]),
			HORIZONTAL_ALIGNMENT_CENTER, step, font_size, ink)
