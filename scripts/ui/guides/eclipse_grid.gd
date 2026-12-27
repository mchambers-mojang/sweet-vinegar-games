extends MicroTutorialGuides


func build() -> void:
	const P := EclipseGridLogic.PLUS
	const M := EclipseGridLogic.MINUS
	const E := EclipseGridLogic.EMPTY
	const EQ := EclipseGridLogic.EQ
	const NEQ := EclipseGridLogic.NEQ
	var solution: Array[int] = [
		P, P, M, P, M, M,
		M, M, P, M, P, P,
		P, M, P, P, M, M,
		M, P, M, M, P, P,
		P, M, M, P, P, M,
		M, P, P, M, M, P,
	]
	var givens: Array[int] = []
	givens.resize(36)
	givens.fill(E)
	for idx in [0, 1, 4, 5, 9, 14, 18, 19, 23, 25, 29, 30, 31, 35]:
		givens[idx] = solution[idx]
	var h_relations := {
		Vector2i(2, 2): EQ,
		Vector2i(4, 0): EQ,
		Vector2i(0, 3): NEQ,
	}
	var v_relations := {
		Vector2i(3, 1): NEQ,
		Vector2i(1, 4): NEQ,
	}
	var model := EclipseGridLogic.new()
	model.assistance_mode = EclipseGridLogic.ASSIST_FREE
	model.init_new_game(6, 1, {
		"givens": givens,
		"solution": solution,
		"h_relations": h_relations,
		"v_relations": v_relations,
	})
	for i in 36:
		if i != 2 and i != 3 and i != 15:
			model.set_cell_direct(i, solution[i])

	var board := EclipseGridBoard.new()
	_host.mount_board(board, model)
	board.setup(6, givens, model.cells, h_relations, v_relations)
	board.cell_tapped.connect(_on_eclipse_tap)

	_host.steps = [
		{
			"cell": 2,
			"value": M,
			"instruction": "Place a Moon next to the two Suns in Row 1.",
			"why": "Never place three identical symbols in a row! Tap twice to cycle Blank → Sun → Moon.",
			"nudge": "Tap the pulsing square in Row 1 twice to place a Moon.",
		},
		{
			"cell": 15,
			"value": P,
			"instruction": "Place a Sun beside the = and ≠ clues in Row 3.",
			"why": "= means neighbors must match (Sun = Sun) and ≠ means they must differ (Moon ≠ Sun) — both force a Sun!",
			"nudge": "Tap the pulsing square beside the = badge once to place a Sun.",
		},
		{
			"cell": 3,
			"value": P,
			"instruction": "Place the final Sun in Row 1 to balance the board.",
			"why": "Every row and column needs equal Suns and Moons (3 each). Row 1 already has 3 Moons — so the last spot must be Sun!",
			"nudge": "Tap the last pulsing empty square in Row 1 once to place a Sun.",
		},
	]
	_host.set_copy(
		"Balanced Suns and Moons in every row and column, zero three-in-a-rows, and every = / ≠ clue satisfied!",
		"Tap a square to cycle Blank → Sun → Moon."
	)


func _on_eclipse_tap(index: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var expected := int(step["value"])
	var model := _host.active_logic as EclipseGridLogic
	var board := _host.active_board as EclipseGridBoard
	if index != target:
		_host.show_nudge(str(step["nudge"]))
		return
	var res := model.cycle_cell(index)
	board.update_cells(model.cells)
	board.update_errors(model.get_error_cells())
	board.update_error_relations(model.get_broken_relations())
	if res.new_value == expected:
		var center := board.get_cell_rect(index % 6, index / 6).get_center()
		_host.advance_step(center)
	elif res.new_value == EclipseGridLogic.PLUS and expected == EclipseGridLogic.MINUS:
		_host.show_nudge("Three suns in a row isn't allowed — tap once more to switch it to a Moon!")
	else:
		_host.show_nudge(str(step["nudge"]))


func update_status_strip() -> void:
	var model := _host.active_logic as EclipseGridLogic
	if model:
		var filled := 0
		for v in model.cells:
			if v != EclipseGridLogic.EMPTY:
				filled += 1
		_host.set_status_meters("Filled  %d / %d" % [filled, model.cells.size()], filled, model.cells.size())


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as EclipseGridBoard
	if board == null or board.grid_size <= 0 or board.grid_rect().size.x < 10.0:
		return
	var idx := int(step["cell"])
	var rect := board.get_cell_rect(idx % board.grid_size, idx / board.grid_size)
	var side := minf(rect.size.x, rect.size.y)
	var center := rect.get_center()
	# Keep clear of circular = / ≠ badges that extend 0.24 * side inward from cell edges.
	var r := side * 0.24
	var ov := _host.cue_overlay()
	ov.draw_arc(center, r, 0.0, TAU, 36, backing, 5.2 + 1.0 * pulse, true)
	ov.draw_arc(center, r, 0.0, TAU, 36, cue_color, 3.0 + 1.0 * pulse, true)
	if _host.animations_enabled():
		ov.draw_arc(center, r + 3.0 + 3.5 * pulse, 0.0, TAU, 36, Color(cue_color, 0.72 - 0.42 * pulse), 2.0, true)
