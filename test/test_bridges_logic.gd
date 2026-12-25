extends GutTest


func _square(clue: int) -> Dictionary:
	return {"clues": [
		clue, 0, 0, 0, clue,
		0, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
		clue, 0, 0, 0, clue,
	]}


func test_full_islands_must_still_form_one_network() -> void:
	var model := BridgesLogic.from_puzzle(_square(2), 0)
	assert_eq(model.solution, [1, 1, 1, 1])
	assert_true(model.move(0, 2))
	assert_true(model.move(3, 2))
	assert_eq(model.progress(), Vector2i(4, 4))
	assert_false(model.is_completed)
	assert_string_contains(model.status_text(), "network")
	assert_true(model.undo())
	assert_eq(model.progress(), Vector2i(2, 4))
	assert_true(model.redo())
	assert_true(model.reset())
	assert_eq(model.progress(), Vector2i(0, 4))
	assert_true(model.undo())
	assert_eq(model.progress(), Vector2i(4, 4))


func test_rejects_ambiguous_impossible_or_malformed_clues() -> void:
	assert_null(BridgesLogic.from_puzzle(_square(3), 0), "Either opposite pair could be doubled")
	assert_null(BridgesLogic.from_puzzle(_square(1), 0), "Two disconnected pairs")
	assert_null(BridgesLogic.from_puzzle(_square(2), 1))
	assert_null(BridgesLogic.from_puzzle(_square(2), -1))
	assert_null(BridgesLogic.from_puzzle({}, 0))
	for bad in [null, false, "2", 2.5, -1, 9]:
		var data := _square(2)
		data.clues[0] = bad
		assert_null(BridgesLogic.from_puzzle(data, 0))


func test_crossing_capacity_and_hints_after_a_blocking_move() -> void:
	var model := BridgesLogic.from_puzzle({"clues": BridgesGenerator.RESERVE[0]}, 0)
	assert_eq(model.solution, [2, 2, 1, 1, 2, 0, 0, 1, 1, 1])
	assert_false(model.can_set(-1, 1))
	assert_false(model.can_set(model.values.size(), 1))
	assert_false(model.can_set(0, -1))
	assert_false(model.can_set(0, 3))
	assert_true(model.move(5, 1))
	assert_false(model.move(5, 1))
	assert_false(model.move(3, 1), "The vertical route crosses the horizontal one")
	assert_false(model.move(1, 2), "Only one slot remains on the left island")
	assert_eq(model.hint(), Vector2i(5, 0))
	assert_true(model.move(5, 0))
	assert_true(model.can_set(3, 1))
	assert_true(model.undo())
	assert_false(model.can_set(3, 1))
	for _step in model.routes.size():
		if model.is_completed:
			break
		var hint := model.hint()
		assert_true(model.move(hint.x, hint.y))
	assert_true(model.is_completed)


func test_seeded_boards_recover_the_same_solution_from_json_clues_alone() -> void:
	for level in BridgesLogic.SIZES.size():
		var reserve := BridgesLogic.from_puzzle({"clues": BridgesGenerator.RESERVE[level]}, level)
		assert_not_null(reserve, "Bridges reserve tier %d must solve uniquely" % level)
		var layouts := []
		for puzzle_seed in [1, 42, 100, 982451653]:
			var model := BridgesGenerator.generate(level, puzzle_seed)
			assert_not_null(model)
			assert_eq(model.side, BridgesLogic.SIZES[level])
			var data := model.puzzle_data()
			assert_eq(data, BridgesGenerator.generate(level, puzzle_seed).puzzle_data())
			var restored := BridgesLogic.from_puzzle(JSON.parse_string(JSON.stringify(data)), level)
			assert_not_null(restored)
			assert_eq(restored.solution, model.solution)
			if not layouts.has(model.points):
				layouts.append(model.points)
			for i in model.routes.size():
				if model.solution[i] > 0:
					assert_true(restored.move(i, model.solution[i]))
			assert_true(restored.is_completed)
			assert_eq(restored.progress().x, model.points.size())
		assert_gt(layouts.size(), 1)
	assert_null(BridgesGenerator.generate(BridgesLogic.SIZES.size(), 1))
	assert_null(BridgesLogic.from_puzzle(_square(2), BridgesLogic.SIZES.size()))


func test_drag_and_route_tap_request_moves_without_mutating_the_model() -> void:
	var board := BridgesBoard.new()
	board.size = Vector2(540, 320)
	add_child_autofree(board)
	var model := BridgesLogic.from_puzzle(_square(2), 0)
	board.setup(model)
	var requests: Array[Vector2i] = []
	board.move_requested.connect(func(i: int, count: int) -> void: requests.append(Vector2i(i, count)))
	var start := board._center(0, board.grid_rect())
	var end := board._center(1, board.grid_rect())
	var touch := InputEventScreenTouch.new()
	touch.position = end
	touch.pressed = true
	board._gui_input(touch)
	touch.position = start
	touch.pressed = false
	board._gui_input(touch)
	assert_eq(requests, [Vector2i(0, 1)])
	assert_eq(model.values[0], 0)
	model.move(0, 1)
	board.refresh()
	var midpoint := (start + end) * 0.5
	board._gui_input(GutInputFactory.mouse_left_button_down(midpoint))
	board._gui_input(GutInputFactory.mouse_left_button_up(midpoint))
	assert_eq(requests.back(), Vector2i(0, 2))


func test_explainable_hints_cover_blocking_capacity_neighbor_and_network_rules() -> void:
	# 1. Blocking / crossing bridge removal.
	var reserve := BridgesLogic.from_puzzle({"clues": BridgesGenerator.RESERVE[0]}, 0)
	reserve.move(5, 1)
	var blocking := reserve.hint_with_reason()
	assert_eq(Vector2i(blocking.index, blocking.value), Vector2i(5, 0))
	assert_string_contains(blocking.reason.to_lower(), "block")
	assert_eq(reserve.last_hint_reason, blocking.reason)

	# 2. Single remaining neighbor forces remaining bridges.
	var two_islands := BridgesLogic.from_puzzle({"clues": [
		2, 0, 2, 0, 0,
		0, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
	]}, 0)
	var single := two_islands.hint_with_reason()
	assert_eq(Vector2i(single.index, single.value), Vector2i(0, 2))
	assert_string_contains(single.reason.to_lower(), "one open neighbor")

	# 3. Remaining capacity equals remaining need (island 4 with 2 open routes = 4 slots).
	var full_cap := BridgesLogic.from_puzzle({"clues": [
		4, 0, 2, 0, 0,
		0, 0, 0, 0, 0,
		2, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
	]}, 0)
	var cap_hint := full_cap.hint_with_reason()
	assert_eq(cap_hint.value, 2)
	assert_string_contains(cap_hint.reason.to_lower(), "4 open slots")

	# 4. Avoiding an isolated 2-island sub-network on a square of 2s.
	var square := BridgesLogic.from_puzzle(_square(2), 0)
	var net_hint := square.hint_with_reason()
	assert_eq(net_hint.value, 1)
	assert_string_contains(net_hint.reason.to_lower(), "sub-network")

	# 5. Cut-bridge detection (bridge between left and right halves).
	var bridge_graph := BridgesLogic.from_puzzle({"clues": [
		2, 0, 2, 0, 1,
		0, 0, 0, 0, 0,
		2, 0, 1, 0, 0,
		0, 0, 0, 0, 0,
		0, 0, 0, 0, 0,
	]}, 0)
	assert_not_null(bridge_graph)
	# Satisfy the single-neighbor island first so cut-bridge/capacity still produces crisp reasons.
	for _i in bridge_graph.routes.size():
		if bridge_graph.is_completed:
			break
		var step := bridge_graph.hint_with_reason()
		assert_false(step.reason.is_empty())
		assert_true(bridge_graph.move(step.index, step.value))
	assert_true(bridge_graph.is_completed)


func test_generator_honors_cooperative_cancel_check() -> void:
	var checks := {"count": 0}
	var cancelled := BridgesGenerator.generate(3, 42, func() -> bool:
		checks.count += 1
		return true
	)
	assert_null(cancelled)
	assert_gt(checks.count, 0)
