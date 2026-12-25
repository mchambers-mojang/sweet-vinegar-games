extends GutTest


func _bent_tank() -> AquariumLogic:
	var logic := AquariumLogic.new()
	logic.setup({
		"size": 3,
		"tanks": [0, 1, 0, 0, 1, 0, 0, 0, 0],
		"row_targets": [2, 3, 3],
		"column_targets": [3, 2, 3],
		"levels": [3, 2],
	})
	return logic


func test_fill_and_drain_reach_disjoint_cells_on_the_same_level() -> void:
	var logic := _bent_tank()
	logic.tap(3)
	assert_eq(logic.row_counts, [0, 2, 3])
	assert_eq(logic.column_counts, [2, 1, 2])
	assert_true(logic.is_wet(5))
	assert_false(logic.is_wet(4))
	logic.tap(2)
	assert_eq(logic.row_counts, [2, 2, 3])
	logic.tap(5)
	assert_eq(logic.row_counts, [0, 0, 3])
	logic.tap(6)
	assert_eq(logic.row_counts, [0, 0, 0])


func test_undo_redo_and_new_branch_change_whole_tanks() -> void:
	var logic := _bent_tank()
	logic.tap(0)
	logic.tap(3)
	logic.undo()
	assert_eq(logic.row_counts, [2, 2, 3])
	logic.redo()
	assert_eq(logic.row_counts, [0, 0, 3])
	logic.undo()
	logic.tap(1)
	assert_false(logic.history.can_redo())
	assert_false(logic.is_completed)
	logic.tap(1)
	assert_true(logic.is_completed)
	assert_eq(logic.tap(0), -1)
	assert_eq(logic.undo(), -1)


func test_solver_counts_only_distinct_water_lines_and_checks_both_axes() -> void:
	var logic := _bent_tank()
	assert_eq(AquariumSolver.solve(logic), [[0, 1]])
	logic.column_targets.assign([2, 3, 3])
	assert_true(AquariumSolver.solve(logic).is_empty())
	logic.setup({
		"size": 2, "tanks": [0, 1, 2, 3], "levels": [1, 1, 2, 2],
		"row_targets": [1, 1], "column_targets": [1, 1],
	})
	assert_eq(AquariumSolver.solve(logic).size(), 2)


func test_generated_boards_are_connected_unique_and_playable() -> void:
	for n: int in AquariumLogic.TANK_COUNTS:
		for puzzle_seed in [0, 1, 9, 42, 1701, 123456789]:
			var puzzle := AquariumGenerator.generate(n, puzzle_seed)
			assert_eq(puzzle, AquariumGenerator.generate(n, puzzle_seed))
			var logic := AquariumLogic.new()
			logic.setup(puzzle)
			assert_eq(logic.recount(), 0)
			if n >= 9:
				for target in logic.row_targets + logic.column_targets:
					assert_between(target, 1, n - 1, "Large puzzles must not give away a whole line")
			var solutions := AquariumSolver.solve(logic)
			assert_eq(solutions.size(), 1)
			for tank in logic.levels.size():
				var first := logic.tanks.find(tank)
				var seen := [first]
				var i := 0
				while i < seen.size():
					for neighbor in AquariumLogic.neighbors(seen[i], n):
						if logic.tanks[neighbor] == tank and neighbor not in seen:
							seen.append(neighbor)
					i += 1
				assert_eq(seen.size(), logic.tanks.count(tank))
				var rows := {}
				var cols := {}
				for index: int in seen:
					rows[index / n] = true
					cols[index % n] = true
				assert_lt(seen.size(), rows.size() * cols.size(), "Every tank must have a bend")
				var level: int = solutions[0][tank]
				if level < logic.levels[tank]:
					logic.tap(logic.tanks.find(tank, level * n))
			assert_true(logic.is_completed)


func test_hint_fixes_overfilled_tanks_first_explains_deductions_and_roundtrips() -> void:
	var logic := _bent_tank()
	# Overfill Tank 1 to row 0 (solution is [0, 1]).
	logic.tap(1)
	assert_eq(logic.levels[1], 0)
	var hinted := logic.use_hint()
	assert_eq(hinted, 1, "Over-filled tank must be fixed before filling other tanks")
	assert_eq(logic.levels[1], 1)
	assert_eq(logic.hints_used, 1)
	assert_false(logic.last_hint_reason.is_empty())
	assert_eq(logic.undo(), 1)
	assert_eq(logic.levels[1], 0)
	assert_eq(logic.redo(), 1)
	assert_eq(logic.levels[1], 1)

	# Next hint fills Tank 0 to row 0 and completes the board.
	hinted = logic.use_hint()
	assert_eq(hinted, 0)
	assert_true(logic.is_completed)
	assert_eq(logic.hints_used, 2)
	assert_string_contains(logic.last_hint_reason, "Row 1")
	assert_eq(logic.use_hint(), -1, "Completed board must not apply further hints")

	# Serialize/setup preserves hints_used and defaults missing legacy field to 0.
	var saved := logic.serialize()
	assert_eq(saved["hints_used"], 2)
	var restored := AquariumLogic.new()
	restored.setup(saved)
	assert_eq(restored.hints_used, 2)
	saved.erase("hints_used")
	restored.setup(saved)
	assert_eq(restored.hints_used, 0)


func test_repeated_hints_solve_generated_aquarium_board() -> void:
	var logic := AquariumLogic.new()
	logic.setup(AquariumGenerator.generate(5, 42))
	var steps := 0
	while not logic.is_completed and steps < 20:
		var tank := logic.use_hint()
		assert_gte(tank, 0)
		assert_false(logic.last_hint_reason.is_empty())
		steps += 1
	assert_true(logic.is_completed)
	assert_eq(logic.hints_used, steps)
