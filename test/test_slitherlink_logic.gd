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
