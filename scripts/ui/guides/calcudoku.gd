extends MicroTutorialGuides


func build() -> void:
	var solution := PackedInt32Array([
		1, 2, 3, 4,
		2, 1, 4, 3,
		3, 4, 1, 2,
		4, 3, 2, 1,
	])
	var cages: Array = [
		{"cells": [0], "op": "=", "target": 1},
		{"cells": [1, 2], "op": "+", "target": 5},
		{"cells": [3, 7], "op": "+", "target": 7},
		{"cells": [4, 5], "op": "-", "target": 1},
		{"cells": [6, 10], "op": "/", "target": 4},
		{"cells": [8, 12], "op": "+", "target": 7},
		{"cells": [9, 13], "op": "+", "target": 7},
		{"cells": [11, 15], "op": "*", "target": 2},
		{"cells": [14], "op": "=", "target": 2},
	]
	var model := CalcudokuLogic.new()
	model.setup(4, cages, solution)
	# Pre-fill all cells except 0 (=1), 6 (=4), 11 (=2).
	for i in 16:
		if i != 0 and i != 6 and i != 11:
			model.set_value(i, solution[i], false)
	model.history.clear()

	var board := CalcudokuBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.selected = 0
	board.digit_entered.connect(_on_calcudoku_digit)
	board.selection_changed.connect(func(_idx: int) -> void: _host.redraw_cue())

	_host.steps = [
		{
			"cell": 0,
			"digit": 1,
			"instruction": "Enter 1 in the top-left single-cell cage.",
			"why": "A 1-cell cage with no math sign is a freebie — it simply equals its clue!",
			"nudge": "Select the top-left square and tap 1 on the keypad (or press 1).",
		},
		{
			"cell": 6,
			"digit": 4,
			"instruction": "Enter 4 to complete the 4÷ cage.",
			"why": "The cell below holds 1, and 4 ÷ 1 = 4 — also the only digit missing from Row 2!",
			"nudge": "Select the pulsing empty square inside 4÷ and enter 4.",
		},
		{
			"cell": 11,
			"digit": 2,
			"instruction": "Enter 2 to finish the 2× cage and solve the grid.",
			"why": "2 × 1 = 2, and every row & column now contains 1–4 with no repeats!",
			"nudge": "Select the last empty square in 2× and enter 2.",
		},
	]
	_host.set_copy(
		"Every cage matches its arithmetic clue with 1–4 once per row and column! Use Notes (N) to track candidate digits.",
		"Tap a square, then tap a digit below (or type 1–4)."
	)


func _on_calcudoku_digit(index: int, digit: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var expected := int(step["digit"])
	var model := _host.active_logic as CalcudokuLogic
	var board := _host.active_board as CalcudokuBoard
	if index == target and digit == expected:
		model.set_value(index, digit)
		board.refresh(index)
		var grid := board.grid_rect()
		var side := grid.size.x / 4.0
		var center := grid.position + Vector2((index % 4) + 0.5, (index / 4) + 0.5) * side
		_host.advance_step(center)
		if not _host.is_completed and _host.step_index < _host.steps.size():
			board.selected = int(_host.steps[_host.step_index]["cell"])
			board.queue_redraw()
	elif index != target:
		board.selected = target
		board.queue_redraw()
		_host.show_nudge("Focus on the pulsing empty square — I selected it for you. Now enter %d!" % expected)
	else:
		_host.show_nudge(str(step["nudge"]))


func board_aspect_ratio() -> float:
	return 1.18


func update_status_strip() -> void:
	var model := _host.active_logic as CalcudokuLogic
	if model:
		_host.set_status_meters(
			"Cells  %d / %d" % [model.filled_count, model.total_cells()],
			model.filled_count,
			model.total_cells(),
			"Cages  %d / %d" % [model.satisfied_cages, model.cages.size()]
		)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as CalcudokuBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var idx := int(step["cell"])
	var digit := int(step["digit"])
	var grid := board.grid_rect()
	var side := grid.size.x / 4.0
	var rect := Rect2(grid.position + Vector2((idx % 4) * side, (idx / 4) * side), Vector2(side, side))
	# Leave the top-left corner open so cage clues (1, 4÷, 2×) remain completely unobstructed.
	_host.draw_domino_target_frame(rect.grow(-3.0), side, cue_color, backing, 2.8 + 1.2 * pulse)
	_draw_keypad_target(board._keys_rect(), 5, digit, pulse, cue_color, backing)
