extends GutTest

## Unit tests for SudokuLogic — pure game-rules module.
## No autoloads, no scene tree, no side effects required.

const LogicScript := preload("res://scripts/sudoku/sudoku_logic.gd")

# A known valid 9x9 Sudoku puzzle and solution for deterministic tests.
const TEST_PUZZLE: Array[int] = [
	5, 3, 0, 0, 7, 0, 0, 0, 0,
	6, 0, 0, 1, 9, 5, 0, 0, 0,
	0, 9, 8, 0, 0, 0, 0, 6, 0,
	8, 0, 0, 0, 6, 0, 0, 0, 3,
	4, 0, 0, 8, 0, 3, 0, 0, 1,
	7, 0, 0, 0, 2, 0, 0, 0, 6,
	0, 6, 0, 0, 0, 0, 2, 8, 0,
	0, 0, 0, 4, 1, 9, 0, 0, 5,
	0, 0, 0, 0, 8, 0, 0, 7, 9,
]
const TEST_SOLUTION: Array[int] = [
	5, 3, 4, 6, 7, 8, 9, 1, 2,
	6, 7, 2, 1, 9, 5, 3, 4, 8,
	1, 9, 8, 3, 4, 2, 5, 6, 7,
	8, 5, 9, 7, 6, 1, 4, 2, 3,
	4, 2, 6, 8, 5, 3, 7, 9, 1,
	7, 1, 3, 9, 2, 4, 8, 5, 6,
	9, 6, 1, 5, 3, 7, 2, 8, 4,
	2, 8, 7, 4, 1, 9, 6, 3, 5,
	3, 4, 5, 2, 8, 6, 1, 7, 9,
]

var logic: SudokuLogic


func before_each() -> void:
	logic = SudokuLogic.new(false, true)  # non-strict, auto-remove enabled
	logic._setup_from_arrays(0, TEST_PUZZLE, TEST_SOLUTION)


# ---------------------------------------------------------------------------
# Helper: fill all cells except the given one with correct answers
# ---------------------------------------------------------------------------

func _fill_all_except(skip_index: int) -> void:
	for i in 81:
		if i != skip_index and logic.puzzle[i] == 0:
			logic.current_grid[i] = logic.solution[i]


# ---------------------------------------------------------------------------
# 1. init_new_game initialises state correctly
# ---------------------------------------------------------------------------

func test_new_game_initializes_state() -> void:
	var ok := logic.init_new_game(SudokuSolver.Difficulty.EASY, 42)
	assert_true(ok, "init_new_game should return true on success")
	assert_eq(logic.puzzle.size(), 81, "puzzle should have 81 cells")
	assert_eq(logic.solution.size(), 81, "solution should have 81 cells")
	assert_eq(logic.current_grid.size(), 81, "current_grid should have 81 cells")
	assert_eq(logic.pencil_marks.size(), 81, "pencil_marks should have 81 entries")
	assert_eq(logic.strikes, 0)
	assert_false(logic.is_failed)
	assert_false(logic.is_completed)
	assert_eq(logic.hints_used, 0)
	assert_true(logic.undo_stack.is_empty())
	assert_true(logic.redo_stack.is_empty())


# ---------------------------------------------------------------------------
# 2. Correct placement (non-strict): valid=true, placed=true, no strike
# ---------------------------------------------------------------------------

func test_place_correct_number() -> void:
	var empty_index := 2  # puzzle[2] == 0, solution[2] == 4
	var result := logic.place_number(empty_index, 4)
	assert_true(result.valid, "Correct placement should be valid")
	assert_true(result.placed, "Correct placement should be placed")
	assert_eq(result.cell_index, empty_index)
	assert_eq(result.number, 4)
	assert_eq(result.strikes_added, 0)
	assert_false(result.game_failed)
	assert_eq(logic.current_grid[empty_index], 4)
	assert_eq(logic.strikes, 0)


# ---------------------------------------------------------------------------
# 3. Wrong placement in strict mode: adds strike, does not update grid
# ---------------------------------------------------------------------------

func test_place_incorrect_number_strict() -> void:
	logic.strict_mode = true
	var empty_index := 2  # solution[2] == 4
	var result := logic.place_number(empty_index, 9)  # Wrong: 9 != 4
	assert_true(result.valid, "Attempt on an editable cell is valid")
	assert_false(result.placed, "Wrong number in strict mode should NOT be placed")
	assert_eq(result.strikes_added, 1)
	assert_false(result.game_failed)
	assert_eq(logic.strikes, 1)
	assert_eq(logic.current_grid[empty_index], 0, "Grid must not change on wrong strict placement")


# ---------------------------------------------------------------------------
# 4. Fourth strike (4th wrong answer) causes game_failed
# ---------------------------------------------------------------------------

func test_place_number_game_over() -> void:
	logic.strict_mode = true
	logic.strikes = 3  # Already at 3
	var empty_index := 2  # solution[2] == 4
	var result := logic.place_number(empty_index, 9)
	assert_eq(result.strikes_added, 1)
	assert_true(result.game_failed, "4th strike should trigger game_failed")
	assert_true(logic.is_failed)


# ---------------------------------------------------------------------------
# 5. Last correct placement triggers game_won
# ---------------------------------------------------------------------------

func test_place_number_wins_game() -> void:
	# Find first empty cell
	var last_empty := -1
	for i in 81:
		if logic.puzzle[i] == 0:
			last_empty = i
			break
	_fill_all_except(last_empty)
	var result := logic.place_number(last_empty, logic.solution[last_empty])
	assert_true(result.game_won, "Filling the last cell correctly should win the game")
	assert_true(logic.is_completed)


# ---------------------------------------------------------------------------
# 6. Pencil mark toggle: adds then removes
# ---------------------------------------------------------------------------

func test_pencil_mark_toggle() -> void:
	var empty_index := 2
	var pr1 := logic.toggle_pencil_mark(empty_index, 4)
	assert_true(pr1.valid)
	assert_true(pr1.added, "First toggle should add the mark")
	assert_true(4 in logic.pencil_marks[empty_index])

	var pr2 := logic.toggle_pencil_mark(empty_index, 4)
	assert_true(pr2.valid)
	assert_false(pr2.added, "Second toggle should remove the mark")
	assert_false(4 in logic.pencil_marks[empty_index])


# ---------------------------------------------------------------------------
# 7. Auto-remove pencil marks after placement
# ---------------------------------------------------------------------------

func test_auto_remove_pencil_marks() -> void:
	# Cell 2 is (row=0, col=2); set pencil mark 4 in same row (col 3, index 3) and
	# same box (row=1 col=0, index=9) — these should be cleared when we place 4 at index 2.
	logic.pencil_marks[3] = [4, 5]   # row-mate
	logic.pencil_marks[9] = [4, 7]   # box-mate (row=1, col=0 → same top-left box as cell 2)
	logic.auto_remove_pencil_marks = true

	var result := logic.place_number(2, 4)
	assert_true(result.placed)
	assert_true(result.pencil_marks_removed.size() > 0, "Should report removed marks")

	# Mark 4 should be gone from those cells
	assert_false(4 in logic.pencil_marks[3], "Row-mate pencil mark 4 should be removed")
	assert_false(4 in logic.pencil_marks[9], "Box-mate pencil mark 4 should be removed")
	# Other marks should be intact
	assert_true(5 in logic.pencil_marks[3], "Other marks in row-mate should survive")
	assert_true(7 in logic.pencil_marks[9], "Other marks in box-mate should survive")


# ---------------------------------------------------------------------------
# 8. Hint places correct number and increments hints_used
# ---------------------------------------------------------------------------

func test_hint_places_correct_number() -> void:
	var empty_index := 2  # solution[2] == 4
	var result := logic.use_hint(empty_index)
	assert_true(result.success)
	assert_eq(result.cell_index, empty_index)
	assert_eq(result.number, logic.solution[empty_index])
	assert_eq(logic.current_grid[empty_index], logic.solution[empty_index])
	assert_eq(logic.hints_used, 1)


# ---------------------------------------------------------------------------
# 9. Erase clears number and returns old value
# ---------------------------------------------------------------------------

func test_erase_cell() -> void:
	var empty_index := 2
	logic.current_grid[empty_index] = 4  # Place without undo
	logic.pencil_marks[empty_index] = [1, 2]
	var result := logic.erase_cell(empty_index)
	assert_true(result.success)
	assert_eq(result.old_number, 4)
	assert_eq(result.old_pencil_marks, [1, 2])
	assert_eq(logic.current_grid[empty_index], 0)
	assert_true((logic.pencil_marks[empty_index] as Array).is_empty())


# ---------------------------------------------------------------------------
# 10. Undo reverts a placement and restores previous state
# ---------------------------------------------------------------------------

func test_undo_place() -> void:
	var empty_index := 2
	logic.pencil_marks[empty_index] = [3, 4]
	logic.place_number(empty_index, 4)
	assert_eq(logic.current_grid[empty_index], 4)
	assert_true((logic.pencil_marks[empty_index] as Array).is_empty())

	var undo_result := logic.undo()
	assert_true(undo_result.success)
	assert_eq(undo_result.cell_index, empty_index)
	assert_eq(undo_result.restored_value, 0, "Value should revert to 0")
	assert_eq(undo_result.restored_pencil_marks, [3, 4], "Pencil marks should be restored")
	assert_eq(logic.current_grid[empty_index], 0)


# ---------------------------------------------------------------------------
# 11. Redo re-applies an undone action
# ---------------------------------------------------------------------------

func test_redo_after_undo() -> void:
	var empty_index := 2
	logic.place_number(empty_index, 4)
	logic.undo()
	assert_eq(logic.current_grid[empty_index], 0)

	var redo_result := logic.redo()
	assert_true(redo_result.success)
	assert_eq(redo_result.restored_value, 4, "Redo should restore the placed number")
	assert_eq(logic.current_grid[empty_index], 4)


# ---------------------------------------------------------------------------
# 12. Serialize/deserialize round-trip preserves all state
# ---------------------------------------------------------------------------

func test_serialize_deserialize_roundtrip() -> void:
	# Make some moves
	logic.place_number(2, 4)
	logic.pencil_marks[5] = [1, 2, 3]
	logic.colors[10] = Color(1.0, 0.5, 0.0)
	logic.strikes = 2

	var saved: Dictionary = logic.serialize()

	var fresh := SudokuLogic.new(false, true)
	fresh.init_from_save(saved)

	assert_eq(fresh.current_grid[2], logic.current_grid[2])
	assert_eq(fresh.puzzle, logic.puzzle)
	assert_eq(fresh.solution, logic.solution)
	assert_eq(fresh.strikes, logic.strikes)
	assert_eq(fresh.hints_used, logic.hints_used)
	assert_eq(fresh.difficulty, logic.difficulty)
	assert_eq(fresh.pencil_marks[5], logic.pencil_marks[5])
	# Color round-trips through HTML string
	var saved_color: Color = fresh.colors[10]
	assert_almost_eq(saved_color.r, logic.colors[10].r, 0.01)
	assert_almost_eq(saved_color.g, logic.colors[10].g, 0.01)
	assert_almost_eq(saved_color.b, logic.colors[10].b, 0.01)


# ---------------------------------------------------------------------------
# 13. Unit completion detection
# ---------------------------------------------------------------------------

func test_unit_completion_detection() -> void:
	# Fill row 0 with correct answers, leaving index 2 empty (puzzle[2]==0, sol[2]==4)
	for c in 9:
		if c != 2:
			logic.current_grid[c] = logic.solution[c]

	var result := logic.place_number(2, logic.solution[2])
	assert_true(result.placed)

	var row_completed := false
	for unit in result.units_completed:
		if unit["type"] == "row" and unit["unit_index"] == 0:
			row_completed = true
			break
	assert_true(row_completed, "Completing row 0 should be reported in units_completed")

# ---------------------------------------------------------------------------
# New tests added in the logic/screen separation refactor
# ---------------------------------------------------------------------------

func test_can_undo_false_when_stack_empty() -> void:
	assert_false(logic.can_undo(), "can_undo should be false with empty stack")


func test_can_undo_true_after_place() -> void:
	var empty_index := -1
	for i in 81:
		if logic.puzzle[i] == 0:
			empty_index = i
			break
	logic.place_number(empty_index, logic.solution[empty_index])
	assert_true(logic.can_undo(), "can_undo should be true after a placement")


func test_can_redo_false_initially() -> void:
	assert_false(logic.can_redo(), "can_redo should be false with empty redo stack")


func test_can_redo_true_after_undo() -> void:
	var empty_index := -1
	for i in 81:
		if logic.puzzle[i] == 0:
			empty_index = i
			break
	logic.place_number(empty_index, logic.solution[empty_index])
	logic.undo()
	assert_true(logic.can_redo(), "can_redo should be true after an undo")


func test_count_number_placements() -> void:
	# In TEST_PUZZLE, puzzle[0]==5 so there is at least one 5 in the grid already.
	var initial := logic.count_number_placements(5)
	# Place a 5 at a cell where solution == 5 and puzzle == 0
	var target := -1
	for i in 81:
		if logic.puzzle[i] == 0 and logic.solution[i] == 5:
			target = i
			break
	logic.current_grid[target] = 5
	assert_eq(logic.count_number_placements(5), initial + 1, "count should increase after placing the number")


func test_pick_unsolved_cell_returns_valid_index() -> void:
	var index := logic.pick_unsolved_cell()
	assert_true(index >= 0 and index < 81, "pick_unsolved_cell should return a valid index")
	assert_ne(logic.current_grid[index], logic.solution[index], "returned cell should be unsolved")


func test_pick_unsolved_cell_returns_minus_one_when_solved() -> void:
	# Fill all cells with the solution
	for i in 81:
		logic.current_grid[i] = logic.solution[i]
	assert_eq(logic.pick_unsolved_cell(), -1, "should return -1 when fully solved")


func test_use_hint_auto_uses_preferred_cell() -> void:
	# Find an unsolved editable cell (puzzle==0 and current!=solution)
	var preferred := -1
	for i in 81:
		if logic.puzzle[i] == 0 and logic.current_grid[i] != logic.solution[i]:
			preferred = i
			break
	var result := logic.use_hint_auto(preferred)
	assert_true(result.success, "use_hint_auto should succeed with a valid preferred cell")
	assert_eq(result.cell_index, preferred, "preferred cell should be used when valid")


func test_use_hint_auto_falls_back_to_random_cell() -> void:
	# Pass an index of a given cell (puzzle!=0) — should fall back to random
	var given_index := -1
	for i in 81:
		if logic.puzzle[i] != 0:
			given_index = i
			break
	var result := logic.use_hint_auto(given_index)
	assert_true(result.success, "use_hint_auto should succeed even if preferred is a given cell")


func test_use_hint_auto_fails_when_all_solved() -> void:
	# Fill all cells with the solution
	for i in 81:
		logic.current_grid[i] = logic.solution[i]
	var result := logic.use_hint_auto(0)
	assert_false(result.success, "use_hint_auto should return success=false when all cells are solved")


# ---------------------------------------------------------------------------
# Killer mode extensions
# ---------------------------------------------------------------------------

func test_init_from_killer_data_sets_fields() -> void:
	var cage_data := {
		"puzzle":     TEST_PUZZLE,
		"solution":   TEST_SOLUTION,
		"difficulty": 0,
		"cages": [
			{"cells": [0, 1, 2], "sum": 12},
			{"cells": [3, 4],    "sum": 13},
		],
	}
	var killer_logic := SudokuLogic.new(false, true)
	killer_logic.init_from_killer_data(cage_data)
	assert_true(killer_logic.is_killer, "is_killer should be true after init_from_killer_data")
	assert_eq(killer_logic.killer_cages.size(), 2, "should have 2 cages")
	assert_eq(int((killer_logic.killer_cages[0] as Dictionary)["sum"]), 12)
	assert_eq(int((killer_logic.killer_cages[1] as Dictionary)["sum"]), 13)


func test_killer_serialize_deserialize_roundtrip() -> void:
	logic.is_killer = true
	logic.killer_cages = [
		{"cells": [0, 1, 2], "sum": 12},
		{"cells": [9, 10],   "sum": 13},
	]

	var saved: Dictionary = logic.serialize()
	assert_true(saved.get("is_killer", false), "serialized data should include is_killer")
	assert_eq((saved["killer_cages"] as Array).size(), 2)

	var fresh := SudokuLogic.new(false, true)
	fresh.init_from_save(saved)
	assert_true(fresh.is_killer, "restored logic should be killer mode")
	assert_eq(fresh.killer_cages.size(), 2)
	assert_eq(int((fresh.killer_cages[0] as Dictionary)["sum"]), 12)
	assert_eq(int((fresh.killer_cages[1] as Dictionary)["sum"]), 13)


func test_non_killer_serialize_omits_killer_fields() -> void:
	var saved: Dictionary = logic.serialize()
	assert_false(saved.get("is_killer", false), "non-killer saves should not include is_killer=true")
	assert_false(saved.has("killer_cages"), "non-killer saves should not have killer_cages key")


# ---------------------------------------------------------------------------
# Explainable hints
# ---------------------------------------------------------------------------

func test_hint_explains_wrong_digit_replacement() -> void:
	# Cell 2 (Row 1, Col 3) has solution 4; put wrong digit 9 first.
	logic.current_grid[2] = 9
	var result := logic.use_hint(2)
	assert_true(result.success)
	assert_eq(result.reason, "Replaced incorrect 9 at Row 1, Col 3 with 4.")


func test_hint_explains_standard_naked_single() -> void:
	# Fill all cells in Row 0 except index 2 (solution 4).
	for c in 9:
		if c != 2:
			logic.current_grid[c] = logic.solution[c]
	var result := logic.use_hint(2)
	assert_true(result.success)
	assert_eq(result.reason, "4 is the only legal digit for Row 1, Col 3.")


func test_hint_explains_hidden_single_in_box() -> void:
	# In TEST_PUZZLE, Box 1 (rows 0..2, cols 0..2) has empty cells at 2(4), 10(7), 11(2), 18(1).
	# Row 1 already has 1 at (1,3), Row 0 has no 1 yet — place 1 at (0,7) so 1 cannot go in row 0
	# of Box 1 (index 2). Now in Box 1, 1 can only go in index 18 (Row 3, Col 1), while index 18
	# still has multiple legal candidates (1 and 2).
	logic.current_grid[7] = 1
	var result := logic.use_hint(18)
	assert_true(result.success)
	assert_eq(result.reason, "1 can only go in Row 3, Col 1 within Box 1.")


func test_hint_explains_variant_constraint_naked_single() -> void:
	# Leave Row 0 missing index 6 (9) and index 7 (1); Box 3 and Col 7 lack both 1 and 9,
	# so standard candidates at index 7 (Row 1, Col 8) are {1, 9}. Place 9 at knight-peer
	# index 14 (Row 2, Col 6) so Anti-Knight eliminates 9 and forces 1.
	for c in 9:
		if c != 6 and c != 7:
			logic.current_grid[c] = logic.solution[c]
	logic.current_grid[13] = 0
	logic.current_grid[14] = 9
	logic.constraints = [AntiKnightConstraint.new()]
	var result := logic.use_hint(7)
	assert_true(result.success)
	assert_eq(result.reason, "1 is the only legal digit for Row 1, Col 8 under Anti-Knight rules.")


func test_hint_explains_killer_cage_sum_forcing_last_cell() -> void:
	# Leave index 6 (solution 9) and index 7 (solution 1) empty in Row 0 so standard candidates
	# at index 6 are {1, 9}. Put a Killer cage on [6, 8] with sum 9+2 = 11 (index 8 holds 2).
	for c in 9:
		if c != 6 and c != 7:
			logic.current_grid[c] = logic.solution[c]
	logic.is_killer = true
	logic.killer_cages = [{"cells": [6, 8], "sum": 11}]
	var result := logic.use_hint(6)
	assert_true(result.success)
	assert_eq(result.reason, "Killer cage sum (11) forces 9 at Row 1, Col 7.")


func test_use_hint_auto_prefers_deducible_single_when_unselected() -> void:
	# Fill almost the whole board except index 2 (naked single in row 0) and a 2-cell pair
	# (indices 50 and 51) that each have 2 candidates — wait: just fill all except index 2,
	# plus clear two cells in different rows/boxes that share 2 candidates: better yet,
	# on TEST_PUZZLE itself, index 13 is given; fill Row 0 except index 2 so index 2 is a naked single,
	# and verify use_hint_auto(-1) picks a naked single with a non-fallback reason!
	for c in 9:
		if c != 2:
			logic.current_grid[c] = logic.solution[c]
	var result := logic.use_hint_auto(-1)
	assert_true(result.success)
	assert_false(result.reason.contains("unique solution"),
		"use_hint_auto should prefer a deducible single over an arbitrary cell: got '%s'" % result.reason)


func test_sudoku_screen_displays_hint_reason_and_preserves_across_palette_switch() -> void:
	var screen := (load(Scenes.SUDOKU_GAME) as PackedScene).instantiate()
	add_child_autofree(screen)
	screen._suppress_auto_resume = true
	screen.logic = SudokuLogic.new(false, true)
	screen.logic._setup_from_arrays(0, TEST_PUZZLE, TEST_SOLUTION)
	for c in 9:
		if c != 2:
			screen.logic.current_grid[c] = screen.logic.solution[c]
	screen.board.configure_for_spec(screen.logic.spec)
	screen._load_board_from_logic()
	screen.board.select_cell(2)
	screen.interaction.set_selected_index(2)

	screen._on_hint_pressed()
	var status := screen.get_node("%Status") as Label
	assert_eq(status.text, "4 is the only legal digit for Row 1, Col 3.")

	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	var secondary := Color(0.3, 1.2, 0.9)
	var idx := palette.add_custom_palette("Sudoku hint test", Color("121024"), Color(1.1, 0.9, 0.2), secondary, Color.RED)
	palette.active_custom_palette_index = idx
	AppTheme.set_theme_mode("custom")
	assert_eq(status.text, "4 is the only legal digit for Row 1, Col 3.")
	assert_eq(status.get_theme_color("font_color"), secondary.clamp())
	palette.remove_custom_palette(idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)

	# Selecting another cell clears the hint explanation.
	screen._on_cell_selected(0)
	assert_ne(status.text, "4 is the only legal digit for Row 1, Col 3.")


func test_auto_prune_notes_defaults_false_and_undoes_cleanly_when_enabled() -> void:
	var default_logic := SudokuLogic.new()
	assert_false(default_logic.auto_remove_pencil_marks, "Auto-prune notes must default off")
	default_logic._setup_from_arrays(0, TEST_PUZZLE, TEST_SOLUTION)
	default_logic.pencil_marks[3] = [4, 5]
	default_logic.pencil_marks[9] = [4, 7]
	default_logic.place_number(2, 4)
	assert_true(4 in default_logic.pencil_marks[3], "Peer pencil mark must remain when auto-prune is off")
	assert_true(4 in default_logic.pencil_marks[9], "Box peer pencil mark must remain when auto-prune is off")

	# When enabled, placing a digit prunes peers and Undo restores them cleanly.
	default_logic.undo()
	default_logic.auto_remove_pencil_marks = true
	default_logic.place_number(2, 4)
	assert_eq(default_logic.pencil_marks[3], [5])
	assert_eq(default_logic.pencil_marks[9], [7])
	default_logic.undo()
	assert_eq(default_logic.pencil_marks[3], [4, 5])
	assert_eq(default_logic.pencil_marks[9], [4, 7])
	default_logic.redo()
	assert_eq(default_logic.pencil_marks[3], [5])
	assert_eq(default_logic.pencil_marks[9], [7])


func test_fill_notes_populates_legal_candidates_and_undoes_redoes_atomically() -> void:
	# Put a manual partial mark on cell 2 to verify exact restoration on Undo.
	logic.pencil_marks[2] = [9]
	var res := logic.fill_notes()
	assert_true(res.success)
	assert_gt(res.updated_cells.size(), 0)
	# Given cell 0 must stay without pencil marks; empty cell 2 (row 0, col 2) has legal candidates {1, 2, 4}.
	assert_eq(logic.pencil_marks[0], [])
	assert_eq(logic.pencil_marks[2], [1, 2, 4])
	# Calling fill_notes again when already up-to-date is a no-op without adding undo history.
	var undo_depth := logic.undo_stack.size()
	var second := logic.fill_notes()
	assert_false(second.success)
	assert_eq(logic.undo_stack.size(), undo_depth)

	# Single Undo reverts ALL cells back to their exact prior pencil marks!
	var u := logic.undo()
	assert_true(u.success)
	assert_eq(logic.pencil_marks[2], [9])
	assert_eq(logic.pencil_marks[3], [])

	# Single Redo restores the filled candidate notes!
	var r := logic.redo()
	assert_true(r.success)
	assert_eq(logic.pencil_marks[2], [1, 2, 4])
	assert_gt((logic.pencil_marks[3] as Array).size(), 0)


func test_fill_notes_respects_mini_and_variant_constraints() -> void:
	var ak_logic := SudokuLogic.new(false, false)
	ak_logic._setup_from_arrays(0, TEST_PUZZLE, TEST_SOLUTION)
	ak_logic.constraints = [AntiKnightConstraint.new()]
	# Cell 2 (0,2) has a knight-peer at (1,4)=13 which holds given 9, and (2,1)=19 holds given 9,
	# and (1,0)=9 holds given 6, and (2,3)=21 is empty. Verify 6 and 9 are excluded from cell 2!
	var res := ak_logic.fill_notes()
	assert_true(res.success)
	assert_false(6 in ak_logic.pencil_marks[2], "Anti-Knight peer 6 at (1,0) must be excluded")
	assert_true(4 in ak_logic.pencil_marks[2], "True solution digit 4 must remain a legal candidate")
