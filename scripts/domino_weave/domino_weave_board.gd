class_name DominoWeaveBoard
extends GlassBoard

signal placement_requested(slot: int, pair: Vector2i)
signal selection_changed

const Logic := preload("res://scripts/domino_weave/domino_weave_logic.gd")
const FELT_SHADER := preload("res://scripts/domino_weave/domino_felt.gdshader")
const Clue := DominoWeaveSolver.Clue
const WIDTH := DominoWeaveSolver.WIDTH
const BOARD_RATIO := 1.28
const TRAY_PITCH := 0.5
const LIFT_TRACK := -1
# Each group of three bits is one row on a horizontal domino.
const PIP_PATTERNS := [0b000_000_000, 0b000_010_000, 0b100_000_001, 0b100_010_001,
		0b101_000_101, 0b101_010_101, 0b111_000_111]
const INK := Color("14203b")
const IVORY := Color("f3ede0")
const GOLD := Color("ffda83")
const MINT := Color("78f4d6")
const ERROR := Color("ff8290")
const COLORS := [Color("79dfff"), Color("ffaf81"), Color("b9a1ff"), Color("72e5bf"),
		Color("f895cc"), Color("f6d577"), Color("92adff")]

var logic: DominoWeaveLogic
var selected := -1
var vertical := false
var reversed := false
var preview_pair := Logic.IN_TRAY
var blocked_cell := -1
var hint_cell := -1
var _press := Vector2.ZERO
var _pointer := Vector2(-1, -1)
var _grip := Vector2.ZERO
var _swipe_start := -1
var _tracking := false
var _dragged := false
var _repeat := false
var _bold := MenuStyle.bold()
var _colors: Array[Color] = []
var _motion := BoardMotion.new(self)
var _placements: Array[Vector2i] = []
var _offsets: Array[Vector4] = []
var _lift_progress: float:
	get:
		return lerpf(0.15, 1.0, BoardMotion.ease_out(_motion.progress(LIFT_TRACK))) if selected >= 0 else 0.0


func _init() -> void:
	super(FELT_SHADER)
	set_process(false)


func _ready() -> void:
	super._ready()
	mouse_exited.connect(_clear_hover)
	if not PlatformSettings.settings_changed.is_connected(_sync_settings):
		PlatformSettings.settings_changed.connect(_sync_settings)
	_sync_settings()


func _notification(what: int) -> void:
	if _lost_input_focus(what) and _tracking:
		select_tile()
	elif what == NOTIFICATION_EXIT_TREE:
		_stop_tracking()
		if PlatformSettings.settings_changed.is_connected(_sync_settings):
			PlatformSettings.settings_changed.disconnect(_sync_settings)
	elif what == NOTIFICATION_ENTER_TREE and is_node_ready():
		if not PlatformSettings.settings_changed.is_connected(_sync_settings):
			PlatformSettings.settings_changed.connect(_sync_settings)
		_sync_settings()


func _apply_glass_theme() -> void:
	super._apply_glass_theme()
	var custom := AppTheme.palette.is_custom()
	var frame: StyleBoxFlat
	if custom:
		var paper := AppTheme.get_color("cell_background").clamp()
		var primary := AppTheme.get_color("text_primary").clamp()
		if AppTheme.is_dark:
			var rim := AppTheme.get_color("grid_line_thick")
			frame = MenuStyle.panel(paper.darkened(0.32), 14, rim)
			frame.shadow_color = Color(rim.clamp(), 0.20)
			frame.shadow_size = 12
			frame.shadow_offset = Vector2.ZERO
		else:
			frame = MenuStyle.panel(paper.lerp(primary, 0.34), 14, primary.lerp(paper, 0.25))
			frame.set_border_width_all(2)
			frame.shadow_color = Color(primary.darkened(0.65), 0.24)
			frame.shadow_size = 10
			frame.shadow_offset = Vector2(0, 4)
	elif AppTheme.is_neon:
		var rim := AppTheme.get_color("grid_line_thick")
		frame = MenuStyle.panel(Color("091620"), 14, rim)
		frame.shadow_color = Color(rim.clamp(), 0.20)
		frame.shadow_size = 12
		frame.shadow_offset = Vector2.ZERO
	elif AppTheme.is_dark:
		frame = MenuStyle.panel(Color("162120"), 14, Color("6b7c70"))
		frame.set_border_width_all(2)
		frame.shadow_color = Color("040a088c")
		frame.shadow_size = 12
		frame.shadow_offset = Vector2(0, 5)
	else:
		frame = MenuStyle.panel(Color("4c3a2c"), 14, Color("b49670"))
		frame.set_border_width_all(2)
		frame.shadow_color = Color("18110a44")
		frame.shadow_size = 11
		frame.shadow_offset = Vector2(0, 4)
	frame.set_expand_margin_all(5)
	_tray.add_theme_stylebox_override("panel", frame)
	_sync_felt_uniforms()


func _sync_felt_uniforms() -> void:
	_surface.set_shader_parameter("dark_mode", AppTheme.is_dark)
	_surface.set_shader_parameter("uses_glow", AppTheme.uses_glow())
	_surface.set_shader_parameter("reduce_motion", PlatformSettings.reduce_motion)
	if AppTheme.palette.is_custom():
		_surface.set_shader_parameter("paper", AppTheme.get_color("cell_background").clamp())
		_surface.set_shader_parameter("primary", AppTheme.get_color("text_primary").clamp())
		_surface.set_shader_parameter("secondary", AppTheme.get_color("text_secondary").clamp())


func _sync_settings() -> void:
	_sync_felt_uniforms()
	queue_redraw()


func setup(model: DominoWeaveLogic) -> void:
	_motion.clear()
	_placements.clear()
	logic = model
	_colors.clear()
	if not logic:
		_tray.hide()
		select_tile()
		return
	_placements = logic.placements.duplicate()
	_offsets.resize(_placements.size())
	_setup_tiles(WIDTH, DominoWeaveSolver.rows(logic.pieces.size()), Color("162a2a"))
	_sync_felt_uniforms()
	# Adjacent regions always differ in color; borders also carry the shape.
	for clue in logic.clues:
		var options := COLORS.duplicate()
		for cell in clue.cells:
			for other in logic.region.size():
				var index := logic.region[other]
				if index >= 0 and index < _colors.size() and DominoWeaveSolver.neighbors(1 << cell) & (1 << other):
					options.erase(_colors[index])
		_colors.append(options[_colors.size() % options.size()] if not options.is_empty() else COLORS[0])
	select_tile()


func select_tile(slot := -1, marked_cell := -1) -> void:
	if selected >= 0 and selected < _placements.size() and _placements[selected] == Logic.IN_TRAY:
		_motion.stop(selected)
	if logic and _placements != logic.placements:
		_sync_placements()
	var prev_selected := selected
	_stop_tracking()
	selected = slot
	hint_cell = marked_cell
	_set_orientation(logic.placements[slot] if logic != null and slot >= 0 else Logic.IN_TRAY)
	preview_pair = Logic.IN_TRAY
	blocked_cell = -1
	_pointer = Vector2(-1, -1)
	if selected < 0:
		_motion.stop(LIFT_TRACK)
	elif selected != prev_selected:
		_motion.play(0.13, LIFT_TRACK)
	queue_redraw()
	selection_changed.emit()


# Relative to the committed pose: x/y in cells, angle in radians, scale delta.
func _tile_offset(slot: int) -> Vector4:
	return _offsets[slot] * (1.0 - BoardMotion.settle(_motion.progress(slot)))


func _animate_tile(slot: int, offset: Vector4) -> void:
	offset.z = wrapf(offset.z, -PI, PI)
	_offsets[slot] = offset
	_motion.play(0.12, slot)


static func _cell_position(index: int) -> Vector2:
	return Vector2(index % WIDTH, index / WIDTH)


func _sync_placements() -> void:
	for slot in _placements.size():
		var before := _placements[slot]
		var after := logic.placements[slot]
		if before == after:
			continue
		_placements[slot] = after
		var offset := Vector4(0.0, -0.14, -0.05, -0.08)
		if before != Logic.IN_TRAY and after != Logic.IN_TRAY:
			var old_axis := _cell_position(before.y) - _cell_position(before.x)
			var new_axis := _cell_position(after.y) - _cell_position(after.x)
			var delta := _cell_position(before.x) - _cell_position(after.x) + (old_axis - new_axis) * 0.5
			if delta.length_squared() <= 1.0:
				offset = Vector4(delta.x, delta.y, new_axis.angle_to(old_axis), 0) + _tile_offset(slot)
		_animate_tile(slot, offset)


func _set_orientation(pair: Vector2i) -> void:
	vertical = absi(pair.x - pair.y) == WIDTH
	reversed = pair.x > pair.y


func grid_rect() -> Rect2:
	if not logic:
		return Rect2()
	var height := minf(size.y, size.x * BOARD_RATIO)
	var margin := minf(5, height * 0.014)
	var top := (size.y - height) * 0.5 + margin
	var available := Vector2(size.x - margin * 2, tray_rect(0).position.y - top - margin * 4) / _dimensions
	var extent := _dimensions * maxf(0, minf(available.x, available.y))
	return Rect2(Vector2((size.x - extent.x) * 0.5, top), extent)


func cell_rect(index: int) -> Rect2:
	var grid := grid_rect()
	var side := grid.size.x / WIDTH
	return Rect2(grid.position + _cell_position(index) * side, Vector2.ONE * side)


func tray_rect(slot: int) -> Rect2:
	var columns := (logic.pieces.size() + 1) / 2
	var total_height := minf(size.y, size.x * BOARD_RATIO)
	var width := floorf(minf(size.x / columns, total_height * 0.215))
	var row := slot / columns
	var count := mini(columns, logic.pieces.size() - row * columns)
	var x := (size.x - width * count) * 0.5 + (slot % columns) * width
	var height := minf(width, total_height * 0.17)
	return Rect2(x, (size.y + total_height) * 0.5 - (2 - row) * height, width, height)


func _pair_rect(pair: Vector2i) -> Rect2:
	return cell_rect(pair.x).merge(cell_rect(pair.y))


func _cell_at(pos: Vector2) -> int:
	var grid := grid_rect()
	if not grid.has_point(pos):
		return -1
	var local := (pos - grid.position) * WIDTH / grid.size.x
	var cell := int(local.y) * WIDTH + int(local.x)
	return cell if logic.region[cell] >= 0 else -1


func _tile_at(pos: Vector2) -> int:
	var cell := _cell_at(pos)
	if cell >= 0:
		return logic.owner[cell]
	for slot in logic.pieces.size():
		if logic.placements[slot] == Logic.IN_TRAY and tray_rect(slot).has_point(pos):
			return slot
	return -1


func _ordered(pair: Vector2i, swap_ends := false) -> Vector2i:
	return Vector2i(pair.y, pair.x) if reversed != swap_ends else pair


func _fit_at(cell: int, upright: bool, prefer_before := false) -> Vector2i:
	var step := WIDTH if upright else 1
	var before := Vector2i(cell - step, cell)
	var after := Vector2i(cell, cell + step)
	var preferred := before if prefer_before else after
	if logic.fits(selected, preferred):
		return preferred
	var other := after if prefer_before else before
	return other if logic.fits(selected, other) else Logic.IN_TRAY


func is_dragging_tile() -> bool:
	return _tracking and _dragged and _swipe_start < 0


func can_turn() -> bool:
	if selected < 0 or logic.is_completed or (_tracking and _swipe_start >= 0):
		return false
	return is_dragging_tile() or logic.placements[selected] == Logic.IN_TRAY or _rotated_pair() != Logic.IN_TRAY


func _rotated_pair(pivot := -1) -> Vector2i:
	var pair := logic.placements[selected]
	var first := mini(pair.x, pair.y)
	var last := maxi(pair.x, pair.y)
	if pivot < 0:
		pivot = first
	# Try to keep the touched face fixed, kicking off a wall only when needed.
	var turned := _fit_at(pivot, not vertical, (pivot == last) != vertical)
	if turned == Logic.IN_TRAY:
		turned = _fit_at(last if pivot == first else first, not vertical)
	return _ordered(turned, vertical)


func turn(pivot := -1) -> void:
	if not can_turn():
		return
	if not is_dragging_tile() and logic.placements[selected] != Logic.IN_TRAY:
		placement_requested.emit(selected, _rotated_pair(pivot))
		return
	if vertical:
		reversed = not reversed
	vertical = not vertical
	if is_dragging_tile():
		_grip = Vector2(-_grip.y, _grip.x)
	else:
		_animate_tile(selected, _tile_offset(selected) - Vector4(0, 0, PI * 0.5, 0))
	_preview_at(_pointer)
	selection_changed.emit()
	queue_redraw()


func flip() -> void:
	if selected < 0 or logic.is_completed:
		return
	var pair := logic.placements[selected]
	if pair != Logic.IN_TRAY:
		placement_requested.emit(selected, Vector2i(pair.y, pair.x))
	else:
		reversed = not reversed
		if not is_dragging_tile():
			_animate_tile(selected, _tile_offset(selected) - Vector4(0, 0, PI, 0))
		_preview_at(_pointer)
		queue_redraw()
		selection_changed.emit()


func _gui_input(event: InputEvent) -> void:
	if not logic or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event.index != 0:
			return
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if is_dragging_tile():
				turn()
			elif not _tracking:
				var slot := _tile_at(event.position)
				if slot >= 0 and logic.placements[slot] != Logic.IN_TRAY:
					placement_requested.emit(slot, Logic.IN_TRAY)
			accept_event()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	elif not event is InputEventMouseMotion:
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.canceled:
			select_tile()
		elif event.pressed:
			_begin(event.position)
		elif _tracking:
			_finish(event.position)
	elif _tracking:
		_track(event.position)
	elif event is InputEventMouseMotion and selected >= 0 and logic.placements[selected] == Logic.IN_TRAY:
		_preview_at(event.position)
	else:
		return
	accept_event()


func _clear_hover() -> void:
	if not _tracking and selected >= 0:
		_preview_at(Vector2(-1, -1))


func _begin(pos: Vector2) -> void:
	hint_cell = -1
	var slot := _tile_at(pos)
	var cell := _cell_at(pos)
	_repeat = slot >= 0 and slot == selected
	if slot >= 0 and not _repeat:
		select_tile(slot)
	elif slot < 0 and (selected < 0 or cell < 0):
		select_tile()
		return
	_press = pos
	_dragged = false
	_tracking = true
	DragEffect.suppress()
	_swipe_start = cell if slot < 0 else -1
	if slot >= 0:
		# Keep the pickup point in cell units as a tray tile grows to board size.
		var pair := logic.placements[slot]
		var source := tray_rect(slot) if pair == Logic.IN_TRAY else _pair_rect(pair)
		var pitch := source.size.y * TRAY_PITCH if pair == Logic.IN_TRAY else cell_rect(0).size.x
		var limit := Vector2(0.22, 0.5) if vertical else Vector2(0.5, 0.22)
		_grip = ((pos - source.get_center()) / pitch).clamp(-limit, limit)
	_preview_at(pos)
	selection_changed.emit()


func _track(pos: Vector2) -> void:
	if not _dragged:
		if pos.distance_to(_press) < 8.0:
			return
		_dragged = true
		selection_changed.emit()
	_preview_at(pos)


func _target_pair(pos: Vector2, cell: int) -> Vector2i:
	# Only a stroke starting on an empty square specifies both ends.
	if _tracking and _swipe_start >= 0 and _dragged and cell != _swipe_start:
		var stroke := Vector2i(_swipe_start, cell)
		return _ordered(stroke) if logic.fits(selected, stroke) else Logic.IN_TRAY
	if logic.placements[selected] != Logic.IN_TRAY and _swipe_start < 0 and not is_dragging_tile():
		return Logic.IN_TRAY
	var pair := _aligned_pair(pos, cell)
	if pair != Logic.IN_TRAY:
		return _ordered(pair)

	# Turn around the pointer, not the held center: grabbing one end can
	# put the center outside the board even when that end is over a gap.
	var anchor := _pointer if is_dragging_tile() else pos
	var pivot := _cell_at(anchor)
	if pivot < 0:
		return Logic.IN_TRAY
	var grip := _grip.y if vertical else _grip.x
	if is_dragging_tile() and absf(grip) > 0.12:
		var grabbed_last := grip > 0
		pair = _fit_at(pivot, not vertical, grabbed_last != vertical)
		# Turn the other way if needed to keep the grabbed face under the pointer.
		return _ordered(pair, grabbed_last != (pair.y == pivot))
	var rect := cell_rect(pivot)
	var delta := (anchor - rect.get_center()) / rect.size
	var offset := delta.x if vertical else delta.y
	return _ordered(_fit_at(pivot, not vertical, offset < -0.1), vertical)


func _aligned_pair(pos: Vector2, cell: int) -> Vector2i:
	if cell < 0:
		return Logic.IN_TRAY
	var rect := cell_rect(cell)
	var delta := (pos - rect.get_center()) / rect.size
	var offset := delta.y if vertical else delta.x
	var pair := _fit_at(cell, vertical, offset < (-0.01 if is_dragging_tile() else -0.1))
	# A tap can use either neighbor. Never pull a held tile a whole square
	# past an edge or obstruction to make it fit.
	if is_dragging_tile() and pair != Logic.IN_TRAY:
		if (pair.x == cell and offset < -0.12) or (pair.y == cell and offset > 0.12):
			return Logic.IN_TRAY
	return pair


func _preview_at(pos: Vector2) -> void:
	_pointer = pos
	var center := _held_center() if is_dragging_tile() else pos
	var cell := _cell_at(center)
	var pair := _target_pair(center, cell)
	var blocked := -1
	if pair == Logic.IN_TRAY and cell >= 0 and (is_dragging_tile() or logic.owner[cell] != selected):
		blocked = cell
	var changed := (preview_pair == Logic.IN_TRAY) != (pair == Logic.IN_TRAY)
	if preview_pair != pair or blocked_cell != blocked or (is_dragging_tile() and pair == Logic.IN_TRAY):
		queue_redraw()
	preview_pair = pair
	var was_blocked := blocked_cell >= 0
	blocked_cell = blocked
	if was_blocked != (blocked >= 0) or (changed and is_dragging_tile()):
		selection_changed.emit()


func _held_center() -> Vector2:
	return _pointer - _grip * cell_rect(0).size.x


func _stop_tracking() -> void:
	if _tracking:
		_tracking = false
		DragEffect.unsuppress()


func _finish(pos: Vector2) -> void:
	_track(pos)
	_stop_tracking()
	var pair := preview_pair
	preview_pair = Logic.IN_TRAY
	var placed := logic.placements[selected]
	if placed != Logic.IN_TRAY:
		_set_orientation(placed)
	if _dragged and placed != Logic.IN_TRAY and pos.y >= tray_rect(0).position.y \
			and Rect2(Vector2.ZERO, size).has_point(pos):
		placement_requested.emit(selected, Logic.IN_TRAY)
	elif pair != Logic.IN_TRAY:
		placement_requested.emit(selected, pair)
	elif not _dragged and _repeat:
		turn(_cell_at(_press))
	selection_changed.emit()
	queue_redraw()


func _effective_color(c: Color) -> Color:
	var tint := MenuStyle.content_tint()
	var clamped := c.clamp()
	return Color(clamped.r * tint.r, clamped.g * tint.g, clamped.b * tint.b, clamped.a)


func _bloom_safe(c: Color, max_eff := 0.64) -> Color:
	var clamped := c.clamp()
	if not AppTheme.uses_glow():
		return clamped
	var tint := MenuStyle.content_tint().r
	var cap := clampf(max_eff / maxf(tint, 0.01), 0.0, 1.0)
	var peak := maxf(clamped.r, maxf(clamped.g, clamped.b))
	if peak <= cap or peak <= 0.0001:
		return clamped
	var scale := cap / peak
	return Color(clamped.r * scale, clamped.g * scale, clamped.b * scale, clamped.a)


func _ensure_contrast_ink(preferred: Color, bg: Color, min_ratio := 5.5) -> Color:
	var bg_eff := _effective_color(bg)
	var pref := _bloom_safe(preferred, 0.66)
	if ThemePalette.contrast_ratio(_effective_color(pref), bg_eff) >= min_ratio:
		return pref
	var dark_ink := Color("091120")
	var light_ink := _bloom_safe(Color("f4f1ea"), 0.66)
	var dark_c := ThemePalette.contrast_ratio(_effective_color(dark_ink), bg_eff)
	var light_c := ThemePalette.contrast_ratio(_effective_color(light_ink), bg_eff)
	return dark_ink if dark_c >= light_c else light_ink


func _ensure_readable_surface(base_fill: Color, preferred_ink: Color, min_ratio := 5.5,
		max_eff := 0.63) -> Dictionary:
	var fill := _bloom_safe(base_fill, max_eff)
	var ink := _ensure_contrast_ink(preferred_ink, fill, min_ratio)
	var ratio := ThemePalette.contrast_ratio(_effective_color(ink), _effective_color(fill))
	if ratio >= min_ratio:
		return {"fill": fill, "ink": ink}
	var dark_ink := Color("091120")
	var light_ink := _bloom_safe(Color("f4f1ea"), 0.66)
	var dark_fill := fill
	var light_fill := fill
	for _step in 10:
		dark_fill = dark_fill.darkened(0.16)
		if ThemePalette.contrast_ratio(_effective_color(light_ink), _effective_color(dark_fill)) >= min_ratio:
			return {"fill": dark_fill, "ink": light_ink}
		light_fill = _bloom_safe(light_fill.lightened(0.16), max_eff)
		if ThemePalette.contrast_ratio(_effective_color(dark_ink), _effective_color(light_fill)) >= min_ratio:
			return {"fill": light_fill, "ink": dark_ink}
	var d_ratio := ThemePalette.contrast_ratio(_effective_color(light_ink), _effective_color(dark_fill))
	var l_ratio := ThemePalette.contrast_ratio(_effective_color(dark_ink), _effective_color(light_fill))
	if d_ratio >= l_ratio:
		return {"fill": dark_fill, "ink": light_ink}
	return {"fill": light_fill, "ink": dark_ink}


func _palette() -> Dictionary:
	var custom := AppTheme.palette.is_custom()
	var uses_glow := AppTheme.uses_glow()
	var highlight := _bloom_safe(AppTheme.custom_color("text_secondary", GOLD), 0.65)
	var matched := _bloom_safe(AppTheme.custom_color("text_primary", MINT), 0.64)
	var error_col := _bloom_safe(AppTheme.custom_color("text_error", ERROR), 0.65)

	var tile_face: Color
	var tile_sheen: Color
	var tile_bevel: Color
	var tile_outline: Color
	var tile_pip: Color
	var selected_base: Color
	var selected_bevel: Color
	var dock_fill: Color
	var dock_rim: Color
	var dock_shadow: Color
	var region_backing: Color
	var region_fill_alpha: float
	var shadow_col: Color

	if uses_glow:
		# Calibrated safely below ACES 0.8 HDR bloom threshold (with content_tint 0.7 -> effective <= 0.58).
		tile_face = Color("d0c9ba")
		tile_sheen = Color("e4dfd2")
		tile_bevel = Color("8f8674")
		tile_outline = Color("060b14")
		tile_pip = Color("04070e")
		selected_base = tile_face.lerp(highlight, 0.36) if custom else Color("dac182")
		selected_bevel = selected_base.darkened(0.32)
		var dock_base := AppTheme.get_color("cell_background").clamp().darkened(0.18) if custom else Color("0d1624")
		dock_fill = Color(dock_base.r, dock_base.g, dock_base.b, 0.92)
		dock_rim = Color(MenuStyle.ink(), 0.24)
		dock_shadow = Color(0.01, 0.02, 0.05, 0.34)
		region_backing = Color(0.02, 0.05, 0.08, 0.30)
		region_fill_alpha = 0.22
		shadow_col = Color(0.01, 0.02, 0.05, 0.58)
	elif custom:
		# Custom light palette: warm sculpted porcelain dominoes on heritage slate felt.
		var paper := AppTheme.get_color("cell_background").clamp()
		var primary := AppTheme.get_color("text_primary").clamp()
		tile_face = Color("f3ede0")
		tile_sheen = Color("fffdf8")
		tile_bevel = Color("b9ae9a")
		tile_outline = Color("161d29")
		tile_pip = Color("0d1422")
		selected_base = tile_face.lerp(highlight, 0.34)
		selected_bevel = selected_base.darkened(0.30)
		dock_fill = paper.lerp(primary, 0.10)
		dock_rim = primary.lerp(paper, 0.62)
		dock_shadow = Color(0.05, 0.08, 0.14, 0.12)
		region_backing = Color(0.04, 0.06, 0.11, 0.26)
		region_fill_alpha = 0.25
		shadow_col = Color(0.02, 0.04, 0.08, 0.46)
	elif AppTheme.is_dark:
		tile_face = Color("efe8da")
		tile_sheen = Color("fcf9f1")
		tile_bevel = Color("afa490")
		tile_outline = Color("111824")
		tile_pip = Color("0c1320")
		selected_base = Color("f5da93")
		selected_bevel = Color("ae8033")
		dock_fill = Color("152021")
		dock_rim = Color(MenuStyle.ink(), 0.20)
		dock_shadow = Color(0.01, 0.03, 0.04, 0.36)
		region_backing = Color(0.03, 0.06, 0.07, 0.30)
		region_fill_alpha = 0.23
		shadow_col = Color(0.01, 0.03, 0.04, 0.54)
	else:
		# Light mode: carved ivory ceramic tiles over sunlit sage-emerald parlour felt.
		tile_face = Color("f5efe2")
		tile_sheen = Color("fffdf8")
		tile_bevel = Color("bdb29d")
		tile_outline = Color("1a2026")
		tile_pip = Color("101724")
		selected_base = Color("fbe099")
		selected_bevel = Color("b68332")
		dock_fill = Color("e5e2d8")
		dock_rim = Color("b8b5a7")
		dock_shadow = Color(0.07, 0.09, 0.08, 0.12)
		region_backing = Color(0.04, 0.08, 0.07, 0.26)
		region_fill_alpha = 0.27
		shadow_col = Color(0.02, 0.05, 0.04, 0.48)

	var tile_surf := _ensure_readable_surface(tile_face, tile_pip, 5.8, 0.60)
	var sel_surf := _ensure_readable_surface(selected_base, tile_pip, 5.5, 0.61)
	var blocked_base := tile_face.lerp(error_col, 0.45)
	var blocked_surf := _ensure_readable_surface(blocked_base, tile_pip, 5.5, 0.60)

	return {
		"highlight": highlight,
		"matched": matched,
		"error": error_col,
		"tile_face": tile_surf["fill"],
		"tile_pip": tile_surf["ink"],
		"tile_sheen": _bloom_safe(tile_sheen, 0.66),
		"tile_bevel": tile_bevel,
		"tile_outline": tile_outline,
		"selected_face": sel_surf["fill"],
		"selected_pip": sel_surf["ink"],
		"selected_bevel": selected_bevel,
		"blocked_face": blocked_surf["fill"],
		"blocked_pip": blocked_surf["ink"],
		"blocked_bevel": blocked_surf["fill"].darkened(0.32),
		"dock_fill": dock_fill,
		"dock_rim": dock_rim,
		"dock_shadow": dock_shadow,
		"region_backing": region_backing,
		"region_fill_alpha": region_fill_alpha,
		"shadow": shadow_col,
		"bezel_dark": Color("0b1220"),
		"bezel_lip": _bloom_safe(Color("d9d6cc"), 0.56),
	}


func _medallion_colors(base_tint: Color, state: int, pal: Dictionary) -> Dictionary:
	var raw_bg: Color = base_tint
	var rim_col: Color = _bloom_safe(base_tint, 0.64)
	if state == Clue.CONFLICT:
		raw_bg = pal["error"]
		rim_col = pal["error"]
	elif state == Clue.MATCHED:
		raw_bg = pal["matched"]
		rim_col = pal["matched"]
	var surf := _ensure_readable_surface(raw_bg, INK, 5.5, 0.62)
	return {
		"fill": surf["fill"],
		"ink": surf["ink"],
		"rim": rim_col,
	}


func _draw() -> void:
	if not logic or grid_rect().size.x < 5:
		return
	var pal := _palette()
	var highlight: Color = pal["highlight"]
	for i in logic.clues.size():
		_draw_region(i, pal)
	for slot in logic.pieces.size():
		var pair := logic.placements[slot]
		var tile := logic.pieces[slot]
		var active := slot == selected
		var dock := tray_rect(slot)
		var dock_rect := dock.grow(-dock.size.y * 0.045)
		var dock_radius := int(dock.size.y * 0.18)
		var active_in_tray := active and pair == Logic.IN_TRAY
		var rim: Color = highlight if active_in_tray else pal["dock_rim"]
		var dock_box := MenuStyle.panel(pal["dock_fill"], dock_radius, rim)
		dock_box.set_border_width_all(2 if active_in_tray else 1)
		dock_box.shadow_color = pal["dock_shadow"]
		dock_box.shadow_offset = Vector2(0, 1)
		dock_box.shadow_size = 2
		draw_style_box(dock_box, dock_rect)
		# Subtle recessed inner lip inside each tray cradle.
		draw_line(
			dock_rect.position + Vector2(dock_radius * 0.8, 1.5),
			dock_rect.position + Vector2(dock_rect.size.x - dock_radius * 0.8, 1.5),
			Color(0.0, 0.0, 0.0, 0.18), 1.2, true
		)
		if active and is_dragging_tile():
			continue
		if pair == Logic.IN_TRAY:
			_draw_tile(dock.get_center(), dock.size.y * TRAY_PITCH, _ordered(tile) if active else tile,
					active and vertical, active, false, _lift_progress if active else 0.0, false, slot)
		elif not active or preview_pair == Logic.IN_TRAY:
			_draw_placed(pair, tile, active, _lift_progress if active else 0.0, slot)
			var shine := _finish_wave(float(slot) / maxi(1, logic.pieces.size() - 1))
			if shine > 0.0:
				var face := _pair_rect(pair).grow(-dock.size.y * 0.055)
				var rim_light := MenuStyle.panel(Color.TRANSPARENT, 8, Color(highlight, shine))
				rim_light.set_border_width_all(3)
				draw_style_box(rim_light, face)
	var side := cell_rect(0).size.x
	if preview_pair != Logic.IN_TRAY:
		var preview_rect := _pair_rect(preview_pair).grow(-1)
		var frame := MenuStyle.panel(Color(highlight, 0.18), int(side * 0.13), highlight)
		frame.set_border_width_all(maxi(2, roundi(side * 0.042)))
		draw_style_box(frame, preview_rect)
		_draw_placed(preview_pair, logic.pieces[selected], true, 0.55)
	elif blocked_cell >= 0:
		var err_col: Color = pal["error"]
		var block_box := MenuStyle.panel(Color(err_col, 0.14), int(side * 0.12), err_col)
		block_box.set_border_width_all(maxi(2, roundi(side * 0.045)))
		draw_style_box(block_box, cell_rect(blocked_cell).grow(-2))
	for i in logic.clues.size():
		if logic.clues[i].kind != "free":
			_draw_badge(i, pal)
	if hint_cell >= 0:
		var rect := cell_rect(hint_cell)
		var hint_box := MenuStyle.panel(Color(highlight, 0.10), int(rect.size.x * 0.13), highlight)
		hint_box.set_border_width_all(maxi(2, roundi(rect.size.x * 0.055)))
		draw_style_box(hint_box, rect.grow(-1))
	if is_dragging_tile() and preview_pair == Logic.IN_TRAY and Rect2(Vector2.ZERO, size).has_point(_pointer):
		var center := _held_center()
		var blocked := grid_rect().has_point(center)
		_draw_tile(center, side, _ordered(logic.pieces[selected]), vertical, not blocked, blocked, 1.0, true)


func _draw_region(index: int, pal: Dictionary) -> void:
	var tint := _bloom_safe(_colors[index], 0.64)
	var state := logic.states[index]
	var rim := tint
	if state == Clue.CONFLICT:
		rim = pal["error"]
	elif state == Clue.MATCHED:
		rim = tint.lerp(pal["matched"], 0.35)
	var fill_alpha: float = pal["region_fill_alpha"]
	if state == Clue.CONFLICT:
		fill_alpha += 0.06
	elif state == Clue.MATCHED:
		fill_alpha += 0.03
	var backing: Color = pal["region_backing"]
	var inlay_fill := Color(tint.r, tint.g, tint.b, fill_alpha)
	var bevel_lit := _bloom_safe(rim.lightened(0.30), 0.66)
	var bevel_dark := Color(0.02, 0.04, 0.07, 0.58)
	var cells := logic.clues[index].cells

	for cell in cells:
		var base_rect := cell_rect(cell)
		var rect := base_rect
		var side := rect.size.x
		var gap := side * 0.038
		var border_w := maxi(2, roundi(side * 0.032))
		var corner_r := int(side * 0.14)
		var outer := [false, false, false, false]
		for i in 4:
			var neighbor: int = cell + [-1, -WIDTH, 1, WIDTH][i]
			if not (neighbor in cells and DominoWeaveSolver.neighbors(1 << cell) & (1 << neighbor)):
				rect = rect.grow_side(i, -gap)
				outer[i] = true

		# Recessed dark channel underneath the region inlay so it seats into the woven felt.
		var casing := MenuStyle.panel(backing, 0, bevel_dark)
		for i in 4:
			casing.set_border_width(i, maxi(1, border_w - 1) if outer[i] else 0)
		for i in 4:
			if outer[i] and outer[(i + 1) % 4]:
				casing.set_corner_radius(i, corner_r)
		draw_style_box(casing, rect.grow(0.8))

		# Translucent tinted inlay + crisp colored outer rim.
		var box := MenuStyle.panel(inlay_fill, 0, rim)
		for i in 4:
			box.set_border_width(i, border_w if outer[i] else 0)
		for i in 4:
			if outer[i] and outer[(i + 1) % 4]:
				box.set_corner_radius(i, corner_r)
		draw_style_box(box, rect)

		# Subtle inner top/left bevel catchlight and bottom/right inner shade along outer walls.
		var inset := float(border_w) + 0.6
		var pad := float(corner_r) * 0.68
		if outer[1]:
			var l_pad := pad if outer[0] else 1.0
			var r_pad := pad if outer[2] else 1.0
			draw_line(
				Vector2(rect.position.x + l_pad, rect.position.y + inset),
				Vector2(rect.end.x - r_pad, rect.position.y + inset),
				Color(bevel_lit.r, bevel_lit.g, bevel_lit.b, 0.42), 1.1, true
			)
		if outer[0]:
			var t_pad := pad if outer[1] else 1.0
			var b_pad := pad if outer[3] else 1.0
			draw_line(
				Vector2(rect.position.x + inset, rect.position.y + t_pad),
				Vector2(rect.position.x + inset, rect.end.y - b_pad),
				Color(bevel_lit.r, bevel_lit.g, bevel_lit.b, 0.34), 1.1, true
			)
		if outer[3]:
			var l_pad := pad if outer[0] else 1.0
			var r_pad := pad if outer[2] else 1.0
			draw_line(
				Vector2(rect.position.x + l_pad, rect.end.y - inset),
				Vector2(rect.end.x - r_pad, rect.end.y - inset),
				Color(0.0, 0.0, 0.0, 0.28), 1.1, true
			)
		if outer[2]:
			var t_pad := pad if outer[1] else 1.0
			var b_pad := pad if outer[3] else 1.0
			draw_line(
				Vector2(rect.end.x - inset, rect.position.y + t_pad),
				Vector2(rect.end.x - inset, rect.end.y - b_pad),
				Color(0.0, 0.0, 0.0, 0.24), 1.1, true
			)

		# Quiet internal cell division seam inside multi-cell regions.
		var seam_col := Color(rim.r, rim.g, rim.b, 0.24)
		if not outer[2]:
			draw_line(
				Vector2(rect.end.x, rect.position.y + side * 0.14),
				Vector2(rect.end.x, rect.end.y - side * 0.14),
				seam_col, 1.0, true
			)
		if not outer[3]:
			draw_line(
				Vector2(rect.position.x + side * 0.14, rect.end.y),
				Vector2(rect.end.x - side * 0.14, rect.end.y),
				seam_col, 1.0, true
			)

		# Recessed felt socket dimple guiding where each domino half seats.
		var c := base_rect.get_center()
		var dimple_r := side * 0.078
		draw_circle(c + Vector2(0, side * 0.012), dimple_r, Color(0.0, 0.0, 0.0, 0.24), true, -1, true)
		draw_arc(c, dimple_r, 0.0, TAU, 24, Color(rim.r, rim.g, rim.b, 0.52), maxf(1.2, side * 0.022), true)
		draw_circle(c, maxf(1.2, side * 0.022), Color(rim.r, rim.g, rim.b, 0.34), true, -1, true)


func _draw_badge(index: int, pal: Dictionary) -> void:
	var clue := logic.clues[index]
	var text := str(clue.target)
	match clue.kind:
		"less": text = "<" + text
		"more": text = ">" + text
		"same": text = "="
		"distinct": text = "≠"
	var rect := cell_rect(clue.cells.min())
	var side := rect.size.x
	var font_size := maxi(1, roundi(side * 0.20))
	var state := logic.states[index]
	if state == Clue.CONFLICT:
		text += "!"
	elif state == Clue.MATCHED:
		text += "✓"
	var med := _medallion_colors(_colors[index], state, pal)
	var fill: Color = med["fill"]
	var ink: Color = med["ink"]
	var rim_col: Color = med["rim"]

	var width := _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var tag := Rect2(
		rect.position + Vector2(0.048, -0.012) * side,
		Vector2(maxf(width + side * 0.15, side * 0.35), side * 0.236)
	)
	var radius := maxi(4, roundi(side * 0.095))

	# Outer recessed dark bezel socket with bottom-right carved lip catchlight.
	var bezel := MenuStyle.panel(pal["bezel_dark"], radius + 1, Color(pal["bezel_lip"], 0.36))
	bezel.border_width_top = 0
	bezel.border_width_left = 0
	bezel.border_width_bottom = 1
	bezel.border_width_right = 1
	bezel.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
	bezel.shadow_offset = Vector2(0, maxf(1.0, side * 0.016))
	bezel.shadow_size = maxi(2, roundi(side * 0.032))
	draw_style_box(bezel, tag.grow(1.4))

	# Sculpted recessed enamel medallion face.
	var medallion := MenuStyle.panel(fill, radius, pal["bezel_dark"])
	medallion.set_border_width_all(1 if state == Clue.OPEN else 2)
	if state != Clue.OPEN:
		medallion.border_color = pal["bezel_dark"].lerp(rim_col, 0.35)
	draw_style_box(medallion, tag)

	# Recessed inner top bevel shadow + bottom inner lip glint.
	var h_pad := float(radius) * 0.72
	draw_line(
		Vector2(tag.position.x + h_pad, tag.position.y + 1.6),
		Vector2(tag.end.x - h_pad, tag.position.y + 1.6),
		Color(0.0, 0.0, 0.0, 0.22), 1.3, true
	)
	draw_line(
		Vector2(tag.position.x + h_pad, tag.end.y - 1.5),
		Vector2(tag.end.x - h_pad, tag.end.y - 1.5),
		Color(1.0, 1.0, 1.0, 0.16 if AppTheme.uses_glow() else 0.24), 1.0, true
	)

	var baseline := tag.get_center().y + (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5
	draw_string(_bold, Vector2(tag.position.x, baseline), text, HORIZONTAL_ALIGNMENT_CENTER,
			tag.size.x, font_size, ink)


func _draw_placed(pair: Vector2i, tile: Vector2i, active: bool, elevated := 0.0, slot := -1) -> void:
	if pair.x > pair.y:
		tile = Vector2i(tile.y, tile.x)
	_draw_tile(_pair_rect(pair).get_center(), cell_rect(0).size.x, tile,
			absi(pair.x - pair.y) == WIDTH, active, false, elevated, false, slot)


func _draw_tile(center: Vector2, pitch: float, tile: Vector2i, upright: bool, active: bool,
		blocked := false, elevated := 0.0, floating := false, slot := -1) -> void:
	var moving := slot >= 0 and _motion.progress(slot) < 1.0
	if moving:
		var offset := _tile_offset(slot)
		draw_set_transform(center + Vector2(offset.x, offset.y) * pitch, offset.z)
		center = Vector2.ZERO
		pitch *= 1.0 + offset.w
	var pal := _palette()
	var scale := 1.045 if floating else 1.0
	var draw_pitch := pitch * scale
	# The same rigid 2:1 body everywhere. The two pip centers are one cell apart.
	var extent := (Vector2(1, 2) if upright else Vector2(2, 1)) * draw_pitch * 0.85
	var side := draw_pitch * 0.69
	var lift := 1.0 if floating else (clampf(elevated, 0.0, 1.0) if active else 0.0)
	var lift_offset := Vector2(0.0, -side * (0.095 if floating else 0.052 * lift))
	var draw_center := center + lift_offset
	var rect := Rect2(draw_center - extent * 0.5, extent)
	var radius := maxi(3, roundi(side * 0.20))

	var fill: Color = pal["tile_face"]
	var ink: Color = pal["tile_pip"]
	var bevel_col: Color = pal["tile_bevel"]
	var sheen: Color = pal["tile_sheen"]
	var outline: Color = pal["tile_outline"]
	if blocked:
		fill = pal["blocked_face"]
		ink = pal["blocked_pip"]
		bevel_col = pal["blocked_bevel"]
	elif active:
		fill = pal["selected_face"]
		ink = pal["selected_pip"]
		bevel_col = pal["selected_bevel"]

	# 1. Grounded contact shadow or elevated floating drop shadow beneath the domino.
	var sh_base: Color = pal["shadow"]
	if floating:
		var far_sh := MenuStyle.panel(Color(sh_base.r, sh_base.g, sh_base.b, 0.0), radius)
		far_sh.shadow_color = Color(sh_base.r, sh_base.g, sh_base.b, sh_base.a * 0.72)
		far_sh.shadow_offset = Vector2(side * 0.09, side * 0.23)
		far_sh.shadow_size = maxi(4, roundi(side * 0.24))
		draw_style_box(far_sh, rect.grow(-1.0))
		var near_sh := MenuStyle.panel(Color(sh_base.r, sh_base.g, sh_base.b, 0.0), radius)
		near_sh.shadow_color = Color(sh_base.r, sh_base.g, sh_base.b, sh_base.a * 0.52)
		near_sh.shadow_offset = Vector2(side * 0.045, side * 0.13)
		near_sh.shadow_size = maxi(2, roundi(side * 0.11))
		draw_style_box(near_sh, rect.grow(-0.5))
	elif lift > 0.01:
		var elev_sh := MenuStyle.panel(Color(sh_base.r, sh_base.g, sh_base.b, 0.0), radius)
		elev_sh.shadow_color = Color(sh_base.r, sh_base.g, sh_base.b, sh_base.a * (0.85 - 0.12 * lift))
		elev_sh.shadow_offset = Vector2(side * (0.025 + 0.035 * lift), side * (0.065 + 0.095 * lift))
		elev_sh.shadow_size = maxi(3, roundi(side * (0.09 + 0.11 * lift)))
		draw_style_box(elev_sh, rect.grow(-0.5))
	else:
		var contact_sh := MenuStyle.panel(Color(sh_base.r, sh_base.g, sh_base.b, 0.0), radius)
		contact_sh.shadow_color = sh_base
		contact_sh.shadow_offset = Vector2(side * 0.025, side * 0.062)
		contact_sh.shadow_size = maxi(2, roundi(side * 0.085))
		draw_style_box(contact_sh, rect.grow(-0.5))

	# 2. Crisp dark outer casing + sculpted 3D ceramic slab with bottom-right chamfer bevel.
	var casing := MenuStyle.panel(outline, radius + 1)
	draw_style_box(casing, rect.grow(1.0))

	var slab := MenuStyle.panel(fill, radius, bevel_col)
	slab.border_width_top = 1
	slab.border_width_left = 1
	slab.border_width_right = maxi(1, roundi(side * 0.048))
	slab.border_width_bottom = maxi(2, roundi(side * 0.088))
	draw_style_box(slab, rect)

	# 3. Subtle directional top-left ceramic sheen & bottom-right chamfer bevel.
	var glaze_rect := Rect2(
		rect.position + Vector2(2.0, 2.0),
		Vector2(rect.size.x - 4.0, (rect.size.y - 4.0) * 0.44)
	)
	if glaze_rect.size.x > 4.0 and glaze_rect.size.y > 2.0:
		var glaze := MenuStyle.panel(
			Color(sheen.r, sheen.g, sheen.b, 0.16 if AppTheme.uses_glow() else 0.26),
			maxi(2, radius - 2)
		)
		glaze.corner_radius_bottom_left = 0
		glaze.corner_radius_bottom_right = 0
		draw_style_box(glaze, glaze_rect)
	var top_inset := maxf(1.2, side * 0.048)
	var span_pad := float(radius) * 0.85
	var sheen_alpha := 0.46 if AppTheme.uses_glow() else 0.72
	draw_line(
		rect.position + Vector2(span_pad, top_inset),
		Vector2(rect.end.x - span_pad, rect.position.y + top_inset),
		Color(sheen.r, sheen.g, sheen.b, sheen_alpha), maxf(1.1, side * 0.040), true
	)
	draw_line(
		rect.position + Vector2(top_inset, span_pad),
		Vector2(rect.position.x + top_inset, rect.end.y - span_pad - side * 0.04),
		Color(sheen.r, sheen.g, sheen.b, sheen_alpha * 0.72), maxf(1.0, side * 0.032), true
	)
	var inner_shade_y := rect.end.y - maxf(2.0, side * 0.095)
	draw_line(
		Vector2(rect.position.x + span_pad, inner_shade_y),
		Vector2(rect.end.x - span_pad, inner_shade_y),
		Color(bevel_col.r, bevel_col.g, bevel_col.b, 0.36), maxf(1.0, side * 0.025), true
	)

	# Crisp active or blocked selection rim around the ceramic casing.
	if active or blocked:
		var accent_col: Color = pal["error"] if blocked else pal["highlight"]
		var rim_box := MenuStyle.panel(Color.TRANSPARENT, radius + 2, accent_col)
		rim_box.set_border_width_all(maxi(2, roundi(side * 0.042)))
		draw_style_box(rim_box, rect.grow(1.5))

	# 4. Crisp etched center divider groove (dark concave crease + lower-right catchlight lip).
	var axis := Vector2.DOWN if upright else Vector2.RIGHT
	var bar := axis.orthogonal() * side * 0.33
	var groove_w := maxf(1.2, side * 0.042)
	var groove_shift := axis * maxf(0.8, side * 0.022)
	draw_line(
		draw_center - bar - groove_shift * 0.5,
		draw_center + bar - groove_shift * 0.5,
		Color(ink.r, ink.g, ink.b, 0.56), groove_w, true
	)
	draw_line(
		draw_center - bar + groove_shift,
		draw_center + bar + groove_shift,
		Color(sheen.r, sheen.g, sheen.b, 0.62 if AppTheme.uses_glow() else 0.78),
		maxf(0.9, side * 0.024), true
	)

	# 5. Recessed engraved pips on both halves.
	_draw_pips(draw_center - axis * draw_pitch * 0.5, side, tile.x, upright, ink, sheen)
	_draw_pips(draw_center + axis * draw_pitch * 0.5, side, tile.y, upright, ink, sheen)
	if moving:
		draw_set_transform(Vector2.ZERO)


func _draw_pips(center: Vector2, side: float, value: int, upright: bool,
		ink: Color, sheen := Color("f5f2ea")) -> void:
	var pattern: int = PIP_PATTERNS[value]
	var pip_r := maxf(1.5, side * 0.094)
	var light_alpha := 0.52 if AppTheme.uses_glow() else 0.74
	for i in 9:
		if pattern & (1 << i):
			var offset := Vector2(i % 3 - 1, i / 3 - 1)
			if upright:
				offset = Vector2(-offset.y, offset.x)
			var pos := center + offset * side * 0.255
			# Bottom-right concave catchlight rim outside the drilled pip lip.
			draw_circle(
				pos + Vector2(0.18, 0.22) * pip_r,
				pip_r * 0.98,
				Color(sheen.r, sheen.g, sheen.b, light_alpha), true, -1, true
			)
			# Solid engraved pip bowl.
			draw_circle(pos, pip_r, ink, true, -1, true)
			# Subtle interior concave depth shadow + lower-right ceramic glint at board scale.
			if pip_r >= 2.5:
				draw_circle(
					pos - Vector2(0.16, 0.18) * pip_r,
					pip_r * 0.56,
					Color(0.01, 0.02, 0.05, 0.44), true, -1, true
				)
				draw_circle(
					pos + Vector2(0.24, 0.25) * pip_r,
					maxf(0.65, pip_r * 0.22),
					Color(sheen.r, sheen.g, sheen.b, 0.22), true, -1, true
				)
