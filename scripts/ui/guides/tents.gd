extends MicroTutorialGuides


func build() -> void:
	# 5×5 grove: Trees at 1, 4, 12, 21; Tents at 0 (pre-placed), 3, 13, 22.
	var trees := PackedByteArray()
	trees.resize(25)
	for idx in [1, 4, 12, 21]:
		trees[idx] = 1
	var solution := PackedByteArray()
	solution.resize(25)
	for idx in [0, 3, 13, 22]:
		solution[idx] = 1
	var row_clues := PackedInt32Array([2, 0, 1, 0, 1])
	var col_clues := PackedInt32Array([1, 0, 1, 2, 0])

	var puzzle := TentsPuzzle.new(5, trees, row_clues, col_clues, solution)
	var model := TentsLogic.new(puzzle)
	model.apply_stroke([{"index": 0, "to": TentsLogic.TENT}])
	var board := TentsBoard.new()
	board.active_tool = TentsBoard.TOOL_PLAY
	_host.mount_board(board, model)
	board.setup(model)
	board.cell_tapped.connect(_on_tents_tap)
	board.tent_toggled.connect(_on_tents_tap)
	board.grass_swiped.connect(func(_indices: PackedInt32Array, _state: int) -> void:
		if not _host.is_completed and _host.step_index < _host.steps.size():
			_host.show_nudge(str(_host.steps[_host.step_index]["nudge"]))
	)

	_host.steps = [
		{
			"cell": 3,
			"instruction": "Pitch a tent beside the top-right tree.",
			"why": "Row 2 needs no tents, so this tree's tent must go to its left.",
			"nudge": "Tap the highlighted square to the left of the top-right tree.",
		},
		{
			"cell": 13,
			"instruction": "Pitch a tent to the right of the center tree.",
			"why": "Column 4 needs a second tent. Tents can't touch, even diagonally.",
			"nudge": "Tap the highlighted square to the right of the center tree.",
		},
		{
			"cell": 22,
			"instruction": "Pitch the last tent beside the bottom tree.",
			"why": "Column 1 already has its tent. Column 3 still needs one.",
			"nudge": "Tap the highlighted square to the right of the bottom tree.",
		},
	]
	_host.set_copy(
		"Every tree has a tent! Grass is optional. Use it to rule out squares, like those in a row marked 0.",
		"Tap the highlighted square to pitch a tent."
	)


func _on_tents_tap(index: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as TentsLogic
	var board := _host.active_board as TentsBoard
	if index != target:
		_host.show_nudge(str(step["nudge"]))
		return
	if model.toggle_tent(index).is_empty():
		return
	board.refresh(index)
	var n := model.puzzle.size
	_host.advance_step(board.cell_rect(index % n, index / n).get_center())


func update_status_strip() -> void:
	var model := _host.active_logic as TentsLogic
	if model:
		_host.set_status_meters(
			"Tents  %d / %d" % [model.tent_count, model.tree_count],
			mini(model.tent_count, model.tree_count),
			model.tree_count
		)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as TentsBoard
	if board and board.logic and board.grid_rect().size.x >= 10.0:
		var idx := int(step["cell"])
		var n := board.logic.puzzle.size
		_draw_cell_target(board.cell_rect(idx % n, idx / n), pulse, cue_color, backing)
