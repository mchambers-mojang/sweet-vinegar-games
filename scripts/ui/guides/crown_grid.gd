extends MicroTutorialGuides


func build() -> void:
	# 4×4 4-queens layout: Crowns at (1,0), (3,1), (0,2), (2,3) -> zero diagonal contact!
	var regions := PackedInt32Array([
		0, 0, 1, 1,
		0, 2, 1, 1,
		2, 2, 3, 1,
		2, 3, 3, 3,
	])
	var solution: Array[int] = [1, 3, 0, 2]
	var model := CrownGridLogic.new()
	model.init_new_game(4, regions, solution, false, CrownGridLogic.ASSISTANCE_FREE, CrownGridLogic.RULE_CLASSIC)
	model.tap_cell(1, 0, true)  # Anchor Crown in Region 0!

	var board := CrownGridBoard.new()
	board.swipe_enabled = false
	_host.mount_board(board, model)
	board.setup(4, regions, CrownGridLogic.RULE_CLASSIC, false)
	board.set_cells(model.cells)
	board.cell_tapped.connect(_on_crown_tap)
	board.crown_requested.connect(_on_crown_direct)

	_host.steps = [
		{
			"cell": Vector2i(3, 1),
			"instruction": "Place a Crown on the right side of Row 2.",
			"why": "Every row, column, and colored region holds 1 Crown — and Crowns can't touch diagonally! Tap twice.",
			"nudge": "Tap the pulsing square at Row 2, Column 4 twice to place a Crown.",
		},
		{
			"cell": Vector2i(0, 2),
			"instruction": "Place a Crown on the left side of Row 3.",
			"why": "That satisfies the teal region and Row 3 while staying clear of both existing Crowns.",
			"nudge": "Tap the pulsing square at Row 3, Column 1 twice to place a Crown.",
		},
		{
			"cell": Vector2i(2, 3),
			"instruction": "Place the last Crown in the bottom pink region.",
			"why": "Every row, column, and color region now has exactly 1 Crown with zero neighbors touching!",
			"nudge": "Tap the pulsing square in the bottom row twice to win.",
		},
	]
	_host.set_copy(
		"One Crown per row, column, and colored region — with zero touching Crowns! Drag across cells to sweep × marks quickly.",
		"Tap once to mark ×, tap a second time to place a Crown."
	)


func _on_crown_tap(cell: Vector2i) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target: Vector2i = step["cell"]
	var model := _host.active_logic as CrownGridLogic
	var board := _host.active_board as CrownGridBoard
	if cell != target:
		_host.show_nudge(str(step["nudge"]))
		return
	var res := model.tap_cell(cell.x, cell.y, false)
	board.set_cells(model.cells)
	if res.new_state == CrownGridLogic.CELL_CROWN:
		_host.advance_step(board.get_cell_center(cell.x, cell.y))
	else:
		_host.show_nudge("× mark placed! Tap once more to place the Crown.")


func _on_crown_direct(cell: Vector2i) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target: Vector2i = step["cell"]
	var model := _host.active_logic as CrownGridLogic
	var board := _host.active_board as CrownGridBoard
	if cell != target:
		_host.show_nudge(str(step["nudge"]))
		return
	var res := model.tap_cell(cell.x, cell.y, true)
	board.set_cells(model.cells)
	if res.new_state == CrownGridLogic.CELL_CROWN:
		_host.advance_step(board.get_cell_center(cell.x, cell.y))


func update_status_strip() -> void:
	var model := _host.active_logic as CrownGridLogic
	if model:
		var crowns := model.cells.count(CrownGridLogic.CELL_CROWN)
		_host.set_status_meters("Crowns  %d / %d" % [crowns, model.size], mini(crowns, model.size), model.size)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as CrownGridBoard
	if board and board.grid_rect().size.x >= 10.0:
		var cell: Vector2i = step["cell"]
		_draw_cell_target(board.get_cell_screen_rect(cell.x, cell.y), pulse, cue_color, backing)
