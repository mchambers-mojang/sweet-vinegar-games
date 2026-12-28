extends GutTest

const O := AkariPuzzle.OPEN
const W := AkariPuzzle.WALL


func test_light_stops_at_both_wall_types_and_marks_let_light_through() -> void:
	var logic := AkariLogic.new(AkariPuzzle.new(5, PackedInt32Array([
		O, O, 0, O, O,
		O, O, O, O, O,
		O, O, O, W, O,
		O, O, O, O, O,
		O, O, O, O, O,
	])))
	assert_eq(logic.toggle(2), -1)
	assert_eq(logic.toggle(13, true), -1)
	logic.toggle(17, true)
	logic.toggle(12)
	assert_eq(logic.lit_count, 6)
	for i in [10, 11, 12, 7, 17, 22]:
		assert_eq(logic.counts[i], 1)
	assert_eq(logic.counts[14], 0)
	assert_eq(logic.counts[18], 0)
	assert_eq(logic.cells[17], AkariLogic.MARK)
	logic.toggle(14)
	assert_false(logic.bulb_conflict)
	logic.toggle(10)
	assert_true(logic.bulb_conflict)
	assert_eq(logic.conflicts[10], 1)
	assert_eq(logic.conflicts[12], 1)
	logic.undo()
	assert_false(logic.bulb_conflict)


func test_beams_can_cross_but_all_lit_is_not_enough_with_a_collision() -> void:
	var logic := AkariLogic.new(AkariPuzzle.new(2, PackedInt32Array([O, O, O, O])))
	assert_true(logic.puzzle.solve().is_empty(), "A blank 2×2 has two solutions, not a proof")
	logic.toggle(0)
	logic.toggle(1)
	assert_eq(logic.lit_count, 4)
	assert_false(logic.is_completed)
	logic.undo()
	logic.toggle(3)
	assert_eq(logic.counts[1], 2)
	assert_true(logic.is_completed)


func test_numbered_wall_requires_exactly_its_side_neighbors() -> void:
	var logic := AkariLogic.new(AkariPuzzle.new(3, PackedInt32Array([
		O, O, O,
		O, 1, O,
		O, O, O,
	])))
	logic.toggle(0)
	logic.toggle(8)
	assert_eq(logic.lit_count, 8)
	assert_eq(logic.counts[4], 0, "Diagonal bulbs do not touch the wall")
	assert_true(logic.clue_conflict)
	assert_false(logic.is_completed)
	var zero := AkariLogic.new(AkariPuzzle.new(2, PackedInt32Array([0, O, W, W])))
	zero.toggle(1)
	assert_true(zero.clue_conflict)
	assert_false(zero.is_completed)
	var four := AkariLogic.new(AkariPuzzle.new(3, PackedInt32Array([
		W, O, W,
		O, 4, O,
		W, O, W,
	])))
	for i in [1, 3, 5, 7]:
		four.toggle(i)
	assert_true(four.is_completed)


func test_seeded_generation_produces_distinct_complete_proofs_at_every_size() -> void:
	for n: int in AkariPuzzle.SIZES:
		var layouts := []
		var seeds := [1, 42, 100, 982451653]
		if n == 13:
			# Both exhaust the initial search. They must not share a fixed fallback.
			seeds.append_array([527, 735])
		for puzzle_seed in seeds:
			var puzzle := AkariGenerator.generate(n, puzzle_seed)
			assert_eq(puzzle.tiles, AkariGenerator.generate(n, puzzle_seed).tiles)
			assert_false(layouts.has(puzzle.tiles))
			layouts.append(puzzle.tiles)
			var logic := AkariLogic.new(puzzle)
			for cell in puzzle.solve():
				logic.toggle(cell)
			assert_true(logic.is_completed, "Proof for %d×%d seed %d" % [n, n, puzzle_seed])
	assert_null(AkariGenerator.generate(9, 42, func() -> bool: return true))


func test_quick_board_keeps_distinct_clues_relevant_through_the_second_half() -> void:
	var puzzle := AkariGenerator.generate(5, 20)
	var steps := puzzle.solve_steps()
	var sources := {}
	for i in steps.size():
		var step := steps[i]
		if step.clue == O:
			var distance := absi(step.cell - step.source)
			if distance <= 1 or distance == puzzle.size:
				continue
		elif step.clue == puzzle.sources[step.source].size():
			continue
		if not sources.has(step.source):
			sources[step.source] = i
	assert_gte(sources.size(), 2)
	assert_gte(sources.values().max(), steps.size() / 2)


func test_large_boards_vary_wall_shapes_and_chain_wall_and_beam_deductions() -> void:
	for n: int in [11, 13]:
		var densities := {}
		var symmetries := {}
		var distant_source := false
		var constrained_wall := false
		for puzzle_seed in 4:
			var puzzle := AkariGenerator.generate(n, puzzle_seed)
			var tiles := puzzle.tiles
			densities[tiles.count(O)] = true
			var rotational := true
			var mirrored := true
			for i in tiles.size():
				if tiles[i] == O:
					rotational = rotational and tiles[tiles.size() - 1 - i] == O
					mirrored = mirrored and tiles[i / n * n + n - 1 - i % n] == O
			if rotational:
				symmetries["rotational"] = true
			elif mirrored:
				symmetries["mirrored"] = true
			else:
				symmetries["irregular"] = true
			var steps := puzzle.solve_steps()
			assert_false(steps.is_empty())
			for step in steps:
				if step.clue == O:
					var offset := absi(step.source - step.cell)
					if offset > 1 and offset != n:
						distant_source = true
				elif step.clue < puzzle.sources[step.source].size():
					constrained_wall = true
		assert_gt(densities.size(), 1)
		assert_eq(symmetries.size(), 3, "Include rotational, mirrored and irregular layouts")
		assert_true(distant_source)
		assert_true(constrained_wall)


func test_cancelling_during_large_board_search_discards_partial_results() -> void:
	var polls := [0]
	var puzzle := AkariGenerator.generate(13, 42, func() -> bool:
		polls[0] += 1
		return polls[0] >= 70
	)
	assert_null(puzzle)


func test_generated_small_boards_have_only_one_solution_by_enumeration() -> void:
	for puzzle_seed in [1, 42, 100]:
		var puzzle := AkariGenerator.generate(5, puzzle_seed)
		assert_eq(_count_layouts(puzzle, 0, []), 1)


# Check every non-attacking placement independently of the deduction solver.
func _count_layouts(puzzle: AkariPuzzle, index: int, bulbs: Array) -> int:
	if index == puzzle.tiles.size():
		for i in puzzle.tiles.size():
			if puzzle.tiles[i] == W:
				continue
			var count := 0
			for cell in puzzle.sources[i]:
				if bulbs.has(cell):
					count += 1
			if (puzzle.tiles[i] == O and count == 0) or (puzzle.tiles[i] >= 0 and count != puzzle.tiles[i]):
				return 0
		return 1
	var total := _count_layouts(puzzle, index + 1, bulbs)
	if puzzle.tiles[index] == O:
		for other in bulbs:
			if puzzle.sources[index].has(other):
				return total
		total += _count_layouts(puzzle, index + 1, bulbs + [index])
	return total


func test_hint_repairs_bad_bulbs_then_replaces_a_wrong_mark_and_can_be_undone() -> void:
	var puzzle := AkariGenerator.generate(5, 42)
	var logic := AkariLogic.new(puzzle)
	var proof := puzzle.solve()
	var wrong := 0
	while not logic.can_edit(wrong) or wrong in proof:
		wrong += 1
	logic.toggle(wrong)
	logic.toggle(proof[0], true)
	assert_eq(logic.use_hint(), wrong)
	assert_eq(logic.cells[wrong], AkariLogic.EMPTY)
	assert_eq(logic.use_hint(), proof[0])
	assert_eq(logic.cells[proof[0]], AkariLogic.BULB)
	logic.undo()
	assert_eq(logic.cells[proof[0]], AkariLogic.MARK)
	assert_eq(logic.hints_used, 2)
	logic.redo()
	assert_eq(logic.cells[proof[0]], AkariLogic.BULB)
	logic.undo()
	logic.toggle(wrong, true)
	assert_false(logic.history.can_redo())


func test_hint_explains_conflicting_bulb_wall_saturation_and_sole_light_source() -> void:
	# 1. Conflicting bulb removal explanation
	var puzzle := AkariGenerator.generate(5, 42)
	var logic := AkariLogic.new(puzzle)
	var steps := puzzle.solve_steps()
	var proof := puzzle.solve()
	assert_eq(steps.size(), proof.size())
	for idx in steps.size():
		assert_eq(int(steps[idx]["cell"]), proof[idx])

	var wrong := 0
	while not logic.can_edit(wrong) or wrong in proof:
		wrong += 1
	logic.toggle(wrong)
	assert_eq(logic.use_hint(), wrong)
	assert_eq(logic.last_hint_reason,
		"Removed a conflicting bulb at R%d C%d that cannot be in the solution." % [wrong / 5 + 1, wrong % 5 + 1])

	# 2. Numbered wall saturation explanation (open corners ensure no isolated square fires first)
	var wall_puzzle := AkariPuzzle.new(3, PackedInt32Array([
		O, O, O,
		O, 4, O,
		O, O, O,
	]))
	var wall_logic := AkariLogic.new(wall_puzzle)
	assert_eq(wall_logic.use_hint(), 1)
	assert_eq(wall_logic.last_hint_reason, "Wall 4 at R2 C2 needs bulbs on all remaining open sides.")

	# 3. Sole light source explanation (remote square + self-only square)
	var light_puzzle := AkariPuzzle.new(3, PackedInt32Array([
		O, O, W,
		0, W, W,
		W, W, W,
	]))
	var light_logic := AkariLogic.new(light_puzzle)
	assert_eq(light_logic.use_hint(), 1)
	assert_eq(light_logic.last_hint_reason, "Only R1 C2 can light the unlit square at R1 C1.")

	var isolated_puzzle := AkariPuzzle.new(3, PackedInt32Array([
		W, O, W,
		O, 4, O,
		W, O, W,
	]))
	var isolated_logic := AkariLogic.new(isolated_puzzle)
	assert_eq(isolated_logic.use_hint(), 1)
	assert_eq(isolated_logic.last_hint_reason, "Only R1 C2 can light itself.")
