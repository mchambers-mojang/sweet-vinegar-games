extends GutTest

const Solver := preload("res://scripts/domino_weave/domino_weave_solver.gd")
const Clue := Solver.Clue


func test_uniqueness_counts_physical_pairings_and_never_accepts_a_partial_search() -> void:
	# The same four faces admit both horizontal and vertical pairings.
	var clues: Array[Clue] = [
		Clue.new([0], "sum", 1), Clue.new([1], "sum", 2),
		Clue.new([5], "sum", 2), Clue.new([6], "sum", 5),
	]
	var solver := Solver.new(99, [Vector2i(1, 2), Vector2i(2, 5)])
	assert_eq(solver.count_solutions(clues), 2)
	assert_true(solver.deduce(clues).is_empty())
	assert_eq(solver.count_solutions(clues, 3), Solver.UNVERIFIED)
	assert_true(solver.solutions.is_empty())
	assert_null(DominoWeaveGenerator.new().generate(12, 42, func() -> bool: return true))


func test_blank_orientation_doubles_and_strict_clues() -> void:
	var solver := Solver.new(3, [Vector2i(0, 1)])
	assert_eq(solver.count_solutions([Clue.new([0, 1], "sum", 1)]), 2)
	assert_eq(solver.count_solutions([Clue.new([0], "less", 1), Clue.new([1], "more", 0)]), 1)
	var double := Solver.new(3, [Vector2i(4, 4)])
	assert_eq(double.count_solutions([Clue.new([0, 1], "same")]), 1)
	assert_eq(double.count_solutions([Clue.new([0, 1], "distinct")]), 0)
	assert_eq(double.count_solutions([Clue.new([0, 1], "more", 8)]), 0)
	assert_eq(double.count_solutions([Clue.new([0, 1], "less", 8)]), 0)
	var partial := PackedInt32Array([4, -1, 4])
	assert_eq(Clue.new([0, 1, 2], "distinct").status(partial), Clue.CONFLICT)
	assert_eq(Clue.new([0, 1, 2], "same").status(partial), Clue.OPEN)
	assert_eq(Clue.new([0, 1, 2], "sum", 7).status(partial), Clue.CONFLICT)
	assert_eq(Clue.new([0, 1, 2], "more", 14).status(partial), Clue.CONFLICT)
	partial[1] = 0
	assert_eq(Clue.new([0, 1, 2], "sum", 8).status(partial), Clue.MATCHED)
	assert_eq(Clue.new([0, 1, 2], "same").status(partial), Clue.CONFLICT)


func test_chain_rules_out_a_fit_that_leaves_another_tile_nowhere_to_go() -> void:
	# Both 0-3 and 2-3 fit the left column. With 0-3 there, the middle
	# column needs two threes and the right total of 2 rules out the 1-2.
	var clues: Array[Clue] = [
		Clue.new([0, 1], "sum", 3), Clue.new([2, 7], "sum", 2),
		Clue.new([5], "sum", 3), Clue.new([6], "sum", 3),
	]
	var pieces: Array[Vector2i] = [Vector2i(0, 3), Vector2i(2, 3), Vector2i(1, 2)]
	var board := 0b00111_00111
	var solver := Solver.new(board, pieces)
	var steps := solver.deduce(clues)
	assert_eq(steps.size(), 3)
	assert_eq(steps[0].rank, Solver.RANK_CHAIN)
	var game := DominoWeaveLogic.new(board, pieces, clues, steps)
	assert_eq(game.use_hint(), 1)
	assert_eq(game.placements[1], Vector2i(0, 5))
	assert_false(game.hint_text.is_empty())
	assert_eq(solver.count_solutions(clues), 1)
	assert_eq(solver.solutions[0][1], game.placements[1])


func test_every_size_generates_repeatable_unique_boards_solved_by_hints() -> void:
	var generator := DominoWeaveGenerator.new()
	for count in [8, 9, 10, 11, 12]:
		for sample in [0, 42, 97, 561]:
			var logic := generator.generate(count, sample)
			assert_not_null(logic)
			if not logic:
				continue
			var state := logic.board_state()
			assert_eq(logic.pieces.size(), count)
			assert_eq(generator.generate(count, sample).board_state(), state)
			assert_eq(DominoWeaveLogic.from_board_state(state).board_state(), state)
			var revealed := 0
			for clue in logic.clues:
				var domain := clue.domain(logic.pips)
				if (domain & (domain - 1)) == 0:
					revealed += clue.cells.size()
			assert_lte(revealed, count / 3)
			var direct := logic.steps.filter(func(step): return step.rank == Solver.RANK_SQUARE)
			var chains := logic.steps.filter(func(step): return step.rank == Solver.RANK_CHAIN)
			assert_lte(direct.size(), count * 2 / 3)
			assert_gte(chains.size(), {8: 1, 9: 1, 10: 2, 11: 2, 12: 3}[count])
			var solver := Solver.new(logic.board, logic.pieces)
			assert_eq(solver.count_solutions(logic.clues), 1)
			for i in count:
				assert_false(logic.is_completed)
				assert_gte(logic.use_hint(), 0)
			assert_true(logic.is_completed)
			assert_eq(logic.placements, solver.solutions[0])
			assert_eq(logic.hints_used, count)
			assert_eq(logic.undo(), -1)
			assert_eq(logic.move(0, DominoWeaveLogic.IN_TRAY), -1)


func test_weave_keeps_interacting_tiles_in_the_last_few_placements() -> void:
	var generator := DominoWeaveGenerator.new()
	var old := generator.generate(8, 4, Callable(), true)
	var current := generator.generate(8, 4)
	assert_true(old.steps.slice(4).all(func(step): return step.rank == Solver.RANK_SQUARE))
	assert_true(current.steps.slice(5).any(func(step): return step.rank > Solver.RANK_SQUARE))


func test_move_rejects_wrap_overlap_and_off_board_then_hint_fixes_orientation() -> void:
	var logic := DominoWeaveGenerator.new().generate(8, 42)
	var step := logic.steps[0]
	var pair: Vector2i = step.cells
	var slot: int = step.slot
	assert_eq(logic.move(slot, Vector2i(4, 5)), -1)
	assert_eq(logic.move(slot, Vector2i(-1, 1)), -1)
	assert_eq(logic.move(slot, Vector2i(pair.y, pair.x)), slot)
	assert_true(logic.has_conflict)
	assert_eq(logic.move((slot + 1) % logic.pieces.size(), pair), -1)
	assert_eq(logic.history.undo_size(), 1)
	assert_eq(logic.use_hint(), slot)
	assert_eq(logic.placed_count, 0)
	assert_eq(logic.undo(), slot)
	assert_true(logic.has_conflict)
	assert_eq(logic.move(slot, pair), slot)
	assert_false(logic.has_conflict)
	assert_false(logic.history.can_redo())
	assert_eq(logic.hints_used, 1)


func test_save_rejects_corrupt_regions_tray_placement_and_disconnected_history() -> void:
	var logic := DominoWeaveGenerator.new().generate(8, 42)
	logic.use_hint()
	logic.use_hint()
	logic.undo()
	var data := logic.serialize()
	assert_eq(DominoWeaveLogic.from_save(data).serialize(), data)
	var bad := data.duplicate(true)
	bad.clues[0].cells[0] = bad.clues[1].cells[0]
	assert_null(DominoWeaveLogic.from_save(bad))
	bad = data.duplicate(true)
	bad.pieces[0] = bad.pieces[1]
	assert_null(DominoWeaveLogic.from_save(bad))
	bad = data.duplicate(true)
	bad.placements[0] = [20, 21]
	assert_null(DominoWeaveLogic.from_save(bad))
	bad = data.duplicate(true)
	bad.redo[0].after = bad.undo[0].after
	assert_null(DominoWeaveLogic.from_save(bad))
	bad = data.duplicate(true)
	bad.undo[0].slot = 9
	assert_null(DominoWeaveLogic.from_save(bad))
