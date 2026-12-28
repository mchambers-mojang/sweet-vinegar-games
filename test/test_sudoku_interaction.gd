extends GutTest

## Pure unit tests for SudokuInteraction — zero scene tree, zero autoloads, deterministic clock.

# Standard 9×9 test puzzle and solution (same deterministic board as test_sudoku_logic.gd)
const PUZZLE_9X9: Array[int] = [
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
const SOLUTION_9X9: Array[int] = [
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

# Valid Mini 6×6 puzzle and solution (3×2 regions)
const SOLUTION_6X6: Array[int] = [
	1, 2, 3, 4, 5, 6,
	4, 5, 6, 1, 2, 3,
	2, 3, 1, 6, 4, 5,
	5, 6, 4, 2, 3, 1,
	3, 1, 2, 5, 6, 4,
	6, 4, 5, 3, 1, 2,
]
const PUZZLE_6X6: Array[int] = [
	1, 0, 3, 0, 5, 6,
	0, 5, 6, 1, 0, 3,
	2, 3, 0, 6, 4, 0,
	5, 0, 4, 2, 3, 1,
	3, 1, 2, 0, 6, 4,
	6, 4, 0, 3, 1, 2,
]

var logic: SudokuLogic
var interaction: SudokuInteraction


func before_each() -> void:
	logic = _make_logic_9x9(false)
	interaction = SudokuInteraction.new()


func _make_logic_9x9(strict_mode: bool = false) -> SudokuLogic:
	var l := SudokuLogic.new(strict_mode, true)
	l._setup_from_arrays(0, PUZZLE_9X9, SOLUTION_9X9)
	return l


func _make_logic_6x6(strict_mode: bool = false) -> SudokuLogic:
	var l := SudokuLogic.new(strict_mode, true)
	l.spec = SudokuGridSpec.MINI_6X6
	l._setup_from_arrays(0, PUZZLE_6X6, SOLUTION_6X6)
	return l


# ---------------------------------------------------------------------------
# 1. Cell-first mode: placement, pencil marks, erase, given protection, filter
# ---------------------------------------------------------------------------

func test_cell_first_place_number_updates_logic_and_returns_side_effects() -> void:
	# Cell 2 is empty (solution[2] == 4); plant peer pencil mark 4 at cell 3
	logic.pencil_marks[3] = [4, 6]

	var tap := interaction.on_cell_selected(logic, 2, 1.0, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_true(tap.handled)
	assert_eq(tap.action, "select_cell")
	assert_eq(interaction.selected_index, 2)
	assert_eq(tap.replay_inputs, [{"type": "cell_selected", "payload": {"index": 2}}])

	var res := interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_true(res.handled)
	assert_eq(res.action, "place_number")
	assert_eq(logic.current_grid[2], 4)
	assert_eq(res.placed_cells.size(), 1)
	assert_eq(res.placed_cells[0]["index"], 2)
	assert_eq(res.placed_cells[0]["number"], 4)
	assert_true(res.play_place_sound)
	assert_true(res.vibrate_light)
	assert_true(res.should_save)
	assert_true(res.sync_board_state)
	assert_true(res.update_number_completion)
	assert_eq(res.pencil_marks_removed, [{"index": 3, "number": 4}])
	assert_eq(res.replay_inputs, [{
		"type": "number_button",
		"payload": {"number": 4, "notes_mode": false, "input_mode": "cell_first"},
	}])
	assert_eq(res.move_events, [{
		"event_type": "number_input",
		"index": 2,
		"cell_index": 2,
		"number": 4,
		"notes_mode": false,
	}])


func test_cell_first_pencil_toggle_and_erase() -> void:
	interaction.on_cell_selected(logic, 2, 1.0, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_true(interaction.toggle_notes_mode())

	var add_res := interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_true(add_res.handled)
	assert_eq(add_res.action, "toggle_pencil")
	assert_eq(logic.pencil_marks[2], [4])
	assert_eq(add_res.pencil_updated_cells, [2])
	assert_true(add_res.play_pencil_sound)
	assert_true(add_res.vibrate_light)
	assert_true(add_res.should_save)
	assert_eq(add_res.move_events[0]["notes_mode"], true)

	# Second press removes mark
	var rem_res := interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_eq(rem_res.action, "toggle_pencil")
	assert_eq(logic.pencil_marks[2], [])

	# Add a mark and place a value, then erase it
	interaction.toggle_notes_mode()
	interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_eq(logic.current_grid[2], 4)

	var erase_res := interaction.on_erase_pressed(logic)
	assert_true(erase_res.handled)
	assert_eq(erase_res.action, "erase")
	assert_eq(erase_res.erased_cells, [2])
	assert_eq(logic.current_grid[2], 0)
	assert_true(erase_res.play_erase_sound)
	assert_true(erase_res.vibrate_light)
	assert_true(erase_res.should_save)
	assert_eq(erase_res.replay_inputs, [{"type": "erase_pressed", "payload": {"index": 2}}])


func test_cell_first_given_cell_cannot_be_edited_or_erased() -> void:
	# Cell 0 is a given 5
	interaction.on_cell_selected(logic, 0, 1.0, SudokuInteraction.INPUT_MODE_CELL_FIRST)

	var num_res := interaction.on_number_pressed(logic, 9, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_true(num_res.handled)
	assert_eq(num_res.action, "none")
	assert_eq(logic.current_grid[0], 5)
	assert_false(num_res.should_save)

	var erase_res := interaction.on_erase_pressed(logic)
	assert_false(erase_res.handled)
	assert_eq(logic.current_grid[0], 5)


func test_cell_first_notes_mode_no_selection_toggles_number_filter() -> void:
	interaction.toggle_notes_mode()

	var r1 := interaction.on_number_pressed(logic, 7, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_eq(r1.action, "toggle_number_filter")
	assert_eq(interaction.filter_number, 7)
	assert_true(r1.sync_board_state)

	var r2 := interaction.on_number_pressed(logic, 7, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_eq(r2.action, "toggle_number_filter")
	assert_eq(interaction.filter_number, 0)


# ---------------------------------------------------------------------------
# 2. Number-first mode: select number, tap empty cells, tap given cell
# ---------------------------------------------------------------------------

func test_number_first_selects_number_and_places_or_notes_on_empty_cells() -> void:
	var sel := interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_NUMBER_FIRST)
	assert_true(sel.handled)
	assert_eq(sel.action, "select_number")
	assert_eq(interaction.selected_number, 4)
	assert_true(sel.update_number_buttons)

	# Tap empty cell 2 -> places 4 directly
	var place := interaction.on_cell_selected(logic, 2, 1.0, SudokuInteraction.INPUT_MODE_NUMBER_FIRST)
	assert_true(place.handled)
	assert_eq(place.action, "place_number")
	assert_eq(logic.current_grid[2], 4)
	assert_eq(place.placed_cells.size(), 1)
	assert_true(place.should_save)
	assert_eq(place.move_events[0]["index"], 2)
	assert_eq(place.move_events[0]["number"], 4)

	# Enable notes mode, tap empty cell 3 -> toggles pencil mark 4
	interaction.toggle_notes_mode()
	var note := interaction.on_cell_selected(logic, 3, 2.0, SudokuInteraction.INPUT_MODE_NUMBER_FIRST)
	assert_eq(note.action, "toggle_pencil")
	assert_eq(logic.pencil_marks[3], [4])
	assert_true(note.play_pencil_sound)

	# Pressing active number 4 again deselects it
	var desel := interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_NUMBER_FIRST)
	assert_eq(desel.action, "select_number")
	assert_eq(interaction.selected_number, 0)


func test_number_first_tapping_given_cell_selects_its_number() -> void:
	# Cell 0 is given 5, cell 1 is given 3
	interaction.on_number_pressed(logic, 9, SudokuInteraction.INPUT_MODE_NUMBER_FIRST)
	assert_eq(interaction.selected_number, 9)

	var tap_given := interaction.on_cell_selected(logic, 0, 1.0, SudokuInteraction.INPUT_MODE_NUMBER_FIRST)
	assert_true(tap_given.handled)
	assert_eq(tap_given.action, "select_number")
	assert_eq(interaction.selected_number, 5)
	assert_true(tap_given.update_number_buttons)
	assert_eq(logic.current_grid[0], 5, "Given cell value must remain unchanged")
	assert_false(tap_given.should_save)

	# Now tapping an empty cell (cell 28, solution=5) places 5
	var tap_empty := interaction.on_cell_selected(logic, 28, 2.0, SudokuInteraction.INPUT_MODE_NUMBER_FIRST)
	assert_eq(tap_empty.action, "place_number")
	assert_eq(logic.current_grid[28], 5)


# ---------------------------------------------------------------------------
# 3. Double-tap on a filled cell selects all matching-number cells
# ---------------------------------------------------------------------------

func test_double_tap_filled_cell_selects_all_matching_number_cells() -> void:
	# Count all 5s in PUZZLE_9X9: indices 0, 14, 71
	var expected_fives: Array[int] = []
	for i in logic.grid_cells:
		if logic.current_grid[i] == 5:
			expected_fives.append(i)
	assert_gt(expected_fives.size(), 1)

	# First tap selects cell 0
	var tap1 := interaction.on_cell_selected(logic, 0, 1.0, SudokuInteraction.INPUT_MODE_CELL_FIRST, true)
	assert_eq(tap1.action, "select_cell")
	assert_true(interaction.multi_selected_cells.is_empty())

	# Second tap within DOUBLE_CLICK_TIME selects all cells matching value 5
	var tap2 := interaction.on_cell_selected(logic, 0, 1.25, SudokuInteraction.INPUT_MODE_CELL_FIRST, true)
	assert_true(tap2.handled)
	assert_eq(tap2.action, "multi_select_number")
	assert_eq(interaction.multi_selected_cells, expected_fives)
	assert_eq(interaction.filter_number, 5)
	assert_true(interaction.show_row_col_box)
	assert_true(tap2.sync_board_state)

	# Tapping a non-matching cell clears multi-selection and filters
	var tap_other := interaction.on_cell_selected(logic, 2, 2.0, SudokuInteraction.INPUT_MODE_CELL_FIRST, true)
	assert_eq(tap_other.action, "select_cell")
	assert_true(interaction.multi_selected_cells.is_empty())
	assert_eq(interaction.filter_number, 0)
	assert_false(interaction.show_row_col_box)


func test_slow_second_tap_does_not_trigger_double_tap() -> void:
	interaction.on_cell_selected(logic, 0, 1.0, SudokuInteraction.INPUT_MODE_CELL_FIRST, true)
	var slow := interaction.on_cell_selected(logic, 0, 1.0 + SudokuInteraction.DOUBLE_CLICK_TIME + 0.05,
		SudokuInteraction.INPUT_MODE_CELL_FIRST, true)
	assert_eq(slow.action, "select_cell")
	assert_true(interaction.multi_selected_cells.is_empty())
	assert_false(interaction.show_row_col_box)


# ---------------------------------------------------------------------------
# 4. Color painting, double-tap color multi-selection, and batch updates
# ---------------------------------------------------------------------------

func test_color_palettes_light_and_neon() -> void:
	assert_eq(SudokuInteraction.get_color_palette(false), SudokuInteraction.CELL_COLORS)
	assert_eq(SudokuInteraction.get_color_palette(true), SudokuInteraction.NEON_CELL_COLORS)
	assert_eq(SudokuInteraction.CELL_COLORS[0], Color.TRANSPARENT)
	assert_eq(SudokuInteraction.NEON_CELL_COLORS[0], Color.TRANSPARENT)
	assert_eq(SudokuInteraction.CELL_COLORS.size(), SudokuInteraction.NEON_CELL_COLORS.size())


func test_note_colors_still_match_after_resume_and_theme_change() -> void:
	logic.set_cell_color(2, SudokuInteraction.CELL_COLORS[2])
	logic.set_cell_color(3, SudokuInteraction.NEON_CELL_COLORS[2])
	logic.set_cell_color(5, SudokuInteraction.CELL_COLORS[3])
	var saved := logic.serialize()
	var resumed := SudokuLogic.new()
	resumed.init_from_save(saved)
	var orange := SudokuInteraction.NEON_CELL_COLORS[2]
	interaction.on_color_pressed(resumed, orange, 1.0)
	var board := SudokuBoard.new()
	add_child_autofree(board)
	board.filter_color = interaction.filter_color
	board.load_state(resumed.current_grid, resumed.puzzle, {}, saved.cell_colors)
	assert_true(board.cells[2].is_same_color)
	assert_true(board.cells[3].is_same_color)
	assert_false(board.cells[5].is_same_color)
	interaction.on_color_pressed(resumed, orange, 1.15)
	assert_eq(interaction.multi_selected_cells, [2, 3])
	assert_eq(resumed.serialize().cell_colors, saved.cell_colors)


func test_color_paint_double_tap_color_button_and_batch_notes_and_number() -> void:
	var red: Color = SudokuInteraction.CELL_COLORS[1]
	var blue: Color = SudokuInteraction.CELL_COLORS[5]

	# Paint two empty cells (2, 3) and one given cell (0) red, plus cell 5 blue
	interaction.on_cell_selected(logic, 2, 1.0)
	var paint2 := interaction.on_color_pressed(logic, red, 1.1)
	assert_eq(paint2.action, "paint_color")
	assert_eq(logic.colors[2], red)
	assert_true(paint2.should_save)

	interaction.on_cell_selected(logic, 3, 2.0)
	interaction.on_color_pressed(logic, red, 2.1)
	assert_eq(logic.colors[3], red)

	interaction.on_cell_selected(logic, 0, 3.0)  # Given cell
	interaction.on_color_pressed(logic, red, 3.1)
	assert_eq(logic.colors[0], red)

	interaction.on_cell_selected(logic, 5, 4.0)
	interaction.on_color_pressed(logic, blue, 4.1)
	assert_eq(logic.colors[5], blue)

	# Deselect cell so click 1 of double-click doesn't repaint cell 5 red
	interaction.set_selected_index(-1)

	# Double-tap red color button -> multi-selects ONLY non-given red cells [2, 3]
	interaction.on_color_pressed(logic, red, 5.0)
	var multi := interaction.on_color_pressed(logic, red, 5.15)
	assert_eq(multi.action, "multi_select_color")
	assert_eq(interaction.multi_selected_color, red)
	assert_eq(interaction.multi_selected_cells, [2, 3],
		"Given cell 0 and blue cell 5 must be excluded from red multi-selection")

	# Batch-apply pencil mark 7 in notes mode
	interaction.toggle_notes_mode()
	var batch_note := interaction.on_number_pressed(logic, 7, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_eq(batch_note.action, "multi_apply_pencil")
	assert_eq(logic.pencil_marks[2], [7])
	assert_eq(logic.pencil_marks[3], [7])
	assert_eq(logic.pencil_marks[0], [], "Given cell must not receive pencil marks")
	assert_true(batch_note.play_pencil_sound)
	assert_true(batch_note.should_save)
	assert_false(interaction.has_multi_selection(), "Multi-selection must clear after batch apply")

	# Re-select red cells by double-tapping colored cell 2 directly
	interaction.on_cell_selected(logic, 2, 6.0)
	var dbl_cell := interaction.on_cell_selected(logic, 2, 6.15)
	assert_eq(dbl_cell.action, "multi_select_color")
	assert_eq(interaction.multi_selected_cells, [2, 3])

	# Batch-apply number 4 in normal mode (even in number_first mode, multi-selection applies!)
	interaction.toggle_notes_mode()  # off
	var batch_num := interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_NUMBER_FIRST)
	assert_eq(batch_num.action, "multi_apply_number")
	assert_eq(logic.current_grid[2], 4)
	assert_eq(logic.current_grid[3], 4)
	assert_eq(logic.current_grid[0], 5, "Given cell must never be overwritten")
	assert_eq(batch_num.placed_cells.size(), 2)
	assert_false(interaction.has_multi_selection())


func test_color_clear_and_batch_erase_on_multi_selection() -> void:
	var green: Color = SudokuInteraction.CELL_COLORS[4]
	interaction.on_cell_selected(logic, 2, 1.0)
	interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	interaction.on_color_pressed(logic, green, 1.5)

	interaction.on_cell_selected(logic, 3, 2.0)
	interaction.on_number_pressed(logic, 6, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	interaction.on_color_pressed(logic, green, 2.5)

	# Double-tap green -> multi-select [2, 3], then batch erase both
	interaction.on_color_pressed(logic, green, 2.65)
	assert_eq(interaction.multi_selected_cells, [2, 3])

	var batch_erase := interaction.on_erase_pressed(logic)
	assert_true(batch_erase.handled)
	assert_eq(batch_erase.action, "multi_erase")
	assert_eq(batch_erase.erased_cells, [2, 3])
	assert_eq(logic.current_grid[2], 0)
	assert_eq(logic.current_grid[3], 0)
	assert_true(batch_erase.play_erase_sound)
	assert_false(interaction.has_multi_selection())

	# Single-click Color.TRANSPARENT clears color on selected cell
	interaction.on_cell_selected(logic, 2, 4.0)
	var clr := interaction.on_color_pressed(logic, Color.TRANSPARENT, 4.5)
	assert_eq(clr.action, "paint_color")
	assert_eq(logic.colors[2], Color.TRANSPARENT)


# ---------------------------------------------------------------------------
# 5. Locked board & strict-mode strikes / failure
# ---------------------------------------------------------------------------

func test_locked_board_ignores_all_inputs() -> void:
	interaction.on_cell_selected(logic, 2, 1.0)
	assert_eq(interaction.selected_index, 2)

	var r_tap := interaction.on_cell_selected(logic, 3, 2.0, SudokuInteraction.INPUT_MODE_CELL_FIRST, true, true)
	assert_false(r_tap.handled)
	assert_eq(interaction.selected_index, 2, "Selection must not change while locked")

	var r_num := interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_CELL_FIRST, true)
	assert_false(r_num.handled)
	assert_eq(logic.current_grid[2], 0)

	var r_col := interaction.on_color_pressed(logic, SudokuInteraction.CELL_COLORS[1], 3.0, true)
	assert_false(r_col.handled)
	assert_eq(logic.colors[2], Color.TRANSPARENT)

	var r_erase := interaction.on_erase_pressed(logic, true)
	assert_false(r_erase.handled)


func test_strict_mode_strike_and_failure_transition() -> void:
	var strict_logic := _make_logic_9x9(true)
	strict_logic.strikes = SudokuLogic.FAIL_AT_STRIKES - 2
	interaction.on_cell_selected(strict_logic, 2, 1.0)  # solution[2] == 4

	var strike_res := interaction.on_number_pressed(strict_logic, 9, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_eq(strike_res.action, "place_strike")
	assert_eq(strike_res.strikes_added, 1)
	assert_false(strike_res.game_failed)
	assert_true(strike_res.play_error_feedback)
	assert_true(strike_res.update_strikes_display)
	assert_eq(strike_res.strike_cells.size(), 1)
	assert_eq(strict_logic.current_grid[2], 0)

	# Final strike fails the game
	var fail_res := interaction.on_number_pressed(strict_logic, 9, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_eq(fail_res.action, "place_strike")
	assert_true(fail_res.game_failed)
	assert_true(strict_logic.is_failed)


func test_strict_mode_multi_selection_stops_on_game_failed() -> void:
	var strict_logic := _make_logic_9x9(true)
	strict_logic.strikes = SudokuLogic.FAIL_AT_STRIKES - 1
	var red: Color = SudokuInteraction.CELL_COLORS[1]
	strict_logic.set_cell_color(2, red)  # solution[2] == 4
	strict_logic.set_cell_color(3, red)  # solution[3] == 6
	strict_logic.set_cell_color(5, red)  # solution[5] == 8

	# Double-tap red to multi-select [2, 3, 5]
	interaction.on_color_pressed(strict_logic, red, 1.0)
	interaction.on_color_pressed(strict_logic, red, 1.15)
	assert_eq(interaction.multi_selected_cells, [2, 3, 5])

	# Wrong digit 9 fails on cell 2 and must stop before piling strikes on cells 3 & 5
	var batch := interaction.on_number_pressed(strict_logic, 9, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_true(batch.game_failed)
	assert_eq(batch.strikes_added, 1, "Batch placement must stop immediately once game_failed")
	assert_eq(strict_logic.strikes, SudokuLogic.FAIL_AT_STRIKES)


func test_move_events_are_compatible_with_sudoku_replay_adapter() -> void:
	var adapter := SudokuReplayAdapter.new()
	var initial_state := {
		"grid_spec_id": "standard_9x9",
		"puzzle": PUZZLE_9X9.duplicate(),
	}
	var replay_board := adapter.setup_playback(initial_state) as SudokuBoard
	add_child_autofree(replay_board)
	adapter.reset_to_state(initial_state, replay_board)

	# Notes-mode move event must be filtered out by should_include_frame
	interaction.on_cell_selected(logic, 2, 1.0)
	interaction.toggle_notes_mode()
	var note_res := interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	var note_frame := {
		"input_event": {
			"type": note_res.move_events[0]["event_type"],
			"payload": note_res.move_events[0],
		},
	}
	assert_false(adapter.should_include_frame(note_frame),
		"Notes-mode number_input must be excluded from replay frames")

	# Normal placement move event must replay onto the exact cell index and value
	interaction.toggle_notes_mode()
	var place_res := interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	var place_frame := {
		"input_event": {
			"type": place_res.move_events[0]["event_type"],
			"payload": place_res.move_events[0],
		},
	}
	assert_true(adapter.should_include_frame(place_frame))
	adapter.apply_frame(place_frame, replay_board, true)
	assert_eq(replay_board.cells[2].value, 4,
		"SudokuReplayAdapter must replay SudokuInteraction number_input onto cell 2")


func test_sudoku_game_screen_delegates_input_to_interaction() -> void:
	var screen_script := load("res://scripts/sudoku/sudoku_game_screen.gd")
	assert_eq(screen_script.CELL_COLORS, SudokuInteraction.CELL_COLORS,
		"SudokuGameScreen.CELL_COLORS must remain accessible and match SudokuInteraction")
	assert_eq(screen_script.NEON_CELL_COLORS, SudokuInteraction.NEON_CELL_COLORS,
		"SudokuGameScreen.NEON_CELL_COLORS must remain accessible and match SudokuInteraction")

	var orig_input_mode = GameRulesRegistry.get_rule("sudoku", "input_mode")
	var orig_error_mode = GameRulesRegistry.get_rule("sudoku", "error_mode")
	var reduced := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	GameRulesRegistry.set_rule("sudoku", "input_mode", "cell_first")
	GameRulesRegistry.set_rule("sudoku", "error_mode", "free")

	var sudoku = load(Scenes.SUDOKU_GAME).instantiate()
	sudoku._suppress_auto_resume = true
	add_child_autofree(sudoku)
	sudoku._save_adapter = null
	sudoku.logic = _make_logic_9x9(false)
	sudoku.board.configure_for_spec(sudoku.logic.spec)
	sudoku._load_board_from_logic()

	# Select empty cell 2, toggle notes, add pencil mark 4, then place 4 and erase
	sudoku._on_cell_selected(2)
	assert_eq(sudoku.interaction.selected_index, 2)
	assert_eq(sudoku.board.selected_index, 2)

	sudoku._on_notes_pressed()
	assert_true(sudoku.notes_mode)
	assert_true(sudoku.interaction.notes_mode)
	assert_true(sudoku.notes_button.button_pressed)
	assert_true(sudoku.color_container.visible)

	sudoku._on_number_pressed(4)
	assert_eq(sudoku.logic.pencil_marks[2], [4])
	assert_eq(sudoku.board.cells[2].pencil_marks, [4])

	sudoku._on_notes_pressed()
	assert_false(sudoku.notes_mode)
	assert_false(sudoku.color_container.visible, "Hidden swatches must not receive taps")

	sudoku._on_number_pressed(4)
	assert_eq(sudoku.logic.current_grid[2], 4)
	assert_eq(sudoku.board.cells[2].value, 4)
	assert_eq(sudoku.get_node("%ProgressMeter").value, 31.0)
	var cell: SudokuCell = sudoku.board.cells[2]
	cell._fold._tweens[0].custom_step(0.065)
	var mid: float = cell._fold.poses[0].amount
	assert_between(mid, 0.01, 0.99)
	sudoku._on_undo_pressed()
	assert_eq(cell.pencil_marks, [4])
	assert_eq(cell.value, 0)
	assert_eq(cell._fold.poses[0].amount, mid)
	cell._fold._tweens[0].custom_step(0.05)
	assert_lt(cell._fold.poses[0].amount, mid)
	sudoku._on_redo_pressed()
	assert_eq(cell.value, 4)
	assert_true(cell.pencil_marks.is_empty())

	sudoku._on_erase_pressed()
	assert_true(cell._fold.poses.is_empty())
	assert_eq(sudoku.logic.current_grid[2], 0)
	assert_eq(sudoku.board.cells[2].value, 0)
	assert_eq(sudoku.get_node("%ProgressMeter").value, 30.0)

	GameRulesRegistry.set_rule("sudoku", "input_mode", orig_input_mode)
	GameRulesRegistry.set_rule("sudoku", "error_mode", orig_error_mode)
	PlatformSettings.reduce_motion = reduced


func test_apply_hint_fits_the_full_action_row_on_a_short_phone() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 568)
	add_child_autofree(viewport)
	var old_mode = GameRulesRegistry.get_rule("sudoku", "error_mode")
	var mirrored := PlatformSettings.mirror_controls
	var timer := PlatformSettings.show_timer
	PlatformSettings.show_timer = false
	GameRulesRegistry.set_rule("sudoku", "error_mode", "free")
	var screen = load(Scenes.SUDOKU_GAME).instantiate()
	screen._suppress_auto_resume = true
	viewport.add_child(screen)
	screen._save_adapter = null
	screen._setup_game(logic.serialize())
	screen.notes_button.pressed.emit()
	var hint: Button = screen.hint_button
	assert_eq(hint.text, "Apply hint")
	assert_true(screen.erase_button.visible)
	for mirror in [false, true]:
		PlatformSettings.mirror_controls = mirror
		PlatformSettings.settings_changed.emit()
		await wait_process_frames(3)
		assert_eq(hint.position.x < screen.undo_button.position.x, mirror)
		for button: Button in screen.get_node("%Actions").get_children():
			assert_true(viewport.get_visible_rect().encloses(button.get_global_rect()), button.text)
			assert_gte(button.get_global_rect().size.x, 44.0, button.text)
		hint.pressed.emit()
	assert_eq(screen.logic.hints_used, 1)
	assert_true(hint.disabled)
	PlatformSettings.show_timer = timer
	PlatformSettings.mirror_controls = mirrored
	PlatformSettings.settings_changed.emit()
	GameRulesRegistry.set_rule("sudoku", "error_mode", old_mode)


func test_mini_keypad_keeps_number_and_layout_when_toggling_notes_and_pausing() -> void:
	var old_mode = GameRulesRegistry.get_rule("sudoku", "input_mode")
	GameRulesRegistry.set_rule("sudoku", "input_mode", "number_first")
	var screen = load(Scenes.SUDOKU_GAME).instantiate()
	screen._suppress_auto_resume = true
	add_child_autofree(screen)
	screen.rule_set = SudokuVariants.MINI
	screen._setup_game(_make_logic_6x6().serialize())
	await wait_process_frames(3)
	assert_eq(screen.number_container.get_child_count(), 6)
	var keys: Rect2 = screen.number_container.get_global_rect()
	var two: Button = screen.number_container.get_child(1)
	two.pressed.emit()
	assert_true(two.button_pressed)
	screen.notes_button.pressed.emit()
	await wait_process_frames(3)
	assert_eq(screen.number_container.get_global_rect(), keys)
	assert_true(screen.color_container.visible)
	screen.pause_button.pressed.emit()
	assert_true(two.disabled)
	assert_false(screen.color_container.visible)
	screen._on_number_pressed(5)
	assert_eq(screen.interaction.selected_number, 2)
	screen.pause_button.pressed.emit()
	assert_true(two.button_pressed)
	assert_false(two.disabled)
	assert_true(screen.color_container.visible)
	GameRulesRegistry.set_rule("sudoku", "input_mode", old_mode)


func test_custom_palette_recolors_the_live_board_and_keypad_without_resetting_notes() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	AppTheme.set_theme_mode("neon")
	var screen = load(Scenes.SUDOKU_GAME).instantiate()
	screen._suppress_auto_resume = true
	add_child_autofree(screen)
	screen._setup_game(_make_logic_9x9(true).serialize())
	screen._on_notes_pressed()
	var key: Button = screen.number_container.get_child(0)
	var board: SudokuBoard = screen.board
	var accent := Color(1.6, 1.1, 0.1)
	var secondary := Color(0.1, 1.4, 0.5)
	var index := palette.add_custom_palette("Sudoku test", Color("160924"), accent, secondary, Color.RED)
	palette.active_custom_palette_index = index
	AppTheme.set_theme_mode("custom")
	assert_eq(board._surface.get_shader_parameter("neon_rim"), accent)
	assert_eq(key.get_theme_color("font_color"), accent)
	assert_eq(screen.hint_button.get_theme_color("font_color"), secondary)
	assert_eq(screen.get_node("%TimerLabel").get_theme_color("font_color"), secondary)
	assert_eq(screen.get_node("%Progress").get_theme_color("font_color"), accent)
	screen.logic.strikes = 1
	screen._update_number_completion()
	assert_eq(screen.get_node("%ProgressDetail").get_theme_color("font_color"), Color.RED)
	assert_true(screen.notes_button.button_pressed)
	assert_true(screen.color_container.visible)
	AppTheme.set_theme_mode("light")
	assert_eq(screen.get_node("%ProgressDetail").get_theme_color("font_color"), Color.WHITE)
	assert_false(board._surface.get_shader_parameter("neon"))
	assert_ne(key.get_theme_color("font_color"), accent)
	palette.remove_custom_palette(index)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


# ---------------------------------------------------------------------------
# 6. Mini 6×6 & Anti-Knight / Killer constraint conflict reporting
# ---------------------------------------------------------------------------

func test_mini_6x6_bounds_and_same_number_double_tap() -> void:
	var mini := _make_logic_6x6(false)
	assert_eq(mini.grid_cells, 36)
	assert_eq(mini.spec.sym_max, 6)

	# Out-of-bounds cell index rejected
	var oob_cell := interaction.on_cell_selected(mini, 36, 1.0)
	assert_false(oob_cell.handled)

	# Select empty cell 1 (solution[1] == 2)
	var tap := interaction.on_cell_selected(mini, 1, 1.0)
	assert_true(tap.handled)

	# Digits 7..9 rejected for Mini 6×6
	for invalid_num in [7, 8, 9]:
		var rejected := interaction.on_number_pressed(mini, invalid_num, SudokuInteraction.INPUT_MODE_CELL_FIRST)
		assert_false(rejected.handled, "Mini 6×6 must reject digit %d" % invalid_num)
	assert_eq(mini.current_grid[1], 0)

	# Valid digit 2 succeeds
	var placed := interaction.on_number_pressed(mini, 2, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_true(placed.handled)
	assert_eq(placed.action, "place_number")
	assert_eq(mini.current_grid[1], 2)

	# Double-tap on cell 1 selects all 2s across the 36-cell Mini grid
	interaction.on_cell_selected(mini, 1, 2.0)
	var dbl := interaction.on_cell_selected(mini, 1, 2.15)
	assert_eq(dbl.action, "multi_select_number")
	for idx: int in interaction.multi_selected_cells:
		assert_lt(idx, 36)
		assert_eq(mini.current_grid[idx], 2)
	assert_true(1 in interaction.multi_selected_cells)


func test_anti_knight_constraint_conflicts_reported_through_coordinator() -> void:
	# Cell 0 is given 5 (row 0, col 0). Knight's moves from (0,0) are (1,2)=11 and (2,1)=19.
	# Cell 11 is empty (puzzle[11] == 0). Placing 5 at cell 11 conflicts with cell 0!
	logic.constraints.append(AntiKnightConstraint.new())

	interaction.on_cell_selected(logic, 11, 1.0)
	var res := interaction.on_number_pressed(logic, 5, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	assert_true(res.handled)
	assert_eq(res.action, "place_number")
	assert_true(0 in res.constraint_conflicts,
		"Placing 5 a knight's move from cell 0 must report cell 0 in constraint_conflicts")
	assert_true(res.refresh_constraint_errors)

	# Free-mode error calculation flags non-given conflicting cell 11 (and excludes given cell 0)
	var free_errors := SudokuInteraction.compute_constraint_error_cells(logic, "free")
	assert_true(11 in free_errors, "Non-given conflicting cell 11 must be flagged in free mode")
	assert_false(0 in free_errors, "Given cell 0 must not be flagged as user error")

	# Strict mode returns no persistent free-mode error cells
	assert_eq(SudokuInteraction.compute_constraint_error_cells(logic, "strict"), [])


func test_killer_constraint_error_cells_for_duplicate_and_wrong_sum() -> void:
	logic.is_killer = true
	var cages: Array = [
		{"cells": [2, 3], "sum": 10},  # Empty cells in PUZZLE_9X9
		{"cells": [5, 6], "sum": 17},  # Empty cells in PUZZLE_9X9
	]
	var killer := KillerConstraint.new(cages)
	logic.constraints.append(killer)

	# Wrong sum in cage [2, 3]: 4 + 5 = 9 != 10
	logic.current_grid[2] = 4
	logic.current_grid[3] = 5
	# Duplicate in cage [5, 6]: 8 + 8
	logic.current_grid[5] = 8
	logic.current_grid[6] = 8

	var errors := SudokuInteraction.compute_constraint_error_cells(logic, "free", killer)
	assert_true(2 in errors and 3 in errors, "Wrong-sum cage cells must be flagged")
	assert_true(5 in errors and 6 in errors, "Duplicate-digit cage cells must be flagged")
	assert_eq(SudokuInteraction.compute_constraint_error_cells(logic, "strict", killer), [])


# ---------------------------------------------------------------------------
# 7. Reset clears all selection, color, notes, filter, and double-tap state
# ---------------------------------------------------------------------------

func test_reset_clears_all_interaction_state() -> void:
	var red: Color = SudokuInteraction.CELL_COLORS[1]
	interaction.toggle_notes_mode()
	interaction.on_number_pressed(logic, 4, SudokuInteraction.INPUT_MODE_NUMBER_FIRST)
	interaction.on_cell_selected(logic, 2, 1.0, SudokuInteraction.INPUT_MODE_CELL_FIRST)
	interaction.on_color_pressed(logic, red, 1.1)
	interaction.on_color_pressed(logic, red, 1.2)
	interaction.show_row_col_box = true
	interaction.filter_number = 4
	interaction.filter_color = red

	interaction.reset()

	assert_eq(interaction.selected_index, -1)
	assert_eq(interaction.selected_number, 0)
	assert_false(interaction.notes_mode)
	assert_eq(interaction.multi_selected_color, Color.TRANSPARENT)
	assert_true(interaction.multi_selected_cells.is_empty())
	assert_eq(interaction.last_cell_pressed, -1)
	assert_eq(interaction.last_cell_press_time, 0.0)
	assert_eq(interaction.last_color_pressed, Color.TRANSPARENT)
	assert_eq(interaction.last_color_press_time, 0.0)
	assert_false(interaction.show_row_col_box)
	assert_eq(interaction.filter_number, 0)
	assert_eq(interaction.filter_color, Color.TRANSPARENT)

	# Verify stale double-tap cannot fire immediately after reset
	var post_reset := interaction.on_cell_selected(logic, 2, 1.25)
	assert_eq(post_reset.action, "select_cell", "Tap after reset must be treated as a single tap")
