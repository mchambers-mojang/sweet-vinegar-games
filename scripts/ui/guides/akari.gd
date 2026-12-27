extends MicroTutorialGuides


func build() -> void:
	const O := AkariPuzzle.OPEN
	const W := AkariPuzzle.WALL
	var layout := PackedInt32Array([
		O, O, 1, O, O,
		W, O, O, O, W,
		O, O, 3, O, O,
		W, O, O, O, W,
		O, O, 1, O, O,
	])
	var initial := PackedByteArray()
	initial.resize(25)
	for idx in [0, 4, 10, 20, 24]:
		initial[idx] = AkariLogic.BULB
	var model := AkariLogic.new(AkariPuzzle.new(5, layout), initial)
	var board := AkariBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.cell_tapped.connect(_on_akari_tap)

	_host.steps = [
		{
			"cell": 7,
			"instruction": "Place a Bulb right below the top 1 wall.",
			"why": "The squares left and right of that 1 are already lit — so its 1 bulb must go below, lighting all of Row 2!",
			"nudge": "Tap the pulsing square directly beneath the top 1 wall.",
		},
		{
			"cell": 17,
			"instruction": "Place a Bulb directly above the bottom 1 wall.",
			"why": "That satisfies the bottom 1 wall and shines light all the way across Row 4.",
			"nudge": "Tap the pulsing square directly above the bottom 1 wall.",
		},
		{
			"cell": 13,
			"instruction": "Place the last Bulb to the right of the center 3.",
			"why": "The left side of the 3 is already lit (bulbs can't see each other!) — placing here lights the last corridor!",
			"nudge": "Tap the pulsing square to the right of the center 3 wall.",
		},
	]
	_host.set_copy(
		"Every square is bathed in light with zero clashing bulbs! Right-click (or use Mark) to cross out spots that can't hold a bulb.",
		"Tap an open square to place a Bulb."
	)


func _on_akari_tap(index: int, mark: bool) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as AkariLogic
	var board := _host.active_board as AkariBoard
	if index == target and not mark:
		if model.apply_cell(index, AkariLogic.BULB) != 0:
			board.refresh(index)
			var grid := board.grid_rect()
			var side := grid.size.x / 5.0
			var center := grid.position + Vector2((index % 5) + 0.5, (index / 5) + 0.5) * side
			_host.advance_step(center)
	elif index == target and mark:
		_host.show_nudge("Left-click or tap to place a Bulb here (right-click places an X mark).")
	else:
		_host.show_nudge(str(step["nudge"]))


func update_status_strip() -> void:
	var model := _host.active_logic as AkariLogic
	if model:
		_host.set_status_meters(
			"Lit  %d / %d" % [model.lit_count, model.open_count],
			model.lit_count,
			model.open_count,
			"Clues  %d / %d" % [model.matched_count, model.clue_count]
		)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as AkariBoard
	if board and board.logic and board.grid_rect().size.x >= 10.0:
		var idx := int(step["cell"])
		var n := board.logic.puzzle.size
		var grid := board.grid_rect()
		var side := grid.size.x / float(n)
		var rect := Rect2(grid.position + Vector2((idx % n) * side, (idx / n) * side), Vector2(side, side))
		_draw_cell_target(rect, pulse, cue_color, backing)
