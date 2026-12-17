extends GutTest

## Contract tests for EclipseGridReplayAdapter — setup_playback, reset_to_state,
## apply_frame, should_include_frame, and get_visual_event_types.

const EMPTY := EclipseGridSolver.EMPTY
const PLUS := EclipseGridSolver.PLUS
const MINUS := EclipseGridSolver.MINUS
const EQ := EclipseGridSolver.EQ
const NEQ := EclipseGridSolver.NEQ

var _adapter: EclipseGridReplayAdapter
var _board: EclipseGridBoard


func _make_frame(event_type: String, payload: Dictionary) -> Dictionary:
	return {"input_event": {"type": event_type, "payload": payload}}


func _make_initial_state(n: int = 4) -> Dictionary:
	var givens: Array = []
	givens.resize(n * n)
	givens.fill(EMPTY)
	givens[0] = PLUS
	givens[5] = MINUS
	return {
		"size": n,
		"givens": givens,
		"h_relations": {"0,0": EQ, Vector2i(1, 2): NEQ},
		"v_relations": {"2,0": NEQ, Vector2i(0, 1): EQ},
	}


func before_each() -> void:
	_adapter = EclipseGridReplayAdapter.new()
	var visual: Control = _adapter.setup_playback(_make_initial_state())
	_board = visual as EclipseGridBoard
	_board.size = Vector2(320, 320)
	add_child_autofree(_board)
	_adapter.reset_to_state(_make_initial_state(), _board)


# ---------------------------------------------------------------------------
# setup_playback & get_initial_state
# ---------------------------------------------------------------------------

func test_setup_playback_returns_eclipse_grid_board() -> void:
	var visual := _adapter.setup_playback({})
	assert_not_null(visual)
	assert_true(visual is EclipseGridBoard, "setup_playback must return an EclipseGridBoard")
	visual.free()


func test_get_initial_state_extracts_deep_copy() -> void:
	var init_state := _make_initial_state(4)
	var replay := {"header": {"initial_state": init_state}}
	var extracted := _adapter.get_initial_state(replay)
	assert_eq(extracted["size"], 4)
	(extracted["givens"] as Array)[0] = EMPTY
	assert_eq((init_state["givens"] as Array)[0], PLUS, "get_initial_state must return an independent copy")


# ---------------------------------------------------------------------------
# reset_to_state
# ---------------------------------------------------------------------------

func test_reset_to_state_configures_board_and_deserializes_relations() -> void:
	assert_eq(_board.grid_size, 4)
	assert_eq(_board.givens.size(), 16)
	assert_eq(_board.cells.size(), 16)
	assert_eq(_board.givens[0], PLUS)
	assert_eq(_board.givens[5], MINUS)
	assert_eq(_board.cells[0], PLUS)
	assert_eq(_board.cells[5], MINUS)
	assert_eq(_board.cells[1], EMPTY)
	assert_eq(_board.h_relations.get(Vector2i(0, 0)), EQ)
	assert_eq(_board.h_relations.get(Vector2i(1, 2)), NEQ)
	assert_eq(_board.v_relations.get(Vector2i(2, 0)), NEQ)
	assert_eq(_board.v_relations.get(Vector2i(0, 1)), EQ)


func test_reset_to_state_clears_mutated_cells_for_backward_scrub() -> void:
	_board.cells[1] = PLUS
	_board.cells[2] = MINUS
	_adapter.reset_to_state(_make_initial_state(), _board)
	assert_eq(_board.cells[1], EMPTY, "Mutated non-given cell must reset to EMPTY")
	assert_eq(_board.cells[2], EMPTY, "Mutated non-given cell must reset to EMPTY")
	assert_eq(_board.cells[0], PLUS, "Given cell must remain PLUS")


# ---------------------------------------------------------------------------
# apply_frame
# ---------------------------------------------------------------------------

func test_apply_frame_glyph_changed_updates_cell() -> void:
	_adapter.apply_frame(_make_frame("glyph_changed", {"index": 1, "new_value": PLUS}), _board)
	assert_eq(_board.cells[1], PLUS)

	_adapter.apply_frame(_make_frame("glyph_changed", {"index": 1, "new_value": MINUS}), _board)
	assert_eq(_board.cells[1], MINUS)

	_adapter.apply_frame(_make_frame("glyph_changed", {"index": 1, "new_value": EMPTY}), _board)
	assert_eq(_board.cells[1], EMPTY)


func test_apply_frame_hint_applied_updates_cell() -> void:
	_adapter.apply_frame(_make_frame("hint_applied", {"index": 3, "value": MINUS}), _board)
	assert_eq(_board.cells[3], MINUS)


func test_apply_frame_out_of_bounds_index_ignored() -> void:
	var before := _board.cells.duplicate()
	_adapter.apply_frame(_make_frame("glyph_changed", {"index": -1, "new_value": PLUS}), _board)
	_adapter.apply_frame(_make_frame("glyph_changed", {"index": 16, "new_value": PLUS}), _board)
	_adapter.apply_frame(_make_frame("hint_applied", {"index": 99, "value": MINUS}), _board)
	assert_eq(_board.cells, before)


func test_apply_frame_unknown_event_leaves_board_unchanged() -> void:
	var before := _board.cells.duplicate()
	_adapter.apply_frame(_make_frame("game_completed", {"index": 1, "new_value": PLUS}), _board)
	assert_eq(_board.cells, before)


# ---------------------------------------------------------------------------
# should_include_frame & get_visual_event_types
# ---------------------------------------------------------------------------

func test_should_include_frame_glyph_changed() -> void:
	assert_true(_adapter.should_include_frame(_make_frame("glyph_changed", {"index": 0, "new_value": PLUS})))
	assert_false(_adapter.should_include_frame(_make_frame("glyph_changed", {"index": 0})))
	assert_false(_adapter.should_include_frame(_make_frame("glyph_changed", {"new_value": PLUS})))


func test_should_include_frame_hint_applied() -> void:
	assert_true(_adapter.should_include_frame(_make_frame("hint_applied", {"index": 2, "value": MINUS})))
	assert_false(_adapter.should_include_frame(_make_frame("hint_applied", {"index": 2})))
	assert_false(_adapter.should_include_frame(_make_frame("hint_applied", {"value": MINUS})))


func test_should_include_frame_rejects_non_visual_events() -> void:
	assert_false(_adapter.should_include_frame(_make_frame("game_completed", {})))
	assert_false(_adapter.should_include_frame(_make_frame("unknown_event", {"index": 0, "new_value": PLUS})))
	assert_false(_adapter.should_include_frame({}))


func test_get_visual_event_types_exact_and_consistent() -> void:
	var types := _adapter.get_visual_event_types()
	assert_eq(Array(types), ["glyph_changed", "hint_applied"])
	var sample_payloads := {
		"glyph_changed": {"index": 0, "new_value": PLUS},
		"hint_applied": {"index": 1, "value": MINUS},
	}
	for event_type in types:
		assert_true(
			_adapter.should_include_frame(_make_frame(event_type, sample_payloads[event_type])),
			"Event type '%s' from get_visual_event_types() must pass should_include_frame()" % event_type
		)
