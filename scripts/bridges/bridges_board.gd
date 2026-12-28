class_name BridgesBoard
extends DeductionBoard

const HARBOUR_SHADER := preload("res://scripts/bridges/bridges_harbour.gdshader")
const ANIMATION_INTERVAL := 1.0 / 30.0
const INK := Color("101734")
const MINT := Color("6af4d5")
const GOLD := Color("ffcf80")
const MISS := Vector2i(-1, -1)

var logic: BridgesLogic
var _bold := _make_pier_font()
var _selected := -1
var _pressed := MISS
var _hover := MISS
var _pointer := Vector2.ZERO
var _conflict_route := -1
var _anim_time := 0.0
var _redraw_accum := 0.0
var _motion := BoardMotion.new(self)
var _counts: Array[int] = []
var _span_starts := PackedVector3Array()
var _shores := PackedByteArray()
var _last_island := 0
var _hops := PackedInt32Array()
var _max_hops := 0


static func _make_pier_font() -> FontVariation:
	var font := MenuStyle.bold()
	font.variation_embolden = 0.92
	return font


func _init() -> void:
	super()
	_surface.shader = HARBOUR_SHADER
	_surface.set_shader_parameter("water_time", 0.0)
	set_process(false)


func _ready() -> void:
	super._ready()
	mouse_exited.connect(_set_hover.bind(MISS))
	if not PlatformSettings.settings_changed.is_connected(_sync_settings):
		PlatformSettings.settings_changed.connect(_sync_settings)
	_sync_settings()


func _apply_glass_theme() -> void:
	super._apply_glass_theme()
	_sync_harbour_uniforms()


func _sync_settings() -> void:
	_sync_harbour_uniforms()
	_sync_animation_state()
	queue_redraw()


func _sync_harbour_uniforms() -> void:
	_surface.set_shader_parameter("dark_mode", AppTheme.is_dark)
	_surface.set_shader_parameter("uses_glow", AppTheme.uses_glow())
	_surface.set_shader_parameter(
		"animate_water",
		not PlatformSettings.reduce_motion and mouse_filter != MOUSE_FILTER_IGNORE
	)
	if PlatformSettings.reduce_motion or mouse_filter == MOUSE_FILTER_IGNORE:
		_surface.set_shader_parameter("water_time", 0.0)
	if logic != null:
		_surface.set_shader_parameter("side", logic.side)


func _should_animate() -> bool:
	return logic != null \
			and not PlatformSettings.reduce_motion \
			and mouse_filter != MOUSE_FILTER_IGNORE \
			and is_inside_tree() \
			and is_visible_in_tree()


func _sync_animation_state() -> void:
	var active := _should_animate()
	set_process(active)
	if not active:
		_redraw_accum = 0.0
	_surface.set_shader_parameter(
		"animate_water",
		not PlatformSettings.reduce_motion and mouse_filter != MOUSE_FILTER_IGNORE
	)
	if PlatformSettings.reduce_motion or mouse_filter == MOUSE_FILTER_IGNORE:
		_surface.set_shader_parameter("water_time", 0.0)


func _process(delta: float) -> void:
	if not _should_animate():
		_sync_animation_state()
		return
	_anim_time = fmod(_anim_time + delta, 1000.0)
	_redraw_accum += delta
	if _redraw_accum >= ANIMATION_INTERVAL:
		_redraw_accum = fmod(_redraw_accum, ANIMATION_INTERVAL)
		_surface.set_shader_parameter("water_time", _anim_time)
		queue_redraw()


func setup(model: DeductionPuzzle) -> void:
	_motion.clear()
	logic = model as BridgesLogic
	_conflict_route = -1
	_last_island = 0
	if logic:
		_counts = logic.values.duplicate()
		_span_starts.resize(_counts.size())
		_shores.resize(_counts.size())
		_shores.fill(0)
		_setup_tiles(1, 1, Color("105471"))
		_surface.set_shader_parameter("side", logic.side)
	else:
		_tray.hide()
	super.setup(model)
	_sync_harbour_uniforms()
	_sync_animation_state()


func refresh(highlight_index := -1, hint_reason := "") -> void:
	if logic and _counts != logic.values:
		for i in _counts.size():
			if _counts[i] == logic.values[i]:
				continue
			var pair := logic.routes[i]
			var pose := _span_pose(i)
			if _selected == pair.x or _selected == pair.y:
				_shores[i] = int(_selected == pair.y)
			if _counts[i] == 0 and _motion.progress(i) == 1.0:
				pose = Vector3(_shores[i], _shores[i], 0)
			_last_island = pair[_shores[i]]
			_span_starts[i] = pose
			_counts[i] = logic.values[i]
			_motion.play(0.11 if _counts[i] == 0 else 0.145, i)
	_stop_tracking()
	_hover = MISS
	_selected = -1
	_conflict_route = -1
	var reason := hint_reason
	if logic and highlight_index >= 0 and highlight_index < logic.values.size() and reason.is_empty():
		var count := logic.values[highlight_index]
		reason = ["Hint: leave this route empty.", "Hint: one bridge here.", "Hint: two bridges here."][count]
	super.refresh(highlight_index, reason)
	_sync_animation_state()


# Span endpoints in route coordinates, plus the separation of a double deck.
func _span_pose(index: int) -> Vector3:
	var shore := _shores[index]
	var end := Vector3(shore, shore, 0) if _counts[index] == 0 else Vector3(0, 1, _counts[index] - 1)
	return _span_starts[index].lerp(end, BoardMotion.ease_out(_motion.progress(index)))


func play_solution() -> void:
	# Follow built spans from the last island, not proximity across open water.
	_hops.resize(logic.points.size())
	_hops.fill(-1)
	_hops[_last_island] = 0
	var queue := [_last_island]
	var cursor := 0
	while cursor < queue.size():
		var island: int = queue[cursor]
		cursor += 1
		for route: int in logic.incident[island]:
			var pair := logic.routes[route]
			var other := pair.y if island == pair.x else pair.x
			if logic.values[route] > 0 and _hops[other] < 0:
				_hops[other] = _hops[island] + 1
				queue.append(other)
	_max_hops = _hops[queue.back()]
	_motion.play(0.46, -1)


func _notification(what: int) -> void:
	if _lost_input_focus(what) or what == NOTIFICATION_EXIT_TREE:
		_stop_tracking()
		if what == NOTIFICATION_EXIT_TREE:
			set_process(false)
	elif (what == NOTIFICATION_ENTER_TREE or what == NOTIFICATION_VISIBILITY_CHANGED) and is_node_ready():
		_sync_settings()


func _stop_tracking() -> void:
	if _pressed.x >= 0:
		DragEffect.unsuppress()
	_pressed = MISS
	queue_redraw()


func _set_hover(hit: Vector2i) -> void:
	if _hover != hit:
		_hover = hit
		queue_redraw()


func _center(island: int, grid: Rect2) -> Vector2:
	var gap := grid.size.x / (logic.side + 0.8)
	return grid.position + (Vector2(logic.points[island]) + Vector2.ONE * 0.9) * gap


# An island hit has x set, a route hit has y set. At an intersection,
# prefer a built bridge so it can always be removed.
func _hit(pos: Vector2) -> Vector2i:
	var grid := grid_rect()
	if not grid.has_point(pos):
		return MISS
	var gap := grid.size.x / (logic.side + 0.8)
	for i in logic.points.size():
		if pos.distance_to(_center(i, grid)) < gap * 0.52:
			return Vector2i(i, -1)
	var best := -1
	var distance := gap * 0.42
	for i in logic.routes.size():
		var pair := logic.routes[i]
		var a := _center(pair.x, grid)
		var b := _center(pair.y, grid)
		var d := pos.distance_to(Geometry2D.get_closest_point_to_segment(pos, a, b))
		if d < distance or (is_equal_approx(d, distance) and logic.values[i] > 0):
			best = i
			distance = d
	return Vector2i(-1, best)


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventKey:
		_selected = -1
		_conflict_route = -1
		handle_link_key(event, _cycle)
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event.index != 0:
			return
	elif event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	elif not event is InputEventMouseMotion:
		return
	var hit := _hit(event.position)
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if event.canceled:
			_stop_tracking()
		elif event.pressed:
			_pressed = hit
			_pointer = event.position
			if _pressed.x >= 0:
				DragEffect.suppress()
			queue_redraw()
		else:
			var start := _pressed
			_stop_tracking()
			if start.x >= 0 and hit.x >= 0:
				if start.x != hit.x:
					_selected = start.x
				_island(hit.x)
			elif hit.y >= 0 and start == hit:
				_cycle(hit.y)
	elif _pressed.x >= 0:
		_pointer = event.position
		queue_redraw()
	elif event is InputEventMouseMotion:
		_set_hover(hit)
	accept_event()


func _island(index: int) -> void:
	highlight = -1
	_conflict_route = -1
	if _selected == index:
		_selected = -1
		set_notice("")
	elif _selected < 0:
		_selected = index
		set_notice("Choose a neighbor. This island has %d of %d bridges." % [
				logic.count_at(index), logic.needs[index]])
	else:
		var pair := Vector2i(mini(_selected, index), maxi(_selected, index))
		var route := logic.routes.find(pair)
		if route < 0:
			set_notice("Choose the next island in the same row or column.")
		else:
			_cycle(route)


func _cycle(index: int) -> void:
	var count := logic.values[index]
	if logic.can_set(index, count + 1):
		_conflict_route = -1
		move_requested.emit(index, count + 1)
	elif count > 0:
		_conflict_route = -1
		move_requested.emit(index, 0)
	elif logic.blocked(index):
		_conflict_route = index
		set_notice("Bridges can’t cross. Remove the other route first.", "text_error")
	else:
		_conflict_route = index
		set_notice("An island is full. Tap an existing bridge to change it.", "text_error")


func _ensure_contrast_ink(preferred: Color, bg: Color, min_ratio: float = 7.0) -> Color:
	var tint := 0.7 if AppTheme.uses_glow() else 1.0
	var bg_eff := Color(bg.r * tint, bg.g * tint, bg.b * tint)
	var pref := preferred.clamp()
	var pref_eff := Color(pref.r * tint, pref.g * tint, pref.b * tint)
	if ThemePalette.contrast_ratio(pref_eff, bg_eff) >= min_ratio:
		return pref
	var dark_ink := Color("071022")
	var light_ink := Color("f6fbff")
	var dark_c := ThemePalette.contrast_ratio(Color(dark_ink.r * tint, dark_ink.g * tint, dark_ink.b * tint), bg_eff)
	var light_c := ThemePalette.contrast_ratio(Color(light_ink.r * tint, light_ink.g * tint, light_ink.b * tint), bg_eff)
	return dark_ink if dark_c >= light_c else light_ink


func _palette() -> Dictionary:
	var custom := AppTheme.palette.is_custom()
	var accent := AppTheme.custom_color("text_secondary", GOLD)
	var error_col := AppTheme.custom_color("text_error", Color("ff5c77"))
	var guide_base := AppTheme.custom_color("text_primary", Color("8ce3eb6e"))

	if custom:
		var paper := AppTheme.get_color("cell_background").clamp()
		var primary := AppTheme.get_color("text_primary").clamp()
		var secondary := AppTheme.get_color("text_secondary").clamp()
		var pier_face: Color
		var pier_plinth: Color
		var pier_rim: Color
		var satisfied_face: Color
		var selected_face: Color
		var deck_fill: Color
		var deck_lit: Color
		var deck_outline: Color
		var deck_plank: Color
		var deck_cable: Color
		var foam_col: Color

		if AppTheme.is_dark:
			pier_face = Color("f6fbff").lerp(primary, 0.08)
			pier_plinth = paper.lerp(primary, 0.25).darkened(0.18)
			pier_rim = primary.lerp(Color("d8eef5"), 0.35)
			satisfied_face = secondary.lerp(Color("ffffff"), 0.72)
			selected_face = primary.lerp(Color("fff8e6"), 0.56)
			deck_fill = Color("edf3f7").lerp(primary, 0.20)
			deck_lit = Color("ffffff")
			deck_outline = Color("050b18")
			deck_plank = deck_outline.lerp(primary, 0.28)
			deck_cable = Color("ffffff")
			foam_col = primary.lerp(Color("d4f6ff"), 0.55)
		else:
			pier_face = paper.lerp(Color("ebeae2"), 0.60)
			pier_face = Color(minf(pier_face.r, 0.90), minf(pier_face.g, 0.90), minf(pier_face.b, 0.89))
			pier_plinth = primary.lerp(Color("3b4f66"), 0.45)
			pier_rim = primary.lerp(Color("c4d0de"), 0.42)
			satisfied_face = secondary.lerp(Color("eef4f2"), 0.66)
			selected_face = Color("f7d98e").lerp(secondary, 0.10)
			deck_fill = Color("f0e0bc")
			deck_lit = Color("fbf1d8")
			deck_outline = primary.darkened(0.35)
			deck_plank = Color("7b5a34")
			deck_cable = Color("fffaf0")
			foam_col = Color("e4f5fc")

		var pier_ink := _ensure_contrast_ink(primary if not AppTheme.is_dark else Color("000000"), pier_face, 8.0)
		var satisfied_ink := _ensure_contrast_ink(Color("000000") if AppTheme.is_dark else Color("081224"), satisfied_face, 7.5)
		var selected_ink := _ensure_contrast_ink(Color("000000") if AppTheme.is_dark else Color("081224"), selected_face, 7.5)
		var badge_bg := Color("0a172b")
		var badge_fg := _ensure_contrast_ink(secondary.lerp(Color("ffffff"), 0.35), badge_bg, 6.5)
		var dark_accent := ThemePalette.is_dark_color(accent)
		var hint_backing := Color("f4f8fc") if dark_accent else deck_outline
		var hint_badge_bg := Color("f4f8fc") if dark_accent else badge_bg
		var hint_mark := _ensure_contrast_ink(accent, hint_badge_bg, 6.0)
		return {
			"accent": accent,
			"hint_backing": hint_backing,
			"hint_badge_bg": hint_badge_bg,
			"hint_mark": hint_mark,
			"error": error_col,
			"guide": Color(guide_base.r, guide_base.g, guide_base.b, 0.48),
			"guide_lit": Color(guide_base.r, guide_base.g, guide_base.b, 0.92),
			"pier_face": pier_face,
			"pier_hover": pier_face.lerp(Color("ffffff"), 0.22),
			"pier_plinth": pier_plinth,
			"pier_rim": pier_rim,
			"pier_ink": pier_ink,
			"satisfied_face": satisfied_face,
			"satisfied_rim": secondary,
			"satisfied_ink": satisfied_ink,
			"selected_face": selected_face,
			"selected_ink": selected_ink,
			"badge_bg": badge_bg,
			"badge_fg": badge_fg,
			"deck_fill": deck_fill,
			"deck_lit": deck_lit,
			"deck_outline": deck_outline,
			"deck_plank": Color(deck_plank.r, deck_plank.g, deck_plank.b, 0.56),
			"deck_cable": deck_cable,
			"shadow": Color(0.01, 0.04, 0.10, 0.48),
			"foam": foam_col,
		}

	if AppTheme.is_neon:
		# Calibrated for WorldEnvironment ACES + MenuStyle.content_tint (0.7) -> zero bloom washout.
		return {
			"accent": Color("ffd470"),
			"hint_backing": Color("050d1c"),
			"hint_badge_bg": Color("050d1c"),
			"hint_mark": Color("ffd470"),
			"error": Color("ff5c78"),
			"guide": Color("7fe8f268"),
			"guide_lit": Color("9cfaf0ee"),
			"pier_face": Color("f4feff"),
			"pier_hover": Color("ffffff"),
			"pier_plinth": Color("1f6f80"),
			"pier_rim": Color("7ddae6"),
			"pier_ink": Color("000000"),
			"satisfied_face": Color("a6ffea"),
			"satisfied_rim": Color("4ff2cd"),
			"satisfied_ink": Color("000000"),
			"selected_face": Color("ffe394"),
			"selected_ink": Color("000000"),
			"badge_bg": Color("050f20"),
			"badge_fg": Color("86ffe6"),
			"deck_fill": Color("a8faee"),
			"deck_lit": Color("defffb"),
			"deck_outline": Color("050f21"),
			"deck_plank": Color("144e638c"),
			"deck_cable": Color("eafffd"),
			"shadow": Color(0.01, 0.05, 0.12, 0.52),
			"foam": Color("8ff7fa"),
		}

	if AppTheme.is_dark:
		return {
			"accent": GOLD,
			"hint_backing": Color("08182b"),
			"hint_badge_bg": Color("0a182e"),
			"hint_mark": GOLD,
			"error": Color("ff667f"),
			"guide": Color("8cdde662"),
			"guide_lit": Color("a4f5e8eb"),
			"pier_face": Color("dce8e3"),
			"pier_hover": Color("eef6f3"),
			"pier_plinth": Color("246375"),
			"pier_rim": Color("89ccd6"),
			"pier_ink": Color("071224"),
			"satisfied_face": Color("78ebc8"),
			"satisfied_rim": Color("46d8b0"),
			"satisfied_ink": Color("061120"),
			"selected_face": Color("f6ce74"),
			"selected_ink": Color("071120"),
			"badge_bg": Color("0a182e"),
			"badge_fg": Color("7ef5d4"),
			"deck_fill": Color("ead29e"),
			"deck_lit": Color("faecc6"),
			"deck_outline": Color("08182b"),
			"deck_plank": Color("6b4c2d8a"),
			"deck_cable": Color("f9edd0"),
			"shadow": Color(0.01, 0.05, 0.12, 0.46),
			"foam": Color("9ff2f8"),
		}

	# Light mode: sunlit coastal harbour with limestone piers and warm timber spans.
	return {
		"accent": Color("ffb732"),
		"hint_backing": Color("0b1f34"),
		"hint_badge_bg": Color("0b1c30"),
		"hint_mark": Color("ffca52"),
		"error": Color("e02c4d"),
		"guide": Color("dff8ff7a"),
		"guide_lit": Color("ffffffeb"),
		"pier_face": Color("eae5d5"),
		"pier_hover": Color("f4f0e4"),
		"pier_plinth": Color("5b656e"),
		"pier_rim": Color("c4b9a0"),
		"pier_ink": Color("091529"),
		"satisfied_face": Color("7de8c5"),
		"satisfied_rim": Color("18ad7c"),
		"satisfied_ink": Color("061622"),
		"selected_face": Color("f5cc6d"),
		"selected_ink": Color("091529"),
		"badge_bg": Color("0b1c30"),
		"badge_fg": Color("88f7d4"),
		"deck_fill": Color("efd399"),
		"deck_lit": Color("faebc4"),
		"deck_outline": Color("0b1f34"),
		"deck_plank": Color("82582c8c"),
		"deck_cable": Color("fbf2dc"),
		"shadow": Color(0.02, 0.09, 0.18, 0.42),
		"foam": Color("e6fbff"),
	}


func _draw() -> void:
	if not logic:
		return
	var grid := grid_rect()
	var unit := grid.size.x / 480.0
	if unit < 0.05:
		return
	var gap := grid.size.x / (logic.side + 0.8)
	var radius := gap * (0.4 if logic.side <= 7 else 0.44)
	var route_unit := minf(unit, gap / 56.0)
	var pal := _palette()

	_draw_island_water_ripples(grid, radius, pal)
	for i in logic.routes.size():
		if logic.values[i] == 0:
			_draw_route(i, grid, route_unit, radius, pal)
	for i in logic.routes.size():
		if logic.values[i] > 0:
			_draw_route(i, grid, route_unit, radius, pal)
	if _motion.progress(-1) < 1.0:
		var wave := _motion.progress(-1) * (_max_hops + 2)
		for i in logic.routes.size():
			if logic.values[i] == 0:
				continue
			var pair := logic.routes[i]
			var phase := wave - minf(_hops[pair.x], _hops[pair.y])
			if phase > 0.0 and phase < 2.0:
				var reverse := _hops[pair.y] < _hops[pair.x]
				var a := _center(pair.y if reverse else pair.x, grid)
				var b := _center(pair.x if reverse else pair.y, grid)
				var tail := a.lerp(b, maxf(0.0, phase - 1.0))
				var head := a.lerp(b, minf(phase, 1.0))
				draw_line(tail, head, Color(pal["accent"], 0.65), route_unit * 14.0, true)
				draw_line(tail, head, Color.WHITE, route_unit * 3.0, true)
				draw_circle(head, route_unit * 6.0, Color.WHITE, true, -1, true)
	_draw_keyboard_focus(grid, route_unit, radius, pal)
	_draw_drag_preview(grid, route_unit, radius, pal)
	for i in logic.points.size():
		_draw_island(i, _center(i, grid), radius, pal)


func _draw_island_water_ripples(grid: Rect2, radius: float, pal: Dictionary) -> void:
	var foam: Color = pal["foam"]
	var animate := not PlatformSettings.reduce_motion and mouse_filter != MOUSE_FILTER_IGNORE
	for i in logic.points.size():
		var center := _center(i, grid)
		var full := logic.count_at(i) == logic.needs[i]
		# Gentle coastal shallows foam collar around every pier base.
		draw_arc(center + Vector2(0.0, radius * 0.06), radius * 1.15, 0.0, TAU, 32,
				Color(foam.r, foam.g, foam.b, 0.24 if full else 0.14), maxf(1.0, radius * 0.055), true)
		if not full:
			continue
		if animate:
			# Two staggered expanding water ripples around satisfied piers.
			for wave_idx in 2:
				var phase := fmod(_anim_time * 0.42 + float(i) * 0.37 + float(wave_idx) * 0.5, 1.0)
				var ripple_r := lerpf(radius * 1.16, radius * 1.62, phase)
				var fade := sin(phase * PI) * (1.0 - phase * 0.35)
				var col := Color(foam.r, foam.g, foam.b, fade * 0.44)
				draw_arc(center + Vector2(0.0, radius * 0.04), ripple_r, 0.0, TAU, 36,
						col, maxf(1.0, radius * 0.065 * (1.0 - phase * 0.35)), true)
		else:
			# Calm static ripple ring under Reduce Motion or replay preview.
			draw_arc(center + Vector2(0.0, radius * 0.04), radius * 1.28, 0.0, TAU, 32,
					Color(foam.r, foam.g, foam.b, 0.30), maxf(1.0, radius * 0.055), true)


func _draw_route(index: int, grid: Rect2, unit: float, radius: float, pal: Dictionary) -> void:
	var pair := logic.routes[index]
	var a := _center(pair.x, grid)
	var b := _center(pair.y, grid)
	var count := logic.values[index]
	var hinted := index == highlight
	var conflict := index == _conflict_route
	var lit := pair.x == _selected or pair.y == _selected or index == _hover.y
	var blocked_empty := count == 0 and logic.blocked(index)
	var accent: Color = pal["accent"]
	var err: Color = pal["error"]

	if count == 0:
		var show_conflict := conflict or (blocked_empty and (lit or (has_focus(true) and keyboard_link == index)))
		var guide_col: Color = pal["guide_lit"] if lit else pal["guide"]
		var guide_backing: Color = pal["deck_outline"]
		if hinted:
			guide_col = accent
			guide_backing = pal["hint_backing"]
		elif show_conflict:
			guide_col = err
			guide_backing = Color("f4f8fc") if ThemePalette.is_dark_color(err) else pal["deck_outline"]
		var dash_w := (5.0 if (hinted or show_conflict) else (4.0 if lit else 2.4)) * unit
		if hinted or show_conflict or lit:
			draw_dashed_line(a, b, guide_backing, dash_w + 3.0 * unit, 7.0 * unit)
		draw_dashed_line(a, b, guide_col, dash_w, 7.0 * unit)
		if hinted:
			var mid := (a + b) * 0.5
			draw_circle(mid, 12.5 * unit, pal["hint_badge_bg"], true, -1, true)
			draw_arc(mid, 12.5 * unit, 0.0, TAU, 24, accent, maxf(1.5, 2.2 * unit), true)
			_draw_mark(mid, 40.0 * unit, pal["hint_mark"])
		elif show_conflict:
			var mid := (a + b) * 0.5
			var mark_ink := MenuStyle.on_accent(err)
			draw_circle(mid, 11.2 * unit, guide_backing, true, -1, true)
			draw_circle(mid, 9.4 * unit, err, true, -1, true)
			_draw_mark(mid, 32.0 * unit, mark_ink)
		if _motion.progress(index) >= 1.0:
			return

	var separation := float(count - 1)
	if _motion.progress(index) < 1.0:
		var pose := _span_pose(index)
		if pose.y - pose.x < 0.001:
			return
		var span := b - a
		b = a + span * pose.y
		a += span * pose.x
		separation = pose.z
		count = 2 if separation > 0.02 else 1

	var dir := a.direction_to(b)
	var normal := dir.orthogonal() * unit
	var shadow_offset := Vector2(2.2, 5.0) * unit
	var outer_w := lerpf(12.2, 8.8, separation) * unit
	var deck_w := lerpf(8.4, 5.8, separation) * unit
	var spacing := 15.5 * separation
	var deck_col: Color = accent if hinted else (err if conflict else (pal["deck_lit"] if lit else pal["deck_fill"]))
	var outline_col: Color = pal["deck_outline"]
	var plank_col: Color = pal["deck_plank"]
	var cable_col: Color = pal["deck_cable"]

	# 1. Cast shadows onto the harbour water below each span.
	for k in count:
		var offset := normal * (k - (count - 1) * 0.5) * spacing
		draw_line(a + offset + shadow_offset, b + offset + shadow_offset,
				pal["shadow"], outer_w * 1.10, true)

	# 2. Suspension spans: dark structural outline, timber deck, cross-ties, top cable rail, and pier bollards.
	var span_len := a.distance_to(b)
	var anchor_dist := minf(radius * 1.12, span_len * 0.42)
	var rail_shift := dir.orthogonal() * (deck_w * 0.34)
	if rail_shift.y > 0.0:
		rail_shift = -rail_shift
	for k in count:
		var offset := normal * (k - (count - 1) * 0.5) * spacing
		var start := a + offset
		var end := b + offset
		if hinted or conflict:
			var halo_col: Color = accent if hinted else err
			draw_line(start, end, outline_col, outer_w + 5.2 * unit, true)
			draw_line(start, end, halo_col, outer_w + 2.6 * unit, true)
		draw_line(start, end, outline_col, outer_w, true)
		draw_line(start, end, deck_col, deck_w, true)
		draw_dashed_line(start, end, plank_col, deck_w * 0.82, maxf(2.5, 4.2 * unit))
		# Crisp suspension handrail cable highlight along upper/left deck lip.
		draw_line(start + rail_shift, end + rail_shift,
				Color(cable_col.r, cable_col.g, cable_col.b, 0.72), maxf(1.0, 1.35 * unit), true)
		# Pier anchorage bollards where each span meets the stone piers.
		var bollard_r := maxf(1.8, (3.2 if count == 1 else 2.4) * unit)
		for anchor: Vector2 in [start + dir * anchor_dist, end - dir * anchor_dist]:
			draw_circle(anchor, bollard_r + 1.0 * unit, outline_col, true, -1, true)
			draw_circle(anchor, bollard_r, cable_col, true, -1, true)


func _draw_keyboard_focus(grid: Rect2, unit: float, radius: float, pal: Dictionary) -> void:
	if not has_focus(true) or logic.is_completed:
		return
	if keyboard_link < 0 or keyboard_link >= logic.routes.size():
		return
	var pair := logic.routes[keyboard_link]
	var a := _center(pair.x, grid)
	var b := _center(pair.y, grid)
	var blocked := logic.values[keyboard_link] == 0 and logic.blocked(keyboard_link)
	var focus_col: Color = pal["error"] if blocked else pal["accent"]
	var backing: Color = Color("f4f8fc") if ThemePalette.is_dark_color(focus_col) else pal["deck_outline"]
	draw_dashed_line(a, b, backing, 8.4 * unit, 10.0 * unit)
	draw_dashed_line(a, b, focus_col, 4.8 * unit, 10.0 * unit)
	for endpoint: int in [pair.x, pair.y]:
		var c := _center(endpoint, grid)
		draw_arc(c, radius * 1.24, 0.0, TAU, 32, backing, maxf(2.4, radius * 0.14), true)
		draw_arc(c, radius * 1.24, 0.0, TAU, 32, focus_col, maxf(1.5, radius * 0.085), true)


func _draw_drag_preview(grid: Rect2, unit: float, radius: float, pal: Dictionary) -> void:
	if _pressed.x < 0:
		return
	var start := _center(_pressed.x, grid)
	var end := _pointer.clamp(grid.position, grid.end)
	if start.distance_to(end) <= radius:
		return
	var preview_col: Color = pal["accent"]
	var show_error := false
	var target := _hit(_pointer).x
	if target >= 0 and target != _pressed.x:
		end = _center(target, grid)
		var pair := Vector2i(mini(_pressed.x, target), maxi(_pressed.x, target))
		var route := logic.routes.find(pair)
		if route < 0:
			preview_col = pal["error"]
			show_error = true
		else:
			var count := logic.values[route]
			if not logic.can_set(route, count + 1) and count == 0:
				preview_col = pal["error"]
				show_error = true
			var target_backing: Color = Color("f4f8fc") if ThemePalette.is_dark_color(preview_col) else pal["deck_outline"]
			draw_arc(end, radius * 1.24, 0.0, TAU, 32, target_backing, maxf(2.4, radius * 0.14), true)
			draw_arc(end, radius * 1.24, 0.0, TAU, 32, preview_col, maxf(1.6, radius * 0.09), true)
	var line_backing: Color = Color("f4f8fc") if ThemePalette.is_dark_color(preview_col) else pal["deck_outline"]
	draw_dashed_line(start, end, line_backing, 8.0 * unit, 9.5 * unit)
	draw_dashed_line(start, end, preview_col, 4.8 * unit, 9.5 * unit)
	if show_error:
		var mid := (start + end) * 0.5
		draw_circle(mid, 10.5 * unit, line_backing, true, -1, true)
		draw_circle(mid, 8.8 * unit, pal["error"], true, -1, true)
		_draw_mark(mid, 30.0 * unit, MenuStyle.on_accent(pal["error"]))


func _draw_island(index: int, center: Vector2, radius: float, pal: Dictionary) -> void:
	var full := logic.count_at(index) == logic.needs[index]
	var selected := index == _selected or index == _pressed.x
	var hinted := highlight >= 0 and logic.incident[index].has(highlight)
	var accent: Color = pal["accent"]

	var face: Color = pal["satisfied_face"] if full else pal["pier_face"]
	var ink: Color = pal["satisfied_ink"] if full else pal["pier_ink"]
	if selected:
		face = pal["selected_face"]
		ink = pal["selected_ink"]
	elif index == _hover.x:
		face = face.lerp(pal["pier_hover"], 0.55)
		ink = _ensure_contrast_ink(ink, face, 7.5)

	# 1. Grounded harbour water drop shadow & sculpted stone pier plinth.
	var shadow_center := center + Vector2(radius * 0.05, radius * 0.16)
	draw_circle(shadow_center, radius * 1.19, pal["shadow"], true, -1, true)
	draw_circle(center + Vector2(0.0, radius * 0.11), radius * 1.05, pal["pier_plinth"], true, -1, true)

	# 2. Outer stone collar ring & high-contrast sculpted pier cap.
	var rim_col: Color = pal["satisfied_rim"] if full else pal["pier_rim"]
	draw_circle(center, radius * 1.05, pal["deck_outline"], true, -1, true)
	draw_circle(center, radius * 0.99, rim_col, true, -1, true)
	draw_circle(center, radius * 0.89, face, true, -1, true)

	# 3. Directional radial rim bevel highlight (kept outside inner 0.78*r so numeral core stays razor-clean).
	var bevel_r := radius * 0.84
	var bevel_w := maxf(1.0, radius * 0.055)
	draw_arc(center, bevel_r, -PI * 0.88, -PI * 0.12, 20, Color(1.0, 1.0, 1.0, 0.36), bevel_w, true)
	draw_arc(center, bevel_r, PI * 0.12, PI * 0.88, 20, Color(0.02, 0.08, 0.16, 0.16), bevel_w, true)

	# 4. Non-color double-ring collar cue on satisfied piers.
	if full:
		draw_arc(center, radius * 1.08, 0.0, TAU, 32, pal["satisfied_rim"], maxf(1.4, radius * 0.065), true)

	# 5. High-contrast selection or hint beacon ring.
	if selected or hinted:
		draw_arc(center, radius * 1.24, 0.0, TAU, 36, pal["hint_backing"], maxf(2.8, radius * 0.165), true)
		draw_arc(center, radius * 1.24, 0.0, TAU, 36, accent, maxf(1.8, radius * 0.10), true)

	# 6. Bold, ultra-high-contrast pier numeral (WCAG >= 4.5:1 across all 5 palettes + monochrome).
	var font_size := maxi(10, roundi(radius * 1.16))
	var baseline := (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5
	var text_pos := center + Vector2(-radius, baseline)
	var text := str(logic.needs[index])
	if AppTheme.uses_glow():
		draw_string_outline(_bold, text_pos, text, HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, font_size, 1, ink)
	draw_string(_bold, text_pos, text, HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, font_size, ink)

	# 7. Crisp satisfied checkmark seal badge (shape cue for colorblind/monochrome play).
	if full:
		var badge := center + Vector2(0.72, 0.72) * radius
		var badge_r := radius * 0.37
		draw_circle(badge, badge_r + maxf(1.0, radius * 0.045), pal["badge_fg"], true, -1, true)
		draw_circle(badge, badge_r, pal["badge_bg"], true, -1, true)
		var check := PackedVector2Array([
			badge + Vector2(-0.18, -0.01) * radius,
			badge + Vector2(-0.04, 0.13) * radius,
			badge + Vector2(0.18, -0.13) * radius,
		])
		draw_polyline(check, pal["badge_fg"], maxf(1.5, radius * 0.105), true)

