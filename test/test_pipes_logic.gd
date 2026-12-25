extends GutTest


func test_bitmask_rotation_and_opposite() -> void:
	assert_eq(PipesPuzzle.rotate_mask(PipesPuzzle.NORTH, 1), PipesPuzzle.EAST)
	assert_eq(PipesPuzzle.rotate_mask(PipesPuzzle.EAST, 1), PipesPuzzle.SOUTH)
	assert_eq(PipesPuzzle.rotate_mask(PipesPuzzle.SOUTH, 1), PipesPuzzle.WEST)
	assert_eq(PipesPuzzle.rotate_mask(PipesPuzzle.WEST, 1), PipesPuzzle.NORTH)
	assert_eq(PipesPuzzle.rotate_mask(PipesPuzzle.NORTH | PipesPuzzle.EAST, 2), PipesPuzzle.SOUTH | PipesPuzzle.WEST)
	assert_eq(PipesPuzzle.opposite(PipesPuzzle.NORTH), PipesPuzzle.SOUTH)
	assert_eq(PipesPuzzle.opposite(PipesPuzzle.EAST), PipesPuzzle.WEST)


func test_generator_produces_valid_degree3_spanning_trees_never_starting_solved() -> void:
	for sz: int in PipesPuzzle.SIZES:
		for seed_val in [11, 42, 777]:
			var puzzle := PipesGenerator.generate(sz, seed_val)
			assert_not_null(puzzle, "Pipes puzzle must generate for size %d seed %d" % [sz, seed_val])
			assert_true(puzzle.is_valid(), "Pipes puzzle must be a valid spanning tree")
			assert_eq(puzzle.size, sz)
			for m in puzzle.solution_masks:
				var deg := PipesPuzzle.bit_count(m)
				assert_between(deg, 1, 3, "Every conduit must have degree 1..3 (no 4-way crosses)")
			var logic := PipesLogic.new(puzzle)
			assert_false(logic.is_completed, "Scrambled puzzle must never start solved")


func test_generator_is_deterministic_and_honors_cancel_check() -> void:
	var a := PipesGenerator.generate(6, 515)
	var b := PipesGenerator.generate(6, 515)
	assert_eq(a.solution_masks, b.solution_masks)
	assert_eq(a.initial_masks, b.initial_masks)
	var cancelled := PipesGenerator.generate(8, 515, func() -> bool: return true)
	assert_null(cancelled, "Cancelled generation must return null")


func test_live_bfs_power_flow_and_cycle_detection() -> void:
	# Construct a 4x4 puzzle where top-left 2x2 cells form a closed 4-cycle:
	# (0,0)=E|S, (1,0)=W|S, (0,1)=N|E, (1,1)=N|W
	var puzzle := PipesGenerator.generate(4, 42)
	var masks := puzzle.solution_masks.duplicate()
	var logic := PipesLogic.new(puzzle, masks)
	assert_true(logic.is_completed, "Solution masks must complete the board")
	assert_false(logic.has_cycle)
	assert_eq(logic.powered_count, 16)
	assert_eq(logic.leak_count, 0)

	# Build an explicit 4-cycle using 4 corner elbows in a 4x4 board.
	var sol := PipesGenerator._build_fallback_tree(4, 10)
	var cur := sol.duplicate()
	# Replace top-left 2x2 with a closed square loop (all degree 2 elbows).
	cur[0] = PipesPuzzle.EAST | PipesPuzzle.SOUTH
	cur[1] = PipesPuzzle.WEST | PipesPuzzle.SOUTH
	cur[4] = PipesPuzzle.NORTH | PipesPuzzle.EAST
	cur[5] = PipesPuzzle.NORTH | PipesPuzzle.WEST
	var p_loop := PipesPuzzle.new(4, 10, sol, cur)
	var loop_logic := PipesLogic.new(p_loop, cur)
	assert_true(loop_logic.has_cycle, "Closed 2x2 loop must be detected")
	assert_eq(loop_logic.in_cycle[0], 1)
	assert_eq(loop_logic.in_cycle[1], 1)
	assert_eq(loop_logic.in_cycle[4], 1)
	assert_eq(loop_logic.in_cycle[5], 1)
	assert_false(loop_logic.is_completed)

	# Rotating one corner breaks the loop immediately.
	loop_logic.rotate(0, 1)
	assert_false(loop_logic.has_cycle, "Rotating a corner tile must clear the cycle warning")


func test_lock_prevents_rotation_and_undo_redo_restores_state() -> void:
	var puzzle := PipesGenerator.generate(4, 42)
	var logic := PipesLogic.new(puzzle)
	var before := logic.masks[0]

	var lock_res := logic.toggle_lock(0)
	assert_true(lock_res["changed"])
	assert_eq(logic.locked[0], 1)

	var blocked := logic.rotate(0, 1)
	assert_false(blocked["changed"])
	assert_eq(blocked["blocked"], "locked")
	assert_eq(logic.masks[0], before)

	# Unlock, rotate, undo, redo.
	logic.toggle_lock(0)
	assert_eq(logic.locked[0], 0)
	var rot := logic.rotate(0, 1)
	assert_true(rot["changed"])
	assert_eq(logic.masks[0], PipesPuzzle.rotate_mask(before, 1))

	var u := logic.undo()
	assert_true(u["changed"])
	assert_eq(logic.masks[0], before)
	var r := logic.redo()
	assert_true(r["changed"])
	assert_eq(logic.masks[0], PipesPuzzle.rotate_mask(before, 1))


func test_explainable_hints_fix_wrong_locks_and_solve_board() -> void:
	var puzzle := PipesGenerator.generate(4, 42)
	var logic := PipesLogic.new(puzzle)
	# Intentionally lock a misaligned tile to confirm hints repair wrong locks first.
	var wrong_idx := -1
	for i in puzzle.cell_count():
		if logic.masks[i] != puzzle.solution_masks[i]:
			wrong_idx = i
			break
	assert_gte(wrong_idx, 0)
	logic.toggle_lock(wrong_idx)

	var first_hint := logic.use_hint()
	assert_true(first_hint["changed"])
	assert_eq(first_hint["index"], wrong_idx)
	assert_eq(logic.masks[wrong_idx], puzzle.solution_masks[wrong_idx])
	assert_eq(logic.locked[wrong_idx], 1)
	assert_string_contains(first_hint["message"], "Hint:")

	var steps := 0
	while not logic.is_completed and steps < 32:
		var h := logic.use_hint()
		assert_true(h["changed"])
		assert_false(str(h["message"]).is_empty())
		steps += 1
	assert_true(logic.is_completed, "Repeated hints must complete the entire circuit")
	assert_eq(logic.powered_count, 16)
	assert_false(logic.has_cycle)
	assert_eq(logic.leak_count, 0)
