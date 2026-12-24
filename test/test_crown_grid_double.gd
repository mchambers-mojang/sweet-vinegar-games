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
