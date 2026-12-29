class_name NumberPathBoard
extends GlassBoard

## Number Path grid UI.
## Draws the grid, checkpoints, barriers, current path, and handles drag input.
## Emits signals for cell transitions; all rule validation stays in NumberPathLogic.

signal path_cell_entered(cell: Vector2i)
signal path_drag_released()
signal path_drag_started(cell: Vector2i)

var grid_width: int = 5
var grid_height: int = 5
var checkpoints: Array[Dictionary] = []   # [{x, y, n}]
var barriers: Array[Dictionary] = []      # [{r, c, dir}]

## The current path cells (display only — set from outside via set_path).
var _path: Array[Vector2i] = []
var _rings := BoardMotion.new(self)
var _ring_starts: Dictionary[int, float] = {}
var _visited: Dictionary[int, bool] = {}

## Drag state
var _dragging: bool = false
var _last_drag_cell: Vector2i = Vector2i(-1, -1)

# Highlights
var _contradiction_cells: Array[Vector2i] = []
var _hint_cell: Vector2i = Vector2i(-1, -1)

const SURFACE_SHADER := preload("res://scripts/number_path/number_path_surface.gdshader")
const PULSE_INTERVAL := 1.0 / 30.0

# Drawing constants
const PATH_WIDTH_RATIO := 0.30
const CHECKPOINT_RADIUS_RATIO := 0.34
const CHECKPOINT_RADIUS_LARGE_RATIO := 0.40

# User-configurable Number Path visual rules (registered with GameRulesRegistry)
const GAME_ID := "number_path"
const RULE_CHECKPOINT_STYLE := "checkpoint_style"
const RULE_NUMBER_SIZE := "number_size"
const CHECKPOINT_STYLES := ["auto", "high_contrast", "dark_core", "solid_fill"]
const NUMBER_SIZES := ["normal", "large"]
const DEFAULT_RULES := {
	RULE_CHECKPOINT_STYLE: "auto",
	RULE_NUMBER_SIZE: "normal",
}

## Optional per-instance overrides (used by tests and visual verification).
var _checkpoint_style_override: String = ""
var _number_size_override: String = ""

## Active head pulse state (runs at 30 Hz ONLY during active interactive drag; zero idle redraws when static).
var _pulse_time: float = 0.0
var _pulse_accum: float = 0.0
var _step_ripple: float = 0.0


func _init() -> void:
	super(SURFACE_SHADER)
	set_process(false)


func _ready() -> void:
	super()
	GameRulesRegistry.register_rules(GAME_ID, DEFAULT_RULES)
	if not GameRulesRegistry.rule_changed.is_connected(_on_rule_changed):
		GameRulesRegistry.rule_changed.connect(_on_rule_changed)
	if not PlatformSettings.settings_changed.is_connected(_sync_motion_state):
		PlatformSettings.settings_changed.connect(_sync_motion_state)
	_sync_motion_state()


func _exit_tree() -> void:
	if GameRulesRegistry.rule_changed.is_connected(_on_rule_changed):
		GameRulesRegistry.rule_changed.disconnect(_on_rule_changed)
	if PlatformSettings.settings_changed.is_connected(_sync_motion_state):
		PlatformSettings.settings_changed.disconnect(_sync_motion_state)
	_stop_pulse_animation()


func _notification(what: int) -> void:
	if _lost_input_focus(what):
		_end_drag()
		_stop_pulse_animation()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready():
		if not is_visible_in_tree():
			_end_drag()
			_stop_pulse_animation()
		else:
			_sync_motion_state()


func _apply_glass_theme() -> void:
	super()
	var custom := AppTheme.palette.is_custom()
	var dark := AppTheme.is_dark
	var glow := AppTheme.uses_glow()
	var rim := AppTheme.get_color("grid_line_thick").clamp()
	var frame_fill: Color
	var frame_border: Color
	var frame_shadow: Color
	if custom:
		frame_fill = AppTheme.get_color("background")
		frame_border = rim
		frame_shadow = Color(rim, 0.20) if glow else Color("080d1a48")
	elif glow:
		frame_fill = Color("061124")
		frame_border = Color("34c4dc")
		frame_shadow = Color("1bd2eb2e")
	elif dark:
		frame_fill = Color("0e1726")
		frame_border = Color("5a7b9f")
		frame_shadow = Color("04071072")
	else:
		frame_fill = Color("c5d0df")
		frame_border = Color("536884")
		frame_shadow = Color("1a283d46")

	var frame := MenuStyle.panel(frame_fill, 14, frame_border)
	frame.set_border_width_all(2)
	frame.set_expand_margin_all(5)
	frame.shadow_color = frame_shadow
	frame.shadow_size = 12
	frame.shadow_offset = Vector2.ZERO if glow else Vector2(0, 5)
	_tray.add_theme_stylebox_override("panel", frame)
	_surface.set_shader_parameter("dark_mode", dark)
	_surface.set_shader_parameter("uses_glow", glow)
	self_modulate = MenuStyle.content_tint()
	queue_redraw()


func _should_animate_head() -> bool:
	return _dragging \
			and not _path.is_empty() \
			and not PlatformSettings.reduce_motion \
			and mouse_filter != MOUSE_FILTER_IGNORE \
			and is_inside_tree() \
			and is_visible_in_tree()


func _sync_motion_state() -> void:
	var active := _should_animate_head()
	set_process(active)
	if not active:
		_pulse_time = 0.0
		_pulse_accum = 0.0
		_step_ripple = 0.0
	queue_redraw()


func _stop_pulse_animation() -> void:
	set_process(false)
	_pulse_time = 0.0
	_pulse_accum = 0.0
	_step_ripple = 0.0


func _process(delta: float) -> void:
	if not _should_animate_head():
		_stop_pulse_animation()
		queue_redraw()
		return
	_pulse_time = fmod(_pulse_time + delta, 1000.0)
	if _step_ripple > 0.0:
		_step_ripple = maxf(0.0, _step_ripple - delta * 3.4)
	_pulse_accum += delta
	if _pulse_accum >= PULSE_INTERVAL:
		_pulse_accum = fmod(_pulse_accum, PULSE_INTERVAL)
		queue_redraw()


func _on_rule_changed(game_id: String, _key: String) -> void:
	if game_id == GAME_ID:
		queue_redraw()


func set_checkpoint_style(style: String) -> void:
	_checkpoint_style_override = style
	queue_redraw()


func set_number_size(number_size: String) -> void:
	_number_size_override = number_size
	queue_redraw()


func get_active_checkpoint_style() -> String:
	if not _checkpoint_style_override.is_empty():
		return _checkpoint_style_override
	return str(GameRulesRegistry.get_rule(GAME_ID, RULE_CHECKPOINT_STYLE, "auto"))


func get_active_number_size() -> String:
	if not _number_size_override.is_empty():
		return _number_size_override
	return str(GameRulesRegistry.get_rule(GAME_ID, RULE_NUMBER_SIZE, "normal"))


static func get_checkpoint_radius_ratio(number_size: String) -> float:
	return CHECKPOINT_RADIUS_LARGE_RATIO if number_size == "large" else CHECKPOINT_RADIUS_RATIO


func get_checkpoint_radius() -> float:
	return _get_cell_size() * get_checkpoint_radius_ratio(get_active_number_size())


func setup(w: int, h: int, cps: Array[Dictionary], bs: Array[Dictionary]) -> void:
	_rings.clear()
	_ring_starts.clear()
	_visited.clear()
	grid_width = w
	grid_height = h
	if w > 0 and h > 0:
		_setup_tiles(w, h, Color("133b59"))
	else:
		_tray.hide()
	checkpoints = cps
	barriers = bs
	_path = []
	_dragging = false
	_contradiction_cells = []
	_hint_cell = Vector2i(-1, -1)
	_stop_pulse_animation()
	queue_redraw()


func set_path(path: Array[Vector2i], animate := true) -> void:
	var prev_size := _path.size()
	_path = path.duplicate()
	_sync_rings(animate)
	if _dragging and _path.size() != prev_size and not PlatformSettings.reduce_motion and mouse_filter != MOUSE_FILTER_IGNORE:
		_step_ripple = 1.0
	_sync_motion_state()


func extend_path(cell: Vector2i) -> void:
	_path.append(cell)
	_sync_rings(true)
	if _dragging and not PlatformSettings.reduce_motion and mouse_filter != MOUSE_FILTER_IGNORE:
		_step_ripple = 1.0
	_sync_motion_state()


func truncate_path(length: int) -> void:
	while _path.size() > length:
		_path.pop_back()
	_sync_rings(true)
	_sync_motion_state()


func _sync_rings(animate: bool) -> void:
	if not animate:
		_rings.clear()
	for cp in checkpoints:
		var number := int(cp.get("n", 0))
		var visited := _path.has(Vector2i(cp.get("x", 0), cp.get("y", 0)))
		if visited != _visited.get(number, false):
			_ring_starts[number] = _ring_fraction(number)
			_visited[number] = visited
			if animate:
				_rings.play(0.18, number)


func _ring_fraction(number: int) -> float:
	var target := 1.0 if _visited.get(number, false) else 0.0
	return lerpf(_ring_starts.get(number, 0.0), target, BoardMotion.ease_out(_rings.progress(number)))


func flash_contradiction(cells: Array[Vector2i]) -> void:
	_contradiction_cells = cells.duplicate()
	_hint_cell = Vector2i(-1, -1)
	queue_redraw()
	# Auto-clear after 1.5 s
	var t := create_tween()
	t.tween_interval(1.5)
	t.tween_callback(func() -> void:
		_contradiction_cells = []
		queue_redraw()
	)


func flash_hint(cell: Vector2i) -> void:
	_hint_cell = cell
	queue_redraw()
	var t := create_tween()
	t.tween_interval(0.8)
	t.tween_callback(func() -> void:
		_hint_cell = Vector2i(-1, -1)
		queue_redraw()
	)


func flash_all(_color: Color, _duration: float) -> void:
	if PlatformSettings.reduce_motion or mouse_filter == MOUSE_FILTER_IGNORE:
		return
	var original_modulate := modulate
	modulate = Color(1.16, 1.10, 0.88)
	var t := create_tween()
	t.tween_interval(_duration)
	t.tween_callback(func() -> void: modulate = original_modulate)


# --- Input ---

func _gui_input(event: InputEvent) -> void:
	if mouse_filter == MOUSE_FILTER_IGNORE:
		return
	var is_touch := DisplayServer.is_touchscreen_available()

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_start_drag(st.position)
		else:
			_end_drag()
		accept_event()
		return

	if event is InputEventScreenDrag:
		if _dragging:
			_update_drag(event.position)
			accept_event()
		return

	if event is InputEventMouseButton and not is_touch:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_start_drag(mb.position)
			else:
				_end_drag()
			accept_event()
		return

	if event is InputEventMouseMotion and not is_touch:
		if _dragging:
			_update_drag(event.position)
			accept_event()
		return


func _start_drag(screen_pos: Vector2) -> void:
	if not grid_rect().has_point(screen_pos):
		return
	var cell := _pos_to_cell(screen_pos)
	_dragging = true
	_last_drag_cell = cell
	DragEffect.suppress()
	if not PlatformSettings.reduce_motion and mouse_filter != MOUSE_FILTER_IGNORE:
		_step_ripple = 1.0
	_sync_motion_state()
	path_drag_started.emit(cell)


func _update_drag(screen_pos: Vector2) -> void:
	var cell := _pos_to_cell(screen_pos)
	if cell == _last_drag_cell:
		return
	# Interpolate: if pointer skipped cells, walk each step
	var cells := _interpolate_cells(_last_drag_cell, cell)
	for c in cells:
		path_cell_entered.emit(c)
	_last_drag_cell = cell


func _end_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	DragEffect.unsuppress()
	_stop_pulse_animation()
	queue_redraw()
	path_drag_released.emit()


## Walk from 'from' to 'to' one step at a time along a single axis.
## Handles sparse pointer events (touch interpolation) for orthogonal moves only.
## Returns an empty array if the transition is diagonal (both axes differ),
## because a diagonal swipe cannot be decomposed into a valid orthogonal sequence.
func _interpolate_cells(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var dx := to.x - from.x
	var dy := to.y - from.y
	# Reject diagonal transitions outright — the caller should ignore this frame.
	if dx != 0 and dy != 0:
		return result
	var cur := from
	while cur != to:
		var cdx := to.x - cur.x
		var cdy := to.y - cur.y
		if abs(cdx) >= abs(cdy):
			cur.x += signi(cdx)
		else:
			cur.y += signi(cdy)
		result.append(cur)
	return result


# --- Coordinate helpers ---

func _get_cell_size() -> float:
	return grid_rect().size.x / grid_width


func _get_grid_origin() -> Vector2:
	return grid_rect().position


func _pos_to_cell(pos: Vector2) -> Vector2i:
	var origin := _get_grid_origin()
	var cell_size := _get_cell_size()
	var col := int((pos.x - origin.x) / cell_size)
	var row := int((pos.y - origin.y) / cell_size)
	col = clampi(col, 0, grid_width - 1)
	row = clampi(row, 0, grid_height - 1)
	return Vector2i(col, row)


func get_cell_center(col: int, row: int) -> Vector2:
	var cell_size := _get_cell_size()
	var origin := _get_grid_origin()
	return origin + Vector2((col + 0.5) * cell_size, (row + 0.5) * cell_size)


func screen_to_grid(local_pos: Vector2) -> Vector2i:
	return _pos_to_cell(local_pos)


# --- Drawing ---

func _visual_palette() -> Dictionary:
	var dark := AppTheme.is_dark
	var glow := AppTheme.uses_glow()
	var custom := AppTheme.palette.is_custom()

	var dot_col: Color
	var trail_pocket: Color
	var path_halo: Color
	var path_edge: Color
	var path_body: Color
	var path_mid: Color
	var path_core: Color
	var path_shadow := Color(0.0, 0.0, 0.0, 0.0)

	if custom:
		var tint := AppTheme.get_color("text_secondary").clamp()
		dot_col = AppTheme.custom_color("text_primary", Color("92e3ff8c"))
		trail_pocket = Color(tint.r, tint.g, tint.b, 0.16 if dark else 0.14)
		path_halo = Color(tint.r, tint.g, tint.b, 0.28 if dark else 0.22)
		path_edge = tint.darkened(0.56 if dark else 0.48)
		path_body = tint
		path_mid = tint.lightened(0.24)
		path_core = tint.lightened(0.62)
		if not dark:
			path_shadow = Color(path_edge.r, path_edge.g, path_edge.b, 0.22)
	elif dark:
		dot_col = Color("8de4ff66") if glow else Color("a8c8e868")
		trail_pocket = Color("18d8cf26") if glow else Color("28c2c824")
		path_halo = Color("0ad6cb3b") if glow else Color("17b8c436")
		path_edge = Color("052738")
		path_body = Color("11b6be")
		path_mid = Color("5ef3e3")
		path_core = Color("dcfff8")
	else:
		# Light architectural slate: deep-edged vibrant cerulean-aqua ribbon with crisp contrast.
		dot_col = Color("435b7a78")
		trail_pocket = Color("0ca4b822")
		path_shadow = Color("0c2b402c")
		path_halo = Color("0ca6b828")
		path_edge = Color("06394d")
		path_body = Color("0b8ca0")
		path_mid = Color("36cde0")
		path_core = Color("dcfcff")

	# 3D-extruded architectural wall barrier colors (high contrast on all 5 palettes + monochrome).
	var wall_base := AppTheme.custom_color("text_error", Color("f05552") if dark else Color("c8343a"))
	var wall_top: Color
	var wall_side: Color
	var wall_chamfer_hi: Color
	var wall_chamfer_lo: Color
	var wall_outline: Color
	var wall_shadow_outer: Color
	var wall_shadow_contact: Color
	if custom:
		wall_top = wall_base.lightened(0.08) if dark else wall_base
		wall_side = wall_base.darkened(0.42)
		wall_chamfer_hi = wall_base.lightened(0.48)
		wall_chamfer_lo = wall_base.darkened(0.30)
		wall_outline = Color("140712") if dark else Color("241218")
		wall_shadow_outer = Color(0.01, 0.01, 0.04, 0.36) if dark else Color(0.08, 0.12, 0.20, 0.24)
		wall_shadow_contact = Color(0.01, 0.01, 0.04, 0.62) if dark else Color(0.06, 0.09, 0.16, 0.42)
	elif dark:
		wall_top = Color("f25f58") if glow else Color("ea5b55")
		wall_side = Color("86252c")
		wall_chamfer_hi = Color("ffd0ab")
		wall_chamfer_lo = Color("a63137")
		wall_outline = Color("1a0a16")
		wall_shadow_outer = Color(0.01, 0.02, 0.06, 0.42)
		wall_shadow_contact = Color(0.01, 0.02, 0.06, 0.68)
	else:
		wall_top = Color("cf383e")
		wall_side = Color("731c24")
		wall_chamfer_hi = Color("ffc6a8")
		wall_chamfer_lo = Color("8d222a")
		wall_outline = Color("2a1116")
		wall_shadow_outer = Color(0.09, 0.15, 0.25, 0.26)
		wall_shadow_contact = Color(0.07, 0.12, 0.21, 0.46)

	var head_col := AppTheme.custom_color("text_primary", Color("ffcf3b") if dark else Color("e89e0c"))
	if glow and not custom:
		head_col = Color("ffd84a")

	return {
		"dark": dark,
		"glow": glow,
		"custom": custom,
		"dot": dot_col,
		"dot_shadow": Color(0.01, 0.02, 0.05, 0.55) if dark else Color(0.24, 0.34, 0.48, 0.35),
		"trail_pocket": trail_pocket,
		"path_shadow": path_shadow,
		"path_halo": path_halo,
		"path_edge": path_edge,
		"path_body": path_body,
		"path_mid": path_mid,
		"path_core": path_core,
		"wall_top": wall_top,
		"wall_side": wall_side,
		"wall_chamfer_hi": wall_chamfer_hi,
		"wall_chamfer_lo": wall_chamfer_lo,
		"wall_outline": wall_outline,
		"wall_shadow_outer": wall_shadow_outer,
		"wall_shadow_contact": wall_shadow_contact,
		"head_col": head_col,
		"head_core": Color("fff9db"),
		"beacon_shadow": Color(0.01, 0.02, 0.06, 0.54) if dark else Color(0.09, 0.15, 0.24, 0.30),
		"tile_ref": Color("09162e") if (dark and glow) else (Color("172336") if dark else Color("c7d1df")),
	}


func _draw() -> void:
	var side := _get_cell_size()
	if side < 1.0 or not _tray.visible:
		return
	var origin := _get_grid_origin()
	var neon := AppTheme.is_neon
	var dark := AppTheme.is_dark
	var palette := {
		"cell_background": AppTheme.get_color("cell_background"),
		"text_primary": AppTheme.get_color("text_primary"),
	}
	if AppTheme.palette.is_custom():
		palette["text_secondary"] = AppTheme.get_color("text_secondary")
	var vis := _visual_palette()

	# Recessed cell center dimples.
	var dot_r := maxf(1.8, side * 0.044)
	for y in grid_height:
		for x in grid_width:
			var center := origin + Vector2(x + 0.5, y + 0.5) * side
			draw_circle(center + Vector2(-0.6, -0.6), dot_r * 1.15, vis["dot_shadow"], true, -1.0, true)
			draw_circle(center, dot_r, vis["dot"], true, -1.0, true)

	# Soft rounded inner illumination inside visited tile pockets.
	var pocket_style := MenuStyle.panel(vis["trail_pocket"], maxi(3, roundi(side * 0.14)))
	for cell in _path:
		var cell_rect := Rect2(origin + Vector2(cell) * side, Vector2.ONE * side).grow(-side * 0.085)
		draw_style_box(pocket_style, cell_rect)

	for cell in _contradiction_cells:
		var rect := Rect2(origin + Vector2(cell) * side, Vector2.ONE * side)
		var warning := AppTheme.custom_color("text_error", Color("ff334ba6"))
		draw_rect(rect, warning)
		_draw_mark(rect.get_center(), side, MenuStyle.on_accent(warning), true)
	if _hint_cell != Vector2i(-1, -1):
		var rect := Rect2(origin + Vector2(_hint_cell) * side, Vector2.ONE * side)
		var hint := AppTheme.custom_color("text_secondary", Color("43ff7599"))
		draw_rect(rect, hint)
		draw_rect(rect.grow(-side * 0.06), MenuStyle.on_accent(hint), false, side * 0.055)

	# Pass 1: Barrier cast drop shadows grounded onto adjacent tile pockets.
	_draw_barrier_shadows(origin, side, vis)
	# Smooth luminous layered player path ribbon.
	_draw_path(origin, side, vis)
	# Pass 2: 3D-extruded architectural wall barriers & chamfered top caps.
	_draw_barriers(origin, side, vis)
	# Sculpted metallic/luminous checkpoint beacons.
	_draw_checkpoints(origin, side, neon, dark, palette, vis)
	# Inviting glowing path head beacon / pulse.
	_draw_path_head(origin, side, neon, dark, vis)


func _draw_path(origin: Vector2, side: float, vis: Dictionary) -> void:
	if _path.size() < 2:
		return
	var points := PackedVector2Array()
	for i in _path.size():
		var center := origin + (Vector2(_path[i]) + Vector2.ONE * 0.5) * side
		if i == 0 or i == _path.size() - 1:
			points.append(center)
			continue
		var incoming := _path[i] - _path[i - 1]
		var outgoing := _path[i + 1] - _path[i]
		if incoming == outgoing:
			continue
		# Smooth quadratic Bezier turn staying cleanly inside its own tile pocket.
		var start := center - Vector2(incoming) * side * 0.28
		var end := center + Vector2(outgoing) * side * 0.28
		for j in 9:
			var t := float(j) / 8.0
			points.append(start.lerp(center, t).lerp(center.lerp(end, t), t))

	var width := side * PATH_WIDTH_RATIO
	var p_start := points[0]
	var p_end := points[points.size() - 1]

	# Optional subtle drop shadow in light themes for crisp elevation above alabaster tiles.
	var shadow_col: Color = vis["path_shadow"]
	if shadow_col.a > 0.01:
		var shadow_pts := PackedVector2Array()
		shadow_pts.resize(points.size())
		var sh_off := Vector2(0.0, maxf(1.8, side * 0.04))
		for k in points.size():
			shadow_pts[k] = points[k] + sh_off
		draw_polyline(shadow_pts, shadow_col, width * 1.15, true)
		draw_circle(p_start + sh_off, width * 0.575, shadow_col, true, -1.0, true)
		draw_circle(p_end + sh_off, width * 0.575, shadow_col, true, -1.0, true)

	# 1. Soft outer luminous halo.
	var halo_col: Color = vis["path_halo"]
	draw_polyline(points, halo_col, width * 1.88, true)
	draw_circle(p_start, width * 0.94, halo_col, true, -1.0, true)
	draw_circle(p_end, width * 0.94, halo_col, true, -1.0, true)

	# 2. Crisp dark edge containment rim (ensures strong contrast in Light & Monochrome).
	var edge_col: Color = vis["path_edge"]
	draw_polyline(points, edge_col, width * 1.12, true)
	draw_circle(p_start, width * 0.56, edge_col, true, -1.0, true)
	draw_circle(p_end, width * 0.56, edge_col, true, -1.0, true)

	# 3. Vibrant saturated ribbon body.
	var body_col: Color = vis["path_body"]
	draw_polyline(points, body_col, width * 0.88, true)
	draw_circle(p_start, width * 0.44, body_col, true, -1.0, true)
	draw_circle(p_end, width * 0.44, body_col, true, -1.0, true)

	# 4. Luminous mid-band sheen.
	var mid_col: Color = vis["path_mid"]
	draw_polyline(points, mid_col, width * 0.56, true)
	draw_circle(p_start, width * 0.28, mid_col, true, -1.0, true)
	draw_circle(p_end, width * 0.28, mid_col, true, -1.0, true)

	# 5. Crisp bright inner core ridge filament.
	var core_col: Color = vis["path_core"]
	draw_polyline(points, core_col, maxf(1.8, width * 0.22), true)
	draw_circle(p_start, maxf(0.9, width * 0.11), core_col, true, -1.0, true)
	draw_circle(p_end, maxf(0.9, width * 0.11), core_col, true, -1.0, true)


func _barrier_geometry(origin: Vector2, side: float, barrier: Dictionary) -> Dictionary:
	var is_vert: bool = barrier.dir == NumberPathLogic.DIR_RIGHT
	var normal := Vector2.RIGHT if is_vert else Vector2.DOWN
	var center := origin + (Vector2(barrier.c, barrier.r) + (Vector2.ONE + normal) * 0.5) * side
	var thickness := clampf(side * 0.165, 6.2, 13.0)
	var span := side * 0.94
	var base_size := Vector2(thickness, span) if is_vert else Vector2(span, thickness)
	var base_rect := Rect2(center - base_size * 0.5, base_size)
	var lift := Vector2(-clampf(side * 0.022, 1.0, 2.2), -clampf(side * 0.072, 2.8, 5.8))
	var cap_rect := Rect2(base_rect.position + lift, base_rect.size)

	# Keep outer-edge barriers and their end pilasters cleanly tucked inside the tray bezel.
	var grid_bounds := Rect2(origin, Vector2(grid_width, grid_height) * side).grow(-3.0)
	if cap_rect.position.y < grid_bounds.position.y:
		var trim_top := grid_bounds.position.y - cap_rect.position.y
		cap_rect.position.y += trim_top
		cap_rect.size.y = maxf(thickness, cap_rect.size.y - trim_top)
		base_rect.position.y = cap_rect.position.y - lift.y
		base_rect.size.y = cap_rect.size.y
	if cap_rect.position.x < grid_bounds.position.x:
		var trim_left := grid_bounds.position.x - cap_rect.position.x
		cap_rect.position.x += trim_left
		cap_rect.size.x = maxf(thickness, cap_rect.size.x - trim_left)
		base_rect.position.x = cap_rect.position.x - lift.x
		base_rect.size.x = cap_rect.size.x

	var shadow_off := Vector2(clampf(side * 0.095, 3.8, 8.2), clampf(side * 0.120, 4.6, 10.0))
	return {
		"is_vert": is_vert,
		"base_rect": base_rect,
		"cap_rect": cap_rect,
		"shadow_off": shadow_off,
		"thickness": thickness,
	}


func _draw_barrier_shadows(origin: Vector2, side: float, vis: Dictionary) -> void:
	var outer_sh: Color = vis["wall_shadow_outer"]
	var contact_sh: Color = vis["wall_shadow_contact"]
	for barrier in barriers:
		var g := _barrier_geometry(origin, side, barrier)
		var base_rect: Rect2 = g["base_rect"]
		var sh_off: Vector2 = g["shadow_off"]
		var sh_rect := Rect2(base_rect.position + sh_off, base_rect.size)

		# Projected cast drop shadow onto adjacent lower/right recessed tiles.
		var cast_poly := PackedVector2Array([
			Vector2(base_rect.end.x, base_rect.position.y),
			Vector2(sh_rect.end.x, sh_rect.position.y),
			sh_rect.end,
			Vector2(sh_rect.position.x, sh_rect.end.y),
			Vector2(base_rect.position.x, base_rect.end.y),
			base_rect.end,
		])
		draw_colored_polygon(cast_poly, outer_sh)
		# Tighter ambient-occlusion contact shadow directly under the wall base.
		var ao_rect := Rect2(base_rect.position + Vector2(1.5, 2.2), base_rect.size)
		draw_rect(ao_rect, contact_sh)


func _draw_barriers(origin: Vector2, side: float, vis: Dictionary) -> void:
	var wall_top: Color = vis["wall_top"]
	var wall_side: Color = vis["wall_side"]
	var wall_side_east := wall_side.darkened(0.20)
	var chamfer_hi: Color = vis["wall_chamfer_hi"]
	var chamfer_lo: Color = vis["wall_chamfer_lo"]
	var outline: Color = vis["wall_outline"]

	for barrier in barriers:
		var g := _barrier_geometry(origin, side, barrier)
		var is_vert: bool = bool(g["is_vert"])
		var base_rect: Rect2 = g["base_rect"]
		var cap_rect: Rect2 = g["cap_rect"]
		var thickness: float = float(g["thickness"])

		var cap_tl := cap_rect.position
		var cap_tr := Vector2(cap_rect.end.x, cap_rect.position.y)
		var cap_br := cap_rect.end
		var cap_bl := Vector2(cap_rect.position.x, cap_rect.end.y)
		var base_tr := Vector2(base_rect.end.x, base_rect.position.y)
		var base_br := base_rect.end
		var base_bl := Vector2(base_rect.position.x, base_rect.end.y)

		# 1. Grounded dark architectural silhouette behind the extruded wall prism.
		var prism_hull := PackedVector2Array([cap_tl, cap_tr, base_tr, base_br, base_bl, cap_bl])
		draw_colored_polygon(prism_hull, outline)
		var hull_loop := PackedVector2Array([cap_tl, cap_tr, base_tr, base_br, base_bl, cap_bl, cap_tl])
		draw_polyline(hull_loop, outline, 2.6, true)

		# 2. Visible 3D extruded vertical south wall face and shaded east bevel wall face.
		draw_colored_polygon(PackedVector2Array([cap_bl, cap_br, base_br, base_bl]), wall_side)
		draw_colored_polygon(PackedVector2Array([cap_tr, base_tr, base_br, cap_br]), wall_side_east)

		# 3. Elevated chamfered top cap face.
		draw_rect(cap_rect, wall_top)

		# 4. Crisp bright top-left chamfered bevel ridge + lower-right shaded chamfer lip.
		var bevel := clampf(thickness * 0.28, 1.8, 3.2)
		draw_rect(Rect2(cap_rect.position, Vector2(cap_rect.size.x, bevel)), chamfer_hi)
		draw_rect(Rect2(cap_rect.position, Vector2(bevel, cap_rect.size.y)), chamfer_hi)
		draw_rect(Rect2(Vector2(cap_rect.position.x, cap_rect.end.y - bevel * 0.8),
				Vector2(cap_rect.size.x, bevel * 0.8)), chamfer_lo)
		draw_rect(Rect2(Vector2(cap_rect.end.x - bevel * 0.8, cap_rect.position.y),
				Vector2(bevel * 0.8, cap_rect.size.y)), chamfer_lo)

		# Subtle engraved coping joint at the wall midpoint for architectural texture in monochrome.
		var mid := cap_rect.get_center()
		if is_vert:
			draw_line(Vector2(cap_rect.position.x + 1.2, mid.y), Vector2(cap_rect.end.x - 1.2, mid.y), chamfer_lo, 1.4, true)
			draw_line(Vector2(cap_rect.position.x + 1.2, mid.y + 1.2), Vector2(cap_rect.end.x - 1.2, mid.y + 1.2), Color(chamfer_hi, 0.55), 1.0, true)
		else:
			draw_line(Vector2(mid.x, cap_rect.position.y + 1.2), Vector2(mid.x, cap_rect.end.y - 1.2), chamfer_lo, 1.4, true)
			draw_line(Vector2(mid.x + 1.2, cap_rect.position.y + 1.2), Vector2(mid.x + 1.2, cap_rect.end.y - 1.2), Color(chamfer_hi, 0.55), 1.0, true)

		# 5. Sculpted end pilasters (architectural square bollard caps at both wall ends).
		var post_sz := thickness + 2.0
		var post_centers := PackedVector2Array([
			Vector2(cap_rect.get_center().x, cap_rect.position.y + thickness * 0.45),
			Vector2(cap_rect.get_center().x, cap_rect.end.y - thickness * 0.45),
		]) if is_vert else PackedVector2Array([
			Vector2(cap_rect.position.x + thickness * 0.45, cap_rect.get_center().y),
			Vector2(cap_rect.end.x - thickness * 0.45, cap_rect.get_center().y),
		])
		for pc: Vector2 in post_centers:
			var post_rect := Rect2(pc - Vector2.ONE * (post_sz * 0.5), Vector2.ONE * post_sz)
			draw_rect(post_rect.grow(1.0), outline)
			draw_rect(post_rect, wall_top.lightened(0.08))
			draw_rect(Rect2(post_rect.position, Vector2(post_rect.size.x, bevel * 0.85)), chamfer_hi)
			draw_rect(Rect2(post_rect.position, Vector2(bevel * 0.85, post_rect.size.y)), chamfer_hi)

		# Crisp thin perimeter edge around the top cap face.
		draw_rect(cap_rect, Color(outline, 0.65), false, 1.1)


func _draw_path_head(
		origin: Vector2,
		cell_size: float,
		neon_mode: bool,
		is_dark: bool,
		vis: Dictionary) -> void:
	if _path.is_empty():
		return
	var head: Vector2i = _path[_path.size() - 1]
	var center := origin + Vector2((head.x + 0.5) * cell_size, (head.y + 0.5) * cell_size)
	var head_color: Color = vis["head_col"]
	var head_core: Color = vis["head_core"]
	var separator_col := Color(0.02, 0.03, 0.06, 0.92) if (neon_mode or is_dark) else Color(0.08, 0.12, 0.18, 0.90)

	# Active pulse wave while dragging (static resting glow when idle or reduce_motion is on).
	var active_pulse := _dragging and not PlatformSettings.reduce_motion and mouse_filter != MOUSE_FILTER_IGNORE
	var pulse_wave := (0.5 + 0.5 * sin(_pulse_time * 5.2)) if active_pulse else 0.35

	var on_checkpoint := false
	for cp in checkpoints:
		if int(cp.get("x", -1)) == head.x and int(cp.get("y", -1)) == head.y:
			on_checkpoint = true
			break

	if on_checkpoint:
		# Outer luminous aura + segmented beacon halo strictly outside the checkpoint badge
		# so the active endpoint invites dragging without touching or muddying the digit core.
		var badge_r := cell_size * get_checkpoint_radius_ratio(get_active_number_size())
		var halo_r := badge_r + maxf(cell_size * 0.082, 3.4) + (pulse_wave * 1.4 if active_pulse else 0.0)
		draw_arc(center, halo_r + 1.8, 0.0, TAU, 36, Color(head_color.r, head_color.g, head_color.b, 0.20 + 0.10 * pulse_wave), 4.8, true)

		var seg_count := 8
		var seg_arc := TAU / float(seg_count)
		var rot := (_pulse_time * 0.65) if active_pulse else 0.0
		for s in range(seg_count):
			var a0 := rot + float(s) * seg_arc + 0.08
			var a1 := a0 + seg_arc * 0.58
			draw_arc(center, halo_r, a0, a1, 12, separator_col, 4.4, true)
			draw_arc(center, halo_r, a0, a1, 12, head_color, 2.6, true)

		if _step_ripple > 0.01:
			var rip_r := halo_r + (1.0 - _step_ripple) * cell_size * 0.22
			draw_arc(center, rip_r, 0.0, TAU, 32, Color(head_color.r, head_color.g, head_color.b, _step_ripple * 0.55), 2.2, true)
	else:
		var pw := cell_size * PATH_WIDTH_RATIO
		var head_r := pw * 0.72

		# Inviting concentric glowing pulse aura around the open path head.
		var outer_pulse_r := head_r * (1.58 + 0.22 * pulse_wave)
		var inner_pulse_r := head_r * (1.24 + 0.10 * pulse_wave)
		draw_circle(center, outer_pulse_r, Color(head_color.r, head_color.g, head_color.b, 0.16 + 0.08 * pulse_wave), true, -1.0, true)
		draw_circle(center, inner_pulse_r, Color(head_color.r, head_color.g, head_color.b, 0.28 + 0.10 * pulse_wave), true, -1.0, true)

		# Sculpted glowing beacon orb with dark containment moat and crisp luminous core.
		draw_circle(center + Vector2(0.0, 1.4), head_r + 1.2, vis["beacon_shadow"], true, -1.0, true)
		draw_circle(center, head_r + 1.6, separator_col, true, -1.0, true)
		draw_circle(center, head_r, head_color, true, -1.0, true)
		draw_circle(center + Vector2(-head_r * 0.16, -head_r * 0.18), head_r * 0.58, head_core, true, -1.0, true)
		draw_circle(center, head_r * 0.28, separator_col, true, -1.0, true)

		if _step_ripple > 0.01:
			var rip_r := head_r * (1.2 + (1.0 - _step_ripple) * 1.15)
			draw_arc(center, rip_r, 0.0, TAU, 28, Color(head_color.r, head_color.g, head_color.b, _step_ripple * 0.60), 2.0, true)


func _draw_checkpoints(
		origin: Vector2,
		cell_size: float,
		neon_mode: bool,
		is_dark: bool,
		palette_colors: Dictionary,
		vis: Dictionary) -> void:
	var font := ThemeDB.fallback_font
	var style := get_active_checkpoint_style()
	var number_size := get_active_number_size()
	var radius := cell_size * get_checkpoint_radius_ratio(number_size)
	var beacon_shadow: Color = vis["beacon_shadow"]
	var shadow_off := Vector2(0.0, maxf(1.8, cell_size * 0.042))
	var glow_active := AppTheme.uses_glow()

	for cp in checkpoints:
		var cx := int(cp.get("x", 0))
		var cy := int(cp.get("y", 0))
		var cn := int(cp.get("n", 0))
		var center := origin + Vector2((cx + 0.5) * cell_size, (cy + 0.5) * cell_size)

		var visited: bool = _visited.get(cn, false)

		var colors := resolve_checkpoint_colors(visited, neon_mode, is_dark, style, palette_colors)
		var fill_color: Color = colors["fill"]
		var ring_color: Color = colors["ring"]
		var ring_glow: Color = colors["ring_glow"]
		var text_color: Color = colors["text"]
		var text_outline: Color = colors["text_outline"]
		var double_ring: bool = bool(colors["double_ring"])
		var ring_width: float = float(colors["ring_width"])
		var inner_ring_color: Color = colors["inner_ring"]
		var outer_separator: Color = colors["outer_separator"]

		# 1. Grounded cast drop shadow anchoring the sculpted metallic beacon above the pocket.
		draw_circle(center + shadow_off, radius + 1.4, beacon_shadow, true, -1.0, true)

		# 2. Luminous outer beacon activation aura when visited (or subtle neon ring glow).
		var ring_sdr := _sdr_hue(ring_color, Color.WHITE)
		if visited:
			var aura_alpha := 0.24 if (is_dark or glow_active) else 0.18
			draw_arc(center, radius + maxf(2.6, cell_size * 0.055), 0.0, TAU, 36,
					Color(ring_sdr.r, ring_sdr.g, ring_sdr.b, aura_alpha), ring_width + 2.4, true)
		elif ring_glow.a > 0.01 and glow_active:
			draw_arc(center, radius + 1.6, 0.0, TAU, 36, ring_glow, ring_width + 2.8, true)

		# 3. Dark separator moat around beacon so luminous ribbon underneath never muddies edges.
		if outer_separator.a > 0.01:
			draw_circle(center, radius + 1.8, outer_separator, true, -1.0, true)

		# 4. Opaque badge interior (never HDR — guarantees crisp, washout-free numbers).
		draw_circle(center, radius, fill_color, true, -1.0, true)

		# 5. Primary sculpted metallic bezel ring + upper-left specular metallic sheen arc.
		draw_arc(center, radius, 0.0, TAU, 36, ring_color, ring_width, true)
		if _rings.progress(cn) < 1.0:
			var fraction := _ring_fraction(cn)
			var reach := radius + ring_width * 0.55
			var angle := -PI * 0.5 + TAU * fraction
			var gold := AppTheme.custom_color("text_secondary", Color("ffdc81"))
			draw_arc(center, reach, -PI * 0.5, angle, 48, gold, maxf(2.0, ring_width), true)
			draw_circle(center + Vector2.from_angle(angle) * reach, cell_size * 0.053, Color.WHITE, true, -1, true)
		var sheen_col := Color(1.0, 1.0, 1.0, 0.55 if not is_dark else 0.42)
		draw_arc(center, radius + ring_width * 0.22, PI * 1.08, PI * 1.56, 16, sheen_col, maxf(1.0, ring_width * 0.38), true)

		# 6. Visited beacon cues: secondary inner precision ring + 4 diagonal 45-deg beacon pips
		#    (stays clear of orthogonal N/E/S/W path entries and preserves monochrome clarity).
		if double_ring:
			var inner_r := maxf(radius - ring_width - 0.8, radius * 0.78)
			draw_arc(center, inner_r, 0.0, TAU, 32, inner_ring_color, 1.3, true)
		if visited:
			var pip_r := clampf(cell_size * 0.036, 1.4, 2.4)
			var pip_dist := radius + ring_width * 0.38
			var pip_backing := outer_separator if (outer_separator.a > 0.01 and ThemePalette.is_dark_color(outer_separator)) else Color("091420")
			var pip_core := Color(0.96, 1.0, 0.98, 1.0) if style != "high_contrast" else (Color(0.98, 0.99, 1.0, 1.0) if is_dark else Color(0.02, 0.02, 0.03, 1.0))
			for k in 4:
				var ang := PI * 0.25 + float(k) * PI * 0.5
				var ppos := center + Vector2(cos(ang), sin(ang)) * pip_dist
				draw_circle(ppos, pip_r + 0.9, pip_backing, true, -1.0, true)
				draw_circle(ppos, pip_r, pip_core, true, -1.0, true)

		# 7. Number label — auto-scaled for multi-digit numbers and baseline-centered.
		var text := str(cn)
		var font_size := compute_checkpoint_font_size(font, text, cell_size, radius, number_size)
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var ascent := font.get_ascent(font_size)
		# Digits sit above the baseline with no descenders; cap height is ~0.72 * ascent.
		var text_pos := Vector2(
			center.x - text_size.x * 0.5,
			center.y + ascent * 0.36
		)
		if text_outline.a > 0.01:
			draw_string_outline(font, text_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 2, text_outline)
		draw_string(font, text_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)


# --- Contrast-safe checkpoint styling helpers (pure / unit-testable) ---

static func compute_checkpoint_font_size(
		font: Font,
		text: String,
		cell_size: float,
		radius: float,
		number_size: String = "normal") -> int:
	var base_ratio := 0.54 if number_size == "large" else 0.46
	var font_size := maxi(10, int(round(cell_size * base_ratio)))
	var max_width := radius * 1.44
	var text_w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if text_w > max_width and text_w > 0.0:
		font_size = maxi(9, int(floor(float(font_size) * (max_width / text_w))))
	return font_size


static func resolve_checkpoint_colors(
		visited: bool,
		is_neon: bool,
		is_dark: bool,
		style: String = "auto",
		palette_colors: Dictionary = {}) -> Dictionary:
	var bg: Color = palette_colors.get("cell_background", Color(0.06, 0.06, 0.14))
	var accent_raw: Color = palette_colors.get("text_primary", Color(0.0, 2.0, 1.6))
	var accent_sdr := _sdr_hue(accent_raw, Color(0.0, 0.92, 0.95))
	var dark_core := Color(
		clampf(bg.r * 0.45, 0.02, 0.05),
		clampf(bg.g * 0.45, 0.02, 0.06),
		clampf(bg.b * 0.60, 0.04, 0.10),
		1.0
	)
	var crisp_white := Color(0.96, 0.99, 1.0, 1.0)
	var crisp_black := Color(0.02, 0.04, 0.05, 1.0)
	var dark_outline := Color(0.01, 0.02, 0.04, 0.95)
	var no_glow := Color(0.0, 0.0, 0.0, 0.0)

	# A custom trail and its visited checkpoints share a hue. Keep the double
	# ring and dark core even when both palette colors are identical.
	if visited and is_neon and style != "high_contrast" and palette_colors.has("text_secondary"):
		var trail := _sdr_hue(palette_colors.text_secondary, crisp_white)
		return {
			"fill": trail.darkened(0.85 if style == "solid_fill" else 0.92),
			"ring": trail,
			"ring_glow": Color(trail.darkened(0.55), 0.28) if style != "dark_core" else no_glow,
			"inner_ring": Color(trail.lightened(0.18), 0.92),
			"outer_separator": dark_outline,
			"text": crisp_white,
			"text_outline": dark_outline,
			"double_ring": true,
			"ring_width": 2.4,
		}

	match style:
		"high_contrast":
			if not visited:
				return {
					"fill": Color(0.02, 0.02, 0.03, 1.0),
					"ring": Color(0.96, 0.96, 0.98, 1.0),
					"ring_glow": no_glow,
					"inner_ring": no_glow,
					"outer_separator": Color(0.0, 0.0, 0.0, 0.95),
					"text": Color(0.98, 0.98, 1.0, 1.0),
					"text_outline": Color(0.0, 0.0, 0.0, 0.95),
					"double_ring": false,
					"ring_width": 2.4,
				}
			if is_neon:
				# Keep dark interior in neon so additive path bloom never washes out strokes;
				# crisp white double ring distinguishes visited from unvisited unambiguously.
				return {
					"fill": Color(0.02, 0.02, 0.03, 1.0),
					"ring": Color(0.76, 0.78, 0.78, 1.0),
					"ring_glow": no_glow,
					"inner_ring": Color(0.70, 0.72, 0.74, 0.95),
					"outer_separator": Color(0.0, 0.0, 0.0, 1.0),
					"text": Color(0.98, 0.99, 1.0, 1.0),
					"text_outline": Color(0.0, 0.0, 0.0, 0.95),
					"double_ring": true,
					"ring_width": 2.4,
				}
			return {
				"fill": Color(0.97, 0.98, 0.98, 1.0),
				"ring": Color(0.02, 0.02, 0.03, 1.0),
				"ring_glow": no_glow,
				"inner_ring": Color(0.02, 0.02, 0.03, 0.85),
				"outer_separator": Color(0.02, 0.02, 0.03, 0.9),
				"text": Color(0.02, 0.02, 0.03, 1.0),
				"text_outline": Color(0.97, 0.98, 0.98, 0.8),
				"double_ring": true,
				"ring_width": 2.8,
			}

		"dark_core":
			var ring_col := Color(0.22, 0.82, 0.48, 1.0) if visited else (
				Color(accent_sdr.r * 1.25, accent_sdr.g * 1.25, accent_sdr.b * 1.25, 1.0)
				if is_neon else Color(0.18, 0.56, 0.95, 1.0)
			)
			if visited and is_neon:
				ring_col = Color(0.15, 1.25, 0.60, 1.0)
			return {
				"fill": Color(0.03, 0.08, 0.06, 1.0) if visited else dark_core,
				"ring": ring_col,
				"ring_glow": Color(ring_col.r * 0.45, ring_col.g * 0.45, ring_col.b * 0.45, 0.3) if is_neon else no_glow,
				"inner_ring": Color(0.22, 0.74, 0.44, 0.90) if visited else no_glow,
				"outer_separator": Color(0.02, 0.02, 0.05, 0.98),
				"text": crisp_white,
				"text_outline": dark_outline,
				"double_ring": visited,
				"ring_width": 2.4,
			}

		"solid_fill":
			if not visited:
				var fill_u := Color(0.07, 0.22, 0.54, 1.0)
				if is_neon:
					fill_u = Color(
						clampf(accent_sdr.r * 0.20, 0.03, 0.20),
						clampf(accent_sdr.g * 0.22, 0.05, 0.24),
						clampf(accent_sdr.b * 0.30, 0.08, 0.32),
						1.0
					)
				var txt_u := pick_contrast_text_color(fill_u)
				return {
					"fill": fill_u,
					"ring": Color(accent_sdr.r * 1.15, accent_sdr.g * 1.15, accent_sdr.b * 1.15, 1.0) if is_neon else Color(0.05, 0.15, 0.38, 1.0),
					"ring_glow": Color(accent_sdr.r * 0.4, accent_sdr.g * 0.4, accent_sdr.b * 0.4, 0.28) if is_neon else no_glow,
					"inner_ring": no_glow,
					"outer_separator": Color(0.02, 0.03, 0.07, 0.95) if (is_neon or is_dark) else no_glow,
					"text": txt_u,
					"text_outline": dark_outline if _relative_luminance(txt_u) > 0.5 else Color(fill_u.r, fill_u.g, fill_u.b, 0.7),
					"double_ring": false,
					"ring_width": 2.2,
				}
			# In neon mode, keep visited fill deep emerald so crisp white text maintains high
			# post-bloom contrast even directly on top of a glowing neon path.
			var fill_v := Color(0.02, 0.14, 0.07, 1.0) if is_neon else (
				Color(0.24, 0.80, 0.46, 1.0) if is_dark else Color(0.04, 0.37, 0.16, 1.0)
			)
			var txt_v := pick_contrast_text_color(fill_v)
			return {
				"fill": fill_v,
				"ring": Color(0.15, 1.25, 0.60, 1.0) if is_neon else (Color(0.05, 0.22, 0.10, 1.0) if is_dark else Color(0.02, 0.22, 0.08, 1.0)),
				"ring_glow": Color(0.10, 0.65, 0.32, 0.30) if is_neon else no_glow,
				"inner_ring": Color(0.22, 0.74, 0.44, 0.90) if is_neon else (Color(0.05, 0.22, 0.10, 0.85) if is_dark else Color(0.88, 0.98, 0.90, 0.90)),
				"outer_separator": Color(0.02, 0.04, 0.04, 0.98) if (is_neon or is_dark) else Color(1.0, 1.0, 1.0, 0.85),
				"text": txt_v,
				"text_outline": dark_outline if _relative_luminance(txt_v) > 0.5 else Color(fill_v.r, fill_v.g, fill_v.b, 0.7),
				"double_ring": true,
				"ring_width": 2.4,
			}

	# Default: "auto" — theme-native styling with high contrast and monochrome differentiation
	if is_neon:
		if not visited:
			var neon_ring := Color(accent_sdr.r * 1.20, accent_sdr.g * 1.20, accent_sdr.b * 1.20, 1.0)
			return {
				"fill": dark_core,
				"ring": neon_ring,
				"ring_glow": Color(accent_sdr.r * 0.45, accent_sdr.g * 0.45, accent_sdr.b * 0.45, 0.30),
				"inner_ring": no_glow,
				"outer_separator": Color(0.02, 0.02, 0.06, 0.95),
				"text": crisp_white,
				"text_outline": dark_outline,
				"double_ring": false,
				"ring_width": 2.2,
			}
		# Visited in Neon/Custom: opaque deep-emerald core with crisp white digits and a bold
		# glowing emerald double ring + dark separator moat. Keeping the core dark makes the
		# number physically immune to additive glow bloom from the neon path running underneath,
		# while the thick double ring + emerald glow cleanly differentiates visited checkpoints
		# in both color and monochrome.
		return {
			"fill": Color(0.02, 0.08, 0.05, 1.0),
			"ring": Color(0.16, 1.18, 0.56, 1.0),
			"ring_glow": Color(0.10, 0.58, 0.30, 0.28),
			"inner_ring": Color(0.22, 0.74, 0.44, 0.92),
			"outer_separator": Color(0.01, 0.03, 0.04, 1.0),
			"text": Color(0.95, 1.0, 0.97, 1.0),
			"text_outline": dark_outline,
			"double_ring": true,
			"ring_width": 2.4,
		}

	if is_dark:
		if not visited:
			return {
				"fill": Color(0.09, 0.14, 0.24, 1.0),
				"ring": Color(0.38, 0.74, 1.0, 1.0),
				"ring_glow": no_glow,
				"inner_ring": no_glow,
				"outer_separator": Color(0.05, 0.06, 0.10, 0.9),
				"text": crisp_white,
				"text_outline": dark_outline,
				"double_ring": false,
				"ring_width": 2.4,
			}
		return {
			"fill": Color(0.28, 0.82, 0.48, 1.0),
			"ring": Color(0.05, 0.22, 0.10, 1.0),
			"ring_glow": no_glow,
			"inner_ring": Color(0.05, 0.22, 0.10, 0.85),
			"outer_separator": Color(0.05, 0.08, 0.08, 0.9),
			"text": crisp_black,
			"text_outline": Color(0.32, 0.84, 0.52, 0.7),
			"double_ring": true,
			"ring_width": 2.4,
		}

	# Light theme
	if not visited:
		return {
			"fill": Color(0.99, 0.99, 1.0, 1.0),
			"ring": Color(0.10, 0.36, 0.80, 1.0),
			"ring_glow": no_glow,
			"inner_ring": no_glow,
			"outer_separator": Color(1.0, 1.0, 1.0, 0.85),
			"text": Color(0.05, 0.10, 0.24, 1.0),
			"text_outline": Color(1.0, 1.0, 1.0, 0.8),
			"double_ring": false,
			"ring_width": 2.5,
		}
	return {
		"fill": Color(0.04, 0.37, 0.16, 1.0),
		"ring": Color(0.02, 0.22, 0.08, 1.0),
		"ring_glow": no_glow,
		"inner_ring": Color(0.88, 0.98, 0.90, 0.90),
		"outer_separator": Color(1.0, 1.0, 1.0, 0.85),
		"text": Color(1.0, 1.0, 1.0, 1.0),
		"text_outline": Color(0.02, 0.16, 0.06, 0.85),
		"double_ring": true,
		"ring_width": 2.4,
	}


static func pick_contrast_text_color(fill: Color) -> Color:
	var dark_ink := Color(0.02, 0.04, 0.05, 1.0)
	var light_ink := Color(0.97, 0.99, 1.0, 1.0)
	return dark_ink if _contrast_ratio(fill, dark_ink) >= _contrast_ratio(fill, light_ink) else light_ink


static func _sdr_hue(c: Color, fallback: Color) -> Color:
	var peak := maxf(c.r, maxf(c.g, c.b))
	if peak <= 0.001:
		return fallback
	if peak <= 1.0:
		return Color(c.r, c.g, c.b, 1.0)
	return Color(c.r / peak, c.g / peak, c.b / peak, 1.0)


static func _srgb_to_linear(channel: float) -> float:
	var c := clampf(channel, 0.0, 1.0)
	if c <= 0.04045:
		return c / 12.92
	return pow((c + 0.055) / 1.055, 2.4)


static func _relative_luminance(c: Color) -> float:
	return 0.2126 * _srgb_to_linear(c.r) + 0.7152 * _srgb_to_linear(c.g) + 0.0722 * _srgb_to_linear(c.b)


static func _contrast_ratio(c1: Color, c2: Color) -> float:
	var l1 := _relative_luminance(c1)
	var l2 := _relative_luminance(c2)
	return (maxf(l1, l2) + 0.05) / (minf(l1, l2) + 0.05)
