extends GutTest

const KillerConstraintScript := preload("res://scripts/sudoku/killer_constraint.gd")
const KillerSudokuGeneratorScript := preload("res://scripts/sudoku/killer_sudoku_generator.gd")
const KillerSudokuSolverScript := preload("res://scripts/sudoku/killer_sudoku_solver.gd")


class DuplicateDigitGenerator extends KillerSudokuGeneratorScript:
	func _create_puzzle_with_minimal_givens(full_grid: Array[int], _constraint, _difficulty: int, _rng: RandomNumberGenerator, _cancel_check: Callable = Callable()) -> Array[int]:
		var invalid: Array[int] = []
		invalid.assign(full_grid.duplicate())
		invalid[0] = invalid[1]
		return invalid


## Bypass minimization and request cancellation only during the final solve.
class AnalysisCancelGenerator extends KillerSudokuGeneratorScript:
	var ready_for_analysis := false

	func _create_puzzle_with_minimal_givens(full_grid: Array[int], _constraint, _difficulty: int, _rng: RandomNumberGenerator, _cancel_check: Callable = Callable()) -> Array[int]:
		ready_for_analysis = true
		var puzzle := full_grid.duplicate()
		puzzle[0] = 0
		return puzzle


func test_generation_pipeline_returns_unique_logic_solvable_puzzle() -> void:
	var generator := KillerSudokuGeneratorScript.new()
	var result: Dictionary = generator.generate(SudokuSolver.Difficulty.EASY, 9)
	assert_true(result.has("puzzle"))
	assert_true(result.has("solution"))
	assert_true(result.has("cages"))
	assert_eq(result["puzzle"].size(), 81)
	assert_eq(result["solution"].size(), 81)
	assert_true(result["cages"].size() > 0)

	var constraint := KillerConstraintScript.new(result["cages"])
	var solver := KillerSudokuSolverScript.new(constraint)
	var puzzle: Array[int] = []
	puzzle.assign(result["puzzle"])
	var solutions := SudokuSolver.solve_brute_force(puzzle, 2, [constraint])
	assert_eq(solutions.size(), 1)
	assert_true(solver.solve_logic(puzzle.duplicate()))


func test_pure_killer_puzzle_generated_when_cages_provide_uniqueness() -> void:
	var full_grid: Array[int] = []
	full_grid.assign(SudokuGenerator.SEED_GRID.duplicate())
	var cages: Array = []
	for index in 81:
		cages.append({
			"cells": [index],
			"sum": full_grid[index],
		})

	var generator := KillerSudokuGeneratorScript.new()
	var puzzle := generator._minimize_from_full_grid(full_grid, KillerConstraintScript.new(cages), RandomNumberGenerator.new())
	assert_eq(_count_givens(puzzle), 0)


func test_expert_generation_within_budget() -> void:
	var deadline := Time.get_ticks_msec() + 3000
	var expired := func() -> bool: return Time.get_ticks_msec() >= deadline
	var result := KillerSudokuGeneratorScript.new().generate(SudokuSolver.Difficulty.EXPERT, 42, expired)
	assert_false(result.is_empty() or expired.call(), "Expert Killer must generate within three seconds")
	if result.is_empty():
		return
	var constraint := KillerConstraintScript.new(result["cages"])
	var solutions := SudokuSolver.solve_brute_force(result["puzzle"], 2, [constraint])
	assert_eq(solutions, [result["solution"]])


func test_fallback_adds_only_needed_givens_for_uniqueness() -> void:
	var full_grid: Array[int] = []
	full_grid.assign(SudokuGenerator.SEED_GRID.duplicate())
	var generator := KillerSudokuGeneratorScript.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var constraint := KillerConstraintScript.new([])
	var puzzle := generator._minimize_from_full_grid(full_grid, constraint, rng)
	assert_true(_count_givens(puzzle) > 0)
	assert_true(generator._is_acceptable_puzzle(puzzle, constraint))

	for index in 81:
		if puzzle[index] == 0:
			continue
		var candidate: Array[int] = []
		candidate.assign(puzzle.duplicate())
		candidate[index] = 0
		assert_false(generator._is_acceptable_puzzle(candidate, constraint))


func test_generate_returns_empty_result_when_attempts_are_rejected() -> void:
	var result: Dictionary = DuplicateDigitGenerator.new().generate(SudokuSolver.Difficulty.EASY, 9)
	assert_false(result.has("puzzle"))


func test_generate_returns_empty_when_cancelled_during_analysis() -> void:
	var generator := AnalysisCancelGenerator.new()
	var cancel := func() -> bool: return generator.ready_for_analysis
	var result := generator.generate(SudokuSolver.Difficulty.EASY, 9, cancel)
	assert_true(generator.ready_for_analysis)
	assert_false(result.has("puzzle"),
			"generate() must return {} when cancelled during solver analysis")


func _count_givens(puzzle: Array) -> int:
	var count := 0
	for value in puzzle:
		if int(value) != 0:
			count += 1
	return count
