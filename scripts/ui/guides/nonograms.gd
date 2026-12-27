extends MicroTutorialGuides


func build() -> void:
	# 5×5 symmetric diamond star picture!
	var sol := PackedByteArray([
		0, 0, 1, 0, 0,
		0, 1, 1, 1, 0,
		1, 1, 1, 1, 1,
		0, 1, 1, 1, 0,
		0, 0, 1, 0, 0,
	])
	var clues_5 := [[1], [3], [5], [3], [1]]
	var cells := PackedByteArray()
	cells.resize(25)
	for idx in [6, 7, 8, 10, 11, 12, 13, 16, 17, 18]:
		cells[idx] = NonogramsLogic.FILLED
	var model := NonogramsLogic.new(5, clues_5, clues_5, sol, cells)

	var board := NonogramsBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.stroke_started.connect(_on_nonograms_cell)
	board.stroke_continued.connect(func(idx: int) -> void: _on_nonograms_cell(idx, false))

	_host.steps = [
		{
			"cell": 14,
			"instruction": "Fill the right end of the middle 5 row.",
			"why": "A 5 clue on a 5×5 grid means every single square in that row must be filled!",
			"nudge": "Tap the pulsing square on the right edge of the middle row.",
		},
		{
			"cell": 2,
			"instruction": "Fill the top square of the center 5 column.",
			"why": "Column 3 also has a 5 clue, and filling its top square satisfies the top row's 1 clue too!",
			"nudge": "Tap the pulsing top-center square in the 5 column.",
		},
		{
			"cell": 22,
			"instruction": "Fill the bottom tip to complete the diamond.",
			"why": "Every row and column clue now shows a green ✓ — revealing the finished picture!",
			"nudge": "Tap the pulsing bottom-center square to finish the picture.",
		},
	]
	_host.set_copy(
		"Every row and column clue matches! Drag to paint smooth runs, and right-click (or switch to X) to rule out empty squares.",
		"Tap or drag to fill squares matching the row & column clues."
	)


func _on_nonograms_cell(index: int, right_click: bool) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as NonogramsLogic
	var board := _host.active_board as NonogramsBoard
	if index == target and not right_click:
		if not model.apply_stroke([index], NonogramsLogic.FILLED).is_empty():
			board.cancel_drag()
			board.refresh(index)
			var rect := board.get_cell_rect(index % 5, index / 5)
			_host.advance_step(rect.get_center())
	elif index == target and right_click:
		board.cancel_drag()
		_host.show_nudge("Left-click or tap to fill this square (right-click places an X mark).")
	else:
		board.cancel_drag()
		_host.show_nudge(str(step["nudge"]))


func update_status_strip() -> void:
	var model := _host.active_logic as NonogramsLogic
	if model:
		_host.set_status_meters(
			"Filled  %d / %d" % [model.filled_count, model.target_filled_count],
			mini(model.filled_count, model.target_filled_count),
			model.target_filled_count,
			"Lines  %d / %d" % [model.satisfied_lines_count, model.size * 2]
		)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as NonogramsBoard
	if board and board.logic and board.grid_rect().size.x >= 10.0:
		var idx := int(step["cell"])
		var n := board.logic.size
		_draw_cell_target(board.get_cell_rect(idx % n, idx / n), pulse, cue_color, backing)
