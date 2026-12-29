class_name TentsBoard
extends GlassBoard

signal cell_tapped(index: int)
signal tent_toggled(index: int)
signal grass_swiped(indices: PackedInt32Array, target_state: int)

const MEADOW_SHADER := preload("res://scripts/tents/tents_meadow.gdshader")
const MEADOW_ANIMATION_INTERVAL := 1.0 / 30.0
const MAX_CELLS := 81

const TOOL_PLAY := 0
const TOOL_GRASS := 1

var logic: TentsLogic
var active_tool: int = TOOL_PLAY

var _bold := MenuStyle.bold()
var _hint_cell: int = -1
var _pulse: float = 0.0
var _tween: Tween
var _focus_cell := Vector2i.ZERO
var _meadow_redraw_accum: float = 0.0
var _motion := BoardMotion.new(self)

var _grass_mask := PackedInt32Array()
var _tent_mask := PackedInt32Array()
var _tree_mask := PackedInt32Array()
var _row_met_mask := PackedInt32Array()
var _col_met_mask := PackedInt32Array()

# Pointer tap / Grass-swipe state
var _drag_pointer: int = -1
var _drag_cells: Array[Vector2i] = []
var _last_drag_cell := Vector2i(-1, -1)
var _drag_start_state: int = TentsLogic.EMPTY


func _init() -> void:
	super(MEADOW_SHADER)
	_grass_mask.resize(MAX_CELLS)
	_tent_mask.resize(MAX_CELLS)
	_tree_mask.resize(MAX_CELLS)
	_row_met_mask.resize(9)
	_col_met_mask.resize(9)
	set_process(false)


func _ready() -> void:
	super._ready()
	hidden.connect(_cancel_drag)
	visibility_changed.connect(_sync_meadow_animation)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	if not PlatformSettings.settings_changed.is_connected(_sync_shader_settings):
		PlatformSettings.settings_changed.connect(_sync_shader_settings)
	_sync_shader_settings()


func _notification(what: int) -> void:
	if _lost_input_focus(what) or what == NOTIFICATION_EXIT_TREE:
		_cancel_drag()


func _apply_glass_theme() -> void:
	super._apply_glass_theme()
	if not AppTheme.palette.is_custom():
		var frame: StyleBoxFlat
		if AppTheme.is_neon:
			var rim := AppTheme.get_color("grid_line_thick")
			frame = MenuStyle.panel(Color("0c2019"), 14, rim)
			frame.shadow_color = Color(rim.clamp(), 0.20)
			frame.shadow_size = 12
			frame.shadow_offset = Vector2.ZERO
		elif AppTheme.is_dark:
			frame = MenuStyle.panel(Color("152b1f"), 14, Color("4c785c"))
			frame.shadow_color = Color("040e0880")
			frame.shadow_size = 12
			frame.shadow_offset = Vector2(0, 5)
		else:
			frame = MenuStyle.panel(Color("c6de98"), 14, Color("5a7d52"))
			frame.shadow_color = Color("162b143c")
			frame.shadow_size = 10
			frame.shadow_offset = Vector2(0, 4)
		frame.set_expand_margin_all(5)
		_tray.add_theme_stylebox_override("panel", frame)
	_sync_shader_settings()


func _should_animate_meadow() -> bool:
	return not PlatformSettings.reduce_motion and mouse_filter != MOUSE_FILTER_IGNORE


func _sync_shader_settings() -> void:
	_surface.set_shader_parameter("dark_mode", AppTheme.is_dark)
	_surface.set_shader_parameter("uses_glow", AppTheme.uses_glow())
	if AppTheme.palette.is_custom():
		_surface.set_shader_parameter("paper", AppTheme.get_color("cell_background").clamp())
		_surface.set_shader_parameter("primary", AppTheme.get_color("text_primary").clamp())
		_surface.set_shader_parameter("secondary", AppTheme.get_color("text_secondary").clamp())
	_sync_meadow_animation()
	queue_redraw()


func _sync_meadow_animation() -> void:
	var animate := _should_animate_meadow()
	_surface.set_shader_parameter("animate_meadow", animate)
	var active := logic != null and animate and visible
	if not active:
		_meadow_redraw_accum = 0.0
	set_process(active)


func _process(delta: float) -> void:
	if logic == null or not _should_animate_meadow() or not is_visible_in_tree():
		_meadow_redraw_accum = 0.0
		if not _should_animate_meadow():
			_surface.set_shader_parameter("animate_meadow", false)
		if logic == null or not _should_animate_meadow() or not visible:
			set_process(false)
		return
	if not OS.low_processor_usage_mode:
		return
	_meadow_redraw_accum += delta
	if _meadow_redraw_accum >= MEADOW_ANIMATION_INTERVAL:
		_meadow_redraw_accum = fmod(_meadow_redraw_accum, MEADOW_ANIMATION_INTERVAL)
		_tray.queue_redraw()


func _sync_meadow_state(animate := false) -> void:
	if logic == null:
		return
	var n := logic.puzzle.size
	var count := mini(logic.cells.size(), MAX_CELLS)
	var previewing := _drag_cells.size() > 1
	var preview_target := TentsLogic.swipe_grass_target(_drag_start_state)
	for i in MAX_CELLS:
		if i >= count:
			_grass_mask[i] = 0
			_tent_mask[i] = 0
			_tree_mask[i] = 0
			continue
		var is_tree := logic.puzzle.trees[i] == 1
		var state := logic.cells[i]
		var shown_state := state
		if previewing and not is_tree and state != TentsLogic.TENT:
			var cell := Vector2i(i % n, i / n)
			if _drag_cells.has(cell):
				shown_state = preview_target
		var grass := not is_tree and shown_state == TentsLogic.GRASS
		var tent := not is_tree and state == TentsLogic.TENT
		if _grass_mask[i] != int(grass) or _tent_mask[i] != int(tent):
			if animate and (grass or tent):
				_motion.play(0.19 if tent else 0.13, i)
			else:
				_motion.stop(i)
		_tree_mask[i] = 1 if is_tree else 0
		_grass_mask[i] = int(grass)
		_tent_mask[i] = int(tent)
	for k in 9:
		if k < n:
			_row_met_mask[k] = 1 if (logic.row_met[k] != 0 and logic.row_over[k] == 0) else 0
			_col_met_mask[k] = 1 if (logic.col_met[k] != 0 and logic.col_over[k] == 0) else 0
		else:
			_row_met_mask[k] = 0
			_col_met_mask[k] = 0
	_surface.set_shader_parameter("side", n)
	_surface.set_shader_parameter("grass_mask", _grass_mask)
	_surface.set_shader_parameter("tent_mask", _tent_mask)
	_surface.set_shader_parameter("tree_mask", _tree_mask)
	_surface.set_shader_parameter("row_met", _row_met_mask)
	_surface.set_shader_parameter("col_met", _col_met_mask)


func setup(model: TentsLogic) -> void:
	_motion.clear()
	_cancel_drag()
	if _tween:
		_tween.kill()
		_tween = null
	logic = model
	_hint_cell = -1
	_pulse = 0.0
	_focus_cell = Vector2i.ZERO
	focus_mode = FOCUS_ALL if logic != null and mouse_filter != MOUSE_FILTER_IGNORE else FOCUS_NONE
	if logic != null:
		var n := logic.puzzle.size
		_setup_tiles(n, n, Color("1f4933"))
		_sync_meadow_state()
	else:
		_tray.hide()
	_sync_meadow_animation()
	queue_redraw()


func refresh(highlight_index: int = -1) -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_hint_cell = highlight_index
	_pulse = 0.0
	if highlight_index >= 0 and is_inside_tree():
		if PlatformSettings.reduce_motion:
			_pulse = 0.9
			_tween = create_tween()
			_tween.tween_interval(0.65)
			_tween.tween_callback(_set_pulse.bind(0.0))
		else:
			_tween = create_tween()
			_tween.tween_method(_set_pulse, 1.0, 0.0, 0.65)
	_sync_meadow_state(true)
	_sync_meadow_animation()
	queue_redraw()


func _set_pulse(val: float) -> void:
	_pulse = val
	queue_redraw()


## Reserve top and left gutters for column/row tent counts in the same rect
## used for GlassBoard tray placement, hit-testing, and replay previews.
func grid_rect() -> Rect2:
	var base := super.grid_rect()
	if logic == null:
		return base
	var n := logic.puzzle.size
	var gutter := base.size.x * 0.88 / (n + 0.88)
	return Rect2(base.position + Vector2.ONE * gutter, base.size - Vector2.ONE * gutter)


func cell_rect(col: int, row: int) -> Rect2:
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	return Rect2(grid.position + Vector2(col * side, row * side), Vector2(side, side))


func _pos_to_cell(pos: Vector2) -> Vector2i:
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	var col := clampi(int((pos.x - grid.position.x) / side), 0, n - 1)
	var row := clampi(int((pos.y - grid.position.y) / side), 0, n - 1)
	return Vector2i(col, row)


func _gui_input(event: InputEvent) -> void:
	if logic == null or logic.is_completed or mouse_filter == MOUSE_FILTER_IGNORE \
			or event.device == InputEvent.DEVICE_ID_EMULATION:
		return

	if event is InputEventKey:
		if not has_focus() or not event.pressed or event.alt_pressed \
				or event.ctrl_pressed or event.meta_pressed:
			return
		var n := logic.puzzle.size
		match event.keycode:
			KEY_LEFT:
				_focus_cell.x = maxi(0, _focus_cell.x - 1)
			KEY_RIGHT:
				_focus_cell.x = mini(n - 1, _focus_cell.x + 1)
			KEY_UP:
				_focus_cell.y = maxi(0, _focus_cell.y - 1)
			KEY_DOWN:
				_focus_cell.y = mini(n - 1, _focus_cell.y + 1)
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
				if not event.echo:
					var idx := _focus_cell.y * n + _focus_cell.x
					if logic.can_edit(idx):
						cell_tapped.emit(idx)
			KEY_T:
				if not event.echo:
					var idx := _focus_cell.y * n + _focus_cell.x
					if logic.can_edit(idx):
						tent_toggled.emit(idx)
			KEY_G:
				if not event.echo:
					var idx := _focus_cell.y * n + _focus_cell.x
					if logic.can_edit(idx) and logic.cells[idx] != TentsLogic.TENT:
						grass_swiped.emit(
							PackedInt32Array([idx]),
							TentsLogic.swipe_grass_target(logic.cells[idx])
						)
			_:
				return
		queue_redraw()
		accept_event()
		return

	var pointer := -1
	var pressed := false
	var released := false
	var canceled := false
	var pos := Vector2.ZERO

	if event is InputEventScreenTouch:
		if event.index != 0:
			return
		pointer = event.index
		pressed = event.pressed
		released = not pressed
		canceled = event.canceled
		pos = event.position
	elif event is InputEventScreenDrag:
		if event.index != 0:
			return
		pointer = event.index
		pos = event.position
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed and not event.canceled and _drag_cells.is_empty() \
					and grid_rect().has_point(event.position):
				var cell := _pos_to_cell(event.position)
				var idx := cell.y * logic.puzzle.size + cell.x
				if logic.can_edit(idx):
					tent_toggled.emit(idx)
					accept_event()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		pressed = event.pressed
		released = not pressed
		canceled = event.canceled
		pos = event.position
	elif event is InputEventMouseMotion:
		pos = event.position
	else:
		return

	if not _drag_cells.is_empty() and pointer != _drag_pointer:
		return

	if canceled:
		_cancel_drag()
		accept_event()
		return

	if pressed:
		if not grid_rect().has_point(pos):
			return
		var cell := _pos_to_cell(pos)
		var idx := cell.y * logic.puzzle.size + cell.x
		if not logic.can_edit(idx):
			return
		_drag_pointer = pointer
		_last_drag_cell = cell
		_drag_cells = [cell]
		_drag_start_state = logic.cells[idx]
		DragEffect.suppress()
		queue_redraw()
		accept_event()
	elif not _drag_cells.is_empty():
		if grid_rect().has_point(pos):
			_extend_drag(_pos_to_cell(pos))
		if released:
			var path := _drag_cells.duplicate()
			var start_state := _drag_start_state
			# Retain the painted mask until the move commits so the tufts don't restart.
			_cancel_drag(false)
			var n := logic.puzzle.size
			if path.size() == 1:
				var c0: Vector2i = path[0]
				cell_tapped.emit(c0.y * n + c0.x)
			else:
				var indices := PackedInt32Array()
				for c in path:
					indices.append(c.y * n + c.x)
				grass_swiped.emit(indices, TentsLogic.swipe_grass_target(start_state))
			_sync_meadow_state()
		accept_event()


func _extend_drag(cell: Vector2i) -> void:
	if cell == _last_drag_cell:
		return
	for step in Geometry2D.bresenham_line(_last_drag_cell, cell):
		if not _drag_cells.has(step):
			_drag_cells.append(step)
	_last_drag_cell = cell
	_sync_meadow_state(true)
	queue_redraw()


func _cancel_drag(restore := true) -> void:
	if _drag_cells.is_empty():
		return
	_drag_cells.clear()
	_drag_pointer = -1
	DragEffect.unsuppress()
	if restore:
		_sync_meadow_state()
	queue_redraw()


func _badge_pair(base_bg: Color, min_ratio: float = 6.5) -> Array[Color]:
	var bg := base_bg.clamp()
	var white_c := ThemePalette.contrast_ratio(Color.WHITE, bg)
	var black_c := ThemePalette.contrast_ratio(Color.BLACK, bg)
	if white_c >= min_ratio:
		return [bg, Color.WHITE]
	if black_c >= min_ratio:
		return [bg, Color.BLACK]
	# Gently darken for crisp white ink while preserving the custom hue.
	for step in 8:
		bg = bg.darkened(0.14)
		if ThemePalette.contrast_ratio(Color.WHITE, bg) >= min_ratio:
			return [bg, Color.WHITE]
	return [Color("141a28"), Color.WHITE]


func _palette_colors() -> Dictionary:
	var custom := AppTheme.palette.is_custom()
	var err := AppTheme.custom_color("text_error", Color("d92646"))
	if custom:
		var paper := AppTheme.get_color("cell_background").clamp()
		var bg := AppTheme.get_color("background").clamp()
		var btn_bg := AppTheme.get_color("button_bg").clamp()
		var primary := AppTheme.get_color("text_primary").clamp()
		var secondary := AppTheme.get_color("text_secondary").clamp()
		var dark_paper := ThemePalette.is_dark_color(paper)
		var grass_bg := paper.lerp(secondary if not dark_paper else bg, 0.24)
		var grass_ink := primary if ThemePalette.contrast_ratio(primary, grass_bg) >= 4.5 else MenuStyle.on_accent(grass_bg)
		var grass_outline := MenuStyle.on_accent(grass_ink)
		var tree_fill := secondary if ThemePalette.contrast_ratio(secondary, paper) >= 3.2 else primary
		var tree_shadow := tree_fill.darkened(0.28)
		var tree_hi := tree_fill.lightened(0.28 if not dark_paper else 0.24)
		# Always use a crisp dark contour so custom_light trees never get white cutouts on bright paper.
		var tree_outline := tree_fill.darkened(0.66) if not dark_paper else bg.darkened(0.55)
		var tent_base := primary
		if ThemePalette.contrast_ratio(tent_base, paper) < 3.5:
			tent_base = Color("ffb547") if dark_paper else Color("c94a1c")
		var tent_fill := tent_base.darkened(0.10) if dark_paper else tent_base
		var tent_hi := tent_base.lightened(0.22 if dark_paper else 0.34)
		var tent_outline := tent_base.darkened(0.68) if not dark_paper else Color("140904")
		var tent_door := tent_base.darkened(0.76) if not dark_paper else Color("1c0d05")
		var tent_lantern := Color("ffe998") if dark_paper else Color("ffdf70")
		var tent_halo := tent_base.lerp(Color("ffd068"), 0.58)
		# Separate open clue badges cleanly from the page background while keeping >= 6.5:1 ink contrast.
		var open_bg := btn_bg.lightened(0.18) if dark_paper else btn_bg.darkened(0.14)
		if ThemePalette.contrast_ratio(open_bg, bg) < 1.8:
			open_bg = Color("2a3548") if dark_paper else Color("cfd9e2")
		var target_ratio := 9.0 if AppTheme.uses_glow() else 6.5
		var open_pair := _badge_pair(open_bg, target_ratio)
		var clue_bg := open_pair[0]
		var clue_ink := primary if ThemePalette.contrast_ratio(primary, clue_bg) >= target_ratio else open_pair[1]
		var met_pair := _badge_pair(secondary, target_ratio)
		var over_pair := _badge_pair(err, target_ratio)
		var hint_col := AppTheme.custom_color("text_secondary", secondary)
		var focus_col := AppTheme.custom_color("text_primary", primary)
		return {
			"grass_ink": grass_ink,
			"grass_outline": grass_outline,
			"tree_shadow": tree_shadow,
			"tree_fill": tree_fill,
			"tree_hi": tree_hi,
			"tree_outline": tree_outline,
			"trunk": Color("5e3d24") if not dark_paper else Color("c89d76"),
			"trunk_hi": Color("855a37") if not dark_paper else Color("e0ba94"),
			"tent_fill": tent_fill,
			"tent_hi": tent_hi,
			"tent_door": tent_door,
			"tent_outline": tent_outline,
			"tent_lantern": tent_lantern,
			"tent_halo": tent_halo,
			"clue_bg": clue_bg,
			"clue_ink": clue_ink,
			"met_bg": met_pair[0],
			"met_ink": met_pair[1],
			"over_bg": over_pair[0],
			"over_ink": over_pair[1],
			"err": err,
			"hint": hint_col,
			"focus": focus_col,
		}
	if AppTheme.is_neon:
		# Colors stay comfortably under ACES bloom clip after GlassBoard's 0.7 content_tint.
		return {
			"grass_ink": Color("96f5be"),
			"grass_outline": Color("071c13"),
			"tree_shadow": Color("15663e"),
			"tree_fill": Color("27a866"),
			"tree_hi": Color("74f2ab"),
			"tree_outline": Color("061610"),
			"trunk": Color("a86d3e"),
			"trunk_hi": Color("d49866"),
			"tent_fill": Color("e6822b"),
			"tent_hi": Color("ffc859"),
			"tent_door": Color("241005"),
			"tent_outline": Color("120803"),
			"tent_lantern": Color("fff1ab"),
			"tent_halo": Color("ffc052"),
			"clue_bg": Color("264152"),
			"clue_ink": Color("f5fff9"),
			"met_bg": Color("094d2f"),
			"met_ink": Color("ffffff"),
			"over_bg": Color("8f1128"),
			"over_ink": Color("ffffff"),
			"err": Color("ff4763"),
			"hint": Color("55f2c5"),
			"focus": Color("f5fff9"),
		}
	if AppTheme.is_dark:
		return {
			"grass_ink": Color("93ebb5"),
			"grass_outline": Color("0a1d14"),
			"tree_shadow": Color("18643b"),
			"tree_fill": Color("2ca15f"),
			"tree_hi": Color("6ce09a"),
			"tree_outline": Color("07150e"),
			"trunk": Color("a36a3c"),
			"trunk_hi": Color("cc9360"),
			"tent_fill": Color("df7b26"),
			"tent_hi": Color("ffbe55"),
			"tent_door": Color("261105"),
			"tent_outline": Color("140903"),
			"tent_lantern": Color("fff0a6"),
			"tent_halo": Color("ffbe4f"),
			"clue_bg": Color("2d4658"),
			"clue_ink": Color("f7fffb"),
			"met_bg": Color("0b5233"),
			"met_ink": Color("ffffff"),
			"over_bg": Color("96142b"),
			"over_ink": Color("ffffff"),
			"err": Color("ff4f6a"),
			"hint": Color("32d4a5"),
			"focus": Color("ffffff"),
		}
	return {
		"grass_ink": Color("114a2b"),
		"grass_outline": Color("e9f7df"),
		"tree_shadow": Color("125c33"),
		"tree_fill": Color("228a4c"),
		"tree_hi": Color("52c474"),
		"tree_outline": Color("092b17"),
		"trunk": Color("663c1e"),
		"trunk_hi": Color("8f5c34"),
		"tent_fill": Color("d65d1c"),
		"tent_hi": Color("f7a33b"),
		"tent_door": Color("261005"),
		"tent_outline": Color("1f0c04"),
		"tent_lantern": Color("ffec9e"),
		"tent_halo": Color("ffd269"),
		"clue_bg": Color("203c32"),
		"clue_ink": Color("ffffff"),
		"met_bg": Color("0d5936"),
		"met_ink": Color("ffffff"),
		"over_bg": Color("96142c"),
		"over_ink": Color("ffffff"),
		"err": Color("c91c3b"),
		"hint": Color("0b8a6a"),
		"focus": Color("0b3622"),
	}


func _draw() -> void:
	if logic == null:
		return
	var grid := grid_rect()
	var n := logic.puzzle.size
	var side := grid.size.x / n
	if side < 1.0:
		return

	var pal := _palette_colors()
	_draw_clue_gutters(grid, side, pal)

	var pad := maxf(1.2, side * 0.032)
	var previewing := _drag_cells.size() > 1
	var preview_target := TentsLogic.swipe_grass_target(_drag_start_state)

	for i in logic.cells.size():
		var col := i % n
		var row := i / n
		var cell := Vector2i(col, row)
		var full := Rect2(grid.position + Vector2(col * side, row * side), Vector2(side, side))
		var tile := full.grow(-pad)
		var center := tile.get_center()
		var is_tree := logic.puzzle.trees[i] == 1
		var state := logic.cells[i]

		var is_preview_cell := previewing and not is_tree and state != TentsLogic.TENT and _drag_cells.has(cell)

		if is_tree:
			_draw_tree(center, side, col, row, pal)
		elif is_preview_cell:
			_draw_swipe_preview(center, side, preview_target, pal, _motion.progress(i))
		elif state == TentsLogic.GRASS:
			_draw_grass_tuft(center, side, pal["grass_ink"], pal["grass_outline"], _motion.progress(i))
		elif state == TentsLogic.TENT:
			_draw_tent(center, side, pal, _motion.progress(i))
			var light := _finish_wave(float(col + row) / (2 * n - 2))
			if light > 0.0:
				var lantern := center + Vector2.DOWN * side * 0.14
				draw_circle(lantern, side * 0.24, Color("ffb742", light * 0.36), true, -1.0, true)
				draw_circle(lantern, side * 0.095 * light, Color("fff6ac"), true, -1.0, true)
			if logic.touching_conflicts[i] != 0 or logic.orphan_conflicts[i] != 0:
				_draw_tent_conflict(tile, side, pal["err"])

		if i == _hint_cell and _pulse > 0.0:
			_draw_hint_highlight(tile, side, pal["hint"], _pulse)

	if logic.has_touching_conflict:
		_draw_touching_links(grid, side, pal["err"])

	if _drag_cells.size() == 1 and _drag_start_state != TentsLogic.TENT:
		_draw_swipe_cues(_drag_cells[0], grid, side, pal)

	if has_focus() and mouse_filter != MOUSE_FILTER_IGNORE and not logic.is_completed:
		var fc := Vector2i(clampi(_focus_cell.x, 0, n - 1), clampi(_focus_cell.y, 0, n - 1))
		var focus_tile := cell_rect(fc.x, fc.y).grow(-pad)
		_draw_focus_ring(focus_tile, side, pal["focus"])


func _draw_clue_gutters(grid: Rect2, side: float, pal: Dictionary) -> void:
	var n := logic.puzzle.size
	var badge_w := side * 0.78
	var badge_h := side * 0.72
	var radius := maxi(4, roundi(side * 0.18))
	var font_size := maxi(11, roundi(side * 0.44))
	var baseline := (_bold.get_ascent(font_size) - _bold.get_descent(font_size)) * 0.5

	for r in n:
		var center := Vector2(grid.position.x - side * 0.46, grid.position.y + (r + 0.5) * side)
		var met := logic.row_met[r] != 0
		var over := logic.row_over[r] != 0
		_draw_clue_badge(
			center, Vector2(badge_w, badge_h), radius, font_size, baseline,
			logic.puzzle.row_clues[r], met, over, pal
		)
	for c in n:
		var center := Vector2(grid.position.x + (c + 0.5) * side, grid.position.y - side * 0.46)
		var met := logic.col_met[c] != 0
		var over := logic.col_over[c] != 0
		_draw_clue_badge(
			center, Vector2(badge_w, badge_h), radius, font_size, baseline,
			logic.puzzle.col_clues[c], met, over, pal
		)


func _draw_clue_badge(
		center: Vector2,
		extent: Vector2,
		radius: int,
		font_size: int,
		baseline: float,
		target: int,
		met: bool,
		over: bool,
		pal: Dictionary) -> void:
	var bg: Color = pal["over_bg"] if over else (pal["met_bg"] if met else pal["clue_bg"])
	var ink: Color = pal["over_ink"] if over else (pal["met_ink"] if met else pal["clue_ink"])
	var border := Color(ink, 0.52) if (met or over) else Color(pal["clue_ink"], 0.25)
	var box := MenuStyle.panel(bg, radius, border)
	if over:
		box.set_border_width_all(2)
	var rect := Rect2(center - extent * 0.5, extent)
	draw_style_box(box, rect)

	var text := "%d!" % target if over else str(target)
	var x_shift := -extent.x * 0.13 if met else 0.0
	draw_string(
		_bold,
		Vector2(rect.position.x + x_shift, center.y + baseline),
		text,
		HORIZONTAL_ALIGNMENT_CENTER,
		extent.x,
		font_size,
		ink
	)
	if met:
		var ck := center + Vector2(extent.x * 0.24, extent.y * 0.04)
		var s := minf(extent.x, extent.y)
		var pts := PackedVector2Array([
			ck + Vector2(-s * 0.12, 0.0),
			ck + Vector2(-s * 0.03, s * 0.10),
			ck + Vector2(s * 0.13, -s * 0.10),
		])
		draw_polyline(pts, ink, maxf(1.6, s * 0.075), true)


func _draw_ellipse(center: Vector2, rx: float, ry: float, color: Color, segments: int = 18) -> void:
	var pts := PackedVector2Array()
	pts.resize(segments)
	for k in segments:
		var ang := TAU * float(k) / float(segments)
		pts[k] = center + Vector2(cos(ang) * rx, sin(ang) * ry)
	draw_colored_polygon(pts, color)


func _draw_tree(center: Vector2, side: float, col: int, row: int, pal: Dictionary) -> void:
	var outline: Color = pal["tree_outline"]
	var shadow_foliage: Color = pal["tree_shadow"]
	var fill: Color = pal["tree_fill"]
	var hi: Color = pal["tree_hi"]
	var stroke := maxf(1.4, side * 0.038)

	# Subtle deterministic woodland variety across tree positions.
	var hash_v := ((col * 7 + row * 13) % 5) - 2
	var lean := float(hash_v) * side * 0.006
	var w_scale := 1.0 + float((col * 3 + row * 5) % 3 - 1) * 0.035

	# Soft elliptical canopy drop shadow grounded on the sunlit meadow.
	_draw_ellipse(
		center + Vector2(side * 0.045, side * 0.31),
		side * 0.34 * w_scale,
		side * 0.105,
		Color(0.02, 0.08, 0.04, 0.34 if not AppTheme.is_dark else 0.42)
	)

	# Sculpted tapered woodland trunk with bark highlight.
	var tw_top := side * 0.068
	var tw_bot := side * 0.088
	var trunk_pts := PackedVector2Array([
		center + Vector2(-tw_top, side * 0.14),
		center + Vector2(tw_top, side * 0.14),
		center + Vector2(tw_bot, side * 0.35),
		center + Vector2(-tw_bot, side * 0.35),
	])
	draw_colored_polygon(trunk_pts, pal["trunk"])
	var bark_hi := PackedVector2Array([
		center + Vector2(-tw_top, side * 0.15),
		center + Vector2(-tw_top * 0.15, side * 0.15),
		center + Vector2(-tw_bot * 0.15, side * 0.34),
		center + Vector2(-tw_bot * 0.85, side * 0.34),
	])
	draw_colored_polygon(bark_hi, pal["trunk_hi"])
	draw_polyline(
		PackedVector2Array([trunk_pts[0], trunk_pts[1], trunk_pts[2], trunk_pts[3], trunk_pts[0]]),
		outline, stroke * 0.9, true
	)

	# Three lush scalloped pine tiers (broad shaded skirt -> rich mid boughs -> sunlit crown).
	var tiers: Array = [
		{"top_y": -0.05, "bot_y": 0.24, "mid_y": 0.18, "w": 0.36 * w_scale, "col": shadow_foliage, "tip": 0.03},
		{"top_y": -0.22, "bot_y": 0.08, "mid_y": 0.03, "w": 0.30 * w_scale, "col": fill, "tip": 0.025},
		{"top_y": -0.39, "bot_y": -0.08, "mid_y": -0.12, "w": 0.22 * w_scale, "col": hi, "tip": 0.018},
	]
	for t_idx in tiers.size():
		var td: Dictionary = tiers[t_idx]
		var ty: float = td["top_y"] * side
		var by: float = td["bot_y"] * side
		var my: float = td["mid_y"] * side
		var hw: float = td["w"] * side
		var dip: float = td["tip"] * side
		var apex := center + Vector2(lean * float(t_idx + 1) * 0.5, ty)
		var poly := PackedVector2Array([
			apex,
			center + Vector2(hw, my),
			center + Vector2(hw * 0.42, by - dip),
			center + Vector2(0.0, by + dip * 0.6),
			center + Vector2(-hw * 0.42, by - dip),
			center + Vector2(-hw, my),
		])
		if t_idx > 0:
			# Subtle under-bough cast shadow onto the tier below.
			var sh_poly := PackedVector2Array()
			for pt in poly:
				sh_poly.append(pt + Vector2(0.0, side * 0.038))
			draw_colored_polygon(sh_poly, Color(outline, 0.28))
		draw_colored_polygon(poly, td["col"])
		# Sunlit left-slope catchlight so each bough reads with crisp 3D volume.
		var sheen := PackedVector2Array([
			apex,
			center + Vector2(-hw * 0.12, by - dip * 0.3),
			center + Vector2(-hw * 0.45, by - dip * 0.8),
			center + Vector2(-hw * 0.92, my),
		])
		draw_colored_polygon(sheen, Color(1.0, 0.99, 0.90, 0.14 if not AppTheme.palette.is_custom() else 0.10))
		var closed := PackedVector2Array(poly)
		closed.append(poly[0])
		draw_polyline(closed, outline, stroke, true)


func _draw_tent(center: Vector2, side: float, pal: Dictionary, t: float) -> void:
	var outline: Color = pal["tent_outline"]
	var fill: Color = pal["tent_fill"]
	var hi: Color = pal["tent_hi"]
	var door_col: Color = pal["tent_door"]
	var lantern_col: Color = pal["tent_lantern"]
	var halo_col: Color = pal["tent_halo"]
	var stroke := maxf(1.5, side * 0.044)
	var glow_scale := (0.72 if AppTheme.uses_glow() else 1.0) * smoothstep(0.22, 0.83, t)

	# Warm campfire / lantern ambient halo grounded beneath the tent.
	var halo_pos := center + Vector2(0.0, side * 0.16)
	_draw_ellipse(halo_pos, side * 0.44, side * 0.22, Color(halo_col, 0.16 * glow_scale))
	_draw_ellipse(halo_pos, side * 0.31, side * 0.15, Color(lantern_col, 0.22 * glow_scale))

	# Grounded drop shadow under tent footprint.
	_draw_ellipse(
		center + Vector2(side * 0.025, side * 0.305),
		side * 0.37,
		side * 0.085,
		Color(0.04, 0.03, 0.02, 0.34)
	)

	# Taut guy-lines anchored to tiny timber stakes on either side.
	var ground := center + Vector2.DOWN * side * 0.29
	var height := lerpf(0.22, 1.0, BoardMotion.settle(clampf((t - 0.16) / 0.84, 0.0, 1.0)))
	var peg_l := ground + Vector2(-0.41, -0.16 * (1.0 - smoothstep(0.0, 0.23, t))) * side
	var peg_r := ground + Vector2(0.41, -0.16 * (1.0 - smoothstep(0.05, 0.28, t))) * side
	var eave_l := ground + Vector2(-0.22, -0.24 * height) * side
	var eave_r := ground + Vector2(0.22, -0.24 * height) * side
	var guy_col := Color(outline, 0.65)
	draw_line(eave_l, peg_l, guy_col, maxf(1.0, side * 0.024), true)
	draw_line(eave_r, peg_r, guy_col, maxf(1.0, side * 0.024), true)
	draw_circle(peg_l, maxf(1.4, side * 0.032), outline, true, -1.0, true)
	draw_circle(peg_r, maxf(1.4, side * 0.032), outline, true, -1.0, true)

	# Crossed wooden ridge poles peeking above the apex.
	if t < 1.0:
		draw_set_transform(Vector2(0, ground.y * (1.0 - height)), 0, Vector2(1, height))
	draw_line(center + Vector2(-side * 0.075, -side * 0.37), center + Vector2(side * 0.06, -side * 0.21), outline, stroke * 1.05, true)
	draw_line(center + Vector2(side * 0.075, -side * 0.37), center + Vector2(-side * 0.06, -side * 0.21), outline, stroke * 1.05, true)

	# Sculpted two-tone A-frame canvas (sunlit left slope + warm shaded right slope).
	var apex := center + Vector2(0.0, -side * 0.29)
	var bot_r := center + Vector2(side * 0.35, side * 0.29)
	var bot_l := center + Vector2(-side * 0.35, side * 0.29)
	var bot_mid := center + Vector2(0.0, side * 0.29)

	draw_colored_polygon(PackedVector2Array([apex, bot_mid, bot_l]), hi)
	draw_colored_polygon(PackedVector2Array([apex, bot_r, bot_mid]), fill)

	# Subtle sunlit ridge accent down the left canvas seam.
	draw_line(apex + Vector2(-side * 0.015, side * 0.05), center + Vector2(-side * 0.015, -side * 0.04),
			Color(1.0, 0.98, 0.88, 0.32 * glow_scale), maxf(1.2, side * 0.028), true)

	# Crisp perimeter outline around the pitched tent.
	draw_polyline(PackedVector2Array([apex, bot_r, bot_l, apex]), outline, stroke, true)

	# High-contrast dark triangular doorway with warm glowing lantern/hearth inside.
	var door_top := center + Vector2(0.0, -side * 0.05)
	var door_r := center + Vector2(side * 0.145, side * 0.29)
	var door_l := center + Vector2(-side * 0.145, side * 0.29)
	draw_colored_polygon(PackedVector2Array([door_top, door_r, door_l]), door_col)

	# Warm glowing inner campfire / lantern triangle radiating up from the threshold.
	var glow_top := center + Vector2(0.0, side * 0.075)
	var glow_r := center + Vector2(side * 0.088, side * 0.282)
	var glow_l := center + Vector2(-side * 0.088, side * 0.282)
	draw_colored_polygon(PackedVector2Array([glow_top, glow_r, glow_l]), Color(halo_col, 0.72 * glow_scale))
	var core_top := center + Vector2(0.0, side * 0.145)
	var core_r := center + Vector2(side * 0.048, side * 0.282)
	var core_l := center + Vector2(-side * 0.048, side * 0.282)
	draw_colored_polygon(PackedVector2Array([core_top, core_r, core_l]), Color(lantern_col, 0.92 * glow_scale))

	# Crisp doorway edge flaps framing the glowing interior.
	draw_polyline(PackedVector2Array([door_l, door_top, door_r]), outline, maxf(1.1, stroke * 0.75), true)
	if t < 1.0:
		draw_set_transform(Vector2.ZERO)


func _draw_grass_tuft(center: Vector2, side: float, color: Color, backing: Color, t: float) -> void:
	var stroke := maxf(1.5, side * 0.044)
	var base_y := center.y + side * 0.17
	if t < 1.0:
		var height := lerpf(0.26, 1.0, BoardMotion.settle(t))
		draw_set_transform(Vector2(0, base_y * (1.0 - height)), 0, Vector2(1, height))
	var blades: Array = [
		PackedVector2Array([
			Vector2(center.x - side * 0.02, base_y),
			Vector2(center.x - side * 0.01, center.y - side * 0.02),
			Vector2(center.x + side * 0.03, center.y - side * 0.18),
		]),
		PackedVector2Array([
			Vector2(center.x - side * 0.06, base_y),
			Vector2(center.x - side * 0.11, center.y + side * 0.01),
			Vector2(center.x - side * 0.21, center.y - side * 0.11),
		]),
		PackedVector2Array([
			Vector2(center.x + side * 0.06, base_y),
			Vector2(center.x + side * 0.12, center.y + side * 0.01),
			Vector2(center.x + side * 0.21, center.y - side * 0.09),
		]),
		PackedVector2Array([
			Vector2(center.x - side * 0.11, base_y),
			Vector2(center.x - side * 0.25, center.y + side * 0.04),
		]),
		PackedVector2Array([
			Vector2(center.x + side * 0.11, base_y),
			Vector2(center.x + side * 0.25, center.y + side * 0.05),
		]),
	]
	var base_l := Vector2(center.x - side * 0.21, base_y + side * 0.025)
	var base_r := Vector2(center.x + side * 0.21, base_y + side * 0.025)
	# Subtle contrasting halo keeps tufts readable across dappled sunlit grass & monochrome.
	var halo := Color(backing, 0.42)
	for pts: PackedVector2Array in blades:
		draw_polyline(pts, halo, stroke * 1.65, true)
	draw_line(base_l, base_r, halo, stroke * 1.30, true)
	for pts: PackedVector2Array in blades:
		draw_polyline(pts, color, stroke, true)
	draw_line(base_l, base_r, Color(color, 0.85), stroke * 0.82, true)
	if t < 1.0:
		draw_set_transform(Vector2.ZERO)


func _draw_swipe_preview(center: Vector2, side: float, target: int, pal: Dictionary, t: float) -> void:
	var radius := side * 0.30
	var ink: Color = pal["grass_ink"]
	var backing: Color = pal["grass_outline"]
	if target == TentsLogic.GRASS:
		_draw_grass_tuft(center, side, ink, backing, t)
		draw_circle(center, radius, Color(backing, 0.55), false, maxf(2.4, side * 0.072), true)
		draw_circle(center, radius, ink, false, maxf(1.5, side * 0.045), true)
	else:
		draw_circle(center, radius, Color(backing, 0.60), false, maxf(2.6, side * 0.080), true)
		draw_circle(center, radius, Color(ink, 0.85), false, maxf(1.6, side * 0.050), true)
		var d := side * 0.12
		draw_line(center + Vector2(-d, -d), center + Vector2(d, d), Color(backing, 0.65), maxf(2.4, side * 0.075), true)
		draw_line(center + Vector2(d, -d), center + Vector2(-d, d), Color(backing, 0.65), maxf(2.4, side * 0.075), true)
		draw_line(center + Vector2(-d, -d), center + Vector2(d, d), ink, maxf(1.5, side * 0.045), true)
		draw_line(center + Vector2(d, -d), center + Vector2(-d, d), ink, maxf(1.5, side * 0.045), true)


func _draw_swipe_cues(cell: Vector2i, grid: Rect2, side: float, pal: Dictionary) -> void:
	var n := logic.puzzle.size
	var center := grid.position + (Vector2(cell) + Vector2(0.5, 0.5)) * side
	var ink: Color = pal["grass_ink"]
	var outline := MenuStyle.on_accent(ink)
	for dir: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var nxt := cell + dir
		if nxt.x < 0 or nxt.y < 0 or nxt.x >= n or nxt.y >= n:
			continue
		var axis := Vector2(dir) * side
		var tip := center + axis * 0.68
		var base := tip - axis * 0.09
		var wing := axis.orthogonal() * 0.10
		var arrow := PackedVector2Array([base - wing, tip, base + wing])
		draw_polyline(arrow, outline, maxf(2.4, side * 0.095), true)
		draw_polyline(arrow, ink, maxf(1.4, side * 0.048), true)


func _draw_hint_highlight(tile: Rect2, side: float, hint_col: Color, alpha: float) -> void:
	var h_col := Color(hint_col, alpha)
	var outline := Color(MenuStyle.on_accent(hint_col), alpha * 0.92)
	var h_rect := tile.grow(-side * 0.04)
	draw_rect(h_rect, outline, false, maxf(3.6, side * 0.10))
	draw_rect(h_rect, h_col, false, maxf(2.0, side * 0.056))
	var tick := side * 0.14
	for corner: Array in [
		[h_rect.position, Vector2(tick, 0.0), Vector2(0.0, tick)],
		[Vector2(h_rect.end.x, h_rect.position.y), Vector2(-tick, 0.0), Vector2(0.0, tick)],
		[Vector2(h_rect.position.x, h_rect.end.y), Vector2(tick, 0.0), Vector2(0.0, -tick)],
		[h_rect.end, Vector2(-tick, 0.0), Vector2(0.0, -tick)],
	]:
		var c: Vector2 = corner[0]
		var pts := PackedVector2Array([c + corner[1], c, c + corner[2]])
		draw_polyline(pts, outline, maxf(3.8, side * 0.105), true)
		draw_polyline(pts, h_col, maxf(2.2, side * 0.062), true)


func _draw_focus_ring(tile: Rect2, side: float, focus_col: Color) -> void:
	var inset := tile.grow(-side * 0.045)
	var outline := MenuStyle.on_accent(focus_col)
	var radius := maxi(4, roundi(side * 0.14))
	var outer_box := MenuStyle.panel(Color.TRANSPARENT, radius, outline)
	outer_box.set_border_width_all(maxi(3, roundi(side * 0.085)))
	draw_style_box(outer_box, inset)
	var inner_box := MenuStyle.panel(Color.TRANSPARENT, radius, focus_col)
	inner_box.set_border_width_all(maxi(2, roundi(side * 0.048)))
	draw_style_box(inner_box, inset)
	# Corner reticle pips for unmistakable monochrome focus visibility.
	var pip_r := maxf(2.0, side * 0.048)
	for pt: Vector2 in [
		inset.position + Vector2(side * 0.08, side * 0.08),
		Vector2(inset.end.x - side * 0.08, inset.position.y + side * 0.08),
		Vector2(inset.position.x + side * 0.08, inset.end.y - side * 0.08),
		inset.end - Vector2(side * 0.08, side * 0.08),
	]:
		draw_circle(pt, pip_r * 1.35, outline, true, -1.0, true)
		draw_circle(pt, pip_r, focus_col, true, -1.0, true)


func _draw_tent_conflict(tile: Rect2, side: float, err: Color) -> void:
	var inset := tile.grow(-side * 0.04)
	var ink := MenuStyle.on_accent(err)
	var stroke := maxf(2.0, side * 0.06)
	draw_rect(inset, ink, false, stroke * 1.5)
	draw_rect(inset, err, false, stroke)
	var badge := Vector2(tile.end.x - side * 0.19, tile.position.y + side * 0.19)
	draw_circle(badge, side * 0.15, ink, true, -1.0, true)
	draw_circle(badge, side * 0.125, err, true, -1.0, true)
	draw_line(badge + Vector2(0, -side * 0.068), badge + Vector2(0, side * 0.018),
			ink, maxf(1.5, side * 0.042), true)
	draw_circle(badge + Vector2(0, side * 0.062), maxf(1.2, side * 0.024), ink, true, -1.0, true)


func _draw_touching_links(grid: Rect2, side: float, err: Color) -> void:
	var n := logic.puzzle.size
	var outline := MenuStyle.on_accent(err)
	for i in logic.cells.size():
		if logic.cells[i] != TentsLogic.TENT or logic.touching_conflicts[i] == 0:
			continue
		var a := grid.position + Vector2(i % n + 0.5, i / n + 0.5) * side
		for nb in logic.puzzle.king_neighbors[i]:
			if nb > i and logic.cells[nb] == TentsLogic.TENT:
				var b := grid.position + Vector2(nb % n + 0.5, nb / n + 0.5) * side
				draw_dashed_line(a, b, outline, maxf(3.0, side * 0.11), side * 0.13)
				draw_dashed_line(a, b, err, maxf(1.8, side * 0.065), side * 0.13)
