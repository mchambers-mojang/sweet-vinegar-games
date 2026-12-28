extends GutTest


func test_approved_fleets_are_unique_and_need_no_water_marks() -> void:
	for sample in [
		[5, [3, 2, 1, 1], [1, 2, 3, 10, 14, 15, 22]],
		[7, [4, 3, 2, 2, 1, 1, 1, 1], [0, 7, 14, 21, 6, 13, 20, 16, 17, 35, 36, 3, 31, 33, 46]],
		[9, [4, 3, 3, 2, 2, 2, 1, 1, 1, 1],
				[1, 4, 10, 13, 17, 19, 26, 30, 35, 41, 47, 48, 54, 62, 65, 66, 67, 68, 79, 80]],
		[10, [5, 4, 3, 3, 2, 2, 2, 2, 1, 1, 1, 1],
				[2, 7, 8, 10, 12, 14, 15, 22, 32, 38, 40, 46, 48, 54, 56, 58, 61, 62, 66, 76,
				80, 82, 83, 84, 86, 89, 99]],
	]:
		var puzzle := HarborGenerator.example(sample[0])
		assert_not_null(puzzle)
		if not puzzle:
			continue
		assert_eq(Array(puzzle.fleet), sample[1])
		var model := HarborLogic.new(puzzle)
		for i in sample[2]:
			if not puzzle.bows.has(i):
				assert_true(model.mark(i, HarborLogic.SHIP))
				assert_eq(model.problem, "")
		assert_eq(Array(model.counts), Array(puzzle.targets))
		assert_true(model.is_completed)
		assert_eq(model.cells.count(HarborLogic.WATER), puzzle.water.size())
		assert_false(model.undo())
		assert_null(HarborLogic.from_state(model.serialize()))


func test_generation_is_repeatable_varied_and_uniquely_solvable() -> void:
	for n in HarborPuzzle.SIZES:
		var layouts := {}
		for s in 32:
			var chart := HarborGenerator.generate(n, s)
			assert_not_null(chart)
			if not chart:
				continue
			if n >= 9:
				assert_gte(chart.matching_grids, 4 if n == 9 else 8, "Fleet lengths must matter")
			assert_eq(chart.serialize(), HarborGenerator.generate(n, s).serialize())
			var recovered := HarborPuzzle.from_state(JSON.parse_string(JSON.stringify(chart.serialize())))
			assert_not_null(recovered)
			if recovered:
				assert_eq(recovered.solution, chart.solution)
			var model := HarborLogic.new(chart)
			while not model.is_completed:
				var i := model.hint_cell()
				if i < 0 or not model.mark(i, HarborLogic.SHIP):
					fail_test("Stuck on HARBOR-%dC-%d" % [n, s])
					break
				assert_eq(model.problem, "")
			layouts[chart.solution] = true
		assert_gt(layouts.size(), 28)
		assert_null(HarborGenerator.generate(n, 42, func() -> bool: return true))


func test_published_seed_layouts_keep_their_original_clues() -> void:
	assert_eq(HarborGenerator.generate(5, 42).serialize(), {
		"size": 5, "targets": [2, 1, 1, 2, 1, 0, 1, 2, 0, 4], "bows": [[17, -1]], "water": [1, 13]})
	assert_eq(HarborGenerator.generate(7, 42).serialize(), {
		"size": 7, "targets": [0, 4, 2, 3, 1, 2, 3, 4, 0, 4, 0, 2, 0, 5],
		"bows": [[35, 7], [27, -7]], "water": [14, 44, 3]})


func test_interrupted_uniqueness_proof_does_not_leave_an_answer() -> void:
	var chart := HarborGenerator.example(10)
	assert_false(chart.solve_unique(func() -> bool: return chart.matching_grids > 0))
	assert_true(chart.solution.is_empty())
	assert_true(chart.solve_unique())


func test_expert_hint_distinguishes_squares_64_apart_and_rejects_impossible_water() -> void:
	var chart := HarborGenerator.example(10)
	var model := HarborLogic.new(chart)
	model.mark(99, HarborLogic.WATER)
	model.mark(35, HarborLogic.WATER)
	assert_eq(model.hint_cell(), 99)
	model.mark(99, HarborLogic.SHIP)
	assert_ne(model.hint_cell(), 35)
	var data := chart.serialize()
	data.water[0] = 83 # The bow at 82 points here.
	assert_null(HarborPuzzle.from_state(data))


func test_solver_rejects_ambiguous_and_impossible_clues() -> void:
	var puzzle := HarborPuzzle.new(5, [3, 0, 2, 1, 1, 2, 1, 2, 1, 1], {}, [])
	assert_false(puzzle.solve_unique())
	puzzle.bows[4] = 1
	assert_false(puzzle.solve_unique(), "Arrow cannot wrap to the next row")
	puzzle.bows = {1: 1}
	puzzle.water = [2]
	assert_false(puzzle.solve_unique())


func test_fixed_clues_bows_diagonals_and_line_conflicts() -> void:
	var model := HarborLogic.new(HarborGenerator.example(7))
	assert_false(model.mark(20, HarborLogic.WATER))
	assert_false(model.mark(23, HarborLogic.SHIP))
	assert_true(model.mark(13, HarborLogic.WATER))
	assert_eq(model.conflicts[13], 1)
	assert_eq(model.hint_cell(), 13)
	model.undo()
	model.mark(27, HarborLogic.SHIP)
	assert_string_contains(model.problem, "bow")
	model.undo()
	model.mark(10, HarborLogic.SHIP)
	assert_eq(model.conflicts[10], 1)
	assert_eq(model.conflicts[16], 1)
	model.undo()
	model.mark(0, HarborLogic.SHIP)
	model.mark(1, HarborLogic.SHIP)
	model.mark(2, HarborLogic.SHIP)
	model.mark(3, HarborLogic.SHIP)
	assert_eq(model.wrong_lines[0], 1)
	assert_false(model.fill_line(0))


func test_water_line_fill_is_atomic_and_preserves_history_across_resume() -> void:
	var model := HarborLogic.new(HarborGenerator.example(5))
	assert_false(model.fill_line(0))
	model.mark(2, HarborLogic.WATER)
	model.mark(2, HarborLogic.SHIP)
	model.mark(3, HarborLogic.SHIP)
	assert_true(model.fill_line(0))
	assert_eq(model.cells[0], HarborLogic.WATER)
	assert_false(model.fill_line(0))
	assert_true(model.fill_line(1))
	assert_true(model.fill_line(6))
	assert_true(model.undo())
	var resumed := HarborLogic.from_state(JSON.parse_string(JSON.stringify(model.serialize())))
	assert_not_null(resumed)
	if not resumed:
		return
	assert_eq(resumed.cells, model.cells)
	assert_true(resumed.redo())
	assert_true(resumed.undo())
	assert_true(resumed.undo())
	for i in range(5, 10):
		assert_eq(resumed.cells[i], HarborLogic.EMPTY)
	assert_true(resumed.mark(3, HarborLogic.SHIP))
	assert_eq(resumed.cells[3], HarborLogic.EMPTY)
	assert_false(resumed.redo())


func test_invalid_clues_and_commands_never_restore_a_partial_board() -> void:
	var model := HarborLogic.new(HarborGenerator.example(5))
	model.mark(2, HarborLogic.SHIP)
	for change in [{"size": 6}, {"targets": [0]}, {"bows": [[4, 1]]}, {"water": [4, 4]},
			{"cursor": 2}, {"actions": [[1, 2]]}, {"actions": [[0]]}, {"actions": [[0.1, 2]]},
			{"hints_used": -1}, {"is_completed": true}]:
		var data := model.serialize()
		data.merge(change, true)
		assert_null(HarborLogic.from_state(data), str(change))
