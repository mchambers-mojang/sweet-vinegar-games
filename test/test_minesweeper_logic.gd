extends GutTest


func test_generator_produces_valid_pure_deduction_boards_for_all_sizes() -> void:
	for sz: int in MinesweeperPuzzle.SIZES:
		for seed_val in [7, 42, 1337]:
			var puzzle := MinesweeperGenerator.generate(sz, seed_val)
			assert_not_null(puzzle, "Generated puzzle must not be null for %d seed %d" % [sz, seed_val])
			assert_true(puzzle.is_valid(), "Generated puzzle must be valid for %d seed %d" % [sz, seed_val])
			assert_eq(puzzle.size, sz)
			assert_eq(puzzle.mine_count, MinesweeperPuzzle.MINE_COUNTS[sz])
			assert_eq(puzzle.mines[puzzle.start_index], 0, "Start cell must be safe")
			assert_eq(puzzle.counts[puzzle.start_index], 0, "Start cell must have 0 adjacent mines")
			assert_true(
				MinesweeperSolver.is_purely_solvable(puzzle),
				"Board %dx%d seed %d must be 100%% pure-deduction solvable" % [sz, sz, seed_val]
			)


func test_generator_is_deterministic_and_honors_cancel_check() -> void:
	var a := MinesweeperGenerator.generate(6, 999)
	var b := MinesweeperGenerator.generate(6, 999)
	assert_eq(a.start_index, b.start_index)
	assert_eq(a.mines, b.mines)
	var cancelled := MinesweeperGenerator.generate(12, 999, func() -> bool: return true)
	assert_null(cancelled, "Cancelled generation must return null immediately")


func test_solver_rules_single_cell_and_wrong_flag_priority() -> void:
	# 6x6 board with a single mine at (0, 0).
	var mines := PackedByteArray()
	mines.resize(36)
	mines[0] = 1
	var puzzle := MinesweeperPuzzle.new(6, mines, 35)
	var logic := MinesweeperLogic.new(puzzle)

	# Opening hint points to start_index before first move.
	var open_hint := MinesweeperSolver.find_hint(puzzle, logic.cells)
	assert_true(open_hint["found"])
	assert_eq(open_hint["rule"], "opening")
	assert_eq(open_hint["index"], 35)

	# Reveal start -> flood fills entire safe area except (0, 0) which is the only hidden square!
	logic.reveal(35)
	assert_true(logic.is_completed, "Revealing 0 on single-mine board clears all 35 safe squares")

	# Now test single-cell mine & wrong-flag priority on a controlled 6x6 board with 2 mines at (0,0) and (0,1).
	mines.fill(0)
	mines[0] = 1
	mines[6] = 1
	var p2 := MinesweeperPuzzle.new(6, mines, 35)
	var l2 := MinesweeperLogic.new(p2)
	l2.cells[1] = MinesweeperLogic.REVEALED # clue 2 at (1,0), neighbors: (0,0),(0,1),(1,1),(2,0),(2,1)
	l2.cells[7] = MinesweeperLogic.REVEALED # (1,1)
	l2.cells[2] = MinesweeperLogic.REVEALED # (2,0)
	l2.cells[8] = MinesweeperLogic.REVEALED # (2,1)
	l2._refresh()
	# Now (1,0) is clue 2 with ONLY 2 hidden neighbors: (0,0) and (0,1) -> single_mine rule!
	var mine_hint := MinesweeperSolver.find_hint(p2, l2.cells)
	assert_eq(mine_hint["rule"], "single_mine")
	assert_eq(mine_hint["action"], "flag")
	assert_true(mine_hint["index"] in [0, 6])

	# Place a wrong flag on safe cell (3,0) -> wrong_flag must take top priority!
	l2.toggle_flag(3)
	var wrong_hint := MinesweeperSolver.find_hint(p2, l2.cells)
	assert_eq(wrong_hint["rule"], "wrong_flag")
	assert_eq(wrong_hint["action"], "unflag")
	assert_eq(wrong_hint["index"], 3)


func test_solver_subset_overlap_121_pattern() -> void:
	# Classic 1-2-1 pattern along row 1 of a 6x6 board:
	# Row 0 (hidden): [M, S, M] at indices 0, 1, 2 (index 3 revealed safe)
	# Row 1 (revealed): [1, 2, 1] at indices 6, 7, 8 (and row 2 below them revealed safe)
	# Clue 6 sees {0,1} rem=1; Clue 7 sees {0,1,2} rem=2; Clue 8 sees {1,2} rem=1.
	# No single-cell rule fires; subset difference forces index 2 (and index 0) = MINE!
	var mines := PackedByteArray()
	mines.resize(36)
	mines[0] = 1
	mines[2] = 1
	# Extra distant mine so global count doesn't trigger early
	mines[35] = 1
	var puzzle := MinesweeperPuzzle.new(6, mines, 18)
	var logic := MinesweeperLogic.new(puzzle)
	for i in [3, 6, 7, 8, 12, 13, 14, 15]:
		logic.cells[i] = MinesweeperLogic.REVEALED
	logic._refresh()
	var hint := MinesweeperSolver.find_hint(puzzle, logic.cells)
	assert_true(hint["found"])
	assert_eq(hint["rule"], "subset_mine")
	assert_eq(hint["action"], "flag")
	assert_true(hint["index"] in [0, 2])


func test_solver_global_mine_count_rule() -> void:
	# 6x6 board with 2 mines at (0,0) and (5,5); if (0,0) and (5,5) are both flagged,
	# remaining mines == 0 so any isolated hidden cell is globally safe!
	var mines := PackedByteArray()
	mines.resize(36)
	mines[0] = 1
	mines[35] = 1
	var puzzle := MinesweeperPuzzle.new(6, mines, 14)
	var logic := MinesweeperLogic.new(puzzle)
	logic.cells[0] = MinesweeperLogic.FLAGGED
	logic.cells[35] = MinesweeperLogic.FLAGGED
	logic.cells[14] = MinesweeperLogic.REVEALED
	logic._refresh()
	var hint := MinesweeperSolver.find_hint(puzzle, logic.cells)
	assert_true(hint["found"])
	assert_eq(hint["rule"], "global_safe")
	assert_eq(hint["action"], "reveal")


func test_chording_undo_redo_and_mine_hit() -> void:
	# Place mines at (0,0)=0, (2,0)=2 (so chording (1,0)=1 stays bounded), and (5,5)=35.
	var mines := PackedByteArray()
	mines.resize(36)
	mines[0] = 1
	mines[3] = 1
	mines[9] = 1
	mines[12] = 1
	mines[13] = 1
	mines[14] = 1
	mines[35] = 1
	var puzzle := MinesweeperPuzzle.new(6, mines, 28)
	var logic := MinesweeperLogic.new(puzzle)
	# Reveal (1, 0) which has count 1 (adjacent to mine at 0; neighbors 2 and 7 are non-zero safe).
	logic.reveal(1)
	assert_eq(logic.cells[1], MinesweeperLogic.REVEALED)
	# Chording before flagging reports chord_incomplete.
	var inc := logic.reveal(1)
	assert_false(inc["changed"])
	assert_eq(inc["action"], "chord_incomplete")
	assert_eq(inc["needed"], 1)

	# Flag mine at (0,0), then chord (1,0) -> reveals neighbors (6, 7, 2) without winning!
	logic.toggle_flag(0)
	var chord := logic.reveal(1)
	assert_true(chord["changed"])
	assert_eq(chord["action"], "chord")
	assert_eq(logic.cells[6], MinesweeperLogic.REVEALED)
	assert_false(logic.is_completed)

	# Undo chord re-hides those cells; redo re-reveals them.
	var u := logic.undo()
	assert_true(u["changed"])
	assert_eq(logic.cells[6], MinesweeperLogic.HIDDEN)
	var r := logic.redo()
	assert_true(r["changed"])
	assert_eq(logic.cells[6], MinesweeperLogic.REVEALED)

	# Hitting a mine ends the game as failed.
	var boom := logic.reveal(35)
	assert_true(boom["changed"])
	assert_eq(boom["action"], "mine")
	assert_true(logic.is_failed)
	assert_eq(logic.exploded_index, 35)
	assert_false(logic.is_completed)


func test_hints_can_solve_entire_generated_board() -> void:
	var puzzle := MinesweeperGenerator.generate(6, 42)
	var logic := MinesweeperLogic.new(puzzle)
	var steps := 0
	while not logic.is_completed and steps < 80:
		var res := logic.use_hint()
		assert_true(res["changed"], "Hint must progress on pure-deduction board")
		assert_false(logic.is_failed, "Hint must never hit a mine")
		steps += 1
	assert_true(logic.is_completed, "Repeated logical hints must clear the board completely")


func test_auto_flag_numbers_flags_saturated_neighbors_atomically_and_undoes_cleanly() -> void:
	# 6x6 board with 2 mines at (0,0)=0 and (0,1)=6, plus extra distant mine at (5,5)=35.
	var mines := PackedByteArray()
	mines.resize(36)
	mines[0] = 1
	mines[6] = 1
	mines[35] = 1
	var puzzle := MinesweeperPuzzle.new(6, mines, 18)

	# Clue at (1,0)=1 has count 2; reveal safe neighbors (2,0)=2, (1,1)=7, (2,1)=8 so only 0 and 6 remain hidden.
	var logic_off := MinesweeperLogic.new(puzzle)
	assert_false(logic_off.auto_flag_numbers)
	assert_false(logic_off.no_flag_mode)
	for idx in [1, 2, 7, 8]:
		logic_off.cells[idx] = MinesweeperLogic.REVEALED
	logic_off._refresh()
	var off_res := logic_off.reveal(1)
	assert_false(off_res["changed"], "Auto-flag must stay off by default")
	assert_eq(off_res["action"], "chord_incomplete")
	assert_eq(logic_off.cells[0], MinesweeperLogic.HIDDEN)
	assert_eq(logic_off.cells[6], MinesweeperLogic.HIDDEN)

	# Enable auto_flag_numbers: tapping clue 2 at index 1 flags BOTH 0 and 6 in one undoable move!
	var logic := MinesweeperLogic.new(puzzle)
	logic.auto_flag_numbers = true
	for idx in [1, 2, 7, 8]:
		logic.cells[idx] = MinesweeperLogic.REVEALED
	logic._refresh()
	var res := logic.reveal(1)
	assert_true(res["changed"])
	assert_eq(res["action"], "auto_flag")
	assert_eq(logic.cells[0], MinesweeperLogic.FLAGGED)
	assert_eq(logic.cells[6], MinesweeperLogic.FLAGGED)
	assert_eq(logic.history.undo_size(), 1, "Auto-flagging multiple neighbors must be one undo move")

	# Single Undo clears BOTH flags cleanly; single Redo restores both!
	var u := logic.undo()
	assert_true(u["changed"])
	assert_eq(logic.cells[0], MinesweeperLogic.HIDDEN)
	assert_eq(logic.cells[6], MinesweeperLogic.HIDDEN)
	var r := logic.redo()
	assert_true(r["changed"])
	assert_eq(logic.cells[0], MinesweeperLogic.FLAGGED)
	assert_eq(logic.cells[6], MinesweeperLogic.FLAGGED)

	# Unsaturated number (hidden count > remaining) must NOT auto-flag.
	var l2 := MinesweeperLogic.new(puzzle)
	l2.auto_flag_numbers = true
	l2.cells[1] = MinesweeperLogic.REVEALED  # 5 hidden neighbors vs 2 mines -> unsaturated
	l2._refresh()
	var unsat := l2.reveal(1)
	assert_false(unsat["changed"])
	assert_eq(unsat["action"], "chord_incomplete")


func test_no_flag_mode_disables_flagging_suppresses_auto_flag_and_hints_reveal_safely() -> void:
	var puzzle := MinesweeperGenerator.generate(6, 42)
	var logic := MinesweeperLogic.new(puzzle)
	logic.no_flag_mode = true
	logic.auto_flag_numbers = true

	var target := 0 if puzzle.start_index != 0 else 1
	var flag_res := logic.toggle_flag(target)
	assert_false(flag_res["changed"], "toggle_flag must be disabled in no_flag_mode")
	assert_eq(logic.cells[target], MinesweeperLogic.HIDDEN)

	# Hints in no_flag_mode must reveal safe cells without ever placing a flag.
	var steps := 0
	while not logic.is_completed and steps < 80:
		var h := logic.use_hint()
		assert_true(h["changed"], "No-Flag hint must still deduce a safe square")
		assert_eq(logic.flag_count, 0, "No-Flag hint must never place a flag")
		assert_false(logic.is_failed, "No-Flag hint must never hit a mine")
		steps += 1
	assert_true(logic.is_completed)
