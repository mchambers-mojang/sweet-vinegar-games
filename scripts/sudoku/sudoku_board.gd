class_name SudokuBoard
extends GlassBoard

## The Sudoku grid UI — supports dynamic grid sizes via SudokuGridSpec.

signal cell_selected(index: int)

var cells: Array[SudokuCell] = []
var selected_index: int = -1
var show_row_col_box: bool = false
var filter_number: int = 0
var filter_color: Color = Color.TRANSPARENT

## Active grid specification — determines layout, line positions, and cell count.
## Set via configure_for_spec() before loading a puzzle.
var spec: SudokuGridSpec = SudokuGridSpec.STANDARD_9X9

## Killer Sudoku cage data.  Array of { "cells": Array[int], "sum": int }.
## Empty when not in killer mode.
var cage_data: Array = []


func _init() -> void:
	super(preload("res://scripts/sudoku/pearl_glass.gdshader"))
	resized.connect(_layout_cells)


func _ready() -> void:
	super()
	add_to_group("debug_grid_source")
	_create_cells()


func _apply_glass_theme() -> void:
	super()
	var rim := AppTheme.get_color("grid_line_thick")
	var line := AppTheme.get_color("grid_line_thin").lerp(rim.clamp(), 0.35)
	_surface.set_shader_parameter("line", line)
	_surface.set_shader_parameter("neon_rim", rim)
	_surface.set_shader_parameter("dark_mode", AppTheme.is_dark)
	if AppTheme.is_neon:
		var frame := _tray.get_theme_stylebox("panel") as StyleBoxFlat
		frame.border_color = line.lerp(rim.clamp(), 0.25)
		if not AppTheme.is_dark:
			frame.bg_color = rim.clamp()
	for cell in cells:
		cell.self_modulate = MenuStyle.content_tint()
		cell.queue_redraw()


## (Re)configure the board for a new grid specification.
## Destroys and recreates all cells; call before loading a puzzle.
func configure_for_spec(p_spec: SudokuGridSpec) -> void:
	if spec.id == p_spec.id and not cells.is_empty():
		return
	spec = p_spec
	# Remove existing cells
	for cell in cells:
		cell.queue_free()
	cells.clear()
	cage_data.clear()
	selected_index = -1
	_create_cells()


func _create_cells() -> void:
	if not cells.is_empty():
		return
	for i in spec.cell_count:
		var cell := SudokuCell.new()
		cell.setup(i, spec)
		cell.self_modulate = MenuStyle.content_tint()
		cell.cell_pressed.connect(_on_cell_pressed)
		add_child(cell)
		cells.append(cell)
	_surface.set_shader_parameter("side", spec.size)
	_surface.set_shader_parameter("box_size", Vector2(spec.region_w, spec.region_h))
	_tray.show()
	_layout_cells()


func _on_cell_pressed(index: int) -> void:
	selected_index = index
	cell_selected.emit(index)


func select_cell(index: int) -> void:
	selected_index = index
	_update_highlighting()


func _update_highlighting() -> void:
	var n := spec.size
	var sel_row := selected_index / n if selected_index >= 0 else -1
	var sel_col := selected_index % n if selected_index >= 0 else -1
	var sel_box := cells[selected_index].box if selected_index >= 0 else -1
	var sel_value := cells[selected_index].value if selected_index >= 0 else 0
	var sel_color: Color = cells[selected_index].cell_color if selected_index >= 0 else Color.TRANSPARENT

	for cell in cells:
		cell.set_selected(cell.index == selected_index)
		cell.set_highlighted(
			show_row_col_box and selected_index >= 0 and cell.index != selected_index
			and (cell.row == sel_row or cell.col == sel_col or cell.box == sel_box)
		)
		# Same-number: from selected cell or filter
		var show_same_num := false
		if filter_number != 0:
			show_same_num = cell.value == filter_number or filter_number in cell.pencil_marks
		elif selected_index >= 0 and sel_value != 0 and cell.value == sel_value and cell.index != selected_index:
			show_same_num = true
		cell.set_same_number(show_same_num)
		# Same-color: from selected cell or filter
		var show_same_col := false
		if filter_color != Color.TRANSPARENT:
			show_same_col = SudokuInteraction.same_paint(cell.cell_color, filter_color)
		elif sel_color != Color.TRANSPARENT and cell.index != selected_index:
			show_same_col = SudokuInteraction.same_paint(cell.cell_color, sel_color)
		cell.set_same_color(show_same_col)


func load_puzzle(puzzle: Array[int]) -> void:
	_finish_motion.clear()
	if cells.is_empty():
		_create_cells()
	for i in spec.cell_count:
		cells[i].pencil_marks.clear()
		cells[i].cell_color = Color.TRANSPARENT
		cells[i].is_error = false
		if puzzle[i] != 0:
			cells[i].set_value(puzzle[i], true)
		else:
			cells[i].value = 0
			cells[i].is_given = false
			cells[i].queue_redraw()
	selected_index = -1
	_update_highlighting()


func load_state(current_grid: Array[int], puzzle: Array[int], pencil_marks: Dictionary, cell_colors: Dictionary) -> void:
	_finish_motion.clear()
	if cells.is_empty():
		_create_cells()
	for i in spec.cell_count:
		var is_given := puzzle[i] != 0
		cells[i].is_given = is_given
		cells[i].value = current_grid[i]
		cells[i].pencil_marks.clear()
		cells[i].cell_color = Color.TRANSPARENT

		var key := str(i)
		if pencil_marks.has(key):
			var marks = pencil_marks[key]
			if marks is Array:
				for m in marks:
					cells[i].pencil_marks.append(int(m))
		if cell_colors.has(key):
			cells[i].cell_color = Color.from_string(str(cell_colors[key]), Color.TRANSPARENT)
		cells[i].queue_redraw()
	_update_highlighting()


func get_current_grid() -> Array[int]:
	var grid: Array[int] = []
	grid.resize(spec.cell_count)
	for i in spec.cell_count:
		grid[i] = cells[i].value
	return grid


func get_pencil_marks_dict() -> Dictionary:
	var result := {}
	for i in spec.cell_count:
		if cells[i].pencil_marks.size() > 0:
			result[str(i)] = cells[i].pencil_marks.duplicate()
	return result


func get_cell_colors_dict() -> Dictionary:
	var result := {}
	for i in spec.cell_count:
		if cells[i].cell_color != Color.TRANSPARENT:
			result[str(i)] = cells[i].cell_color.to_html()
	return result


func set_variant_clues(rules: int, clues: Dictionary) -> void:
	for cell in cells:
		cell.show_diagonals = bool(rules & SudokuVariants.X)
		cell.thermo_in = Vector2.ZERO
		cell.thermo_out = Vector2.ZERO
		cell.dots.fill(0)
		cell.queue_redraw()
	for path: Array in clues.get("thermos", []):
		for i in range(1, path.size()):
			var a := cells[int(path[i - 1])]
			var b := cells[int(path[i])]
			var direction := Vector2(b.col - a.col, b.row - a.row)
			a.thermo_out = direction
			b.thermo_in = -direction
	# Both cells reserve room for notes; only the right/lower cell draws the dot.
	for dot: Array in clues.get("dots", []):
		var a := int(dot[0])
		var b := int(dot[1])
		cells[a].dots[SIDE_RIGHT if b - a == 1 else SIDE_BOTTOM] = int(dot[2])
		cells[b].dots[SIDE_LEFT if b - a == 1 else SIDE_TOP] = int(dot[2])


## Apply killer cage data.  Clears cage visuals when called with an empty array.
## cage_dicts: Array of { "cells": Array[int], "sum": int } or with optional "anchor": int.
## When "anchor" is absent it is computed as the minimum cell index in the cage.
func set_cages(cage_dicts: Array) -> void:
	cage_data = cage_dicts.duplicate(true)

	var cage_ids := PackedInt32Array()
	cage_ids.resize(spec.cell_count)
	cage_ids.fill(-1)
	for cell in cells:
		cell.cage_anchor_sum = 0
		cell.cage_edges.fill(false)
		cell.queue_redraw()

	for i in cage_data.size():
		var d: Dictionary = cage_data[i]
		var cage_cells = d.get("cells", [])
		var cage_sum: int = int(d.get("sum", 0))
		# Compute anchor as minimum cell index when not explicitly provided
		var anchor: int = -1
		if d.has("anchor"):
			anchor = int(d.get("anchor", -1))
		else:
			for c in cage_cells:
				var ci := int(c)
				if anchor < 0 or ci < anchor:
					anchor = ci
		for c in cage_cells:
			var ci := int(c)
			if ci >= 0 and ci < cage_ids.size():
				cage_ids[ci] = i
		if anchor >= 0 and anchor < cells.size():
			cells[anchor].cage_anchor_sum = cage_sum
	# Inset each boundary on the face of its cell, above selections and paint.
	var n := spec.size
	for cell in cells:
		var i := cell.index
		var id := cage_ids[i]
		if id < 0:
			continue
		cell.cage_edges[SIDE_TOP] = cell.row == 0 or cage_ids[i - n] != id
		cell.cage_edges[SIDE_BOTTOM] = cell.row == n - 1 or cage_ids[i + n] != id
		cell.cage_edges[SIDE_LEFT] = cell.col == 0 or cage_ids[i - 1] != id
		cell.cage_edges[SIDE_RIGHT] = cell.col == n - 1 or cage_ids[i + 1] != id


func _draw() -> void:
	if _finish_motion.progress() >= 1.0:
		return
	var accent := AppTheme.custom_color("text_primary", Color("71eafa") if AppTheme.is_dark else Color("458889"))
	for cell in cells:
		var light := _finish_wave(float(cell.row + cell.col) / (2 * spec.size - 2))
		if light > 0.0:
			var frame := cell.get_rect().grow(-cell.size.x * 0.055)
			draw_rect(frame, Color(accent, light * 0.24))
			draw_rect(frame, Color(accent, light), false, maxf(1.5, cell.size.x * 0.048))


func _layout_cells() -> void:
	for cell in cells:
		var rect := get_cell_rect(cell.index)
		cell.position = rect.position
		cell.size = rect.size


func get_cell_rect(index: int) -> Rect2:
	if index < 0 or index >= spec.cell_count:
		return Rect2()
	var grid := grid_rect()
	var extent := grid.size / spec.size
	return Rect2(grid.position + Vector2(index % spec.size, index / spec.size) * extent, extent)


func debug_screen_to_grid(screen_pos: Vector2) -> Vector2i:
	var local_pos := get_global_transform().affine_inverse() * screen_pos
	var grid := grid_rect()
	if not grid.has_point(local_pos):
		return Vector2i(-1, -1)
	return Vector2i((local_pos - grid.position) / grid.size * spec.size)
