extends GutTest


func test_clues_of_handles_empty_runs_and_x_marks() -> void:
	assert_eq(NonogramsLogic.clues_of(PackedByteArray([0, 0, 0, 0, 0])), [0])
	assert_eq(NonogramsLogic.clues_of(PackedByteArray([2, 0, 2, 2, 0])), [0])
	assert_eq(NonogramsLogic.clues_of(PackedByteArray([1, 1, 1, 1, 1])), [5])
	assert_eq(NonogramsLogic.clues_of(PackedByteArray([1, 0, 1, 1, 2])), [1, 2])
	assert_eq(NonogramsLogic.clues_of(PackedByteArray([0, 1, 2, 1, 0, 1, 1])), [1, 1, 2])


func test_can_line_match_clues_detects_overfill_long_runs_and_impossible_marks() -> void:
	# Blank line can always match any feasible clue
	var empty := PackedByteArray([0, 0, 0, 0, 0])
	assert_true(NonogramsLogic.can_line_match_clues(empty, [2, 1]))
	assert_true(NonogramsLogic.can_line_match_clues(empty, [0]))

	# Overfill (3 filled for clue [2])
	assert_false(NonogramsLogic.can_line_match_clues(PackedByteArray([1, 1, 0, 1, 0]), [2]))

	# Run too long (3 contiguous filled for clue [2])
	assert_false(NonogramsLogic.can_line_match_clues(PackedByteArray([0, 1, 1, 1, 0]), [2]))

	# Separate filled cells that cannot be bridged into a single [2]
	assert_false(NonogramsLogic.can_line_match_clues(PackedByteArray([1, 0, 0, 1, 0]), [2]))

	# Valid partial that can still bridge into [3]
	assert_true(NonogramsLogic.can_line_match_clues(PackedByteArray([0, 1, 0, 1, 0]), [3]))

	# Too many X marks leaving insufficient space for [3]
	assert_false(NonogramsLogic.can_line_match_clues(PackedByteArray([2, 0, 2, 0, 2]), [3]))

	# Filled cell on a [0] clue
	assert_false(NonogramsLogic.can_line_match_clues(PackedByteArray([0, 0, 1, 0, 0]), [0]))


func test_fallback_puzzles_have_strictly_unique_solutions() -> void:
	for n: int in NonogramsLogic.SIZES:
		var puzzle := NonogramsGenerator.fallback_puzzle(n)
		assert_eq(int(puzzle["size"]), n)
		var res := NonogramsLogic.solve_solutions(n, puzzle["row_clues"], puzzle["col_clues"], 2)
		assert_false(res["capped"], "Fallback %dx%d must not hit solver node cap" % [n, n])
		assert_eq(res["solutions"].size(), 1, "Fallback %dx%d must have exactly one solution" % [n, n])
		assert_eq(res["solutions"][0], puzzle["solution"])


func test_every_picture_is_distinct_and_solvable_by_line_deductions_without_changing_pixels() -> void:
	for n: int in NonogramsLogic.SIZES:
		var seen := []
		for id in NonogramsPicture.count(n):
			var puzzle := NonogramsGenerator.generate(n, id)
			var picture: NonogramsPicture = puzzle.picture
			var label := "%dx%d %s" % [n, n, picture.subject]
			var rows: Array = NonogramsPicture.CATALOG[n][picture.subject]
			assert_eq(rows.size(), n, label)
			for row: String in rows:
				assert_eq(row.length(), n, label)
			for pixel in picture.pixels:
				if pixel != "." and not NonogramsPicture.COLORS.has(pixel):
					fail_test("%s has no color for %s" % [label, pixel])
			assert_eq(picture.id, id, label)
			assert_false(puzzle.solution in seen, label)
			seen.append(puzzle.solution)
			var res := NonogramsLogic.solve_solutions(n, puzzle.row_clues, puzzle.col_clues, 2)
			assert_false(res.capped, label)
			assert_eq(res.solutions, [picture.mask()], label)
			assert_eq(res.nodes, 1, "%s should not require search" % label)


func test_rotation_finishes_each_size_before_repeating_even_when_history_rolls_off() -> void:
	var counters := {}
	var history := [{"size": 7}]
	for cycle in 2:
		for n: int in NonogramsLogic.SIZES:
			var seen := []
			for i in NonogramsPicture.count(n):
				var seed_value := NonogramsGenerator.next_seed(n, counters, history)
				var puzzle := NonogramsGenerator.generate(n, seed_value)
				var id: int = puzzle.picture.id
				assert_false(id in seen, "%dx%d repeated %d within a round" % [n, n, id])
				seen.append(id)
				counters[NonogramsPicture.win_counter(n, id)] = cycle + 1
				history.append({"size": n, "picture_id": id})
				if history.size() > GameStatsManager.HISTORY_LIMIT:
					history.pop_front()
			var next := NonogramsGenerator.next_seed(n, counters, history)
			assert_ne(NonogramsGenerator.generate(n, next).picture.id, seen.back())


func test_rotation_prefers_an_unsolved_picture_over_one_missing_from_recent_history() -> void:
	var counters := {}
	for id in range(1, NonogramsPicture.count(7)):
		counters[NonogramsPicture.win_counter(7, id)] = 1
	counters[NonogramsPicture.win_counter(5, 0)] = 1
	var next := NonogramsGenerator.next_seed(7, counters, [])
	assert_ne(next, 0, "Menu prefetch reserves zero")
	assert_eq(NonogramsGenerator.generate(7, next).picture.id, 0)


func test_next_unsolved_skips_revealed_levels_in_order_even_across_the_end() -> void:
	var wins := {}
	for id in [0, 1, 4, 5, 47]:
		wins[NonogramsPicture.win_counter(7, id)] = 3
	wins[NonogramsPicture.win_counter(5, 2)] = 1
	assert_eq(NonogramsGenerator.next_unsolved(7, 3, wins), 6)
	assert_eq(NonogramsGenerator.next_unsolved(7, 46, wins), 2)


func test_saved_picture_must_match_the_recorded_clues() -> void:
	var model := NonogramsLogic.from_puzzle(NonogramsGenerator.generate(10, 0))
	var data := model.serialize()
	var restored := NonogramsLogic.from_save(data)
	assert_eq(restored.picture.subject, "a sailboat")
	assert_eq(restored.solution, model.solution)
	for bad in [1, -1, 0.5, "0", NonogramsPicture.count(10)]:
		data.picture_id = bad
		assert_null(NonogramsLogic.from_save(data))
	data.erase("picture_id")
	assert_null(NonogramsLogic.from_save(data).picture, "Legacy saves still load without artwork")


func test_generator_respects_cooperative_cancellation() -> void:
	var cancelled := NonogramsGenerator.generate(10, 42, func() -> bool: return true)
	assert_true(cancelled.is_empty(), "Cancelled generation must return empty dict")


func test_single_stroke_undo_and_redo() -> void:
	var puzzle := NonogramsGenerator.fallback_puzzle(5)
	var logic := NonogramsLogic.new(5, puzzle["row_clues"], puzzle["col_clues"], puzzle["solution"])

	# Drag across all 5 cells of row 1 in one stroke (plus wobble back onto cell 6)
	logic.begin_stroke()
	for idx in [5, 6, 7, 6, 8, 9]:
		logic.paint_cell_in_stroke(idx, NonogramsLogic.FILLED)
	var edits := logic.end_stroke()

	assert_eq(edits.size(), 5, "Stroke should record 5 unique cell edits")
	assert_eq(logic.history.undo_size(), 1, "Entire drag stroke must be one undo entry")
	assert_eq(logic.row_satisfied[1], 1, "Row 1 ([5]) should be satisfied")
	assert_eq(logic.filled_count, 5)

	# One undo reverts all 5 cells at once
	var undone := logic.undo()
	assert_eq(undone.size(), 5)
	assert_eq(logic.filled_count, 0)
	assert_eq(logic.row_satisfied[1], 0)
	assert_false(logic.history.can_undo())
	assert_true(logic.history.can_redo())

	# One redo restores all 5 cells at once
	var redone := logic.redo()
	assert_eq(redone.size(), 5)
	assert_eq(logic.filled_count, 5)
	assert_eq(logic.row_satisfied[1], 1)


func test_explainable_hints_remove_wrong_fills_before_revealing_missing_fills() -> void:
	var puzzle := NonogramsGenerator.fallback_puzzle(5)
	var logic := NonogramsLogic.new(5, puzzle["row_clues"], puzzle["col_clues"], puzzle["solution"])

	# Cell 0 (row 0, col 0) is EMPTY in the 5x5 Heart fallback; fill it wrongly.
	assert_eq(puzzle["solution"][0], 0)
	logic.apply_stroke([0], NonogramsLogic.FILLED)
	assert_eq(logic.cells[0], NonogramsLogic.FILLED)

	# First hint must remove the wrong fill at index 0 with a clear reason.
	var h1 := logic.use_hint()
	assert_eq(int(h1["index"]), 0)
	assert_eq(int(h1["value"]), NonogramsLogic.EMPTY)
	assert_eq(logic.cells[0], NonogramsLogic.EMPTY)
	assert_string_contains(str(h1["reason"]).to_lower(), "removed")
	assert_eq(logic.hints_used, 1)

	# Next hint must reveal a missing filled cell from a forced line clue.
	var h2 := logic.use_hint()
	var revealed_idx := int(h2["index"])
	assert_eq(int(h2["value"]), NonogramsLogic.FILLED)
	assert_eq(puzzle["solution"][revealed_idx], 1)
	assert_eq(logic.cells[revealed_idx], NonogramsLogic.FILLED)
	assert_string_contains(str(h2["reason"]).to_lower(), "forces")
	assert_eq(logic.hints_used, 2)

	# Hints are undoable
	logic.undo()
	assert_eq(logic.cells[revealed_idx], NonogramsLogic.EMPTY)


func test_win_detection_satisfies_clues_without_requiring_x_marks() -> void:
	var puzzle := NonogramsGenerator.fallback_puzzle(5)
	var logic := NonogramsLogic.new(5, puzzle["row_clues"], puzzle["col_clues"], puzzle["solution"])
	var sol: PackedByteArray = puzzle["solution"]
	var fills: Array = []
	for i in sol.size():
		if sol[i] == 1:
			fills.append(i)
	# Leave every non-solution cell EMPTY (no X marks)
	logic.apply_stroke(fills, NonogramsLogic.FILLED)
	assert_true(logic.is_completed, "Filling all solution squares should win without needing X marks")
	assert_eq(logic.satisfied_lines_count, 10)
	assert_false(logic.has_conflict)


func test_serialize_deserialize_and_save_validation() -> void:
	var puzzle := NonogramsGenerator.fallback_puzzle(7)
	var logic := NonogramsLogic.new(7, puzzle["row_clues"], puzzle["col_clues"], puzzle["solution"])
	logic.apply_stroke([2, 3, 4], NonogramsLogic.FILLED)
	logic.apply_stroke([0], NonogramsLogic.MARKED_X)
	logic.use_hint()

	var data := logic.serialize()
	data["random_seed"] = 42
	data["elapsed_time"] = 18.5

	var restored := NonogramsLogic.from_save(data)
	assert_not_null(restored)
	assert_eq(restored.cells, logic.cells)
	assert_eq(restored.hints_used, 1)
	assert_eq(restored.history.undo_size(), 3)

	# Malformed data is rejected
	var bad := data.duplicate(true)
	bad["cells"][0] = 99
	assert_null(NonogramsLogic.from_save(bad), "Out-of-range cell state must be rejected")

	bad = data.duplicate(true)
	bad["undo"][0]["edits"][0]["index"] = 999
	assert_null(NonogramsLogic.from_save(bad), "Out-of-range undo index must be rejected")

	bad = data.duplicate(true)
	bad["size"] = 6
	assert_null(NonogramsLogic.from_save(bad), "Unsupported size must be rejected")

	# Completed board is rejected as resumable save
	var sol: PackedByteArray = puzzle["solution"]
	var done_cells: Array = []
	for v in sol:
		done_cells.append(NonogramsLogic.FILLED if v == 1 else NonogramsLogic.EMPTY)
	var done_data := data.duplicate(true)
	done_data["cells"] = done_cells
	assert_null(NonogramsLogic.from_save(done_data), "Completed board must not load as resumable save")
