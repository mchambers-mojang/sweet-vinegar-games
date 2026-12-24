extends GutTest

## Contract tests for SudokuReplayAdapter — Standard 9x9 and Mini 6x6 parity
## across setup_playback, reset_to_state, apply_frame, should_include_frame,
## and get_visual_event_types.

var _adapter: SudokuReplayAdapter


func _make_frame(event_type: String, payload: Dictionary = {}) -> Dictionary:
	return {"input_event": {"type": event_type, "payload": payload}}


func _make_puzzle(cell_count: int, givens: Dictionary = {}) -> Array:
	var puzzle: Array = []
	puzzle.resize(cell_count)
	puzzle.fill(0)
	for idx in givens.keys():
		puzzle[int(idx)] = int(givens[idx])
	return puzzle


func _make_initial_state(spec_id: String, givens: Dictionary = {}) -> Dictionary:
	var spec := SudokuGridSpec.from_id(spec_id)
	return {
		"grid_spec_id": spec_id,
		"puzzle": _make_puzzle(spec.cell_count, givens),
	}


func _create_board(initial_state: Dictionary) -> SudokuBoard:
	var visual := _adapter.setup_playback(initial_state)
	var board := visual as SudokuBoard
	board.size = Vector2(360, 360)
	add_child_autofree(board)
	_adapter.reset_to_state(initial_state, board)
	return board


func before_each() -> void:
	_adapter = SudokuReplayAdapter.new()


# ---------------------------------------------------------------------------
# setup_playback & get_initial_state
# ---------------------------------------------------------------------------

func test_setup_playback_defaults_to_standard_9x9_for_legacy_state() -> void:
	var visual := _adapter.setup_playback({})
	assert_not_null(visual)
	assert_true(visual is SudokuBoard, "setup_playback must return a SudokuBoard")
	var board := visual as SudokuBoard
	assert_eq(board.spec.id, "standard_9x9")
	assert_eq(board.spec.cell_count, 81)
	visual.free()


func test_setup_playback_configures_standard_9x9() -> void:
	var board := _create_board(_make_initial_state("standard_9x9"))
	assert_eq(board.spec.id, "standard_9x9")
	assert_eq(board.cells.size(), 81)


func test_setup_playback_configures_mini_6x6() -> void:
	var board := _create_board(_make_initial_state("mini_6x6"))
	assert_eq(board.spec.id, "mini_6x6")
	assert_eq(board.cells.size(), 36)


func test_get_initial_state_extracts_deep_copy() -> void:
	var init_state := _make_initial_state("mini_6x6", {0: 4})
	var replay := {"header": {"initial_state": init_state}}
	var extracted := _adapter.get_initial_state(replay)
	assert_eq(extracted["grid_spec_id"], "mini_6x6")
	(extracted["puzzle"] as Array)[0] = 0
	assert_eq((init_state["puzzle"] as Array)[0], 4, "get_initial_state must return an independent copy")


# ---------------------------------------------------------------------------
# reset_to_state — Standard 9x9 & Mini 6x6
# ---------------------------------------------------------------------------

func test_reset_to_state_loads_standard_9x9_puzzle_and_clears_edits_for_backward_scrub() -> void:
	var init_state := _make_initial_state("standard_9x9", {0: 5, 40: 9, 80: 3})
	var board := _create_board(init_state)

	assert_eq(board.cells[0].value, 5)
	assert_true(board.cells[0].is_given)
	assert_eq(board.cells[40].value, 9)
	assert_true(board.cells[40].is_given)
	assert_eq(board.cells[1].value, 0)
	assert_false(board.cells[1].is_given)

	# Simulate forward playback mutations then scrub backward.
	board.cells[1].set_value(7)
	board.select_cell(1)
	_adapter.reset_to_state(init_state, board)

	assert_eq(board.cells[1].value, 0, "Non-given cell must reset to 0 on backward scrub")
	assert_eq(board.cells[0].value, 5, "Given cell must be preserved")
	assert_true(board.cells[0].is_given)
	assert_eq(board.selected_index, -1)


func test_reset_to_state_loads_mini_6x6_puzzle_and_clears_edits() -> void:
	var init_state := _make_initial_state("mini_6x6", {0: 6, 17: 2, 35: 1})
	var board := _create_board(init_state)

	assert_eq(board.spec.id, "mini_6x6")
	assert_eq(board.cells.size(), 36)
	assert_eq(board.cells[0].value, 6)
	assert_true(board.cells[0].is_given)
	assert_eq(board.cells[35].value, 1)
	assert_true(board.cells[35].is_given)

	board.cells[2].set_value(4)
	_adapter.reset_to_state(init_state, board)
	assert_eq(board.cells[2].value, 0)
	assert_eq(board.cells[17].value, 2)


func test_reset_to_state_reconfigures_board_when_spec_changes() -> void:
	var board := _create_board(_make_initial_state("standard_9x9", {0: 8}))
	assert_eq(board.cells.size(), 81)

	var mini_state := _make_initial_state("mini_6x6", {3: 5})
	_adapter.reset_to_state(mini_state, board)
	assert_eq(board.spec.id, "mini_6x6")
	assert_eq(board.cells.size(), 36)
	assert_eq(board.cells[3].value, 5)
	assert_true(board.cells[3].is_given)


func test_pre_sized_replay_hits_the_same_cells_after_resize_and_mini_switch() -> void:
	var board := _create_board(_make_initial_state("standard_9x9"))
	assert_gt(board.cells[0].size.x, 0.0)
	board.size = Vector2(592, 358)
	_adapter.reset_to_state(_make_initial_state("mini_6x6"), board)
	var last := board.cells[35]
	assert_eq(last.box, 5, "Mini has three bands of two boxes")
	assert_eq(board.debug_screen_to_grid(last.get_global_rect().get_center()), Vector2i(5, 5))
	assert_eq(board.debug_screen_to_grid(board.global_position + Vector2(10, 180)), Vector2i(-1, -1))


func test_killer_preview_draws_only_outer_cage_edges_and_can_clear_them() -> void:
	var data := _make_initial_state("standard_9x9")
	data.current_grid = data.puzzle.duplicate()
	data.is_killer = true
	data.killer_cages = [{"cells": [1, 0, 9], "sum": 12}, {"cells": [2, 11], "sum": 9}]
	var board := _create_board(data)
	_adapter.show_saved_board(data, board)
	assert_eq(board.cells[0].cage_anchor_sum, 12)
	assert_false(board.cells[0].cage_edges[SIDE_BOTTOM])
	assert_false(board.cells[0].cage_edges[SIDE_RIGHT])
	assert_true(board.cells[1].cage_edges[SIDE_RIGHT])
	assert_true(board.cells[2].cage_edges[SIDE_LEFT])
	board.set_cages([])
	assert_false(board.cells[1].cage_edges.has(true))
	assert_eq(board.cells[0].cage_anchor_sum, 0)


func test_reset_to_state_ignores_mismatched_puzzle_length() -> void:
	var board := _create_board(_make_initial_state("standard_9x9", {0: 4}))
	_adapter.reset_to_state({"grid_spec_id": "standard_9x9", "puzzle": [1, 2, 3]}, board)
	assert_eq(board.cells[0].value, 4, "Short puzzle payload must not corrupt loaded cells")


# ---------------------------------------------------------------------------
# apply_frame — number_input & hint_pressed (Standard 9x9 and Mini 6x6)
# ---------------------------------------------------------------------------

func test_apply_frame_number_input_sets_value_and_respects_suppress_effects() -> void:
	var board := _create_board(_make_initial_state("standard_9x9", {0: 5}))

	_adapter.apply_frame(_make_frame("number_input", {"index": 1, "number": 8}), board, false)
	assert_eq(board.cells[1].value, 8)
	assert_eq(board.selected_index, 1, "Normal playback should select the updated cell")

	_adapter.apply_frame(_make_frame("number_input", {"index": 2, "number": 9}), board, true)
	assert_eq(board.cells[2].value, 9)
	assert_eq(board.selected_index, 1, "suppress_effects=true must skip cell selection highlight")


func test_apply_frame_hint_pressed_reads_value_key_on_standard_9x9() -> void:
	var board := _create_board(_make_initial_state("standard_9x9", {0: 5}))

	_adapter.apply_frame(_make_frame("hint_pressed", {"index": 10, "value": 9}), board, false)
	assert_eq(board.cells[10].value, 9)
	assert_eq(board.selected_index, 10)

	_adapter.apply_frame(_make_frame("hint_pressed", {"index": 11, "value": 4}), board, true)
	assert_eq(board.cells[11].value, 4)
	assert_eq(board.selected_index, 10)


func test_apply_frame_mini_6x6_number_input_hint_and_bounds() -> void:
	var board := _create_board(_make_initial_state("mini_6x6", {0: 3}))

	_adapter.apply_frame(_make_frame("number_input", {"index": 1, "number": 6}), board, false)
	assert_eq(board.cells[1].value, 6)
	assert_eq(board.selected_index, 1)

	_adapter.apply_frame(_make_frame("hint_pressed", {"index": 35, "value": 2}), board, false)
	assert_eq(board.cells[35].value, 2)
	assert_eq(board.selected_index, 35)

	# Value > 6 (sym_max for Mini 6x6) and index >= 36 must be ignored.
	_adapter.apply_frame(_make_frame("number_input", {"index": 2, "number": 7}), board, false)
	assert_eq(board.cells[2].value, 0, "Mini 6x6 must reject values above sym_max (6)")

	_adapter.apply_frame(_make_frame("number_input", {"index": 36, "number": 4}), board, false)
	assert_eq(board.selected_index, 35, "Mini 6x6 must ignore index >= 36")


func test_apply_frame_does_not_overwrite_given_cell() -> void:
	var board := _create_board(_make_initial_state("standard_9x9", {0: 5}))

	_adapter.apply_frame(_make_frame("number_input", {"index": 0, "number": 9}), board, false)
	_adapter.apply_frame(_make_frame("hint_pressed", {"index": 0, "value": 7}), board, false)

	assert_eq(board.cells[0].value, 5, "Given cells must never be overwritten during replay")
	assert_eq(board.selected_index, -1)


func test_apply_frame_ignores_invalid_indices_and_numbers() -> void:
	var board := _create_board(_make_initial_state("standard_9x9"))

	_adapter.apply_frame(_make_frame("number_input", {"index": -1, "number": 5}), board, false)
	_adapter.apply_frame(_make_frame("number_input", {"index": 81, "number": 5}), board, false)
	_adapter.apply_frame(_make_frame("number_input", {"index": 3, "number": 0}), board, false)
	_adapter.apply_frame(_make_frame("number_input", {"index": 3, "number": 10}), board, false)
	_adapter.apply_frame(_make_frame("hint_pressed", {"index": 4, "value": 0}), board, false)

	assert_eq(board.cells[3].value, 0)
	assert_eq(board.cells[4].value, 0)
	assert_eq(board.selected_index, -1)


# ---------------------------------------------------------------------------
# should_include_frame & get_visual_event_types
# ---------------------------------------------------------------------------

func test_should_include_frame_filters_notes_mode_and_accepts_placements_and_hints() -> void:
	assert_true(
		_adapter.should_include_frame(_make_frame("number_input", {"index": 1, "number": 4, "notes_mode": false})),
		"Regular placement with notes_mode=false must be included"
	)
	assert_true(
		_adapter.should_include_frame(_make_frame("number_input", {"index": 1, "number": 4})),
		"Legacy placement without notes_mode key must be included"
	)
	assert_false(
		_adapter.should_include_frame(_make_frame("number_input", {"index": 1, "number": 4, "notes_mode": true})),
		"Notes-mode number_input must be excluded"
	)
	assert_true(
		_adapter.should_include_frame(_make_frame("hint_pressed", {"index": 2, "value": 7})),
		"hint_pressed must be included"
	)


func test_get_visual_event_types_exact_and_consistent() -> void:
	var visual_types := _adapter.get_visual_event_types()
	assert_eq(Array(visual_types), ["number_input", "hint_pressed"])
	var sample_payloads := {
		"number_input": {"index": 1, "number": 5, "notes_mode": false},
		"hint_pressed": {"index": 2, "value": 8},
	}
	for event_type in visual_types:
		assert_true(
			_adapter.should_include_frame(_make_frame(event_type, sample_payloads[event_type])),
			"Every visual event type must pass should_include_frame(): %s" % event_type
		)
