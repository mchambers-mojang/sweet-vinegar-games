extends "res://scripts/ui/guides/deduction.gd"


func build() -> void:
	var answer: Array[int] = [
		4, 1, 2, 3,
		1, 2, 3, 4,
		2, 3, 4, 1,
		3, 4, 1, 2,
	]
	var start := answer.duplicate()
	start[0] = 0
	start[6] = 0
	start[14] = 0
	var model := SkyscrapersLogic.new(4)
	# Top, right, bottom, left clues for the 4×4 skyline above.
	model.clues = [
		1, 4, 3, 2,
		2, 1, 2, 2,
		2, 1, 2, 2,
		1, 4, 3, 2,
	]
	model.configure(0, start, answer)
	var board := SkyscrapersBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board._selected = 0
	board.queue_redraw()
	board.move_requested.connect(_on_skyscrapers_move)
	board.notice_changed.connect(_on_deduction_notice)

	_host.steps = [
		{
			"cell": 0,
			"value": 4,
			"instruction": "Build a height-4 tower in the top-left corner.",
			"why": "A 1 clue on the edge means only ONE tower is visible from that side — so the tallest tower (4) MUST go right in front!",
			"nudge": "Select the top-left square and tap 4 on the bottom keypad (or press 4).",
		},
		{
			"cell": 6,
			"value": 3,
			"instruction": "Place a height-3 tower in Row 2, Column 3.",
			"why": "Row 2 has a 4 clue on the left — so all four towers must climb in order: 1, 2, 3, 4!",
			"nudge": "Select the pulsing empty square in Row 2 and enter 3.",
		},
		{
			"cell": 14,
			"value": 1,
			"instruction": "Finish the skyline with height 1 at the bottom.",
			"why": "1 is the last missing height in both Row 4 and Column 3 — turning every edge clue green!",
			"nudge": "Select the final empty square in the bottom row and enter 1.",
		},
	]
	_host.set_copy(
		"Every edge clue matches the visible skyline with 1–4 once per row and column! Toggle Notes for candidate heights.",
		"Tap a square, then tap a height below (or type 1–4)."
	)


func _on_skyscrapers_move(index: int, value: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var expected := int(step["value"])
	var model := _host.active_logic as SkyscrapersLogic
	var board := _host.active_board as SkyscrapersBoard
	if index == target and value == expected:
		if model.move(index, value):
			board.refresh(index)
			var city := board._city_rect()
			var side := city.size.x / 4.0
			var center := city.position + Vector2((index % 4) + 0.5, (index / 4) + 0.5) * side
			_host.advance_step(center)
			if not _host.is_completed and _host.step_index < _host.steps.size():
				board._selected = int(_host.steps[_host.step_index]["cell"])
				board.queue_redraw()
	elif index != target:
		board._selected = target
		board.queue_redraw()
		_host.show_nudge("Focus on the pulsing empty square — I selected it for you. Now enter %d!" % expected)
	else:
		_host.show_nudge(str(step["nudge"]))


func update_status_strip() -> void:
	var model := _host.active_logic as SkyscrapersLogic
	if model:
		var p := model.progress()
		_host.set_status_meters("Towers  %d / %d" % [p.x, p.y], p.x, p.y)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as SkyscrapersBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var idx := int(step["cell"])
	var val := int(step["value"])
	var city := board._city_rect()
	var side := city.size.x / 4.0
	var rect := Rect2(city.position + Vector2((idx % 4) * side, (idx / 4) * side), Vector2(side, side))
	_draw_cell_target(rect, pulse, cue_color, backing)
	_draw_keypad_target(board._keys_rect(), 5, val, pulse, cue_color, backing)
