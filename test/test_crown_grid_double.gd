extends GutTest

const DOUBLE := CrownGridLogic.RULE_DOUBLE
const CROWN := CrownGridLogic.CELL_CROWN
const EMPTY := CrownGridLogic.CELL_EMPTY
const X := CrownGridLogic.CELL_EXCLUDED


func _game(tier := 0) -> CrownGridLogic:
	var puzzle := DoubleCrownGenerator.generate(tier, 42)
	var logic := CrownGridLogic.new()
	logic.init_new_game(puzzle.size, puzzle.regions, puzzle.solution, true, CrownGridLogic.ASSISTANCE_FREE, DOUBLE)
	return logic


func test_seeded_boards_have_connected_regions_and_solve_by_hints_alone() -> void:
	for tier in 3:
		var game := _game(tier)
		var n := 8 + tier
		assert_eq(game.size, n)
		assert_true(CrownGridGenerator._verify_connectivity(n, game.regions))
		assert_eq(game.regions, DoubleCrownGenerator.generate(tier, 42).regions)
		assert_ne(game.regions, DoubleCrownGenerator.generate(tier, 43).regions)
		for i in n * n:
			var hint := game.use_hint()
			if not hint.applied or hint.new_state == EMPTY or hint.reason.is_empty():
				fail_test("Deduction stalled or corrected itself on %dx%d" % [n, n])
				break
			if hint.game_won:
				break
		assert_true(game.is_completed)
		assert_eq(game.cells.count(CROWN), n * 2)
		assert_true(game.get_violations().is_empty())
		for i in game.solution.size():
			assert_eq(game.get_cell(game.solution[i], i / 2), CROWN)


func test_generation_cancels_during_deductions_and_ambiguous_board_is_not_accepted() -> void:
	var calls := [0]
	var result := DoubleCrownGenerator.generate(2, 42, func() -> bool:
		calls[0] += 1
		return calls[0] >= 3
	)
	assert_true(result.is_empty())
	var stripes := PackedInt32Array()
	for i in 64:
		stripes.append(i / 8)
	assert_true(DoubleCrownSolver.new(8, stripes).solve().is_empty())


func test_larger_boards_require_deductions_beyond_single_groups() -> void:
	var techniques := {}
	for tier in [1, 2]:
		for puzzle_seed in [0, 1, 53]:
			var puzzle := DoubleCrownGenerator.generate(tier, puzzle_seed)
			var solver := DoubleCrownSolver.new(puzzle.size, puzzle.regions)
			assert_true(solver.solve(Callable(), false).is_empty(), "Single-group pairs alone should stall")
			assert_eq(solver.solve(), puzzle.solution)
			assert_gte(solver.locks + solver.bands, tier)
			techniques[Vector2i(signi(solver.locks), signi(solver.bands))] = true
	assert_has(techniques, Vector2i(1, 0), "A region quota can fill a run of lines")
	assert_has(techniques, Vector2i(0, 1), "Adjacent lines can force a gap without a region lock")
	assert_has(techniques, Vector2i(1, 1), "Some boards require both techniques")


func test_no_region_gives_away_even_one_crown_on_its_own() -> void:
	for tier in 3:
		for puzzle_seed in [0, 1, 42, 73, 88812]:
			var puzzle := DoubleCrownGenerator.generate(tier, puzzle_seed)
			var label := "tier %d seed %d" % [tier, puzzle_seed]
			assert_false(puzzle.is_empty(), label)
			if puzzle.is_empty():
				continue
			var n: int = puzzle.size
			var regions: PackedInt32Array = puzzle.regions
			assert_true(CrownGridGenerator._verify_connectivity(n, regions), label)
			assert_true(CrownGridSolver.validate_solution(n, regions, puzzle.solution, 2), label)
			var small := 0
			var solid := 0
			for region in n:
				var cells: Array[Vector2i] = []
				for i in regions.size():
					if regions[i] == region:
						cells.append(Vector2i(i % n, i / n))
				assert_between(cells.size(), 5, 2 * n, label)
				assert_false(cells.all(func(c): return c.x == cells[0].x), label)
				assert_false(cells.all(func(c): return c.y == cells[0].y), label)
				if cells.size() == 5:
					small += 1
				for cell in cells:
					if cells.has(cell + Vector2i.RIGHT) and cells.has(cell + Vector2i.DOWN) and cells.has(cell + Vector2i.ONE):
						solid += 1
						break
				var required := cells.duplicate()
				for a in cells:
					for b in cells:
						if a >= b or a.distance_squared_to(b) <= 2:
							continue
						required = required.filter(func(c): return c == a or c == b)
				assert_true(required.is_empty(), "%s region %d forces %s" % [label, region, required])
			assert_lte(small, 2, label)
			assert_gte(solid, n - 3, label)


func test_pair_exclusions_cross_the_64_cell_boundary() -> void:
	var regions := PackedInt32Array()
	for i in 100:
		regions.append(i / 10)
	var solver := DoubleCrownSolver.new(10, regions)
	var cells := PackedByteArray()
	cells.resize(100)
	# The four remaining cells admit three pairs. Each pair touches the
	# same four squares above (indices 52-55) and below (72-75).
	for i in range(60, 70):
		if i < 62 or i > 65:
			cells[i] = X
	var step := solver.find_next_step(cells)
	assert_eq(step.result, X)
	assert_eq(step.affected_cells.size(), 8)
	for col in range(2, 6):
		assert_has(step.affected_cells, Vector2i(col, 5))
		assert_has(step.affected_cells, Vector2i(col, 7))


func test_strict_mode_accepts_both_columns_and_rejects_incorrect_crowns() -> void:
	var game := _game()
	game.assistance_mode = CrownGridLogic.ASSISTANCE_STRICT
	var a := game.solution[0]
	var b := game.solution[1]
	assert_eq(game.tap_cell(a, 0).new_state, X)
	assert_eq(game.tap_cell(a, 0).new_state, CROWN)
	assert_true(game.tap_cell(a + 1, 0, true).rejected)
	assert_eq(game.get_cell(a + 1, 0), EMPTY)
	assert_eq(game.tap_cell(b, 0, true).new_state, CROWN)
	assert_false(game.is_completed)
	game.undo()
	assert_eq(game.get_cell(b, 0), EMPTY)
	assert_eq(game.get_cell(a, 0), CROWN)


func test_touching_and_overfull_groups_highlight_all_offenders() -> void:
	var game := _game()
	for cell: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		game.tap_cell(0, 0, true)
		game.tap_cell(cell.x, cell.y, true)
		assert_eq(game.get_violations().size(), 2)
		game.undo()
		game.undo()
	for i in [0, 2]:
		game.tap_cell(i, 0, true)
	assert_true(game.get_violations().is_empty())
	game.tap_cell(4, 0, true)
	assert_eq(game.get_violations().size(), 3)
	for i in 3:
		game.undo()
	for i in [0, 2, 4]:
		game.tap_cell(0, i, true)
	assert_eq(game.get_violations().size(), 3)
	# Isolate a region overflow with three non-touching crowns on different lines.
	var region := game.regions[0]
	for i in [0, 2, 4]:
		game.regions[i * game.size + i] = region
	game.cells.fill(EMPTY)
	for i in [0, 2, 4]:
		game.tap_cell(i, i, true)
	assert_eq(game.get_violations().size(), 3)


func test_hint_corrections_and_swipes_round_trip_through_save_history() -> void:
	var game := _game(2)
	var a := game.solution[0]
	game.tap_cell(a + 1, 0, true)
	assert_eq(game.use_hint().new_state, EMPTY)
	assert_eq(game.get_cell(a + 1, 0), EMPTY)
	game.undo()
	assert_eq(game.get_cell(a + 1, 0), CROWN)
	game.redo()
	game.tap_cell(a, 0)
	assert_eq(game.use_hint().new_state, EMPTY)
	assert_eq(game.get_cell(a, 0), EMPTY)
	game.tap_cell(a, 0, true)
	var path: Array[Vector2i] = [Vector2i(9, 9), Vector2i(a, 0), Vector2i(8, 9)]
	game.paint_excluded(path)
	assert_eq(game.paint_excluded(path).new_state, EMPTY)
	game.undo()
	var save := game.serialize()
	save.tier = 2
	var adapter := CrownGridSaveAdapter.new()
	assert_true(adapter._can_resume_from(save))
	save.generator_version = 3
	assert_false(adapter._can_resume_from(save), "C3 applies only to Classic")
	save.generator_version = 2
	var restored := CrownGridLogic.new()
	restored.init_from_save(save)
	assert_eq(restored.rule_set, DOUBLE)
	assert_eq(restored.cells, game.cells)
	assert_eq(restored.get_cell(9, 9), X)
	restored.redo()
	assert_eq(restored.get_cell(9, 9), EMPTY)
	assert_eq(restored.get_cell(a, 0), CROWN)
	save.rule_set = CrownGridLogic.RULE_CLASSIC
	assert_false(adapter._can_resume_from(save))
	save.rule_set = DOUBLE
	save.solution[1] = a + 1
	assert_false(adapter._can_resume_from(save))
