extends GutTest

const ALL := SudokuVariants.X | SudokuVariants.THERMO | SudokuVariants.KROPKI


func test_center_shares_both_diagonals_and_thermos_reserve_space() -> void:
	var grid: Array[int] = []
	grid.resize(81)
	grid[0] = 4
	grid[8] = 5
	var diagonal := DiagonalConstraint.new()
	assert_false(diagonal.is_valid(grid, 40, 4))
	assert_false(diagonal.is_valid(grid, 40, 5))
	assert_true(diagonal.is_valid(grid, 41, 4))
	var thermo := ThermoConstraint.new([[0, 1, 10, 11]])
	assert_false(thermo.is_valid(grid, 11, 6), "Two intervening cells need room")
	assert_true(thermo.is_valid(grid, 11, 7))
	assert_false(thermo.is_valid(grid, 0, 7), "Bulb must leave room for three larger digits")
	grid[11] = 7
	assert_eq(SudokuSolver.get_candidates(grid, 10, [thermo]), [6])


func test_kropki_clues_are_bidirectional_and_unmarked_edges_are_free() -> void:
	var grid: Array[int] = []
	grid.resize(81)
	var dots := KropkiConstraint.new([[0, 1, KropkiConstraint.WHITE], [1, 10, KropkiConstraint.BLACK]])
	grid[1] = 4
	assert_eq(SudokuSolver.get_candidates(grid, 0, [dots]), [3, 5])
	assert_eq(SudokuSolver.get_candidates(grid, 10, [dots]), [2, 8])
	assert_true(dots.is_valid(grid, 2, 5))
	grid[10] = 8
	assert_false(dots.is_valid(grid, 1, 3))
	grid[1] = 0
	assert_false(dots.is_valid(grid, 10, 7))


func test_generated_combinations_are_unique_and_solvable_without_search() -> void:
	var generator := SudokuVariantGenerator.new()
	for base in [SudokuVariants.STANDARD, SudokuVariants.ANTI_KING, SudokuVariants.ANTI_KNIGHT]:
		for extras in range(SudokuVariants.X, ALL + 1, SudokuVariants.X):
			var rules: int = base | extras
			var data := generator.generate_variant(SudokuSolver.Difficulty.MEDIUM, 120 + rules, rules)
			assert_false(data.is_empty(), SudokuVariants.label(rules))
			if data.is_empty():
				continue
			var active := SudokuVariants.constraints(rules, data.variant_clues)
			var work: Array[int] = data.puzzle.duplicate()
			assert_true(SudokuSolver.new().solve_logic(work, active))
			assert_eq(work, data.solution)
			assert_eq(SudokuSolver.solve_brute_force(data.puzzle, 2, active), [data.solution])


func test_seed_and_cancellation_cover_the_entire_mix() -> void:
	var generator := SudokuVariantGenerator.new()
	var a := generator.generate_variant(3, 4231, ALL)
	assert_false(a.is_empty())
	assert_eq(generator.generate_variant(3, 4231, ALL), a)
	assert_ne(generator.generate_variant(3, 4232, ALL).puzzle, a.puzzle)
	var polls := [0]
	var result := generator.generate_variant(3, 4231, ALL, func() -> bool:
		polls[0] += 1
		return polls[0] >= 2
	)
	assert_true(result.is_empty())


func test_easier_tiers_reveal_more_of_the_same_solvable_puzzle() -> void:
	var generator := SudokuVariantGenerator.new()
	for rules in [SudokuVariants.THERMO, ALL | SudokuVariants.ANTI_KNIGHT]:
		var previous := generator.generate_variant(SudokuSolver.Difficulty.EXPERT, 87219, rules)
		for tier in [SudokuSolver.Difficulty.HARD, SudokuSolver.Difficulty.MEDIUM, SudokuSolver.Difficulty.EASY]:
			var easier := generator.generate_variant(tier, 87219, rules)
			assert_eq(easier.variant_clues, previous.variant_clues)
			assert_eq(easier.solution, previous.solution)
			assert_lt(easier.puzzle.count(0), previous.puzzle.count(0))
			var work: Array[int] = easier.puzzle.duplicate()
			assert_true(SudokuSolver.new().solve_logic(work, SudokuVariants.constraints(rules, easier.variant_clues)))
			assert_eq(work, previous.solution)
			previous = easier


func test_free_mode_reports_non_equal_conflicts_and_removes_invalid_notes() -> void:
	var grid: Array[int] = []
	grid.resize(81)
	var logic := SudokuLogic.new(false, true)
	logic.init_from_variant_data({"difficulty": 1, "puzzle": grid, "solution": SudokuGenerator.SEED_GRID,
		"rule_set": SudokuVariants.KROPKI, "variant_clues": {"thermos": [], "dots": [[0, 1, KropkiConstraint.WHITE]]}})
	logic.toggle_pencil_mark(1, 4)
	logic.toggle_pencil_mark(1, 8)
	logic.place_number(0, 5)
	assert_eq(logic.pencil_marks[1], [4])
	var placement := logic.place_number(1, 8)
	assert_eq(placement.constraint_conflicts, [0])
	assert_eq(logic.get_constraint_errors(), [0, 1])
	logic.undo()
	assert_eq(logic.get_constraint_errors(), [])
	logic.undo()
	assert_eq(logic.pencil_marks[1], [4, 8], "Undo restores notes removed across a dot")
	logic.redo()
	assert_eq(logic.pencil_marks[1], [4])


func test_kropki_move_only_flashes_the_violated_edge() -> void:
	var grid: Array[int] = []
	grid.resize(81)
	var logic := SudokuLogic.new()
	var dots := [[0, 9, KropkiConstraint.WHITE], [0, 1, KropkiConstraint.WHITE], [1, 2, KropkiConstraint.BLACK]]
	logic.init_from_variant_data({"difficulty": 0, "puzzle": grid, "solution": SudokuGenerator.SEED_GRID,
		"rule_set": SudokuVariants.KROPKI, "variant_clues": {"thermos": [], "dots": dots}})
	logic.place_number(9, 7)
	logic.place_number(0, 3)
	logic.place_number(2, 6)
	var move := logic.place_number(1, 4)
	assert_eq(move.constraint_conflicts, [2], "3 and 4 are consecutive even though 3 conflicts with 7")
	assert_eq(logic.get_constraint_errors(), [0, 1, 2, 9])


func test_save_rejects_missing_malformed_or_inconsistent_clues() -> void:
	var logic := SudokuLogic.new()
	logic.init_from_variant_data(SudokuVariantGenerator.new().generate_variant(1, 675, ALL))
	var adapter := SudokuSaveAdapter.new()
	var saved := logic.serialize()
	assert_true(adapter._can_resume_from(saved))
	saved.variant_clues.thermos[0].reverse()
	assert_false(adapter._can_resume_from(saved))
	saved = logic.serialize()
	saved.variant_clues.dots[0] = [8, 9, KropkiConstraint.WHITE]
	assert_false(adapter._can_resume_from(saved))
	saved.erase("variant_clues")
	assert_false(adapter._can_resume_from(saved))
