class_name KillerSudokuGenerator
extends RefCounted

## Run generation off the main thread so the UI can show a loading spinner.

const MAX_ATTEMPTS := 16
const KillerCagePartitionerScript := preload("res://scripts/sudoku/killer_cage_partitioner.gd")
const KillerConstraintScript := preload("res://scripts/sudoku/killer_constraint.gd")
const KillerSudokuSolverScript := preload("res://scripts/sudoku/killer_sudoku_solver.gd")


## Generate a Killer Sudoku puzzle.
##
## [param cancel_check] is an optional [Callable] that returns [code]true[/code]
## when the caller wants generation to abort early (e.g. because the owning
## scene exited the tree).  It is polled during partitioning, clue removal,
## and solving so teardown can join the generation thread promptly.
##
## Returns a [Dictionary] with keys [code]puzzle[/code], [code]solution[/code],
## [code]cages[/code], and [code]difficulty[/code] on success, or an empty
## [Dictionary] if all attempts were exhausted or [param cancel_check] fired.
func generate(difficulty: int, seed: int = -1, cancel_check: Callable = Callable()) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	if seed >= 0:
		rng.seed = seed
	else:
		rng.randomize()

	for _attempt in MAX_ATTEMPTS:
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		var full_grid := SudokuGenerator.new()._generate_full_grid(rng)
		var cages := KillerCagePartitionerScript.partition_with_rng(full_grid, difficulty, rng, cancel_check)
		if cages.is_empty():
			continue

		var constraint = KillerConstraintScript.new(cages)
		var puzzle := _create_puzzle_with_minimal_givens(full_grid, constraint, difficulty, rng, cancel_check)
		if puzzle.is_empty():
			continue

		var solver := KillerSudokuSolverScript.new(constraint)
		var solved := puzzle.duplicate()
		var logic_solved := solver.solve_logic(solved, null, cancel_check)
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		if logic_solved and solved == full_grid:
			return {
				"puzzle": puzzle,
				"solution": full_grid,
				"cages": constraint.get_cages(),
				"difficulty": solver.rate_difficulty(puzzle, logic_solved),
			}
	return {}


func _create_puzzle_with_minimal_givens(full_grid: Array[int], constraint, difficulty: int, rng: RandomNumberGenerator, cancel_check: Callable = Callable()) -> Array[int]:
	var pure_killer: Array[int] = []
	pure_killer.resize(81)
	pure_killer.fill(0)
	if _is_acceptable_puzzle(pure_killer, constraint, cancel_check):
		return pure_killer

	var seeded_puzzle := SudokuGenerator.new()._remove_cells(full_grid, difficulty, rng, [constraint], cancel_check)
	if seeded_puzzle.is_empty():
		return []
	return _minimize_givens(seeded_puzzle, constraint, rng, cancel_check)


func _minimize_from_full_grid(full_grid: Array[int], constraint, rng: RandomNumberGenerator, cancel_check: Callable = Callable()) -> Array[int]:
	var puzzle: Array[int] = []
	puzzle.resize(81)
	puzzle.fill(0)

	if _is_acceptable_puzzle(puzzle, constraint, cancel_check):
		return puzzle

	puzzle.assign(full_grid.duplicate())
	return _minimize_givens(puzzle, constraint, rng, cancel_check)


func _minimize_givens(puzzle: Array[int], constraint, rng: RandomNumberGenerator, cancel_check: Callable = Callable()) -> Array[int]:
	var minimized: Array[int] = []
	minimized.assign(puzzle.duplicate())
	var indices := range(81)
	_shuffle_array(indices, rng)
	var solver := KillerSudokuSolverScript.new(constraint)
	# `indices` is shuffled once above, then reused for each pass until stable
	# because removing one clue can make another clue non-minimal later in the
	# same sweep. The loop stops as soon as a full pass removes nothing.
	var removed_any := true
	while removed_any:
		if cancel_check.is_valid() and cancel_check.call():
			return []
		removed_any = false
		for index in indices:
			if cancel_check.is_valid() and cancel_check.call():
				return []
			if minimized[index] == 0:
				continue
			var backup := int(minimized[index])
			minimized[index] = 0
			if not solver.solve_logic(minimized.duplicate(), null, cancel_check):
				minimized[index] = backup
			else:
				removed_any = true
	return minimized


func _is_acceptable_puzzle(puzzle: Array[int], constraint, cancel_check: Callable = Callable()) -> bool:
	# Cage elimination and singles only force values. A complete, validated
	# logic solve therefore proves uniqueness at each clue removal.
	var solver := KillerSudokuSolverScript.new(constraint)
	return solver.solve_logic(puzzle.duplicate(), null, cancel_check)


func _shuffle_array(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
