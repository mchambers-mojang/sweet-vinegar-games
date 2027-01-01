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


# ---------------------------------------------------------------------------
# Mode markers — Killer, X, Thermo, Kropki, combined variants, and cleanup
# ---------------------------------------------------------------------------

func test_killer_replay_applies_cages_after_json_roundtrip_and_scrub() -> void:
	var raw_state := _make_initial_state("standard_9x9", {0: 5})
	raw_state["rule_set"] = SudokuVariants.KILLER
	raw_state["is_killer"] = true
	raw_state["killer_cages"] = [
		{"cells": [1, 0, 9], "sum": 12},
		{"cells": [2, 11], "sum": 9},
	]
	# Round-trip through JSON so numeric indices/sums become floats, matching disk replays.
	var json_state: Dictionary = JSON.parse_string(JSON.stringify(raw_state))
	var board := _create_board(json_state)

	assert_eq(board.cells[0].cage_anchor_sum, 12)
	assert_eq(board.cells[2].cage_anchor_sum, 9)
	assert_false(board.cells[0].cage_edges[SIDE_BOTTOM])
	assert_false(board.cells[0].cage_edges[SIDE_RIGHT])
	assert_true(board.cells[1].cage_edges[SIDE_RIGHT])
	assert_true(board.cells[2].cage_edges[SIDE_LEFT])

	# Scrubbing backward must preserve Killer cages while clearing player placements.
	_adapter.apply_frame(_make_frame("number_input", {"index": 1, "number": 4}), board, false)
	assert_eq(board.cells[1].value, 4)
	_adapter.reset_to_state(json_state, board)
	assert_eq(board.cells[1].value, 0)
	assert_eq(board.cells[0].cage_anchor_sum, 12)
	assert_true(board.cells[1].cage_edges[SIDE_RIGHT])


func test_legacy_killer_replay_recovers_cages_from_seed_and_rejects_mismatch() -> void:
	var gen_seed := 424242
	var generated: Dictionary = KillerSudokuGenerator.new().generate(0, gen_seed)
	assert_false(generated.is_empty(), "Expected deterministic Killer puzzle for test seed")

	var legacy_replay: Dictionary = JSON.parse_string(JSON.stringify({
		"header": {
			"seed": gen_seed,
			"initial_state": {
				"difficulty": generated["difficulty"],
				"generation_difficulty": 0,
				"puzzle": generated["puzzle"],
				"rule_set": SudokuVariants.KILLER,
				"grid_spec_id": "standard_9x9",
			},
		},
	}))

	var extracted := _adapter.get_initial_state(legacy_replay)
	assert_true(extracted.get("is_killer", false), "Legacy Killer replay should recover is_killer")
	var cages: Array = extracted.get("killer_cages", [])
	assert_eq(cages.size(), (generated["cages"] as Array).size(), "Recovered cage count must match generated cages")

	var board := _create_board(extracted)
	var sum_count := 0
	for cell in board.cells:
		if cell.cage_anchor_sum > 0:
			sum_count += 1
	assert_eq(sum_count, cages.size(), "Every recovered Killer cage must render a sum badge")

	# Mismatched puzzle must not attach cages from another seed.
	var mismatched_puzzle: Array = (generated["puzzle"] as Array).duplicate()
	mismatched_puzzle[0] = 1 if int(mismatched_puzzle[0]) != 1 else 2
	legacy_replay["header"]["initial_state"]["puzzle"] = mismatched_puzzle
	var bad_extracted := _adapter.get_initial_state(legacy_replay)
	assert_false(bad_extracted.has("killer_cages"), "Mismatched puzzle must not recover wrong Killer cages")


func test_variant_replay_applies_x_thermo_and_kropki_markers_after_json_roundtrip() -> void:
	var rules := SudokuVariants.X | SudokuVariants.THERMO | SudokuVariants.KROPKI
	var raw_state := _make_initial_state("standard_9x9")
	raw_state["rule_set"] = rules
	raw_state["variant_clues"] = {
		"thermos": [[0, 1, 10]],
		"dots": [[3, 4, KropkiConstraint.WHITE], [12, 21, KropkiConstraint.BLACK]],
	}
	var json_state: Dictionary = JSON.parse_string(JSON.stringify(raw_state))
	var board := _create_board(json_state)

	assert_true(board.cells[0].show_diagonals, "X mode must enable diagonal markers")
	assert_eq(board.cells[0].thermo_in, Vector2.ZERO, "Thermo bulb has no incoming edge")
	assert_eq(board.cells[0].thermo_out, Vector2(1, 0), "Thermo bulb points right to cell 1")
	assert_eq(board.cells[1].thermo_in, Vector2(-1, 0))
	assert_eq(board.cells[1].thermo_out, Vector2(0, 1))
	assert_eq(board.cells[10].thermo_in, Vector2(0, -1))
	assert_eq(board.cells[10].thermo_out, Vector2.ZERO)
	assert_eq(board.cells[3].dots[SIDE_RIGHT], KropkiConstraint.WHITE)
	assert_eq(board.cells[4].dots[SIDE_LEFT], KropkiConstraint.WHITE)
	assert_eq(board.cells[12].dots[SIDE_BOTTOM], KropkiConstraint.BLACK)
	assert_eq(board.cells[21].dots[SIDE_TOP], KropkiConstraint.BLACK)


func test_reset_to_state_clears_stale_mode_markers_when_switching_modes() -> void:
	var killer_state := _make_initial_state("standard_9x9")
	killer_state["rule_set"] = SudokuVariants.KILLER
	killer_state["is_killer"] = true
	killer_state["killer_cages"] = [{"cells": [0, 1], "sum": 7}]

	var variant_state := _make_initial_state("standard_9x9")
	variant_state["rule_set"] = SudokuVariants.X | SudokuVariants.THERMO | SudokuVariants.KROPKI
	variant_state["variant_clues"] = {
		"thermos": [[0, 1]],
		"dots": [[2, 3, KropkiConstraint.WHITE]],
	}

	var standard_state := _make_initial_state("standard_9x9")
	standard_state["rule_set"] = SudokuVariants.STANDARD

	# Start in Killer -> switch to X+Thermo+Kropki -> cages must clear and variant clues apply.
	var board := _create_board(killer_state)
	assert_eq(board.cells[0].cage_anchor_sum, 7)
	assert_true(board.cells[0].cage_edges.has(true))

	_adapter.reset_to_state(variant_state, board)
	assert_eq(board.cells[0].cage_anchor_sum, 0, "Switching out of Killer must clear cage sums")
	assert_false(board.cells[0].cage_edges.has(true), "Switching out of Killer must clear cage edges")
	assert_true(board.cells[0].show_diagonals)
	assert_eq(board.cells[0].thermo_out, Vector2(1, 0))
	assert_eq(board.cells[2].dots[SIDE_RIGHT], KropkiConstraint.WHITE)

	# Switch to Standard -> variant clues must clear.
	_adapter.reset_to_state(standard_state, board)
	assert_false(board.cells[0].show_diagonals, "Switching to Standard must clear X diagonals")
	assert_eq(board.cells[0].thermo_out, Vector2.ZERO, "Switching to Standard must clear thermos")
	assert_eq(board.cells[2].dots[SIDE_RIGHT], 0, "Switching to Standard must clear Kropki dots")


func test_sudoku_logic_serialize_killer_cages_returns_independent_copy() -> void:
	var logic := SudokuLogic.new()
	logic.is_killer = true
	logic.killer_cages = [{"cells": [0, 1], "sum": 9}]
	var serialized := logic.serialize_killer_cages()
	assert_eq(serialized.size(), 1)
	assert_eq(serialized[0]["sum"], 9)
	(serialized[0]["cells"] as Array).append(2)
	assert_eq((logic.killer_cages[0]["cells"] as Array).size(), 2, "Mutating serialized cages must not mutate logic")


func test_invalid_killer_cages_clear_stale_cages_without_crashing() -> void:
	var valid_killer := _make_initial_state("standard_9x9")
	valid_killer["rule_set"] = SudokuVariants.KILLER
	valid_killer["is_killer"] = true
	valid_killer["killer_cages"] = [{"cells": [0, 1], "sum": 7}]
	var board := _create_board(valid_killer)
	assert_eq(board.cells[0].cage_anchor_sum, 7)

	var invalid_killer := _make_initial_state("standard_9x9")
	invalid_killer["rule_set"] = SudokuVariants.KILLER
	invalid_killer["is_killer"] = true
	invalid_killer["killer_cages"] = [{"cells": [0, 81], "sum": 7}]
	_adapter.reset_to_state(invalid_killer, board)
	assert_eq(board.cells[0].cage_anchor_sum, 0, "Invalid cages must not leave stale Killer sums behind")
	assert_false(board.cells[0].cage_edges.has(true), "Invalid cages must not leave stale Killer edges behind")


func test_replay_system_backfills_killer_cages_for_legacy_in_progress_save() -> void:
	var replay_script := preload("res://scripts/autoload/replay_system.gd")
	var tmp_dir := "user://test_sudoku_killer_backfill_%d/" % Time.get_ticks_usec()
	var recorder: Node = replay_script.new()
	recorder.active_replay_path = tmp_dir + "active_replay.json"
	recorder.replays_dir = tmp_dir + "replays"
	recorder.index_path = tmp_dir + "replays_index.json"
	recorder.legacy_replays_path = tmp_dir + "replays.json"
	add_child_autofree(recorder)

	var replay_id: String = recorder.start_session("sudoku", 1234, {
		"difficulty": 0,
		"generation_difficulty": 0,
		"puzzle": _make_puzzle(81),
		"rule_set": SudokuVariants.KILLER,
		"grid_spec_id": "standard_9x9",
	}, {})
	recorder.flush_active_replay()

	var cages := [{"cells": [0, 1], "sum": 11}]
	var save_data := {
		"replay_id": replay_id,
		"random_seed": 1234,
		"is_killer": true,
		"killer_cages": cages,
	}
	assert_true(recorder.resume_session("sudoku", save_data))
	var completed: Dictionary = recorder.finish_session("win", 0, 10.0)
	var init_state: Dictionary = completed["header"]["initial_state"]
	assert_true(init_state.get("is_killer", false), "Legacy in-progress Killer save should backfill is_killer")
	assert_eq((init_state.get("killer_cages", []) as Array).size(), 1, "Legacy in-progress Killer save should backfill killer_cages")

	var dir := DirAccess.open(tmp_dir)
	if dir != null:
		for fname in dir.get_files():
			DirAccess.remove_absolute(tmp_dir + fname)
		DirAccess.remove_absolute(tmp_dir)
