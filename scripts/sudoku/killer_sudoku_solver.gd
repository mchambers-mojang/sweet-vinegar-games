class_name KillerSudokuSolver
extends RefCounted

enum Technique {
	NAKED_SINGLE,
	HIDDEN_SINGLE,
	CAGE_COMBINATION,
}

var constraint = null
var solution: Array[int] = []
var is_unique: bool = false
var techniques_used: Array[Technique] = []
var difficulty: int = SudokuSolver.Difficulty.EASY
var _cage_cache: Dictionary = {}


func _init(p_constraint = null) -> void:
	constraint = p_constraint


func solve_logic(grid: Array[int], p_constraint = null, cancel_check: Callable = Callable()) -> bool:
	if p_constraint != null:
		constraint = p_constraint
		_cage_cache.clear()
	techniques_used.clear()
	if not _filled_cells_are_valid(grid):
		return false

	var cages: Array = constraint.get_cages()
	while true:
		if cancel_check.is_valid() and cancel_check.call():
			return false  # Cooperative cancellation
		if not grid.has(0):
			break
		var candidates := _build_candidates(grid, cages)
		if _has_dead_cell(grid, candidates):
			return false

		if _apply_naked_singles(grid, candidates):
			_record_technique(Technique.NAKED_SINGLE)
			continue
		if _apply_hidden_singles(grid, candidates):
			_record_technique(Technique.HIDDEN_SINGLE)
			continue
		break

	return _is_complete(grid)


func analyze(puzzle: Array[int], cancel_check: Callable = Callable()) -> void:
	var solutions := SudokuSolver.solve_brute_force(puzzle, 2, [constraint], cancel_check)
	is_unique = solutions.size() == 1
	if is_unique:
		solution = []
		solution.assign(solutions[0])
	else:
		solution.clear()

	if cancel_check.is_valid() and cancel_check.call():
		return

	var work: Array[int] = []
	work.assign(puzzle.duplicate())
	var logic_solved := solve_logic(work, null, cancel_check)
	difficulty = rate_difficulty(puzzle, logic_solved)


func rate_difficulty(puzzle: Array[int], logic_solved: bool) -> int:
	var givens := 0
	for value in puzzle:
		if int(value) != 0:
			givens += 1
	var max_cage_size := 0
	for cage in constraint.get_cages():
		max_cage_size = maxi(max_cage_size, (cage["cells"] as Array).size())
	if not logic_solved:
		return SudokuSolver.Difficulty.EVIL
	if Technique.CAGE_COMBINATION in techniques_used:
		if givens == 0 and max_cage_size >= 4:
			return SudokuSolver.Difficulty.EXPERT
		return SudokuSolver.Difficulty.HARD
	if givens == 0 and max_cage_size >= 4:
		return SudokuSolver.Difficulty.HARD
	if givens > 0:
		return SudokuSolver.Difficulty.EASY
	return SudokuSolver.Difficulty.MEDIUM


func _build_candidates(grid: Array[int], cages: Array) -> Array:
	var candidates: Array = []
	candidates.resize(81)
	var units := SudokuSolver._UnitMasks.new(grid, SudokuGridSpec.STANDARD_9X9)
	for cage in cages:
		# Reuse a reduction across clue-removal trials only when the entire
		# cage sees the same givens and the same legal Sudoku digits.
		var key := PackedInt32Array([cage["sum"]])
		for cell in cage["cells"]:
			key.append(-grid[cell] if grid[cell] else units.available(cell))
		if not _cage_cache.has(key):
			_cage_cache[key] = _reduce_cage(grid, cage, units)
		var reduction: Dictionary = _cage_cache[key]
		if reduction["changed"]:
			_record_technique(Technique.CAGE_COMBINATION)
		var i := 0
		for cell in cage["cells"]:
			if grid[cell] == 0:
				candidates[cell] = reduction["digits"][i]
				i += 1
	for index in 81:
		if grid[index] == 0 and candidates[index] == null:
			candidates[index] = SudokuSolver.get_candidates(grid, index, [constraint])
	return candidates


func _reduce_cage(grid: Array[int], cage: Dictionary, units: SudokuSolver._UnitMasks) -> Dictionary:
	var changed := false
	var candidates: Array[Array] = []
	var used_digits := 0
	var remaining := int(cage["sum"])
	for cell in cage["cells"]:
		if grid[cell] != 0:
			used_digits |= 1 << grid[cell]
			remaining -= grid[cell]
			continue
		var mask := units.candidates(cell, grid, [constraint])
		var digits: Array[int] = []
		for digit in range(1, 10):
			if mask & (1 << digit):
				digits.append(digit)
		candidates.append(digits)

	var allowed := PackedInt32Array()
	allowed.resize(candidates.size())
	_enumerate_cage_assignments(candidates, 0, used_digits, remaining, allowed)
	for i in candidates.size():
		var filtered: Array[int] = []
		for digit in candidates[i]:
			if allowed[i] & (1 << digit):
				filtered.append(digit)
		if filtered.size() != candidates[i].size():
			changed = true
			candidates[i] = filtered
	return {"changed": changed, "digits": candidates}


func _enumerate_cage_assignments(candidates: Array[Array], i: int, used_digits: int, remaining: int, allowed: PackedInt32Array) -> bool:
	if i == candidates.size():
		return remaining == 0
	var found := false
	for digit: int in candidates[i]:
		var bit := 1 << digit
		if used_digits & bit or digit > remaining:
			continue
		var next_used := used_digits | bit
		if not KillerConstraint.remaining_sum_possible(next_used, remaining - digit, candidates.size() - i - 1):
			continue
		if _enumerate_cage_assignments(candidates, i + 1, next_used, remaining - digit, allowed):
			allowed[i] |= bit
			found = true
	return found


func _apply_naked_singles(grid: Array[int], candidates: Array) -> bool:
	var progress := false
	for index in 81:
		if grid[index] == 0 and candidates[index].size() == 1:
			grid[index] = int(candidates[index][0])
			progress = true
	return progress


func _apply_hidden_singles(grid: Array[int], candidates: Array) -> bool:
	var progress := false
	for unit in SudokuSolver._get_all_units():
		for digit in range(1, 10):
			var positions: Array[int] = []
			for index in unit:
				if grid[index] == 0 and digit in candidates[index]:
					positions.append(index)
			if positions.size() == 1:
				grid[positions[0]] = digit
				progress = true
	return progress


func _has_dead_cell(grid: Array[int], candidates: Array) -> bool:
	for index in 81:
		if grid[index] == 0 and candidates[index].is_empty():
			return true
	return false


func _is_complete(grid: Array[int]) -> bool:
	for value in grid:
		if int(value) == 0:
			return false
	return _filled_cells_are_valid(grid)


func _filled_cells_are_valid(grid: Array[int]) -> bool:
	# This mirrors SudokuSolver._are_filled_cells_valid, but uses this solver's
	# active cage constraint so Killer validation can enforce both base Sudoku
	# legality and cage legality in one pass.
	for index in 81:
		var value := int(grid[index])
		if value == 0:
			continue
		grid[index] = 0
		var is_valid := SudokuSolver.is_valid_placement(grid, index, value)
		if is_valid and constraint != null:
			is_valid = constraint.is_valid(grid, index, value)
		grid[index] = value
		if not is_valid:
			return false
	return true


func _record_technique(technique: Technique) -> void:
	if not technique in techniques_used:
		techniques_used.append(technique)
