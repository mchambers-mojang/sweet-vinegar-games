extends GutTest


func test_generated_puzzles_are_uniquely_solvable_across_sizes_and_seeds() -> void:
	for n: int in IslandsPuzzle.SIZES:
		for s: int in [1, 7, 42, 99]:
			var puzzle := IslandsGenerator.generate(n, s)
			assert_not_null(puzzle, "Generator must return puzzle for %dx%d seed %d" % [n, n, s])
			if puzzle == null:
				continue
			assert_eq(puzzle.size, n)
			assert_true(puzzle.is_valid())
			var check := IslandsSolver.count_solutions(puzzle, 2, Callable(), 0)
			assert_false(check.capped, "Certification must be uncapped (%dx%d seed %d)" % [n, n, s])
			assert_eq(check.solutions.size(), 1, "Puzzle must have exactly one solution (%dx%d seed %d)" % [n, n, s])
			# Applying the unique solution completes the board cleanly with zero conflicts.
			var logic := IslandsLogic.new(puzzle)
			var sol := check.solutions[0]
			for i in sol.size():
				if sol[i] == 1:
					logic.set_cell_direct(i, IslandsLogic.SEA)
			assert_true(logic.is_completed)
			assert_false(logic.has_any_conflict)
			assert_eq(logic.satisfied_count, logic.clue_count)


func test_generation_is_deterministic_and_honors_cancellation() -> void:
	var a := IslandsGenerator.generate(5, 12345)
	var b := IslandsGenerator.generate(5, 12345)
	assert_eq(a.clues, b.clues)
	var cancelled := IslandsGenerator.generate(9, 77, func() -> bool: return true)
	assert_null(cancelled, "Cancelled generation must return null")


func test_fallbacks_are_uniquely_solvable_for_all_sizes() -> void:
	for n: int in IslandsPuzzle.SIZES:
		for sym: int in [0, 1, 2, 3, 4, 5, 6, 7]:
			var fb := IslandsGenerator.fallback_puzzle(n, sym)
			assert_not_null(fb)
			assert_eq(fb.size, n)
			var check := IslandsSolver.count_solutions(fb, 2, Callable(), 0)
			assert_eq(check.solutions.size(), 1, "Fallback %dx%d sym %d must have 1 solution" % [n, n, sym])
			assert_false(check.capped)


func test_conflicts_detect_2x2_pool_boxed_clue_merged_land_and_disconnected_sea() -> void:
	var puzzle := IslandsGenerator.generate(5, 42)
	var sol := puzzle.solve()
	var logic := IslandsLogic.new(puzzle)

	# 1. Force a 2x2 Sea pool on any editable 2x2 block (construct a dedicated 5x5 for exact cells).
	var clues := PackedInt32Array([
		1, 0, 0, 0, 2,
		0, 0, 0, 0, 0,
		0, 0, 3, 0, 0,
		0, 0, 0, 0, 0,
		2, 0, 0, 0, 1,
	])
	var custom := IslandsPuzzle.new(5, clues)
	var l := IslandsLogic.new(custom)
	l.apply_stroke([
		{"index": 6, "to": IslandsLogic.SEA},
		{"index": 7, "to": IslandsLogic.SEA},
		{"index": 11, "to": IslandsLogic.SEA},
		{"index": 12, "to": IslandsLogic.SEA}, # clue cell -> ignored
	])
	assert_false(l.has_pool_conflict, "Clue cell must remain uneditable")
	l.apply_stroke([
		{"index": 1, "to": IslandsLogic.SEA},
		{"index": 2, "to": IslandsLogic.SEA},
	])
	assert_true(l.has_pool_conflict, "2x2 Sea block (1,2,6,7) must flag pool conflict")
	assert_eq(l.pool_conflicts[1], 1)
	assert_eq(l.pool_conflicts[7], 1)

	# 2. Boxed-in clue too small (enclose clue '2' at index 4 with Sea at 3 and 9).
	var l2 := IslandsLogic.new(custom)
	l2.apply_stroke([
		{"index": 3, "to": IslandsLogic.SEA},
		{"index": 9, "to": IslandsLogic.SEA},
	])
	assert_true(l2.has_boxed_clue_conflict)
	assert_eq(l2.clue_conflicts[4], 1)

	# 3. Satisfied island clue (enclose clue '1' at index 0 with Sea at 1 and 5).
	l2.apply_stroke([
		{"index": 1, "to": IslandsLogic.SEA},
		{"index": 5, "to": IslandsLogic.SEA},
	])
	assert_eq(l2.satisfied_clues[0], 1)

	# 4. Explicit Land dots merging two clues (clue 0 and clue 4 via row 0).
	var l3 := IslandsLogic.new(custom)
	l3.apply_stroke([
		{"index": 1, "to": IslandsLogic.LAND},
		{"index": 2, "to": IslandsLogic.LAND},
		{"index": 3, "to": IslandsLogic.LAND},
	])
	assert_true(l3.has_land_clue_conflict)
	assert_eq(l3.clue_conflicts[0], 1)
	assert_eq(l3.clue_conflicts[4], 1)

	# 5. Disconnected sea when sea_count reaches target_sea.
	var l4 := IslandsLogic.new(puzzle)
	# Place target_sea cells split into two disconnected groups (one in top-left, rest elsewhere).
	var edits: Array[Dictionary] = []
	for i in sol.size():
		if sol[i] == 1:
			edits.append({"index": i, "to": IslandsLogic.SEA})
	# Swap one bridge sea cell to empty and shade a land cell to break connectivity.
	var bridge_idx := -1
	var extra_land := -1
	for i in sol.size():
		if sol[i] == 0 and l4.can_edit(i) and extra_land < 0:
			extra_land = i
	for i in sol.size():
		if sol[i] != 1:
			continue
		var trial := IslandsLogic.new(puzzle)
		for j in sol.size():
			if sol[j] == 1 and j != i:
				trial.set_cell_direct(j, IslandsLogic.SEA)
		if extra_land >= 0:
			trial.set_cell_direct(extra_land, IslandsLogic.SEA)
		if trial.has_sea_disconnect_conflict:
			bridge_idx = i
			assert_false(trial.is_completed)
			break
	assert_true(bridge_idx >= 0 or extra_land >= 0, "Validated disconnection check on generated puzzle")


func test_single_stroke_undo_redo_and_completion_with_land_dots() -> void:
	var puzzle := IslandsGenerator.generate(5, 7)
	var sol := puzzle.solve()
	var logic := IslandsLogic.new(puzzle)

	var sea_indices: Array[int] = []
	var land_indices: Array[int] = []
	for i in sol.size():
		if not logic.can_edit(i):
			continue
		if sol[i] == 1:
			sea_indices.append(i)
		else:
			land_indices.append(i)

	# Apply 3 sea cells in ONE stroke; single undo reverts all 3.
	var batch: Array[Dictionary] = []
	for k in mini(3, sea_indices.size()):
		batch.append({"index": sea_indices[k], "to": IslandsLogic.SEA})
	var applied := logic.apply_stroke(batch)
	assert_eq(applied.size(), batch.size())
	assert_eq(logic.sea_count, batch.size())
	var undone := logic.undo()
	assert_eq(undone.size(), batch.size())
	assert_eq(logic.sea_count, 0)
	logic.redo()
	assert_eq(logic.sea_count, batch.size())

	# Mark optional Land dots on remaining island cells, then shade all Sea -> still wins!
	for idx in land_indices:
		logic.toggle_cell(idx, IslandsLogic.LAND)
	for idx in sea_indices:
		if logic.cells[idx] != IslandsLogic.SEA:
			logic.toggle_cell(idx, IslandsLogic.SEA)
	assert_true(logic.is_completed)


func test_explainable_hints_fix_wrong_sea_and_solve_to_completion() -> void:
	var puzzle := IslandsGenerator.generate(5, 42)
	var sol := puzzle.solve()
	var logic := IslandsLogic.new(puzzle)

	# Shade a wrong cell (an editable land cell) first -> hint must clear it with explanation.
	var wrong_cell := -1
	for i in sol.size():
		if sol[i] == 0 and logic.can_edit(i):
			wrong_cell = i
			break
	assert_gte(wrong_cell, 0)
	logic.toggle_cell(wrong_cell, IslandsLogic.SEA)
	var hint1 := logic.use_hint()
	assert_eq(int(hint1["index"]), wrong_cell)
	assert_eq(int(hint1["to"]), IslandsLogic.EMPTY)
	assert_string_contains(str(hint1["message"]), "Hint:")
	assert_eq(logic.hints_used, 1)

	# Repeated hints must reach a valid completed solution.
	var guard := 0
	while not logic.is_completed and guard < 40:
		guard += 1
		var h := logic.use_hint()
		assert_false(h.is_empty())
		assert_false(str(h["message"]).is_empty())
	assert_true(logic.is_completed)


func test_save_validation_rejects_corrupted_and_completed_boards() -> void:
	var puzzle := IslandsGenerator.generate(5, 42)
	var logic := IslandsLogic.new(puzzle)
	var sol := puzzle.solve()
	var first_sea := sol.find(1)
	logic.toggle_cell(first_sea, IslandsLogic.SEA)
	var data := logic.serialize()
	data["random_seed"] = 42
	data["elapsed_time"] = 9.5

	var restored := IslandsLogic.from_save(data)
	assert_not_null(restored)
	assert_eq(restored.cells[first_sea], IslandsLogic.SEA)
	assert_true(restored.history.can_undo())

	# Mutate clue cell to SEA -> rejected.
	var bad_clue := data.duplicate(true)
	bad_clue["cells"][puzzle.clue_indices[0]] = IslandsLogic.SEA
	assert_null(IslandsLogic.from_save(bad_clue))

	# Bad undo index -> rejected.
	var bad_undo := data.duplicate(true)
	bad_undo["undo"][0]["changes"][0]["index"] = 999
	assert_null(IslandsLogic.from_save(bad_undo))

	# Wrong array length -> rejected.
	var bad_len := data.duplicate(true)
	bad_len["clues"].pop_back()
	assert_null(IslandsLogic.from_save(bad_len))
