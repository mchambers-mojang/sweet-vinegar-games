extends GutTest

const SPLIT_4 := [2, 14, 8, 4, 2, 13, 6, 13, 2, 9, 5, 1, 2, 10, 11, 8]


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


func test_torus_neighbor_wrapping_and_border_detection() -> void:
	# 4x4 top-left (0,0) wraps NORTH -> (0,3)=12 and WEST -> (3,0)=3
	assert_eq(PipesPuzzle.neighbor_index(0, PipesPuzzle.NORTH, 4, true), 12)
	assert_eq(PipesPuzzle.neighbor_index(0, PipesPuzzle.WEST, 4, true), 3)
	assert_eq(PipesPuzzle.neighbor_index(12, PipesPuzzle.SOUTH, 4, true), 0)
	assert_eq(PipesPuzzle.neighbor_index(3, PipesPuzzle.EAST, 4, true), 0)
	assert_eq(PipesPuzzle.neighbor_index(0, PipesPuzzle.NORTH, 4, false), -1)
	assert_true(PipesPuzzle.is_border_edge(0, PipesPuzzle.NORTH, 4))
	assert_true(PipesPuzzle.is_border_edge(0, PipesPuzzle.WEST, 4))
	assert_false(PipesPuzzle.is_border_edge(0, PipesPuzzle.EAST, 4))
	assert_false(PipesPuzzle.is_border_edge(5, PipesPuzzle.NORTH, 4))


func test_torus_generator_produces_valid_wrapped_spanning_trees_across_sizes() -> void:
	for sz: int in PipesPuzzle.SIZES:
		for seed_val in [11, 42, 777]:
			var puzzle := PipesGenerator.generate(sz, seed_val, Callable(), PipesPuzzle.RULE_TORUS)
			assert_not_null(puzzle, "Torus puzzle must generate for size %d seed %d" % [sz, seed_val])
			assert_eq(puzzle.rule_set, PipesPuzzle.RULE_TORUS)
			assert_true(puzzle.is_torus())
			assert_true(puzzle.is_valid(), "Torus puzzle must be a valid wrap-around spanning tree")
			assert_false(
				PipesPuzzle.is_spanning_tree(sz, puzzle.source_index, puzzle.solution_masks, false),
				"Torus solution must use wrap-around edges and not be a bounded tree"
			)
			var wrap_h := 0
			var wrap_v := 0
			for i in puzzle.cell_count():
				var m := puzzle.solution_masks[i]
				assert_between(PipesPuzzle.bit_count(m), 1, 3, "Max degree <= 3 in Torus")
				if (i % sz) == (sz - 1) and (m & PipesPuzzle.EAST) != 0:
					wrap_h += 1
				if (i / sz) == (sz - 1) and (m & PipesPuzzle.SOUTH) != 0:
					wrap_v += 1
			assert_gte(wrap_h, 1, "Torus tree must include horizontal wrap")
			assert_gte(wrap_v, 1, "Torus tree must include vertical wrap")
			var logic := PipesLogic.new(puzzle)
			assert_false(logic.is_completed, "Scrambled Torus puzzle must never start solved")

	# Deterministic & cancellable
	var a := PipesGenerator.generate(6, 515, Callable(), PipesPuzzle.RULE_TORUS)
	var b := PipesGenerator.generate(6, 515, Callable(), PipesPuzzle.RULE_TORUS)
	assert_eq(a.solution_masks, b.solution_masks)
	assert_eq(a.initial_masks, b.initial_masks)
	assert_null(PipesGenerator.generate(8, 515, func() -> bool: return true, PipesPuzzle.RULE_TORUS))


func test_torus_fallback_tree_and_wrap_power_and_cycle_detection() -> void:
	for sz: int in PipesPuzzle.SIZES:
		var src := (sz / 2) * sz + (sz / 2)
		var fallback := PipesGenerator._build_fallback_tree(sz, src, true)
		assert_true(PipesPuzzle.is_spanning_tree(sz, src, fallback, true),
			"Torus fallback %dx%d must be a valid Torus spanning tree" % [sz, sz])
		var p := PipesPuzzle.new(sz, src, fallback, fallback, PipesPuzzle.RULE_TORUS)
		var solved := PipesLogic.new(p, fallback)
		assert_true(solved.is_completed)
		assert_eq(solved.powered_count, sz * sz)
		assert_eq(solved.leak_count, 0)
		assert_false(solved.has_cycle)

	# Wrap-around 4-cycle spanning left<->right border on row 0 and row 1 of a 4x4 Torus:
	# (3,0)=E|S, (0,0)=W|S, (3,1)=N|E, (0,1)=N|W
	var sol := PipesGenerator._build_fallback_tree(4, 10, true)
	var cur := sol.duplicate()
	cur[3] = PipesPuzzle.EAST | PipesPuzzle.SOUTH
	cur[0] = PipesPuzzle.WEST | PipesPuzzle.SOUTH
	cur[7] = PipesPuzzle.NORTH | PipesPuzzle.EAST
	cur[4] = PipesPuzzle.NORTH | PipesPuzzle.WEST
	var p_wrap := PipesPuzzle.new(4, 10, sol, cur, PipesPuzzle.RULE_TORUS)
	var logic := PipesLogic.new(p_wrap, cur)
	assert_true(logic.has_cycle, "Wrap-around cycle across border must be detected")
	assert_eq(logic.in_cycle[3], 1)
	assert_eq(logic.in_cycle[0], 1)
	assert_eq(logic.in_cycle[7], 1)
	assert_eq(logic.in_cycle[4], 1)
	assert_true(logic.cycle_edges.has(PipesLogic.edge_key(0, 3)))


func test_torus_hints_and_legacy_save_backward_compatibility() -> void:
	var torus_puzzle := PipesGenerator.generate(4, 42, Callable(), PipesPuzzle.RULE_TORUS)
	var torus_logic := PipesLogic.new(torus_puzzle)
	var steps := 0
	while not torus_logic.is_completed and steps < 32:
		var h := torus_logic.use_hint()
		assert_true(h["changed"])
		var msg := str(h["message"])
		assert_false(msg.contains("outer walls"), "Torus hints must not cite bounded outer walls")
		assert_false(msg.contains("off the board"), "Torus hints must not cite bounded outer walls")
		steps += 1
	assert_true(torus_logic.is_completed)

	# Torus save preserves rule_set = 1
	var torus_fresh := PipesLogic.new(torus_puzzle)
	var torus_data := torus_fresh.serialize()
	assert_eq(torus_data["rule_set"], PipesPuzzle.RULE_TORUS)
	var restored_torus := PipesLogic.from_save(torus_data)
	assert_not_null(restored_torus)
	assert_eq(restored_torus.puzzle.rule_set, PipesPuzzle.RULE_TORUS)

	# Legacy Classic save missing rule_set restores as Classic (0)
	var classic_logic := PipesLogic.new(PipesGenerator.generate(4, 42))
	var legacy_data := classic_logic.serialize()
	legacy_data.erase("rule_set")
	var restored_legacy := PipesLogic.from_save(legacy_data)
	assert_not_null(restored_legacy)
	assert_eq(restored_legacy.puzzle.rule_set, PipesPuzzle.RULE_CLASSIC)

	# Invalid rule_set is rejected
	var bad_data := torus_data.duplicate(true)
	bad_data["rule_set"] = 99
	assert_null(PipesLogic.from_save(bad_data))


func test_split_circuit_puzzle_coast_playthroughs() -> void:
	_play_split(4, 5, 14, SPLIT_4, [1, 0, 2, 0, 1, 2, 0, 1, 0, 0, 0, 1, 1, 0, 0, 1], 7)
	_play_split(6, 8, 27, [
		2, 12, 4, 6, 10, 12, 4, 3, 15, 13, 4, 1, 3, 14, 9, 3, 9, 4,
		2, 9, 4, 6, 10, 9, 6, 10, 15, 11, 10, 12, 1, 2, 9, 2, 10, 9,
	], [
		1, 1, 3, 2, 0, 1, 2, 0, 0, 1, 3, 2, 3, 0, 1, 2, 3, 3,
		2, 1, 1, 0, 1, 2, 1, 1, 0, 0, 1, 2, 0, 3, 2, 1, 0, 1,
	], 19)


func _play_split(n: int, a: int, b: int, solution: Array, turns: Array, count_a: int) -> void:
	var initial := PackedByteArray(solution)
	for i in initial.size():
		initial[i] = PipesPuzzle.rotate_mask(initial[i], -turns[i])
	var puzzle := PipesPuzzle.new(n, a, PackedByteArray(solution), initial, PipesPuzzle.RULE_SPLIT, b)
	assert_true(puzzle.is_valid())
	var model := PipesLogic.new(puzzle)
	assert_false(model.is_completed)
	if n == 6:
		assert_false(model.rotate(a).changed, "A four-way junction cannot turn")
		assert_false(model.history.can_undo())
		assert_true(model.toggle_lock(a).changed)
		model = PipesLogic.from_save(model.serialize())
		assert_eq(model.locked[a], 1)
		assert_eq(model.apply_replay_move(a, 15, 0), a)
	for i in turns.size():
		for _turn in turns[i]:
			assert_true(model.rotate(i).changed)
	assert_true(model.is_completed)
	assert_eq(model.powered_a_count, count_a)
	assert_eq(model.powered_b_count, n * n - count_a)
	assert_eq(model.leak_count, 0)
	assert_false(model.has_short)
	assert_null(PipesLogic.from_save(model.serialize()))


func test_split_short_circuit_is_not_power_and_tracks_undo_redo() -> void:
	var sol := PackedByteArray(SPLIT_4)
	var cur := sol.duplicate()
	cur[5] = 7 # A faces the elbow at 6, which is still pointing away.
	var model := PipesLogic.new(PipesPuzzle.new(4, 5, sol, cur, PipesPuzzle.RULE_SPLIT, 14))
	assert_false(model.has_short)
	model.rotate(6)
	assert_true(model.has_short)
	assert_eq(model.powered[5], PipesPuzzle.SHORT)
	assert_eq(model.powered[10], PipesPuzzle.SHORT)
	assert_eq(model.powered[14], PipesPuzzle.SHORT)
	assert_eq(model.powered_count, 0)
	assert_false(model.is_completed)
	model.undo()
	assert_false(model.has_short)
	model.redo()
	assert_true(model.has_short)
	assert_false(model.is_completed)
	assert_true(model.use_hint().changed)
	assert_false(model.has_short)


func test_split_needs_both_disjoint_sources_all_tiles_and_no_open_ends() -> void:
	var sol := PackedByteArray(SPLIT_4)
	var puzzle := PipesPuzzle.new(4, 5, sol, sol, PipesPuzzle.RULE_SPLIT, 14)
	var cur := sol.duplicate()
	cur[0] |= PipesPuzzle.SOUTH
	var leaking := PipesLogic.new(puzzle, cur)
	assert_eq(leaking.powered_count, 16)
	assert_eq(leaking.leak_count, 1)
	assert_false(leaking.is_completed)
	cur[4] |= PipesPuzzle.NORTH
	assert_true(PipesLogic.new(puzzle, cur).is_completed, "A closed path within one network is not a short")
	cur[0] = PipesPuzzle.SOUTH
	cur[4] = PipesPuzzle.NORTH
	cur[1] &= ~PipesPuzzle.WEST
	cur[5] &= ~PipesPuzzle.WEST
	var isolated := PipesLogic.new(puzzle, cur)
	assert_eq(isolated.powered_count, 14)
	assert_eq(isolated.leak_count, 0)
	assert_false(isolated.is_completed)


func test_split_validation_rejects_missing_duplicate_and_unreachable_sources() -> void:
	var solution := PackedByteArray(SPLIT_4)
	var initial := solution.duplicate()
	initial[0] = PipesPuzzle.NORTH
	var puzzle := PipesPuzzle.new(4, 5, solution, initial, PipesPuzzle.RULE_SPLIT, 14)
	var saved := PipesLogic.new(puzzle).serialize()
	assert_not_null(PipesLogic.from_save(saved))
	for bad_source in [5, 1, -1, 16, 3.5, "14"]:
		saved.source_b_index = bad_source
		assert_null(PipesLogic.from_save(saved))
	saved.erase("source_b_index")
	assert_null(PipesLogic.from_save(saved))
	saved.source_b_index = 14
	saved.rule_set = PipesPuzzle.RULE_CLASSIC
	assert_null(PipesLogic.from_board_state(saved))


func test_split_generator_is_seeded_balanced_deducible_and_solvable() -> void:
	for n in PipesPuzzle.SIZES:
		for seed_value in [0, 42, 202, 515, 9001]:
			var puzzle := PipesGenerator.generate(n, seed_value, Callable(), PipesPuzzle.RULE_SPLIT)
			assert_true(puzzle.is_valid())
			assert_true(PipesGenerator._deducible(n, puzzle.solution_masks))
			var model := PipesLogic.new(puzzle)
			assert_false(model.is_completed)
			var again := PipesGenerator.generate(n, seed_value, Callable(), PipesPuzzle.RULE_SPLIT)
			assert_eq(model.board_state(), PipesLogic.new(again).board_state())
			for _step in n * n:
				if model.is_completed:
					break
				assert_true(model.use_hint().changed)
			assert_true(model.is_completed)
			assert_gte(mini(model.powered_a_count, model.powered_b_count), n * n / 4)
	assert_null(PipesGenerator.generate(8, 42, func() -> bool: return true, PipesPuzzle.RULE_SPLIT))
	assert_null(PipesGenerator.generate(5, 42, Callable(), PipesPuzzle.RULE_SPLIT))
	assert_null(PipesGenerator.generate(6, 42, Callable(), 99))
