class_name BlockudokuBoard
extends GlassBoard

## 9x9 Blockudoku grid — draws cells, placed blocks, previews, and handles clears

signal cells_cleared(count: int, lines: int, boxes: int, is_combo: bool)
signal block_placed
signal clear_sweep_started
signal clear_animation_finished

const GRID_SIZE := 9
const BOX_SIZE := 3
const GLASS := preload("res://scripts/blockudoku/blockudoku_glass.gdshader")

## Grid state: 0 = empty, 1 = filled
var grid: Array[int] = []

## Color for each filled cell (for visual variety)
var cell_colors: Array[Color] = []

## Preview state
var preview_cells: Array[Vector2i] = []
var preview_valid: bool = false
var _preview_color: Color

## Flash animation
var _flash_cells: Array[Vector2i] = []
var _flash_alpha: float = 0.0
var _clear_anim_cells: Array[Vector2i] = []
var _clear_anim_colors: Array[Color] = []
var _clear_anim_delays: Array[float] = []
var _clear_anim_elapsed: float = 0.0
var _clear_anim_tween: Tween = null
var _clear_shatter: TileShatter
var is_clear_animating: bool = false

const CLEAR_FLASH_DURATION := 0.1
const SHATTER_HANDOFF_DURATION := 0.045
const CLEAR_SWEEP_DURATION := 0.26
const CLEAR_CELL_DELAY_MAX := 0.12
const MIN_SWEEP_DURATION := 0.001
const INVALID_CLEAR_DELAY := CLEAR_CELL_DELAY_MAX + 1.0

## Color palette for placed blocks
const PALETTE: Array[Color] = [
	Color(0.45, 0.7, 0.95),    # Blue
	Color(0.95, 0.6, 0.45),    # Orange
	Color(0.55, 0.85, 0.55),   # Green
	Color(0.9, 0.5, 0.5),      # Red
	Color(0.7, 0.55, 0.9),     # Purple
	Color(0.95, 0.85, 0.4),    # Yellow
	Color(0.45, 0.85, 0.8),    # Teal
	Color(0.9, 0.6, 0.75),     # Pink
]
var _color_index: int = 0


func _init() -> void:
	super(GLASS)


func _get_sweep_duration() -> float:
	return maxf(CLEAR_SWEEP_DURATION, MIN_SWEEP_DURATION)


func _ready() -> void:
	super._ready()
	_tray.show()
	add_to_group("debug_grid_source")
	_init_grid()


func _apply_glass_theme() -> void:
	super()
	if AppTheme.is_neon:
		var frame := _tray.get_theme_stylebox("panel") as StyleBoxFlat
		var accent := frame.border_color.clamp()
		frame.border_color = Color(accent.lerp(Color("6188be"), 0.45), 0.62)
		frame.shadow_color = Color(accent, 0.1)


func _init_grid() -> void:
	grid.resize(GRID_SIZE * GRID_SIZE)
	grid.fill(0)
	cell_colors.resize(GRID_SIZE * GRID_SIZE)
	for i in cell_colors.size():
		cell_colors[i] = Color.TRANSPARENT


func reset() -> void:
	_init_grid()
	_color_index = 0
	preview_cells.clear()
	_cancel_clear()
	queue_redraw()


func _get_cell_size() -> float:
	return grid_rect().size.x / GRID_SIZE


func _get_grid_origin() -> Vector2:
	return grid_rect().position


func get_cell_screen_rect(col: int, row: int) -> Rect2:
	var cell_size := _get_cell_size()
	var origin := _get_grid_origin()
	return Rect2(origin + Vector2(col * cell_size, row * cell_size), Vector2(cell_size, cell_size))


func get_cell_center(col: int, row: int) -> Vector2:
	return get_cell_screen_rect(col, row).get_center()


func can_place(shape: Array, grid_col: int, grid_row: int) -> bool:
	for cell in shape:
		var c: Vector2i = cell
		var col := grid_col + c.x
		var row := grid_row + c.y
		if col < 0 or col >= GRID_SIZE or row < 0 or row >= GRID_SIZE:
			return false
		if grid[row * GRID_SIZE + col] != 0:
			return false
	return true


func place_block(shape: Array, grid_col: int, grid_row: int, color: Color = Color(-1, -1, -1)) -> void:
	if color.r < 0:
		color = PALETTE[_color_index % PALETTE.size()]
	_color_index += 1
	for cell in shape:
		var c: Vector2i = cell
		var col := grid_col + c.x
		var row := grid_row + c.y
		grid[row * GRID_SIZE + col] = 1
		cell_colors[row * GRID_SIZE + col] = color
	block_placed.emit()
	queue_redraw()


func check_and_clear(suppress_effects: bool = false) -> Dictionary:
	var rows_to_clear: Array[int] = []
	var cols_to_clear: Array[int] = []
	var boxes_to_clear: Array[Vector2i] = []  # top-left of each 3x3 box

	# Check rows
	for r in GRID_SIZE:
		var row_full := true
		for c in GRID_SIZE:
			if grid[r * GRID_SIZE + c] == 0:
				row_full = false
				break
		if row_full:
			rows_to_clear.append(r)

	# Check columns
	for c in GRID_SIZE:
		var col_full := true
		for r in GRID_SIZE:
			if grid[r * GRID_SIZE + c] == 0:
				col_full = false
				break
		if col_full:
			cols_to_clear.append(c)

	# Check 3x3 boxes
	for box_r in range(0, GRID_SIZE, BOX_SIZE):
		for box_c in range(0, GRID_SIZE, BOX_SIZE):
			var box_full := true
			for r in range(box_r, box_r + BOX_SIZE):
				for c in range(box_c, box_c + BOX_SIZE):
					if grid[r * GRID_SIZE + c] == 0:
						box_full = false
						break
				if not box_full:
					break
			if box_full:
				boxes_to_clear.append(Vector2i(box_c, box_r))

	if rows_to_clear.is_empty() and cols_to_clear.is_empty() and boxes_to_clear.is_empty():
		return {"cleared": 0, "lines": 0, "boxes": 0}

	# Collect all cells to clear (use a set to avoid duplicates)
	var clear_set := {}
	for r in rows_to_clear:
		for c in GRID_SIZE:
			clear_set[Vector2i(c, r)] = true
	for c in cols_to_clear:
		for r in GRID_SIZE:
			clear_set[Vector2i(c, r)] = true
	for box_pos in boxes_to_clear:
		for r in range(box_pos.y, box_pos.y + BOX_SIZE):
			for c in range(box_pos.x, box_pos.x + BOX_SIZE):
				clear_set[Vector2i(c, r)] = true

	# Flash then clear
	_flash_cells.clear()
	_clear_anim_delays.clear()
	_clear_anim_colors.clear()
	for key in clear_set.keys():
		var p: Vector2i = key
		_flash_cells.append(p)
		if not suppress_effects:
			_clear_anim_colors.append(cell_colors[p.y * GRID_SIZE + p.x])
			_clear_anim_delays.append(_compute_clear_cell_delay(p, rows_to_clear, cols_to_clear))

	_clear_shatter = null
	if not suppress_effects:
		# Spawn neon effects before clearing
		if AppTheme.is_neon:
			var cell_size := _get_cell_size()
			var origin := _get_grid_origin()

			_clear_shatter = shatter_cells(_flash_cells, _clear_anim_delays)

			# Sweep effects on cleared rows
			for r in rows_to_clear:
				var row_rect := Rect2(
					origin + Vector2(0, r * cell_size),
					Vector2(GRID_SIZE * cell_size, cell_size)
				)
				EffectFactory.neon_sweep(self, row_rect, true, Color(0.0, 2.0, 1.5))

			# Sweep effects on cleared columns
			for c in cols_to_clear:
				var col_rect := Rect2(
					origin + Vector2(c * cell_size, 0),
					Vector2(cell_size, GRID_SIZE * cell_size)
				)
				EffectFactory.neon_sweep(self, col_rect, false, Color(2.0, 0.3, 1.8))

			# Burst on cleared boxes
			for box_pos in boxes_to_clear:
				var center := origin + Vector2(
					(box_pos.x + BOX_SIZE / 2.0) * cell_size,
					(box_pos.y + BOX_SIZE / 2.0) * cell_size
				)
				EffectFactory.neon_burst(self, center, Color(1.5, 0.2, 1.0), 24, 1.5)

			# Shockwave from center of cleared area
			var all_x := 0.0
			var all_y := 0.0
			for p in _flash_cells:
				all_x += p.x + 0.5
				all_y += p.y + 0.5
			var clear_center := origin + Vector2(
				(all_x / _flash_cells.size()) * cell_size,
				(all_y / _flash_cells.size()) * cell_size
			)
			EffectFactory.neon_ring(self, clear_center, Color(0.0, 2.0, 1.5), cell_size * 5.0, 0.4)

			# Screen shake
			AppTheme.screen_shake(6.0, 0.2)

	# Clear grid state immediately so game-over checks see the updated board
	for p in _flash_cells:
		grid[p.y * GRID_SIZE + p.x] = 0
		cell_colors[p.y * GRID_SIZE + p.x] = Color.TRANSPARENT

	if suppress_effects:
		_cancel_clear()
	else:
		# Animate flash overlay
		_flash_alpha = 1.0
		_clear_anim_cells = _flash_cells.duplicate()
		_clear_anim_elapsed = 0.0
		is_clear_animating = true
		var sweep_duration := _get_sweep_duration()
		if _clear_anim_tween and _clear_anim_tween.is_valid():
			_clear_anim_tween.kill()
		_clear_anim_tween = create_tween()
		_clear_anim_tween.tween_method(_set_flash_alpha, 1.0, 0.0, CLEAR_FLASH_DURATION)
		_clear_anim_tween.tween_method(_set_clear_anim_elapsed, 0.0, sweep_duration, sweep_duration)
		_clear_anim_tween.parallel().tween_callback(clear_sweep_started.emit).set_delay(_clear_anim_delays.min())
		_clear_anim_tween.tween_callback(func() -> void:
			_reset_clear_animation_state()
			queue_redraw()
			clear_animation_finished.emit()
		)

	queue_redraw()

	var lines := rows_to_clear.size() + cols_to_clear.size()
	var boxes := boxes_to_clear.size()
	return {"cleared": clear_set.size(), "lines": lines, "boxes": boxes}


func shatter_cells(cells: Array[Vector2i], delays: Array[float] = []) -> TileShatter:
	var effect := EffectFactory.tile_shatter(self, cells.size())
	if effect:
		for i in cells.size():
			var pos := cells[i]
			var delay := CLEAR_FLASH_DURATION + delays[i] if not delays.is_empty() else 0.0
			var tint := tile_color(cell_colors[pos.y * GRID_SIZE + pos.x])
			effect.set_tile(i, get_cell_screen_rect(pos.x, pos.y), tint, delay)
	return effect


func finish_clear_animation() -> void:
	if is_clear_animating:
		_cancel_clear()
		queue_redraw()
		clear_animation_finished.emit()


func _cancel_clear() -> void:
	if _clear_anim_tween and _clear_anim_tween.is_running():
		_clear_anim_tween.kill()
	_reset_clear_animation_state()
	_flash_alpha = 0.0
	for child in get_children():
		if child is TileShatter:
			child.queue_free()


func _set_flash_alpha(alpha: float) -> void:
	_flash_alpha = alpha
	queue_redraw()


func _set_clear_anim_elapsed(elapsed: float) -> void:
	_clear_anim_elapsed = elapsed
	queue_redraw()


func _reset_clear_animation_state() -> void:
	_clear_shatter = null
	_flash_cells.clear()
	_clear_anim_cells.clear()
	_clear_anim_colors.clear()
	_clear_anim_delays.clear()
	_clear_anim_elapsed = 0.0
	is_clear_animating = false


func _compute_clear_cell_delay(p: Vector2i, rows_to_clear: Array[int], cols_to_clear: Array[int]) -> float:
	var has_row := rows_to_clear.has(p.y)
	var has_col := cols_to_clear.has(p.x)

	var row_delay := INVALID_CLEAR_DELAY
	if has_row:
		row_delay = (float(p.x) / float(max(1, GRID_SIZE - 1))) * CLEAR_CELL_DELAY_MAX

	var col_delay := INVALID_CLEAR_DELAY
	if has_col:
		col_delay = (float(p.y) / float(max(1, GRID_SIZE - 1))) * CLEAR_CELL_DELAY_MAX

	if has_row or has_col:
		return minf(row_delay, col_delay)
	var diag_norm := float(p.x + p.y) / float(max(1, (GRID_SIZE - 1) * 2))
	return diag_norm * CLEAR_CELL_DELAY_MAX


func show_preview(shape: Array, grid_col: int, grid_row: int) -> void:
	_preview_color = BlockudokuShapes.get_shape_color(shape)
	preview_cells.clear()
	preview_valid = can_place(shape, grid_col, grid_row)
	for cell in shape:
		var c: Vector2i = cell
		preview_cells.append(Vector2i(grid_col + c.x, grid_row + c.y))
	queue_redraw()


func clear_preview() -> void:
	preview_cells.clear()
	queue_redraw()


## Check if any of the given shapes can be placed anywhere on the board
func has_valid_placement(shapes: Array) -> bool:
	for shape in shapes:
		for r in GRID_SIZE:
			for c in GRID_SIZE:
				if can_place(shape, c, r):
					return true
	return false


func screen_to_grid(screen_pos: Vector2) -> Vector2i:
	var cell_size := _get_cell_size()
	if cell_size <= 0.0:
		return Vector2i(-1, -1)
	return Vector2i(((screen_pos - _get_grid_origin()) / cell_size).floor())


func debug_screen_to_grid(screen_pos: Vector2) -> Vector2i:
	var local_pos := get_global_transform().affine_inverse() * screen_pos
	if not grid_rect().has_point(local_pos):
		return Vector2i(-1, -1)
	return screen_to_grid(local_pos)


func get_filled_count() -> int:
	var count := 0
	for cell in grid:
		if cell != 0:
			count += 1
	return count


func get_state() -> Dictionary:
	return {
		"grid": grid.duplicate(),
		"cell_colors": _serialize_colors(),
		"color_index": _color_index,
	}


func set_state(state: Dictionary) -> void:
	var raw_grid: Array = state.get("grid", [])
	if raw_grid.size() != GRID_SIZE * GRID_SIZE:
		_init_grid()
	else:
		grid.resize(GRID_SIZE * GRID_SIZE)
		for i in raw_grid.size():
			grid[i] = int(raw_grid[i])
		_deserialize_colors(state.get("cell_colors", []))
	_color_index = int(state.get("color_index", 0))
	_cancel_clear()
	queue_redraw()


func _serialize_colors() -> Array[String]:
	var result: Array[String] = []
	for c in cell_colors:
		result.append(c.to_html())
	return result


func _deserialize_colors(data: Array) -> void:
	cell_colors.resize(GRID_SIZE * GRID_SIZE)
	for i in mini(data.size(), cell_colors.size()):
		cell_colors[i] = Color.from_string(str(data[i]), Color.TRANSPARENT)
	for i in range(data.size(), cell_colors.size()):
		cell_colors[i] = Color.TRANSPARENT


## Flash placed cells white-hot then settle to placed color
func flash_placed_cells(shape: Array, grid_col: int, grid_row: int, color: Color) -> void:
	var positions: Array[Vector2i] = []
	for cell in shape:
		var co: Vector2i = cell
		positions.append(Vector2i(grid_col + co.x, grid_row + co.y))
	_flash_cells = positions
	_flash_alpha = 1.0
	# Tween the flash down
	var t := create_tween()
	t.tween_method(func(a: float) -> void:
		_flash_alpha = a
		queue_redraw()
	, 1.0, 0.0, 0.3)
	t.tween_callback(func() -> void:
		_flash_cells.clear()
		queue_redraw()
	)


static func tile_color(color: Color) -> Color:
	# Older saves can contain occupied squares without a recorded color.
	if color.a == 0.0:
		color = PALETTE[0]
	return Color.from_hsv(color.h, minf(color.s * 1.75, 1.0), 1.0)


func _draw() -> void:
	var side := _get_cell_size()
	if side < 1.0:
		return
	var tiles := PackedColorArray()
	tiles.resize(GRID_SIZE * GRID_SIZE)
	for i in grid.size():
		tiles[i] = tile_color(cell_colors[i]) if grid[i] != 0 else Color.TRANSPARENT
	if preview_valid and not preview_cells.is_empty():
		# A translucent piece gets its own outline, even beside a matching color.
		var ghost := Color(tile_color(_preview_color), 0.55)
		for pos in preview_cells:
			tiles[pos.y * GRID_SIZE + pos.x] = ghost
	_surface.set_shader_parameter("tiles", tiles)

	# Hand the tile off to its fragments instead of leaving a solid square behind.
	var duration := SHATTER_HANDOFF_DURATION if _clear_shatter else _get_sweep_duration()
	for i in _clear_anim_cells.size():
		var pos := _clear_anim_cells[i]
		var t := clampf((_clear_anim_elapsed - _clear_anim_delays[i]) / duration, 0.0, 1.0)
		if t >= 1.0:
			continue
		var rect := get_cell_screen_rect(pos.x, pos.y).grow(-side * t * 0.2)
		var fill := Color(tile_color(_clear_anim_colors[i]), 1.0 - t)
		draw_style_box(MenuStyle.panel(fill, roundi(side * 0.23)), rect)

	if not _flash_cells.is_empty():
		var flash := MenuStyle.panel(Color(1, 1, 0.7, _flash_alpha * 0.6), roundi(side * 0.23))
		for pos in _flash_cells:
			draw_style_box(flash, get_cell_screen_rect(pos.x, pos.y))

	if preview_cells.is_empty() or preview_valid:
		return
	var fill := AppTheme.custom_color("text_error", Color("9f1537bd"))
	var rim := AppTheme.custom_color("text_error", Color("ff8796"))
	var outline := MenuStyle.panel(fill, roundi(side * 0.15), rim)
	outline.set_border_width_all(maxi(2, roundi(side * 0.05)))
	for pos in preview_cells:
		if pos.x < 0 or pos.x >= GRID_SIZE or pos.y < 0 or pos.y >= GRID_SIZE:
			continue
		var rect := get_cell_screen_rect(pos.x, pos.y).grow(-side * 0.025)
		draw_style_box(outline, rect)
		_draw_mark(rect.get_center(), side, MenuStyle.on_accent(fill) if AppTheme.palette.is_custom() else Color.WHITE)
