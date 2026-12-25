extends GutTest


func test_generated_puzzles_are_uniquely_solvable_across_sizes_and_seeds() -> void:
	for n: int in TentsPuzzle.SIZES:
		for s: int in [1, 7, 42, 99]:
			var puzzle := TentsGenerator.generate(n, s)
			assert_not_null(puzzle, "Generator must return puzzle for %dx%d seed %d" % [n, n, s])
			if puzzle == null:
				continue
			assert_eq(puzzle.size, n)
			assert_true(puzzle.is_valid())
			var check := TentsSolver.count_solutions(puzzle, 2, Callable(), 0)
			assert_false(check.capped, "Certification must be uncapped (%dx%d seed %d)" % [n, n, s])
			assert_eq(check.solutions.size(), 1, "Puzzle must have exactly one solution (%dx%d seed %d)" % [n, n, s])
			var logic := TentsLogic.new(puzzle)
			var sol := check.solutions[0]
			var edits: Array[Dictionary] = []
			for i in sol.size():
				if sol[i] == 1:
					edits.append({"index": i, "to": TentsLogic.TENT})
			logic.apply_stroke(edits)
			assert_true(logic.is_completed)
			assert_false(logic.has_any_conflict)


func test_generation_is_deterministic_and_honors_cancellation() -> void:
	var a := TentsGenerator.generate(5, 54321)
	var b := TentsGenerator.generate(5, 54321)
	assert_eq(a.trees, b.trees)
	assert_eq(a.row_clues, b.row_clues)
	assert_eq(a.col_clues, b.col_clues)
	var cancelled := TentsGenerator.generate(9, 88, func() -> bool: return true)
	assert_null(cancelled, "Cancelled generation must return null")


func test_fallbacks_are_uniquely_solvable_for_all_sizes() -> void:
	for n: int in TentsPuzzle.SIZES:
		var fb := TentsGenerator.fallback_puzzle(n, 5)
		assert_not_null(fb)
		assert_eq(fb.size, n)
		var check := TentsSolver.count_solutions(fb, 2, Callable(), 0)
		assert_eq(check.solutions.size(), 1)
		assert_false(check.capped)


func test_bipartite_matching_rejects_hall_violating_board() -> void:
	# 5x5 with 3 trees:
	# Tree A at (0,1), Tree B at (2,1), Tree C at (4,4)
	# Row clues: [1, 0, 1, 0, 1], Col clues: [1, 0, 1, 0, 1]
	# Place tents at (0,0) [touches Tree A], (0,2) [touches Tree A], (2,4) [orphan]...
	# Better Hall violation where EVERY tent touches a tree AND EVERY tree touches a tent:
	# Trees at (1,0), (1,2), (3,1)
	# Wait: 3 tents:
	#   T1 at (0,0) -> touches tree (1,0)
	#   T2 at (2,0) -> touches tree (1,0)
	#   T3 at (2,2) -> touches tree (1,2) AND wait, what about tree (3,1)?
	# Exact 3-tree / 3-tent Hall violation where every tent has >=1 tree and every tree has >=1 tent:
	# Trees:  (0,1), (1,2), (4,1)
	# Tents:  (0,0) [adj (0,1)], (0,2) [adj (0,1) & (1,2)], (4,0) [adj (4,1)]? No, that matches!
	# For non-matching where every tree has a tent AND every tent has a tree:
	#   Trees:  (1,0), (1,2), (1,4)  -- wait, put 2 tents touching ONLY (1,0) and 1 tent touching BOTH (1,2) and (1,4)!
	#   Trees:  (1,0), (1,2), (1,4) -> 3 trees!
	#   Tents:  (0,0) [adj (1,0)], (2,0) [adj (1,0)], (1,3) [adj (1,2) AND (1,4)]!
	#   Check non-touching: (0,0), (2,0), (1,3) -> pairwise Chebyshev distances >= 2!
	#   Check every tent touches a tree: YES!
	#   Check every tree touches a tent: (1,0) touches (0,0)&(2,0); (1,2) touches (1,3); (1,4) touches (1,3)! YES!
	#   Row clues: [1, 1, 1, 0, 0], Col clues: [2, 0, 0, 1, 0] -> ALL line clues MET!
	#   Yet {T1=(0,0), T2=(2,0)} ONLY touch 1 tree {(1,0)} -> NO 1-to-1 matching exists!
	var trees := PackedByteArray()
	trees.resize(25)
	trees[1 * 5 + 0] = 1
	trees[1 * 5 + 2] = 1
	trees[1 * 5 + 4] = 1
	var puzzle := TentsPuzzle.new(5, trees, PackedInt32Array([1, 1, 1, 0, 0]), PackedInt32Array([2, 0, 0, 1, 0]))
	var logic := TentsLogic.new(puzzle)
	logic.apply_stroke([
		{"index": 0 * 5 + 0, "to": TentsLogic.TENT},
		{"index": 2 * 5 + 0, "to": TentsLogic.TENT},
		{"index": 1 * 5 + 3, "to": TentsLogic.TENT},
	])
	assert_false(logic.has_touching_conflict)
	assert_false(logic.has_over_count_conflict)
	assert_true(logic.has_pairing_conflict, "Must catch overcrowded 2-tents-on-1-tree component")
	assert_false(logic.is_completed, "Hall violation must NEVER count as completed")


func test_conflicts_detect_touching_diagonal_orphan_and_overcount() -> void:
	var trees := PackedByteArray()
	trees.resize(25)
	trees[0] = 1  # (0,0)
	trees[24] = 1 # (4,4)
	var puzzle := TentsPuzzle.new(5, trees, PackedInt32Array([1, 0, 0, 0, 1]), PackedInt32Array([0, 1, 0, 1, 0]))
	var logic := TentsLogic.new(puzzle)

	# Place two diagonally touching tents at (0,1)=1 and (1,2)=7 -> touching + orphan + over-count row 1!
	logic.toggle_tent(1)
	logic.toggle_tent(7)
	assert_true(logic.has_touching_conflict)
	assert_eq(logic.touching_conflicts[1], 1)
	assert_eq(logic.touching_conflicts[7], 1)
	assert_true(logic.has_pairing_conflict)
	assert_eq(logic.orphan_conflicts[7], 1, "Cell (1,2) has no adjacent tree")
	assert_true(logic.has_over_count_conflict)
	assert_eq(logic.row_over[1], 1)
	assert_eq(logic.row_met[0], 1)


func test_tap_cycle_and_grass_swipe_preserves_tents_with_single_undo() -> void:
	var puzzle := TentsGenerator.generate(5, 42)
	var logic := TentsLogic.new(puzzle)

	var open_cells := PackedInt32Array()
	for i in 25:
		if logic.can_edit(i):
			open_cells.append(i)
	assert_gte(open_cells.size(), 4)

	# Tap cycle: EMPTY -> GRASS -> TENT -> EMPTY
	var c0 := open_cells[0]
	logic.cycle_cell(c0)
	assert_eq(logic.cells[c0], TentsLogic.GRASS)
	logic.cycle_cell(c0)
	assert_eq(logic.cells[c0], TentsLogic.TENT)
	logic.cycle_cell(c0)
	assert_eq(logic.cells[c0], TentsLogic.EMPTY)

	# Place a tent on open_cells[1], then swipe Grass across open_cells[0..3].
	logic.toggle_tent(open_cells[1])
	var swipe_ids := PackedInt32Array([open_cells[0], open_cells[1], open_cells[2], open_cells[3]])
	var painted := logic.apply_grass_swipe(swipe_ids, TentsLogic.GRASS)
	assert_eq(painted.size(), 3, "Swipe must skip the existing tent")
	assert_eq(logic.cells[open_cells[0]], TentsLogic.GRASS)
	assert_eq(logic.cells[open_cells[1]], TentsLogic.TENT, "Placed tent must stay untouched")
	assert_eq(logic.cells[open_cells[2]], TentsLogic.GRASS)
	assert_eq(logic.cells[open_cells[3]], TentsLogic.GRASS)

	# Single Undo clears all 3 swiped Grass cells while keeping the tent.
	logic.undo()
	assert_eq(logic.cells[open_cells[0]], TentsLogic.EMPTY)
	assert_eq(logic.cells[open_cells[1]], TentsLogic.TENT)
	assert_eq(logic.cells[open_cells[2]], TentsLogic.EMPTY)

	# Redo restores Grass, then swipe starting on Grass erases Grass cleanly.
	logic.redo()
	logic.apply_grass_swipe(swipe_ids, TentsLogic.EMPTY)
	assert_eq(logic.cells[open_cells[0]], TentsLogic.EMPTY)
	assert_eq(logic.cells[open_cells[1]], TentsLogic.TENT)


func test_explainable_hints_remove_misplaced_tents_and_solve_board() -> void:
	var puzzle := TentsGenerator.generate(5, 7)
	var sol := puzzle.solve()
	var logic := TentsLogic.new(puzzle)

	var wrong_cell := -1
	for i in sol.size():
		if sol[i] == 0 and logic.can_edit(i):
			wrong_cell = i
			break
	assert_gte(wrong_cell, 0)
	logic.toggle_tent(wrong_cell)
	var h1 := logic.use_hint()
	assert_eq(int(h1["index"]), wrong_cell)
	assert_eq(int(h1["to"]), TentsLogic.EMPTY)
	assert_string_contains(str(h1["message"]), "Hint:")
	assert_eq(logic.hints_used, 1)

	var guard := 0
	while not logic.is_completed and guard < 25:
		guard += 1
		var h := logic.use_hint()
		assert_false(h.is_empty())
		assert_false(str(h["message"]).is_empty())
	assert_true(logic.is_completed)


func test_save_validation_rejects_corrupted_state() -> void:
	var puzzle := TentsGenerator.generate(5, 42)
	var logic := TentsLogic.new(puzzle)
	var open := -1
	for i in 25:
		if logic.can_edit(i):
			open = i
			break
	logic.toggle_tent(open)
	var data := logic.serialize()
	data["random_seed"] = 42
	data["elapsed_time"] = 6.0

	var restored := TentsLogic.from_save(data)
	assert_not_null(restored)
	assert_eq(restored.cells[open], TentsLogic.TENT)

	var bad_tree := data.duplicate(true)
	bad_tree["cells"][puzzle.tree_indices[0]] = TentsLogic.TENT
	assert_null(TentsLogic.from_save(bad_tree))

	var bad_clues := data.duplicate(true)
	bad_clues["row_clues"][0] = 99
	assert_null(TentsLogic.from_save(bad_clues))


func test_auto_grass_defaults_off_and_marks_zero_lines_neighbors_and_satisfied_lines_atomically() -> void:
	# 5x5 board:
	#   Trees at (0,0)=0 and (4,4)=24
	#   Row clues: [1, 0, 0, 0, 1] -> rows 1, 2, 3 are 0-clue rows
	#   Col clues: [0, 1, 0, 1, 0] -> cols 0, 2, 4 are 0-clue cols
	var trees := PackedByteArray()
	trees.resize(25)
	trees[0] = 1
	trees[24] = 1
	var puzzle := TentsPuzzle.new(5, trees, PackedInt32Array([1, 0, 0, 0, 1]), PackedInt32Array([0, 1, 0, 1, 0]))

	# Default auto_grass is false: placing a tent does not mark any grass.
	var logic_off := TentsLogic.new(puzzle)
	assert_false(logic_off.auto_grass)
	logic_off.toggle_tent(1)  # (0, 1)
	assert_eq(logic_off.cells[1], TentsLogic.TENT)
	assert_eq(logic_off.cells[2], TentsLogic.EMPTY)
	assert_eq(logic_off.cells[3], TentsLogic.EMPTY)
	assert_eq(logic_off.cells[5], TentsLogic.EMPTY)

	# With auto_grass enabled:
	var logic := TentsLogic.new(puzzle)
	logic.auto_grass = true
	var initial_grass := logic.apply_auto_grass(false)
	assert_gt(initial_grass.size(), 0)
	assert_false(logic.history.can_undo(), "Initial 0-clue auto-grass must not pollute undo stack")
	# Row 1..3 and Col 0, 2, 4 non-tree cells are marked Grass; (0,1), (0,3), (4,1), (4,3) remain EMPTY.
	assert_eq(logic.cells[1 * 5 + 1], TentsLogic.GRASS, "0-clue row must be auto-marked Grass")
	assert_eq(logic.cells[0 * 5 + 2], TentsLogic.GRASS, "0-clue col must be auto-marked Grass")
	assert_eq(logic.cells[0], TentsLogic.EMPTY, "Tree cells must remain EMPTY")
	assert_eq(logic.cells[1], TentsLogic.EMPTY)
	assert_eq(logic.cells[3], TentsLogic.EMPTY)
	assert_eq(logic.cells[4 * 5 + 1], TentsLogic.EMPTY)
	assert_eq(logic.cells[4 * 5 + 3], TentsLogic.EMPTY)

	# Build a second puzzle where placing a tent triggers BOTH king-neighbor AND satisfied-line grass
	# while preserving pre-existing manual grass on undo!
	var trees2 := PackedByteArray()
	trees2.resize(25)
	trees2[0] = 1   # (0,0)
	trees2[14] = 1  # (2,4)
	trees2[24] = 1  # (4,4)
	# Row clues: [1, 1, 0, 0, 1], Col clues: [1, 1, 0, 1, 0]
	var p2 := TentsPuzzle.new(5, trees2, PackedInt32Array([1, 1, 0, 0, 1]), PackedInt32Array([1, 1, 0, 1, 0]))
	var l2 := TentsLogic.new(p2)
	l2.auto_grass = true
	# Pre-mark one manual grass at (0,3)=3 before placing tent at (0,1)=1.
	l2.toggle_grass(3)
	assert_eq(l2.cells[3], TentsLogic.GRASS)
	assert_eq(l2.history.undo_size(), 1)

	# Placing tent at (0,1)=1 satisfies row 0 (clue 1) and col 1 (clue 1) and touches (1,0)=5, (1,1)=6, (1,2)=7.
	var applied := l2.toggle_tent(1)
	assert_eq(l2.history.undo_size(), 2, "Tent + all auto-marked grass must be one atomic undo entry")
	assert_gt(applied.size(), 1)
	assert_eq(l2.cells[1], TentsLogic.TENT)
	assert_eq(l2.cells[4], TentsLogic.GRASS, "Remaining empty cell in satisfied row 0 must be Grass")
	assert_eq(l2.cells[5], TentsLogic.GRASS, "Diagonally adjacent cell (1,0) must be Grass")
	assert_eq(l2.cells[6], TentsLogic.GRASS, "Orthogonally adjacent cell (1,1) must be Grass")
	assert_eq(l2.cells[4 * 5 + 1], TentsLogic.GRASS, "Remaining empty cell in satisfied col 1 must be Grass")

	# Single Undo reverts BOTH the tent AND every auto-marked grass cell, keeping manual grass at (0,3)!
	l2.undo()
	assert_eq(l2.cells[1], TentsLogic.EMPTY)
	assert_eq(l2.cells[4], TentsLogic.EMPTY)
	assert_eq(l2.cells[5], TentsLogic.EMPTY)
	assert_eq(l2.cells[6], TentsLogic.EMPTY)
	assert_eq(l2.cells[4 * 5 + 1], TentsLogic.EMPTY)
	assert_eq(l2.cells[3], TentsLogic.GRASS, "Pre-existing manual grass must survive Undo")

	# Single Redo restores both the tent and all auto-marked grass cells!
	l2.redo()
	assert_eq(l2.cells[1], TentsLogic.TENT)
	assert_eq(l2.cells[4], TentsLogic.GRASS)
	assert_eq(l2.cells[5], TentsLogic.GRASS)
	assert_eq(l2.cells[6], TentsLogic.GRASS)
	assert_eq(l2.cells[4 * 5 + 1], TentsLogic.GRASS)
