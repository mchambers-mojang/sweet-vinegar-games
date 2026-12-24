extends GutTest

## Contract tests for BlockudokuReplayAdapter — setup_playback, reset_to_state,
## apply_frame (grid placement, row/col/box clears, suppress_effects),
## should_include_frame, and get_visual_event_types.

var _adapter: BlockudokuReplayAdapter
var _board: BlockudokuBoard


func _make_frame(event_type: String, payload: Dictionary = {}) -> Dictionary:
	return {"input_event": {"type": event_type, "payload": payload}}


func before_each() -> void:
	_adapter = BlockudokuReplayAdapter.new()
	var visual := _adapter.setup_playback({})
	_board = visual as BlockudokuBoard
	_board.size = Vector2(360, 360)
	add_child_autofree(_board)
	_adapter.reset_to_state({}, _board)


# ---------------------------------------------------------------------------
# setup_playback & get_initial_state
# ---------------------------------------------------------------------------

func test_setup_playback_returns_blockudoku_board() -> void:
	var visual := _adapter.setup_playback({})
	assert_not_null(visual)
	assert_true(visual is BlockudokuBoard, "setup_playback must return a BlockudokuBoard")
	visual.free()


func test_get_initial_state_extracts_deep_copy() -> void:
	var init_state := {"board_state": {"grid": [1, 0, 0], "color_index": 2}}
	var replay := {"header": {"initial_state": init_state}}
	var extracted := _adapter.get_initial_state(replay)
	(extracted["board_state"]["grid"] as Array)[0] = 0
	assert_eq((init_state["board_state"]["grid"] as Array)[0], 1,
		"get_initial_state must return an independent copy")


# ---------------------------------------------------------------------------
# reset_to_state
# ---------------------------------------------------------------------------

func test_reset_to_state_clears_board_for_new_game_and_backward_scrub() -> void:
	assert_eq(_board.get_filled_count(), 0)

	_adapter.apply_frame(_make_frame("piece_placed", {
		"grid_x": 1,
		"grid_y": 2,
		"shape": [[0, 0], [1, 0]],
	}), _board, true)
	assert_eq(_board.get_filled_count(), 2)

	_adapter.reset_to_state({}, _board)
	assert_eq(_board.get_filled_count(), 0, "Backward scrub must clear previously placed cells")


func test_reset_to_state_restores_saved_board_state() -> void:
	var saved_grid: Array = []
	saved_grid.resize(81)
	saved_grid.fill(0)
	saved_grid[0] = 1
	saved_grid[4 * 9 + 5] = 1
	saved_grid[80] = 1

	var init_state := {
		"board_state": {
			"grid": saved_grid,
			"color_index": 3,
		},
	}
	_adapter.reset_to_state(init_state, _board)

	assert_eq(_board.get_filled_count(), 3)
	assert_eq(_board.grid[0], 1)
	assert_eq(_board.grid[4 * 9 + 5], 1)
	assert_eq(_board.grid[80], 1)
	assert_eq(_board.grid[1], 0)


# ---------------------------------------------------------------------------
# apply_frame — piece_placed (grid placement & formats)
# ---------------------------------------------------------------------------

func test_apply_frame_piece_placed_with_array_shape() -> void:
	_adapter.apply_frame(_make_frame("piece_placed", {
		"grid_x": 2,
		"grid_y": 3,
		"shape": [[0, 0], [1, 0], [0, 1]],
	}), _board, true)

	assert_eq(_board.grid[3 * 9 + 2], 1)
	assert_eq(_board.grid[3 * 9 + 3], 1)
	assert_eq(_board.grid[4 * 9 + 2], 1)
	assert_eq(_board.grid[4 * 9 + 3], 0)
	assert_eq(_board.get_filled_count(), 3)
	var shape := [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN]
	assert_eq(_board.cell_colors[3 * 9 + 2], BlockudokuShapes.get_shape_color(shape))


func test_saved_preview_fits_its_container_and_preserves_edge_coordinates() -> void:
	var state := _board.get_state()
	state.grid[80] = 1
	_board.size = Vector2(312, 204)
	_adapter.show_saved_board({"board_state": state}, _board)
	var last := _board.get_cell_screen_rect(8, 8)
	assert_true(Rect2(Vector2.ZERO, _board.size).encloses(last))
	assert_eq(_board.screen_to_grid(last.get_center()), Vector2i(8, 8))
	assert_lt(_board.screen_to_grid(_board.get_cell_screen_rect(0, 0).position - Vector2.RIGHT).x, 0)


func test_apply_frame_piece_placed_with_dict_shape() -> void:
	_adapter.apply_frame(_make_frame("piece_placed", {
		"grid_x": 5,
		"grid_y": 1,
		"shape": [{"x": 0, "y": 0}, {"x": 0, "y": 1}],
	}), _board, true)

	assert_eq(_board.grid[1 * 9 + 5], 1)
	assert_eq(_board.grid[2 * 9 + 5], 1)
	assert_eq(_board.get_filled_count(), 2)


func test_apply_frame_empty_shape_is_noop() -> void:
	_adapter.apply_frame(_make_frame("piece_placed", {
		"grid_x": 0,
		"grid_y": 0,
		"shape": [],
	}), _board, true)
	assert_eq(_board.get_filled_count(), 0)


# ---------------------------------------------------------------------------
# apply_frame — row, column, 3x3 box, and combo clears
# ---------------------------------------------------------------------------

func test_apply_frame_completing_row_clears_row_only() -> void:
	# Fill row 2 cols 0..7 plus one unrelated cell at (0, 5).
	for c in range(8):
		_board.grid[2 * 9 + c] = 1
	_board.grid[5 * 9 + 0] = 1

	_adapter.apply_frame(_make_frame("piece_placed", {
		"grid_x": 8,
		"grid_y": 2,
		"shape": [[0, 0]],
	}), _board, true)

	for c in range(9):
		assert_eq(_board.grid[2 * 9 + c], 0, "Completed row cell (%d, 2) must be cleared" % c)
	assert_eq(_board.grid[5 * 9 + 0], 1, "Unrelated cell must remain filled")
	assert_false(_board.is_clear_animating, "suppress_effects=true must skip clear animation")


func test_apply_frame_completing_column_clears_column_only() -> void:
	# Fill col 4 rows 0..7 plus one unrelated cell at (7, 7).
	for r in range(8):
		_board.grid[r * 9 + 4] = 1
	_board.grid[7 * 9 + 7] = 1

	_adapter.apply_frame(_make_frame("piece_placed", {
		"grid_x": 4,
		"grid_y": 8,
		"shape": [[0, 0]],
	}), _board, true)

	for r in range(9):
		assert_eq(_board.grid[r * 9 + 4], 0, "Completed column cell (4, %d) must be cleared" % r)
	assert_eq(_board.grid[7 * 9 + 7], 1, "Unrelated cell must remain filled")


func test_apply_frame_completing_3x3_box_clears_box_only() -> void:
	# Fill top-left 3x3 box except (2, 2), plus one unrelated cell at (8, 8).
	for r in range(3):
		for c in range(3):
			if not (r == 2 and c == 2):
				_board.grid[r * 9 + c] = 1
	_board.grid[8 * 9 + 8] = 1

	_adapter.apply_frame(_make_frame("piece_placed", {
		"grid_x": 2,
		"grid_y": 2,
		"shape": [[0, 0]],
	}), _board, true)

	for r in range(3):
		for c in range(3):
			assert_eq(_board.grid[r * 9 + c], 0, "Completed 3x3 box cell (%d, %d) must be cleared" % [c, r])
	assert_eq(_board.grid[8 * 9 + 8], 1, "Unrelated cell outside cleared box must remain filled")


func test_apply_frame_combo_clears_row_and_column_simultaneously() -> void:
	# Fill row 0 (cols 1..8) and col 0 (rows 1..8); placing (0, 0) clears both.
	for c in range(1, 9):
		_board.grid[0 * 9 + c] = 1
	for r in range(1, 9):
		_board.grid[r * 9 + 0] = 1
	_board.grid[4 * 9 + 4] = 1

	_adapter.apply_frame(_make_frame("piece_placed", {
		"grid_x": 0,
		"grid_y": 0,
		"shape": [[0, 0]],
	}), _board, true)

	assert_eq(_board.get_filled_count(), 1)
	assert_eq(_board.grid[4 * 9 + 4], 1)


func test_apply_frame_with_effects_enabled_triggers_clear_animation() -> void:
	for c in range(8):
		_board.grid[0 * 9 + c] = 1

	_adapter.apply_frame(_make_frame("piece_placed", {
		"grid_x": 8,
		"grid_y": 0,
		"shape": [[0, 0]],
	}), _board, false)

	assert_eq(_board.get_filled_count(), 0)
	assert_true(_board.is_clear_animating, "suppress_effects=false should start clear animation")
	# Kill active tween cleanly before teardown.
	_board.reset()


# ---------------------------------------------------------------------------
# should_include_frame & get_visual_event_types
# ---------------------------------------------------------------------------

func test_should_include_frame_and_get_visual_event_types() -> void:
	var visual_types := _adapter.get_visual_event_types()
	assert_eq(Array(visual_types), ["piece_placed"])
	for event_type in visual_types:
		assert_true(
			_adapter.should_include_frame(_make_frame(event_type, {
				"grid_x": 0,
				"grid_y": 0,
				"shape": [[0, 0]],
			})),
			"Every visual event type must pass should_include_frame(): %s" % event_type
		)
