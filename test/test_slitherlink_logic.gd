extends GutTest

const STARTER := [
	3, 3, -1, 3,
	-1, 2, -1, 3,
	3, 3, 2, 2,
	1, 0, -1, 3,
]


func test_seeded_loops_are_distinct_and_rebuilt_from_json_clues_alone() -> void:
	for tier in SlitherlinkLogic.SIZES.size():
		var reserve := SlitherlinkLogic.from_puzzle({"clues": SlitherlinkGenerator.FALLBACK[tier]}, tier)
		assert_not_null(reserve, "Slitherlink fallback tier %d must solve uniquely" % tier)
		var layouts := []
		for puzzle_seed in [1, 42, 982451653]:
			var model := SlitherlinkGenerator.generate(tier, puzzle_seed)
			assert_not_null(model)
			assert_eq(model.size, SlitherlinkLogic.SIZES[tier])
			assert_eq(model.clues, SlitherlinkGenerator.generate(tier, puzzle_seed).clues)
			assert_false(layouts.has(model.clues))
			layouts.append(model.clues)
			var data: Dictionary = JSON.parse_string(JSON.stringify(model.puzzle_data()))
			assert_eq(data.keys(), ["clues"])
			var restored := SlitherlinkLogic.from_puzzle(data, tier)
			assert_not_null(restored)
			assert_eq(restored.solution, model.solution)
			# Independently check that the answer is one connected 2-regular graph.
			var neighbors := {}
			for i in restored.solution.size():
				if restored.solution[i] != SlitherlinkLogic.LINE:
					continue
				var edge := restored.edges[i]
				neighbors.get_or_add(edge.x, []).append(edge.y)
				neighbors.get_or_add(edge.y, []).append(edge.x)
			var pending := [neighbors.keys().front()]
			while not pending.is_empty():
				var dot: int = pending.pop_back()
				if neighbors.has(dot):
					assert_eq(neighbors[dot].size(), 2)
					pending.append_array(neighbors[dot])
					neighbors.erase(dot)
			assert_true(neighbors.is_empty())
	assert_null(SlitherlinkGenerator.generate(SlitherlinkLogic.SIZES.size(), 1))
	assert_null(SlitherlinkLogic.from_puzzle({"clues": STARTER}, SlitherlinkLogic.SIZES.size()))


func test_hard_loop_needs_new_deductions_after_direct_propagation_stalls() -> void:
	var old := SlitherlinkGenerator.generate(2, 7, Callable(), true)
	assert_true(old.reasoning_breaks().is_empty())
	var current := SlitherlinkGenerator.generate(2, 7)
	var decisions := current.reasoning_breaks()
	var lines := current.solution.count(SlitherlinkLogic.LINE)
	assert_gte(decisions.size(), 4)
	assert_gte(decisions[-1] * 3, lines * 2)
	assert_lt(decisions[-1], lines, "Crosses after completing the loop don't count")
	for i in range(1, decisions.size()):
		assert_gt(decisions[i], decisions[i - 1])


func test_invalid_ambiguous_empty_and_disconnected_loops_are_rejected() -> void:
	assert_null(SlitherlinkLogic.from_puzzle({"clues": STARTER}, 1))
	assert_null(SlitherlinkLogic.from_puzzle({"clues": "3313"}, 0))
	var clues := STARTER.duplicate()
	for invalid in [-2, 4, 1.25, "1", true, null]:
		clues[0] = invalid
		assert_null(SlitherlinkLogic.from_puzzle({"clues": clues}, 0))
	clues.fill(-1)
	assert_null(SlitherlinkLogic.from_puzzle({"clues": clues}, 0), "Multiple loops fit")
	clues.fill(0)
	assert_null(SlitherlinkLogic.from_puzzle({"clues": clues}, 0), "No lines is not a loop")
	# Two isolated 1×2 rectangles match every number and every dot degree.
	assert_null(SlitherlinkLogic.from_puzzle({"clues": [
		3, 3, 1, 0,
		1, 1, 0, 0,
		0, 0, 1, 1,
		0, 1, 3, 3,
	]}, 0))


func test_clue_and_dot_feedback_tracks_history_and_optional_marks() -> void:
	var model := SlitherlinkLogic.from_puzzle({"clues": STARTER}, 0)
	assert_eq(model.progress(), Vector2i(1, 12), "Only the zero is met initially")
	assert_false(model.move(-1, 1))
	assert_false(model.move(model.values.size(), 1))
	assert_false(model.move(0, 2))
	assert_true(model.move(0, -1))
	assert_false(model.move(0, -1))
	model.move(1, -1)
	assert_eq(model.clue_check(0), SlitherlinkLogic.Check.CONFLICT)
	model.undo()
	assert_eq(model.clue_check(0), SlitherlinkLogic.Check.PENDING)
	model.reset()
	for edge in model.dots[1]:
		model.move(edge, 1)
	assert_true(model.dot_conflict(1))
	model.undo()
	assert_false(model.dot_conflict(1))
	model.redo()
	assert_true(model.dot_conflict(1))


func test_stroke_validates_the_whole_path_and_restores_prior_marks() -> void:
	var model := SlitherlinkLogic.from_puzzle({"clues": STARTER}, 0)
	model.move(0, SlitherlinkLogic.LINE)
	model.move(2, SlitherlinkLogic.CROSS)
	var before := model.values.duplicate()
	for invalid in [null, [], [0], [0, 1], [1, 2.5], [24, 25], [4, 5], [1, 2, 8], [1, 2, 1]]:
		assert_false(model.apply_action("loop_stroke", {"dots": invalid}))
		assert_eq(model.values, before)
		assert_eq(model.history.undo_size(), 2)
	assert_true(model.apply_action("loop_stroke", {"dots": [0, 1, 2, 7]}))
	assert_eq(model.values.count(SlitherlinkLogic.LINE), 3)
	assert_eq(model.values[2], SlitherlinkLogic.LINE)
	var after := model.values.duplicate()
	assert_true(model.move(0, SlitherlinkLogic.EMPTY))
	assert_true(model.undo())
	assert_true(model.undo())
	assert_eq(model.values, before)
	assert_true(model.redo())
	assert_eq(model.values, after)
	assert_true(model.reset())
	assert_true(model.undo())
	assert_eq(model.values, after)
	assert_true(model.redo())
	assert_eq(model.values, model.initial)


func test_closed_stroke_can_finish_the_loop_but_cannot_resume_a_solved_game() -> void:
	var model := SlitherlinkLogic.from_puzzle({"clues": [
		3, 3, 1, 0,
		1, 1, 0, 0,
		0, 0, 0, 0,
		0, 0, 0, 0,
	]}, 0)
	assert_true(model.apply_action("loop_stroke", {"dots": [0, 1, 2, 7, 6, 5, 0]}))
	assert_true(model.solved())
	assert_eq(model.history.undo_size(), 1)
	assert_null(SlitherlinkSaveAdapter.new().decode(model.serialize()))


func test_mouse_strokes_ignore_diagonals_cancel_and_allow_full_backtracking() -> void:
	var board := SlitherlinkBoard.new()
	board.size = Vector2(480, 360)
	add_child_autofree(board)
	var model := SlitherlinkLogic.from_puzzle({"clues": STARTER}, 0)
	board.setup(model)
	board.move_requested.connect(model.move)
	var strokes := []
	board.stroke_requested.connect(func(path: Array[int]) -> void: strokes.append(path))
	var grid := board.grid_rect()
	var step := grid.size.x / (model.size + 1)
	var start := board._dot_position(0, grid, step)
	var end := board._dot_position(3, grid, step)
	board._gui_input(GutInputFactory.mouse_left_button_down(start))
	board._gui_input(GutInputFactory.mouse_left_button_up(board._dot_position(6, grid, step)))
	board._gui_input(GutInputFactory.mouse_left_button_down(start))
	board._gui_input(GutInputFactory.mouse_motion(end))
	board._gui_input(GutInputFactory.mouse_left_button_up(start))
	board._gui_input(GutInputFactory.mouse_left_button_down(start))
	board._gui_input(GutInputFactory.mouse_motion(end))
	board.hide()
	board.show()
	board._gui_input(GutInputFactory.mouse_left_button_up(end))
	assert_true(strokes.is_empty())
	assert_eq(model.values, model.initial)
	var near_dot := start + Vector2.RIGHT * step * 0.25
	board._gui_input(GutInputFactory.mouse_left_button_down(near_dot))
	board._gui_input(GutInputFactory.mouse_left_button_up(near_dot))
	assert_eq(model.values[0], SlitherlinkLogic.LINE)
	board._gui_input(GutInputFactory.mouse_left_button_down(start))
	board._gui_input(GutInputFactory.mouse_left_button_up(end))
	assert_eq(strokes, [[0, 1, 2, 3]])
	assert_eq(model.history.undo_size(), 1, "The board requests a stroke without applying edits")


func test_hints_repair_wrong_lines_and_crosses_without_erasing_correct_notes() -> void:
	var model := SlitherlinkLogic.from_puzzle({"clues": STARTER}, 0)
	var note := model.solution.find(0)
	var wrong := model.solution.find(0, note + 1)
	var blocked := model.solution.find(1)
	model.move(note, -1)
	model.move(wrong, 1)
	assert_eq(model.hint(), Vector2i(wrong, 0))
	model.move(wrong, 0)
	model.move(blocked, -1)
	assert_eq(model.hint(), Vector2i(blocked, 1))
	for i in model.values.size():
		if model.is_completed:
			break
		var step := model.hint()
		assert_true(model.move(step.x, step.y))
	assert_true(model.solved())
	assert_eq(model.values[note], SlitherlinkLogic.CROSS)
	assert_eq(model.progress(), Vector2i(12, 12))
	assert_eq(model.hint(), Vector2i(-1, 0))


func test_edge_taps_cycle_once_per_touch_and_right_click_toggles_notes() -> void:
	var board := SlitherlinkBoard.new()
	board.size = Vector2(480, 360)
	add_child_autofree(board)
	var model := SlitherlinkLogic.from_puzzle({"clues": STARTER}, 0)
	board.setup(model)
	board.move_requested.connect(model.move)
	var grid := board.grid_rect()
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = grid.position + Vector2(1, 0.5) * grid.size.x / 5
	var emulated := GutInputFactory.mouse_left_button_down(touch.position)
	emulated.device = InputEvent.DEVICE_ID_EMULATION
	for expected in [SlitherlinkLogic.LINE, SlitherlinkLogic.CROSS, SlitherlinkLogic.EMPTY]:
		board._gui_input(touch)
		board._gui_input(emulated)
		assert_eq(model.values[0], expected)
	var right := GutInputFactory.new_mouse_button_event(touch.position, touch.position, true, MOUSE_BUTTON_RIGHT)
	board._gui_input(right)
	assert_eq(model.values[0], SlitherlinkLogic.CROSS)
	board._gui_input(right)
	assert_eq(model.values[0], SlitherlinkLogic.EMPTY)


func test_explainable_hints_cover_conflicts_clues_and_dot_rules() -> void:
	var model := SlitherlinkLogic.from_puzzle({"clues": STARTER}, 0)

	# 1. Clue conflict when placing a line next to clue 0 (cell 13).
	var zero_edge: int = model.sides[13][0]
	model.move(zero_edge, SlitherlinkLogic.LINE)
	var conflict_hint := model.hint_with_reason()
	assert_eq(Vector2i(conflict_hint.index, conflict_hint.value), Vector2i(zero_edge, SlitherlinkLogic.EMPTY))
	assert_string_contains(conflict_hint.reason.to_lower(), "clue 0")
	assert_eq(model.status_role(), "text_error")
	model.move(zero_edge, SlitherlinkLogic.EMPTY)

	# 2. Misplaced X on a needed edge of a clue 3.
	var top_left_line := -1
	for e in model.sides[0]:
		if model.solution[e] == SlitherlinkLogic.LINE:
			top_left_line = e
			break
	assert_gte(top_left_line, 0)
	model.move(top_left_line, SlitherlinkLogic.CROSS)
	var cross_hint := model.hint_with_reason()
	assert_eq(Vector2i(cross_hint.index, cross_hint.value), Vector2i(top_left_line, SlitherlinkLogic.LINE))
	assert_string_contains(cross_hint.reason.to_lower(), "x")
	model.move(top_left_line, SlitherlinkLogic.EMPTY)

	# 3. Clue 3 with 1 X already marked has 3 open edges left -> forces lines.
	var empty_edge_of_cell0 := -1
	for e in model.sides[0]:
		if model.solution[e] == SlitherlinkLogic.EMPTY:
			empty_edge_of_cell0 = e
			break
	model.move(empty_edge_of_cell0, SlitherlinkLogic.CROSS)
	var three_hint := model.hint_with_reason()
	assert_eq(three_hint.value, SlitherlinkLogic.LINE)
	assert_string_contains(three_hint.reason.to_lower(), "clue 3")
	model.move(empty_edge_of_cell0, SlitherlinkLogic.EMPTY)

	# 4. Dot with 1 line and 1 open exit continues the loop.
	# Corner dot 0 has degree 2: edges 0 (right) and 1 (down), both LINE in STARTER.
	var dot0_edges := model.dots[0]
	model.move(dot0_edges[0], SlitherlinkLogic.LINE)
	var cont_hint := model.hint_with_reason()
	assert_eq(Vector2i(cont_hint.index, cont_hint.value), Vector2i(dot0_edges[1], SlitherlinkLogic.LINE))
	assert_string_contains(cont_hint.reason.to_lower(), "continue")
	model.reset()

	# 5. Clue 0 bans its edges with X when no line-forcing clues apply first.
	var zero_board := SlitherlinkLogic.from_puzzle({"clues": [
		0, 1, 1, 0,
		1, 2, 2, 1,
		1, 2, 2, 1,
		0, 1, 1, 0,
	]}, 0)
	assert_not_null(zero_board)
	var z_hint := zero_board.hint_with_reason()
	assert_eq(z_hint.value, SlitherlinkLogic.CROSS)
	assert_string_contains(z_hint.reason.to_lower(), "clue 0")

	# 6. Dot with 2 lines bans its remaining open edge with X.
	# Start from STARTER with every clue-0 and met-clue edge already marked X except an edge at a 2-line dot.
	var dot2 := SlitherlinkLogic.from_puzzle({"clues": STARTER}, 0)
	# Place two solution lines meeting at interior dot 6 (row 1, col 1) and fill all clues/0s so dot-2 fires.
	for cell in dot2.clues.size():
		if dot2.clues[cell] == 0:
			for e in dot2.sides[cell]:
				dot2.move(e, SlitherlinkLogic.CROSS)
	for e in dot2.solution.size():
		if dot2.solution[e] == SlitherlinkLogic.LINE:
			dot2.move(e, SlitherlinkLogic.LINE)
			if dot2.progress().x == dot2.progress().y - 1:
				break
	# Ensure puzzle is still unfinished and hint produces a valid move with a non-empty explanation.
	assert_false(dot2.is_completed)
	var step := dot2.hint_with_reason()
	assert_gte(step.index, 0)
	assert_false(step.reason.is_empty())

	# Direct dot-2-lines banning check: on dot7 (center 2x2 loop with blank border cells),
	# clear 0-clue edges and met 2-clue edges while leaving dot 7 with 2 lines and 1 open edge (2,7).
	var dot7 := SlitherlinkLogic.from_puzzle({"clues": [
		0, -1, -1, 0,
		-1, 2, 2, -1,
		-1, 2, 2, -1,
		0, -1, -1, 0,
	]}, 0)
	assert_not_null(dot7)
	for cell in dot7.clues.size():
		if dot7.clues[cell] == 0:
			for e in dot7.sides[cell]:
				if dot7.values[e] == SlitherlinkLogic.EMPTY:
					dot7.move(e, SlitherlinkLogic.CROSS)
	# Place top and upper-side loop edges for cells 5 and 6 (dots 6, 7, 8 each reach degree 2).
	for cell in [5, 6]:
		for e in dot7.sides[cell]:
			if dot7.solution[e] == SlitherlinkLogic.LINE and dot7.values[e] == SlitherlinkLogic.EMPTY:
				dot7.move(e, SlitherlinkLogic.LINE)
	# Mark the interior met-clue edges of cells 5 and 6 as X, leaving dot 7's upper edge (2,7) open.
	for cell in [5, 6]:
		for e in dot7.sides[cell]:
			if dot7.values[e] == SlitherlinkLogic.EMPTY:
				dot7.move(e, SlitherlinkLogic.CROSS)
	var dot_hint := dot7.hint_with_reason()
	assert_eq(dot_hint.value, SlitherlinkLogic.CROSS)
	assert_string_contains(dot_hint.reason.to_lower(), "2 lines")


func test_generator_honors_cooperative_cancel_check() -> void:
	var checks := {"count": 0}
	var cancelled := SlitherlinkGenerator.generate(3, 42, func() -> bool:
		checks.count += 1
		return true
	)
	assert_null(cancelled)
	assert_gt(checks.count, 0)
