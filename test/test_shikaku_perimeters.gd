extends GutTest

const MODE := ShikakuLogic.RULE_SET_PERIMETERS

# Puzzle Coast 5A: zero-based cell indices and inclusive opposite corners.
const EXAMPLES := {
	5: {
		"clues": {0: 12, 6: 8, 13: 12, 15: 8, 22: 8},
		"corners": [[0, 4], [5, 11], [7, 19], [15, 21], [22, 24]],
	},
	7: {
		"clues": {2: 12, 5: 8, 11: 6, 13: 8, 16: 8, 19: 8, 35: 10, 22: 12, 37: 8, 31: 10, 34: 8, 47: 12},
		"corners": [[0, 10], [4, 6], [11, 12], [13, 27], [14, 16], [17, 19],
				[21, 42], [22, 26], [29, 37], [31, 40], [34, 48], [43, 47]],
	},
}


func _example(n: int) -> ShikakuLogic:
	var model := ShikakuLogic.new()
	var anchors := {}
	for i: int in EXAMPLES[n].clues:
		anchors[Vector2i(i % n, i / n)] = {"perimeter": EXAMPLES[n].clues[i]}
	var solution: Array[Rect2i] = []
	for pair in EXAMPLES[n].corners:
		var start := Vector2i(pair[0] % n, pair[0] / n)
		var end := Vector2i(pair[1] % n, pair[1] / n)
		solution.append(Rect2i(start, end - start + Vector2i.ONE))
	model.init_from_generated({"width": n, "height": n, "anchors": anchors, "solution": solution}, 0, MODE)
	return model


func test_approved_boards_have_one_solution_and_finish_on_the_last_rectangle() -> void:
	for n in EXAMPLES:
		var model := _example(n)
		assert_eq(ShikakuSolver.count_solutions(n, n, model.anchors), 1)
		var solved := ShikakuSolver.solve_with_anchors(n, n, model.anchors)
		assert_true(ShikakuSolver.validate_anchors(n, n, model.anchors, solved))
		for rect in model.solution:
			assert_false(model.is_completed)
			assert_true(model.place_rectangle(rect.position.x, rect.position.y, rect.size.x, rect.size.y).valid)
		assert_true(model.is_completed)


func test_twelve_accepts_all_orientations_but_not_area_twelve() -> void:
	for span in [Vector2i(1, 5), Vector2i(5, 1), Vector2i(2, 4), Vector2i(4, 2), Vector2i(3, 3)]:
		var model := ShikakuLogic.new()
		model.init_from_save({"mode": MODE, "width": 5, "height": 5, "anchors": {"0,0": {"perimeter": 12}}})
		assert_false(model.place_rectangle(0, 0, 3, 4).valid)
		assert_true(model.place_rectangle(0, 0, span.x, span.y).valid)
		assert_eq(ShikakuSolver.solve_with_anchors(span.x, span.y, model.anchors), model.placed_rects)
	var example := _example(5)
	assert_false(example.place_rectangle(0, 0, 3, 3).valid, "Two clues")
	assert_false(example.place_rectangle(1, 0, 4, 1).valid, "No clue")
	assert_true(example.place_rectangle(0, 0, 5, 1).valid)
	assert_false(example.place_rectangle(3, 0, 1, 5).valid, "Overlap")


func test_existing_perimeter_codes_keep_their_clues() -> void:
	# Row-major clue positions from the original generator, before adding larger sizes.
	var expected := {
		5: {0: 10, 4: 8, 8: 8, 12: 8, 19: 6, 21: 12, 22: 6},
		7: {0: 12, 2: 10, 3: 6, 12: 6, 18: 6, 19: 10, 20: 10, 23: 6,
				31: 10, 37: 8, 39: 8, 41: 6, 42: 6, 43: 6, 45: 6, 48: 8},
	}
	for n: int in expected:
		var puzzle := ShikakuGenerator.generate(n, n, 42, MODE)
		var clues := {}
		for pos: Vector2i in puzzle.anchors:
			clues[pos.y * n + pos.x] = puzzle.anchors[pos].perimeter
		assert_eq(clues, expected[n], "SHIKAKU-%dP-42" % n)


func test_seeded_generation_is_unique_deducible_and_cancellable() -> void:
	for n in [5, 7, 8, 10, 12, 15]:
		for puzzle_seed in [0, 1, 3, 42, 88, 1403, 9223372036854775807]:
			var deadline := Time.get_ticks_msec() + 3000
			var expired := func() -> bool: return Time.get_ticks_msec() >= deadline
			var puzzle := ShikakuGenerator.generate(n, n, puzzle_seed, MODE, expired)
			assert_false(puzzle.is_empty() or expired.call(), "%dP-%d" % [n, puzzle_seed])
			if puzzle.is_empty():
				continue
			assert_eq(ShikakuGenerator.generate(n, n, puzzle_seed, MODE), puzzle)
			assert_true(ShikakuSolver.validate_anchors(n, n, puzzle.anchors, puzzle.solution))
			assert_true(ShikakuSolver.is_human_solvable(n, n, puzzle.anchors))
			# A full forced solve proves uniqueness. Keep the independent
			# exhaustive check on the small boards where it is bounded.
			if n <= 7:
				assert_eq(ShikakuSolver.count_solutions(n, n, puzzle.anchors), 1)
			for clue in puzzle.anchors.values():
				assert_has(clue, "perimeter")
		assert_true(ShikakuGenerator.generate(n, n, 42, MODE, func(): return true).is_empty())
	assert_true(ShikakuGenerator.generate(9, 9, 42, MODE).is_empty())
	assert_true(ShikakuGenerator.generate(5, 7, 42, MODE).is_empty())


func test_large_generation_stops_mid_work_without_returning_a_partial_board() -> void:
	for n in [12, 15]:
		var checks := [0]
		var cancel := func() -> bool:
			checks[0] += 1
			return checks[0] >= 50
		assert_true(ShikakuGenerator.generate(n, n, 3, MODE, cancel).is_empty())
		assert_between(checks[0], 50, 52)


func test_large_perimeters_do_not_give_away_a_common_corner() -> void:
	# These seeds used to align at least 90% of the clues at the same corner.
	for n in [12, 15]:
		var puzzle := ShikakuGenerator.generate(n, n, 6, MODE)
		var counts := [0, 0, 0, 0]
		for rect: Rect2i in puzzle.solution:
			var first := rect.position
			var last := rect.end - Vector2i.ONE
			var corners := [first, Vector2i(last.x, first.y), Vector2i(first.x, last.y), last]
			for i in corners.size():
				if puzzle.anchors.has(corners[i]):
					counts[i] += 1
		assert_lt(counts.max() * 4, puzzle.solution.size() * 3, "No corner should predict 75%% of %dP-6" % n)


func test_save_allows_a_locally_valid_dead_end_but_rejects_corruption() -> void:
	var model := _example(5)
	var adapter := ShikakuSaveAdapter.new()
	assert_true(model.place_rectangle(3, 0, 1, 5).valid)
	assert_eq(model.get_wrong_placed_rects(), [Rect2i(3, 0, 1, 5)])
	var data := model.serialize()
	assert_true(adapter._can_resume_from(data))
	for value in [null, 11, 12.5, "12", 0, 22]:
		var invalid := data.duplicate(true)
		invalid.anchors["0,0"].perimeter = value
		assert_false(adapter._can_resume_from(invalid))
	for invalid in [{"mode": 0}, {"mode": 1}, {"width": 7}, {"solution": []}, {"random_seed": -1}, {"hints_used": 2},
			{"placed_rects": data.solution}, {"placed_rects": [data.solution[0], data.placed_rects[0]]}]:
		assert_false(adapter._can_resume_from(data.merged(invalid, true)))


func _tap(board: ShikakuBoard, col: int, row: int) -> void:
	var event := InputEventScreenTouch.new()
	event.position = board.get_cell_center(col, row)
	event.pressed = true
	board._gui_input(event)
	event.pressed = false
	board._gui_input(event)


func test_tap_corners_cancel_measure_drag_and_erase_on_the_real_board() -> void:
	var screen = load(Scenes.SHIKAKU_GAME).instantiate()
	screen._practice_code = PuzzleCode.parse("SHIKAKU-5P-0")
	screen._suppress_auto_resume = true
	add_child_autofree(screen)
	screen._setup_game(_example(5).serialize())
	await wait_process_frames(3)
	var board: ShikakuBoard = screen.board
	var status := screen.get_node("%Status") as Label
	assert_string_contains(board.tooltip_text, "Perimeter 12")
	_tap(board, 0, 0)
	assert_string_contains(status.text, "opposite corner")
	_tap(board, 0, 0)
	assert_false(board.has_corner())
	assert_true(board.placed_rects.is_empty())
	_tap(board, 4, 0)
	_tap(board, 0, 0)
	assert_eq(board.placed_rects, [Rect2i(0, 0, 5, 1)])
	_tap(board, 3, 1)
	_tap(board, 3, 0)
	assert_string_contains(status.text, "overlap")
	assert_eq(board.placed_rects.size(), 1)
	var press := InputEventScreenTouch.new()
	press.position = board.get_cell_center(2, 0)
	press.pressed = true
	board._gui_input(press)
	press.canceled = true
	press.pressed = false
	board._gui_input(press)
	assert_eq(board.placed_rects.size(), 1, "Canceled presses do not erase")
	_tap(board, 2, 0)
	assert_true(board.placed_rects.is_empty())
	var start := board.get_cell_center(4, 3)
	var end := board.get_cell_center(2, 1)
	board._gui_input(GutInputFactory.mouse_left_button_down(start))
	board._gui_input(GutInputFactory.mouse_motion(end))
	assert_string_contains(status.text, "3 + 3 + 3 + 3 = 12 edges")
	assert_true(board._preview_feedback_state().valid_match)
	board._gui_input(GutInputFactory.mouse_left_button_up(end))
	assert_eq(board.placed_rects, [Rect2i(2, 1, 3, 3)])
	screen._on_undo()
	assert_true(board.placed_rects.is_empty())
	screen._on_redo()
	assert_eq(board.placed_rects, screen.logic.placed_rects)
	board.setup(5, 5, {Vector2i.ZERO: 5})
	_tap(board, 0, 0)
	assert_false(board.has_corner(), "Only Perimeters uses a pending corner")


func test_practice_opens_the_requested_seed_and_keeps_the_regular_save(n = use_parameters([7, 15])) -> void:
	var screen = load(Scenes.SHIKAKU_GAME).instantiate()
	add_child_autofree(screen)
	var previous := GameSaveManager.load_game("shikaku")
	var code := PuzzleCode.parse("SHIKAKU-%dP-0" % n)
	screen.launch_practice(code, Scenes.GAME_PICKER)
	await wait_until(screen._is_initialized, 5.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	assert_eq(screen.logic.anchors, ShikakuGenerator.generate(n, n, 0, MODE).anchors)
	screen._on_hint()
	var restored := ShikakuLogic.new()
	restored.init_from_save(screen._serialize_state())
	assert_eq(PuzzleCode.from_state("shikaku", restored.serialize()).text(), code.text())
	assert_eq(GameSaveManager.load_game("shikaku"), previous)
