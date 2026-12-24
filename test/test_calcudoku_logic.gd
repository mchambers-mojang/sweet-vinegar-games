extends GutTest


func _make_small_model() -> CalcudokuLogic:
	var puzzle := CalcudokuGenerator._raw_fallback(4)
	var logic := CalcudokuLogic.new()
	assert_true(logic.setup(4, puzzle["cages"], puzzle["solution"]))
	return logic


func test_arithmetic_evaluation_and_clue_formatting() -> void:
	assert_eq(CalcudokuLogic.evaluate_values("=", PackedInt32Array([3])), 3)
	assert_eq(CalcudokuLogic.evaluate_values("+", PackedInt32Array([2, 4, 3])), 9)
	assert_eq(CalcudokuLogic.evaluate_values("*", PackedInt32Array([2, 3, 4])), 24)
	assert_eq(CalcudokuLogic.evaluate_values("-", PackedInt32Array([1, 4])), 3)
	assert_eq(CalcudokuLogic.evaluate_values("-", PackedInt32Array([4, 1])), 3)
	assert_eq(CalcudokuLogic.evaluate_values("/", PackedInt32Array([2, 6])), 3)
	assert_eq(CalcudokuLogic.evaluate_values("/", PackedInt32Array([6, 2])), 3)
	assert_eq(CalcudokuLogic.evaluate_values("/", PackedInt32Array([5, 2])), -1, "Non-exact division fails")
	assert_eq(CalcudokuLogic.evaluate_values("+", PackedInt32Array([0, 3])), -1, "Zero digit rejected")

	assert_eq(CalcudokuLogic.format_clue(12, "+"), "12+")
	assert_eq(CalcudokuLogic.format_clue(3, "-"), "3−")
	assert_eq(CalcudokuLogic.format_clue(60, "*"), "60×")
	assert_eq(CalcudokuLogic.format_clue(2, "/"), "2÷")
	assert_eq(CalcudokuLogic.format_clue(4, "="), "4")


func test_generator_produces_unique_deterministic_puzzles_across_all_sizes() -> void:
	for n: int in CalcudokuLogic.SIZES:
		var a := CalcudokuGenerator.generate(n, 42)
		var b := CalcudokuGenerator.generate(n, 42)
		assert_false(a.is_empty(), "%dx%d puzzle must generate" % [n, n])
		assert_eq(a["cages"], b["cages"], "%dx%d generation must be deterministic for a seed" % [n, n])
		assert_eq(a["solution"], b["solution"])

		for seed_idx in range(1, 5):
			var p := CalcudokuGenerator.generate(n, seed_idx * 31 + n)
			var cages := CalcudokuLogic.validate_cages(n, p["cages"])
			assert_false(cages.is_empty(), "%dx%d seed %d cages must validate" % [n, n, seed_idx])
			assert_true(
				CalcudokuGenerator.has_unique_solution(n, cages),
				"%dx%d seed %d must certify a unique solution" % [n, n, seed_idx]
			)
			var solved := CalcudokuGenerator.solve_puzzle(n, cages)
			assert_eq(solved, p["solution"])


func test_verified_fallbacks_are_unique_and_valid_for_every_size() -> void:
	for n: int in CalcudokuLogic.SIZES:
		var fb := CalcudokuGenerator._raw_fallback(n)
		var cages := CalcudokuLogic.validate_cages(n, fb["cages"])
		assert_false(cages.is_empty(), "%dx%d fallback cages must validate" % [n, n])
		assert_true(CalcudokuGenerator.has_unique_solution(n, cages), "%dx%d fallback must be unique" % [n, n])
		assert_eq(CalcudokuGenerator.solve_puzzle(n, cages), fb["solution"])

		# Symmetries must also remain unique and valid.
		var sym := CalcudokuGenerator._apply_symmetry(fb, 5)
		var sym_cages := CalcudokuLogic.validate_cages(n, sym["cages"])
		assert_false(sym_cages.is_empty())
		assert_true(CalcudokuGenerator.has_unique_solution(n, sym_cages))
		assert_eq(CalcudokuGenerator.solve_puzzle(n, sym_cages), sym["solution"])


func test_generator_honors_cancellation() -> void:
	var res := CalcudokuGenerator.generate(6, 77, func() -> bool: return true)
	assert_true(res.is_empty(), "Immediate cancellation must return empty dict")


func test_duplicate_conflicts_and_completed_cage_validation() -> void:
	var logic := _make_small_model()
	# Cage 0 is cells [0, 1], op "/", target 2 (solution: 2, 1).
	logic.set_value(0, 2)
	assert_eq(logic.cage_state[0], CalcudokuLogic.CAGE_INCOMPLETE)
	assert_false(logic.has_cage_conflict)
	assert_false(logic.has_duplicate_conflict)

	# Complete cage 0 with wrong arithmetic (2 and 3 -> 3/2 invalid).
	logic.set_value(1, 3)
	assert_eq(logic.cage_state[0], CalcudokuLogic.CAGE_ERROR)
	assert_true(logic.has_cage_conflict)
	assert_false(logic.has_duplicate_conflict)

	# Create a row duplicate with cell 2 = 2.
	logic.set_value(2, 2)
	assert_true(logic.has_duplicate_conflict)
	assert_true(logic.cell_duplicate[0])
	assert_true(logic.cell_duplicate[2])

	# Fix cell 1 to 1 (2/1 == 2 -> cage satisfied) and clear cell 2.
	logic.set_value(1, 1)
	logic.set_value(2, 0)
	assert_eq(logic.cage_state[0], CalcudokuLogic.CAGE_SATISFIED)
	assert_false(logic.has_cage_conflict)
	assert_false(logic.has_duplicate_conflict)


func test_pencil_notes_auto_clear_and_undo_redo() -> void:
	var logic := _make_small_model()
	# Add notes to (0,0)=0, row peer (0,2)=2, col peer (2,0)=8, and unrelated (3,3)=15.
	assert_true(logic.toggle_note(0, 2)["changed"])
	assert_true(logic.toggle_note(0, 4)["changed"])
	assert_true(logic.toggle_note(2, 2)["changed"])
	assert_true(logic.toggle_note(2, 3)["changed"])
	assert_true(logic.toggle_note(8, 2)["changed"])
	assert_true(logic.toggle_note(15, 2)["changed"])
	assert_true(logic.has_note(0, 2))
	assert_true(logic.has_note(2, 2))
	assert_true(logic.has_note(8, 2))

	# Placing 2 at cell 0 clears cell 0's notes AND clears note 2 from row/col peers only.
	var placed := logic.set_value(0, 2)
	assert_true(placed["changed"])
	assert_eq(logic.notes[0], 0)
	assert_false(logic.has_note(2, 2), "Row peer note 2 should auto-clear")
	assert_true(logic.has_note(2, 3), "Unrelated note 3 on peer should remain")
	assert_false(logic.has_note(8, 2), "Col peer note 2 should auto-clear")
	assert_true(logic.has_note(15, 2), "Non-peer cell note 2 should remain")

	# Toggling a note on an already-filled cell is rejected.
	assert_false(logic.toggle_note(0, 1)["changed"])

	# Undo restores cell 0 to empty AND restores every auto-cleared peer note.
	assert_true(logic.undo()["changed"])
	assert_eq(logic.values[0], 0)
	assert_true(logic.has_note(0, 2))
	assert_true(logic.has_note(0, 4))
	assert_true(logic.has_note(2, 2))
	assert_true(logic.has_note(8, 2))

	# Redo reapplies placement and peer note clearing.
	assert_true(logic.redo()["changed"])
	assert_eq(logic.values[0], 2)
	assert_false(logic.has_note(2, 2))
	assert_false(logic.has_note(8, 2))

	# Erasing an empty cell with notes clears its notes.
	assert_true(logic.set_value(2, 0)["changed"])
	assert_eq(logic.notes[2], 0)


func test_explainable_hints_cover_errors_cages_and_sole_candidates() -> void:
	var logic := _make_small_model()
	# 1. Wrong duplicate entry gets corrected first with explanation.
	logic.set_value(0, 3)
	logic.set_value(1, 3)
	var h1 := logic.use_hint()
	assert_true(h1["changed"])
	assert_eq(h1["focus"], 0)
	assert_eq(logic.values[0], logic.solution[0])
	assert_string_contains(str(h1["reason"]).to_lower(), "duplicate")
	assert_eq(logic.hints_used, 1)

	# Undoing a hint still keeps hints_used counted.
	logic.undo()
	assert_eq(logic.hints_used, 1)
	logic.redo()

	# Fix cell 1 to wrong non-duplicate value (4) -> broken cage [0, 1] (2÷ with 2 and 4 -> wait 4/2=2 matches! Use 3 -> 3/2 invalid).
	logic.set_value(1, 3)
	var h2 := logic.use_hint()
	assert_true(h2["changed"])
	assert_eq(h2["focus"], 1)
	assert_eq(logic.values[1], logic.solution[1])
	assert_string_contains(str(h2["reason"]), "2÷")

	# 2. Cage with 1 empty cell left: fill cell 2 correctly, hint fills cell 6 for cage [2, 6] (1−).
	logic.set_value(2, logic.solution[2])
	var h3 := logic.use_hint()
	assert_true(h3["changed"])
	assert_eq(h3["focus"], 6)
	assert_eq(logic.values[6], logic.solution[6])
	assert_string_contains(str(h3["reason"]), "completes")

	# 3. Complete the entire board via hints and verify win.
	while not logic.is_completed:
		assert_true(logic.use_hint()["changed"])
	assert_true(logic.is_completed)
	assert_eq(logic.values, logic.solution)
	assert_false(logic.use_hint()["changed"], "No hints after completion")


func test_save_serialization_and_strict_validation() -> void:
	var logic := _make_small_model()
	logic.toggle_note(3, 1)
	logic.toggle_note(3, 4)
	logic.set_value(0, 2)
	logic.use_hint()
	var saved := logic.serialize()

	var restored := CalcudokuLogic.from_save(saved)
	assert_not_null(restored)
	assert_eq(restored.values, logic.values)
	assert_eq(restored.notes, logic.notes)
	assert_eq(restored.hints_used, logic.hints_used)
	assert_true(restored.history.can_undo())

	# Reject disconnected cage.
	var bad := saved.duplicate(true)
	bad["cages"][0]["cells"] = [0, 15]
	assert_null(CalcudokuLogic.from_save(bad))

	# Reject invalid operation arity (3-cell subtraction).
	bad = saved.duplicate(true)
	bad["cages"] = [
		{"cells": [0, 1, 2], "op": "-", "target": 1},
		{"cells": [3, 7], "op": "*", "target": 12},
	]
	assert_null(CalcudokuLogic.from_save(bad))

	# Reject out-of-range note bitmask.
	bad = saved.duplicate(true)
	bad["notes"][0] = 999
	assert_null(CalcudokuLogic.from_save(bad))

	# Reject tampered undo index.
	bad = saved.duplicate(true)
	bad["undo"][0]["focus"] = 999
	assert_null(CalcudokuLogic.from_save(bad))
