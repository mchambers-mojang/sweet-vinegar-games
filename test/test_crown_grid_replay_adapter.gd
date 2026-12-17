extends GutTest

## Contract tests for CrownGridReplayAdapter — setup_playback, reset_to_state,
## apply_frame, should_include_frame, and get_visual_event_types parity.

const CELL_EMPTY := CrownGridLogic.CELL_EMPTY
const CELL_EXCLUDED := CrownGridLogic.CELL_EXCLUDED
const CELL_CROWN := CrownGridLogic.CELL_CROWN

var _adapter: CrownGridReplayAdapter
var _board: CrownGridBoard


func _make_frame(event_type: String, payload: Dictionary = {}) -> Dictionary:
	return {"input_event": {"type": event_type, "payload": payload}}


func _make_column_regions_array(n: int = 6) -> Array:
	var regions: Array = []
	for i in range(n * n):
		regions.append(i % n)
	return regions


func _make_initial_state(n: int = 6) -> Dictionary:
	return {
		"size": n,
		"regions": _make_column_regions_array(n),
	}


func before_each() -> void:
	_adapter = CrownGridReplayAdapter.new()
	var visual: Control = _adapter.setup_playback(_make_initial_state())
	_board = visual as CrownGridBoard
	_board.size = Vector2(360, 360)
	add_child_autofree(_board)
	_adapter.reset_to_state(_make_initial_state(), _board)


# ---------------------------------------------------------------------------
# setup_playback & get_initial_state
# ---------------------------------------------------------------------------

func test_setup_playback_returns_crown_grid_board() -> void:
	var visual := _adapter.setup_playback({})
	assert_not_null(visual)
	assert_true(visual is CrownGridBoard, "setup_playback must return a CrownGridBoard")
	visual.free()


func test_get_initial_state_extracts_deep_copy() -> void:
	var init_state := _make_initial_state(6)
	var replay := {"header": {"initial_state": init_state}}
	var extracted := _adapter.get_initial_state(replay)
	assert_eq(extracted["size"], 6)
	(extracted["regions"] as Array)[0] = 5
	assert_eq((init_state["regions"] as Array)[0], 0, "get_initial_state must return an independent copy")


# ---------------------------------------------------------------------------
# reset_to_state
# ---------------------------------------------------------------------------

func test_reset_to_state_from_array_regions() -> void:
	assert_eq(_board.grid_size, 6)
	assert_eq(_board.region_map.size(), 36)
	assert_eq(_board.region_map[0], 0)
	assert_eq(_board.region_map[5], 5)
	assert_eq(_board.cell_states.size(), 36)
	for i in range(36):
		assert_eq(_board.cell_states[i], CELL_EMPTY)


func test_reset_to_state_from_packed_int32_array_regions() -> void:
	var packed := PackedInt32Array()
	for i in range(49):
		packed.append(i % 7)
	_adapter.reset_to_state({"size": 7, "regions": packed}, _board)
	assert_eq(_board.grid_size, 7)
	assert_eq(_board.region_map.size(), 49)
	assert_eq(_board.cell_states.size(), 49)


func test_reset_to_state_clears_cell_states_for_backward_scrub() -> void:
	_board.cell_states[0] = CELL_CROWN
	_board.cell_states[7] = CELL_EXCLUDED
	_adapter.reset_to_state(_make_initial_state(6), _board)
	assert_eq(_board.cell_states[0], CELL_EMPTY)
	assert_eq(_board.cell_states[7], CELL_EMPTY)


# ---------------------------------------------------------------------------
# apply_frame — cell_state_changed
# ---------------------------------------------------------------------------

func test_apply_frame_cell_state_changed_updates_target_cell() -> void:
	_adapter.apply_frame(_make_frame("cell_state_changed", {"col": 2, "row": 1, "new_state": CELL_CROWN}), _board)
	assert_eq(_board.cell_states[1 * 6 + 2], CELL_CROWN)

	_adapter.apply_frame(_make_frame("cell_state_changed", {"col": 2, "row": 1, "new_state": CELL_EXCLUDED}), _board)
	assert_eq(_board.cell_states[1 * 6 + 2], CELL_EXCLUDED)

	_adapter.apply_frame(_make_frame("cell_state_changed", {"col": 2, "row": 1, "new_state": CELL_EMPTY}), _board)
	assert_eq(_board.cell_states[1 * 6 + 2], CELL_EMPTY)


func test_apply_frame_cell_state_changed_out_of_bounds_ignored() -> void:
	var before := _board.cell_states.duplicate()
	_adapter.apply_frame(_make_frame("cell_state_changed", {"col": -1, "row": 0, "new_state": CELL_CROWN}), _board)
	_adapter.apply_frame(_make_frame("cell_state_changed", {"col": 6, "row": 0, "new_state": CELL_CROWN}), _board)
	_adapter.apply_frame(_make_frame("cell_state_changed", {"col": 0, "row": 6, "new_state": CELL_CROWN}), _board)
	assert_eq(_board.cell_states, before)


# ---------------------------------------------------------------------------
# apply_frame — exclusions_painted
# ---------------------------------------------------------------------------

func test_apply_frame_exclusions_painted_marks_empty_cells_only() -> void:
	# Pre-place a crown at (1, 1) — exclusions_painted must not overwrite it.
	_board.cell_states[1 * 6 + 1] = CELL_CROWN
	_adapter.apply_frame(_make_frame("exclusions_painted", {
		"cols": [0, 1, 2, 99],
		"rows": [0, 1, 3, 0],
	}), _board)
	assert_eq(_board.cell_states[0 * 6 + 0], CELL_EXCLUDED)
	assert_eq(_board.cell_states[1 * 6 + 1], CELL_CROWN, "Existing crown must not be overwritten")
	assert_eq(_board.cell_states[3 * 6 + 2], CELL_EXCLUDED)


# ---------------------------------------------------------------------------
# apply_frame — hint_applied (single-cell & multi-cell)
# ---------------------------------------------------------------------------

func test_apply_frame_hint_applied_single_cell() -> void:
	_adapter.apply_frame(_make_frame("hint_applied", {"col": 4, "row": 2, "new_state": CELL_CROWN}), _board)
	assert_eq(_board.cell_states[2 * 6 + 4], CELL_CROWN)


func test_apply_frame_hint_applied_multi_cell_exclusions() -> void:
	_board.cell_states[0 * 6 + 2] = CELL_CROWN
	_adapter.apply_frame(_make_frame("hint_applied", {
		"cols": [1, 2, 3],
		"rows": [0, 0, 1],
	}), _board)
	assert_eq(_board.cell_states[0 * 6 + 1], CELL_EXCLUDED)
	assert_eq(_board.cell_states[0 * 6 + 2], CELL_CROWN, "Existing crown must not be overwritten by exclusion hint")
	assert_eq(_board.cell_states[1 * 6 + 3], CELL_EXCLUDED)


# ---------------------------------------------------------------------------
# apply_frame — board_state_snapshot & unknown events
# ---------------------------------------------------------------------------

func test_apply_frame_board_state_snapshot_replaces_board_cells() -> void:
	var snapshot: Array = []
	snapshot.resize(36)
	snapshot.fill(CELL_EMPTY)
	snapshot[0] = CELL_CROWN
	snapshot[8] = CELL_EXCLUDED
	snapshot[35] = CELL_CROWN
	_adapter.apply_frame(_make_frame("board_state_snapshot", {"cells": snapshot}), _board)
	assert_eq(_board.cell_states[0], CELL_CROWN)
	assert_eq(_board.cell_states[8], CELL_EXCLUDED)
	assert_eq(_board.cell_states[35], CELL_CROWN)
	assert_eq(_board.cell_states[1], CELL_EMPTY)


func test_apply_frame_unknown_event_leaves_board_unchanged() -> void:
	var before := _board.cell_states.duplicate()
	_adapter.apply_frame(_make_frame("game_completed", {"col": 0, "row": 0, "new_state": CELL_CROWN}), _board)
	assert_eq(_board.cell_states, before)


# ---------------------------------------------------------------------------
# should_include_frame & get_visual_event_types parity
# ---------------------------------------------------------------------------

func test_should_include_frame_accepts_visual_and_rejects_others() -> void:
	for valid_type in ["cell_state_changed", "exclusions_painted", "hint_applied", "board_state_snapshot"]:
		assert_true(_adapter.should_include_frame(_make_frame(valid_type)),
			"Event type '%s' must be included" % valid_type)

	for rejected_type in ["game_completed", "unknown_event", ""]:
		assert_false(_adapter.should_include_frame(_make_frame(rejected_type)),
			"Event type '%s' must be excluded" % rejected_type)
	assert_false(_adapter.should_include_frame({}))


func test_get_visual_event_types_parity_with_should_include_frame() -> void:
	var visual_types := _adapter.get_visual_event_types()
	assert_eq(
		Array(visual_types),
		["cell_state_changed", "exclusions_painted", "hint_applied", "board_state_snapshot"]
	)
	assert_false("game_completed" in visual_types,
		"game_completed must not appear in get_visual_event_types() when rejected by should_include_frame()")
	for event_type in visual_types:
		assert_true(_adapter.should_include_frame(_make_frame(event_type)),
			"Every type in get_visual_event_types() must pass should_include_frame(): %s" % event_type)
