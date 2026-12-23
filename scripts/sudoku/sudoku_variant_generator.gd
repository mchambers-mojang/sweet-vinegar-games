class_name SudokuVariantGenerator
extends SudokuGenerator

## Solutions for the positional rules, not puzzles. Reflections, transposition
## and digit permutations preserve these rules; normal band shuffles do not.
const POSITIONAL_GRIDS := {
	SudokuVariants.X: "123456789586379214479182563962718345854963127731245896297631458645827931318594672",
	SudokuVariants.ANTI_KNIGHT: "123456789859713246746289513471895632635172498982634175594361827317528964268947351",
	SudokuVariants.ANTI_KING: "123456789947812365856379412679125834285743196314698257598237641731964528462581973",
	SudokuVariants.X | SudokuVariants.ANTI_KNIGHT: "123456789759381426846729153467293815295148367381567294538672941974815632612934578",
	SudokuVariants.X | SudokuVariants.ANTI_KING: "123456789795138264648297135217563498436829517859714326974382651381645972562971843",
}


func generate_variant(difficulty: int, seed_value: int, rules: int, cancel_check: Callable = Callable()) -> Dictionary:
	if rules < SudokuVariants.X or not SudokuVariants.supported(rules) or difficulty < 0 or difficulty > SudokuSolver.Difficulty.EXPERT:
		push_error("Unsupported Sudoku variant or difficulty")
		return {}
	if cancel_check.is_valid() and cancel_check.call():
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var solution := _make_solution(rules, rng)
	var paths := _make_thermos(solution, rng) if rules & SudokuVariants.THERMO else []
	var dots := _make_dots(solution, paths, rng) if rules & SudokuVariants.KROPKI else []
	var clues := {"thermos": paths, "dots": dots}
	if not SudokuVariants.valid_clues(rules, clues):
		return {}
	var active := SudokuVariants.constraints(rules, clues)
	if not SudokuSolver.is_complete_grid_valid(solution, active):
		return {}
	var puzzle := _make_givens(solution, active, difficulty, rng, cancel_check)
	if puzzle.is_empty():
		return {}
	return {"puzzle": puzzle, "solution": solution, "difficulty": difficulty,
			"rule_set": rules, "variant_clues": clues}


func _make_solution(rules: int, rng: RandomNumberGenerator) -> Array[int]:
	var positional := rules & (SudokuVariants.BASE_MASK | SudokuVariants.X)
	if positional == 0:
		return _generate_full_grid(rng)
	var template: String = POSITIONAL_GRIDS[positional]
	var digits := range(1, 10)
	_shuffle_array(digits, rng)
	var symmetry := rng.randi_range(0, 7)
	var solution: Array[int] = []
	for i in 81:
		var row := 8 - i / 9 if symmetry & 1 else i / 9
		var col := 8 - i % 9 if symmetry & 2 else i % 9
		var index := col * 9 + row if symmetry & 4 else row * 9 + col
		solution.append(digits[int(template[index]) - 1])
	return solution


func _make_thermos(solution: Array[int], rng: RandomNumberGenerator) -> Array:
	var starts := range(81)
	_shuffle_array(starts, rng)
	var paths := []
	var used := {}
	for start in starts:
		if used.has(start):
			continue
		var path: Array[int] = [start]
		while path.size() < 5:
			var tip: int = path.back()
			var options: Array[int] = []
			for other in [tip - 9, tip + 9, tip - 1, tip + 1]:
				if other < 0 or other >= 81 or used.has(other) or not SudokuVariants.adjacent(tip, other):
					continue
				if solution[other] > solution[tip]:
					options.append(other)
			if options.is_empty():
				break
			path.append(options[rng.randi_range(0, options.size() - 1)])
		if path.size() < 3:
			continue
		paths.append(path)
		for index in path:
			used[index] = true
		if paths.size() == 5:
			break
	return paths


func _make_dots(solution: Array[int], paths: Array, rng: RandomNumberGenerator) -> Array:
	var stems := {}
	for path: Array in paths:
		for i in range(1, path.size()):
			stems[Vector2i(mini(path[i - 1], path[i]), maxi(path[i - 1], path[i]))] = true
	var dots := []
	for a in 81:
		for b in [a + 1, a + 9]:
			if b >= 81 or not SudokuVariants.adjacent(a, b) or stems.has(Vector2i(a, b)):
				continue
			for kind in [KropkiConstraint.BLACK, KropkiConstraint.WHITE]:
				if KropkiConstraint.matches(solution[a], solution[b], kind):
					dots.append([a, b, kind])
					break
	_shuffle_array(dots, rng)
	return dots.slice(0, 16)


## Every missing digit must follow from deductions. If the solver stalls,
## reveal a still-unknown cell and continue. All earlier deductions remain
## forced, so a completed pass proves uniqueness without a search tree.
func _make_givens(solution: Array[int], active: Array[SudokuConstraint], difficulty: int,
		rng: RandomNumberGenerator, cancel_check: Callable) -> Array[int]:
	var order := range(81)
	_shuffle_array(order, rng)
	var puzzle: Array[int] = []
	puzzle.resize(81)
	# More rules supply more information. Build the sparse version first so
	# a solver stall can't give Hard and Expert the same starting board.
	var target := 23 - 4 * (active.size() - 1)
	for i in target:
		puzzle[order[i]] = solution[order[i]]
	var work := puzzle.duplicate()
	var solver := SudokuSolver.new()
	var cursor := target
	while not solver.solve_logic(work, active, null, cancel_check):
		if cancel_check.is_valid() and cancel_check.call():
			return []
		while cursor < 81 and work[order[cursor]] != 0:
			cursor += 1
		if cursor == 81:
			return []
		var index: int = order[cursor]
		puzzle[index] = solution[index]
		work[index] = solution[index]
	if work != solution:
		return []
	var extra := 4 * (SudokuSolver.Difficulty.EXPERT - difficulty)
	for index in order:
		if extra == 0:
			break
		if puzzle[index] == 0:
			puzzle[index] = solution[index]
			extra -= 1
	return puzzle
