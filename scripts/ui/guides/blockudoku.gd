extends MicroTutorialGuides

var _blockudoku_slots: Array[Control] = []
var _blockudoku_selected: int = -1
var _blockudoku_dragging: bool = false
var _blockudoku_drag_slot: int = -1
var _blockudoku_drag_start: Vector2 = Vector2.ZERO
var _blockudoku_drag_moved: bool = false


func build() -> void:
	var model := BlockudokuLogic.new(false)
	var board := BlockudokuBoard.new()

	var tray_wrap := PanelContainer.new()
	tray_wrap.name = "BlockudokuTrayWrap"
	var tray_row := HBoxContainer.new()
	tray_row.name = "BlockudokuTray"
	tray_row.add_theme_constant_override("separation", 8)
	tray_wrap.add_child(tray_row)

	for i in BlockudokuLogic.BLOCKS_PER_SET:
		var slot := Control.new()
		slot.name = "TraySlot%d" % i
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var glass := ShaderMaterial.new()
		glass.shader = BlockudokuBoard.GLASS
		glass.set_shader_parameter("tray", true)
		slot.material = glass
		slot.draw.connect(_draw_blockudoku_slot.bind(slot, i))
		slot.gui_input.connect(_on_blockudoku_slot_input.bind(slot, i))
		tray_row.add_child(slot)
		_blockudoku_slots.append(slot)

	_host.mount_board_with_dock(board, tray_wrap, model, 0.185, 66.0, 104.0, 8.0)

	# Pre-fill Row 4 (leaving a 5-cell gap for Moves 1 & 2) and top-left 3×3 box cradle (for Move 3)
	var row4_cells: Array[Vector2i] = [Vector2i(0, 4), Vector2i(1, 4), Vector2i(2, 4), Vector2i(8, 4)]
	var box0_cells: Array[Vector2i] = [
		Vector2i(2, 0), Vector2i(2, 1), Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2),
	]
	for pt in row4_cells:
		model.board_grid[pt.y * BlockudokuLogic.GRID_SIZE + pt.x] = 1
		board.grid[pt.y * BlockudokuBoard.GRID_SIZE + pt.x] = 1
		board.cell_colors[pt.y * BlockudokuBoard.GRID_SIZE + pt.x] = BlockudokuBoard.PALETTE[0]
	for pt in box0_cells:
		model.board_grid[pt.y * BlockudokuLogic.GRID_SIZE + pt.x] = 1
		board.grid[pt.y * BlockudokuBoard.GRID_SIZE + pt.x] = 1
		board.cell_colors[pt.y * BlockudokuBoard.GRID_SIZE + pt.x] = BlockudokuBoard.PALETTE[4]
	board.queue_redraw()

	var shapes: Array[Array] = [
		[Vector2i(0, 0), Vector2i(1, 0)],
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)],
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)],
	]
	model.deal_blocks(shapes)
	board.gui_input.connect(_on_blockudoku_board_input)

	_host.steps = [
		{
			"slot": 0,
			"pos": Vector2i(3, 4),
			"instruction": "Place the 2-block bar into the middle row.",
			"why": "Drag any piece from the tray onto open squares (or tap a piece, then tap the board) to set up clears.",
			"nudge": "Drag the highlighted 2-block bar onto the pulsing squares in Row 5.",
		},
		{
			"slot": 1,
			"pos": Vector2i(5, 4),
			"instruction": "Drop the 3-block bar to clear the full row!",
			"why": "Filling every square across a row, column, or 3×3 box sweeps it away and scores big points.",
			"nudge": "Drag the highlighted 3-block bar into the remaining gap in Row 5 to clear the line.",
		},
		{
			"slot": 2,
			"pos": Vector2i(0, 0),
			"instruction": "Fit the 2×2 square into the top-left 3×3 box for a Combo!",
			"why": "Clearing on back-to-back turns builds a Combo bonus (+20 pts!) and clears room for the next tray of pieces.",
			"nudge": "Drag the 2×2 square into the pulsing top-left 3×3 box to trigger a Combo ×2 clear.",
		},
	]
	_host.set_copy(
		"Line clear, 3×3 box clear, and a Combo ×2 bonus! Place all three tray pieces to deal a fresh set — keep space open!",
		"Drag a piece onto the board, or tap a piece then tap the board."
	)
	apply_theme()


func apply_theme() -> void:
	var dock := _host.board_dock as PanelContainer
	if dock == null or not is_instance_valid(dock):
		return
	var bg := MenuStyle.background().clamp()
	var ink := MicroTutorial._ensure_contrast(MenuStyle.ink(), bg, 4.5)
	var fill := Color(ink, 0.06) if AppTheme.is_dark else Color(bg.darkened(0.05), 1.0)
	var box := MenuStyle.panel(fill, 14, Color(ink, 0.18))
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	dock.add_theme_stylebox_override("panel", box)
	for slot in _blockudoku_slots:
		if is_instance_valid(slot):
			slot.queue_redraw()


func _draw_blockudoku_slot(panel: Control, index: int) -> void:
	var model := _host.active_logic as BlockudokuLogic
	if model == null or index >= model.available_blocks.size() or model.available_blocks[index].is_empty():
		return
	var shape: Array = model.available_blocks[index]
	var bounds := Vector2(BlockudokuShapes.get_bounds(shape))
	var color := BlockudokuBoard.tile_color(BlockudokuShapes.get_shape_color(shape))
	var available := (panel.size - Vector2.ONE * 10.0) / bounds
	var side := minf(28.0, minf(available.x, available.y))
	if side < 4.0:
		return
	var offset := (panel.size - bounds * side) * 0.5
	var tiles := PackedColorArray()
	tiles.resize(BlockudokuBoard.GRID_SIZE * BlockudokuBoard.GRID_SIZE)
	tiles.fill(Color.TRANSPARENT)
	for cell: Vector2i in shape:
		tiles[cell.y * BlockudokuBoard.GRID_SIZE + cell.x] = color
	var glass := panel.material as ShaderMaterial
	glass.set_shader_parameter("dimensions", bounds)
	glass.set_shader_parameter("tiles", tiles)
	panel.draw_rect(Rect2(offset, bounds * side), Color.WHITE)


func _on_blockudoku_slot_input(event: InputEvent, panel: Control, index: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var model := _host.active_logic as BlockudokuLogic
	var board := _host.active_board as BlockudokuBoard
	if model == null or board == null or index >= model.available_blocks.size() or model.available_blocks[index].is_empty():
		return
	if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
		return
	if (event is InputEventScreenTouch or event is InputEventScreenDrag) and event.index != 0:
		return

	if event is InputEventMouseButton or event is InputEventScreenTouch:
		var screen_pos: Vector2 = panel.get_global_transform() * event.position
		if event.pressed and not _blockudoku_dragging:
			_blockudoku_dragging = true
			_blockudoku_drag_slot = index
			_blockudoku_drag_start = screen_pos
			_blockudoku_drag_moved = false
			DragEffect.suppress()
			FeedbackManager.play_select()
			panel.accept_event()
		elif not event.pressed and _blockudoku_dragging and _blockudoku_drag_slot == index:
			_blockudoku_dragging = false
			_blockudoku_drag_slot = -1
			DragEffect.unsuppress()
			board.clear_preview()
			if _blockudoku_drag_moved:
				var shape: Array = model.available_blocks[index]
				var grid_pos := _blockudoku_grid_pos(board, screen_pos, shape)
				_try_blockudoku_place(index, grid_pos)
			else:
				var expected_slot := int(_host.steps[_host.step_index]["slot"])
				if index == expected_slot:
					_blockudoku_selected = -1 if _blockudoku_selected == index else index
					_host.redraw_cue()
				else:
					_host.show_nudge("Use the highlighted piece in the tray for this move.")
			panel.accept_event()
	elif _blockudoku_dragging and _blockudoku_drag_slot == index \
			and (event is InputEventMouseMotion or event is InputEventScreenDrag):
		var screen_pos: Vector2 = panel.get_global_transform() * event.position
		if not _blockudoku_drag_moved and screen_pos.distance_to(_blockudoku_drag_start) >= 10.0:
			_blockudoku_drag_moved = true
		var shape: Array = model.available_blocks[index]
		var grid_pos := _blockudoku_grid_pos(board, screen_pos, shape)
		board.show_preview(shape, grid_pos.x, grid_pos.y)
		panel.accept_event()


func _on_blockudoku_board_input(event: InputEvent) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size() or _blockudoku_selected < 0:
		return
	var pos := Vector2.ZERO
	var fired := false
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
		fired = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		pos = event.position
		fired = true
	if not fired:
		return
	var board := _host.active_board as BlockudokuBoard
	var model := _host.active_logic as BlockudokuLogic
	if board == null or model == null or not board.grid_rect().has_point(pos):
		return
	var tapped_cell := board.screen_to_grid(pos)
	var step := _host.steps[_host.step_index]
	var expected_slot := int(step["slot"])
	var expected_pos: Vector2i = step["pos"]
	if _blockudoku_selected == expected_slot:
		var shape: Array = model.available_blocks[expected_slot]
		for offset: Vector2i in shape:
			if expected_pos + offset == tapped_cell:
				_try_blockudoku_place(expected_slot, expected_pos)
				board.accept_event()
				return
	_try_blockudoku_place(_blockudoku_selected, tapped_cell)
	board.accept_event()


func _try_blockudoku_place(slot: int, grid_pos: Vector2i) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var model := _host.active_logic as BlockudokuLogic
	var board := _host.active_board as BlockudokuBoard
	if model == null or board == null:
		return
	var step := _host.steps[_host.step_index]
	var expected_slot := int(step["slot"])
	var expected_pos: Vector2i = step["pos"]
	if slot != expected_slot:
		_host.show_nudge("Use the highlighted piece in the tray for this move.")
		return
	var shape: Array = model.available_blocks[slot]
	if shape.is_empty():
		return
	if grid_pos == expected_pos:
		var block_color := BlockudokuShapes.get_shape_color(shape)
		var res := model.try_place(slot, grid_pos, board.get_state())
		if res.valid:
			board.place_block(shape, grid_pos.x, grid_pos.y, block_color)
			board.check_and_clear(not _host.animations_enabled())
			_blockudoku_selected = -1
			for s in _blockudoku_slots:
				if is_instance_valid(s):
					s.queue_redraw()
			var footprint := _blockudoku_footprint_rect(board, shape, grid_pos)
			_host.advance_step(footprint.get_center())
			return
	if not model.can_place(shape, grid_pos.x, grid_pos.y):
		_host.show_nudge("Pieces can't overlap filled squares or hang off the edge — drop onto the pulsing squares.")
	else:
		_host.show_nudge(str(step["nudge"]))


static func _blockudoku_grid_pos(board: BlockudokuBoard, screen_pos: Vector2, shape: Array) -> Vector2i:
	var local_pos := board.get_global_transform().affine_inverse() * screen_pos
	var side := board._get_cell_size()
	if side <= 0.0:
		return Vector2i(-1, -1)
	var bounds := Vector2(BlockudokuShapes.get_bounds(shape))
	var grid_f := (local_pos - board._get_grid_origin()) / side - bounds * 0.5
	return Vector2i(roundi(grid_f.x), roundi(grid_f.y))


static func _blockudoku_footprint_rect(board: BlockudokuBoard, shape: Array, grid_pos: Vector2i) -> Rect2:
	var first: Vector2i = grid_pos + (shape[0] as Vector2i)
	var merged := board.get_cell_screen_rect(first.x, first.y)
	for raw in shape:
		var pt := grid_pos + (raw as Vector2i)
		merged = merged.merge(board.get_cell_screen_rect(pt.x, pt.y))
	return merged


func board_aspect_ratio() -> float:
	return 1.24


func update_status_strip() -> void:
	var model := _host.active_logic as BlockudokuLogic
	if model:
		var sec := "Score  %d" % model.score
		if model.combo_count > 1:
			sec += "  ·  Combo ×%d" % model.combo_count
		_host.set_status_meters("Pieces  %d / 3" % model.turns, mini(model.turns, 3), 3, sec)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as BlockudokuBoard
	var model := _host.active_logic as BlockudokuLogic
	if board == null or model == null or board.grid_rect().size.x < 10.0:
		return
	var slot_idx := int(step["slot"])
	var pos: Vector2i = step["pos"]
	if slot_idx < 0 or slot_idx >= model.available_blocks.size():
		return
	var shape: Array = model.available_blocks[slot_idx]
	if shape.is_empty():
		return
	var dst := _blockudoku_footprint_rect(board, shape, pos)
	var side := board._get_cell_size()
	var selected_here := _blockudoku_selected == slot_idx
	if slot_idx < _blockudoku_slots.size() and is_instance_valid(_blockudoku_slots[slot_idx]):
		var dock_rect := _rect_in_overlay(_blockudoku_slots[slot_idx])
		if dock_rect.size.x >= 10.0:
			var dock_width := 3.0 + 1.2 * pulse if not selected_here else 2.2
			_host.draw_rounded_cue_box(dock_rect.grow(-2.0), 10, cue_color, backing, dock_width)
			if not selected_here:
				var start := Vector2(dock_rect.get_center().x, dock_rect.position.y - 2.0)
				var end := Vector2(dst.get_center().x, dst.end.y + 4.0)
				if start.distance_to(end) > 20.0:
					_host.draw_directional_arrow(start, end, cue_color, backing, 2.8, 9.0)
	_host.draw_rounded_cue_box(dst.grow(-side * 0.04), maxi(5, roundi(side * 0.18)), cue_color, backing,
			3.0 + 1.4 * pulse if selected_here else 2.6 + 0.8 * pulse)
	if _host.animations_enabled():
		_host.draw_rounded_cue_box(dst.grow(2.0 + 3.5 * pulse), maxi(7, roundi(side * 0.2)),
				Color(cue_color, 0.7 - 0.4 * pulse), Color.TRANSPARENT, 2.0)
