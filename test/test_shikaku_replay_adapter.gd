extends GutTest

## Contract tests for ShikakuReplayAdapter — Standard and Shapes mode setup,
## reset_to_state, legacy numbers migration, apply_frame (placement, removal,
## hint/undo sequences), should_include_frame, and get_visual_event_types.

var _adapter: ShikakuReplayAdapter


func _make_frame(event_type: String, payload: Dictionary = {}) -> Dictionary:
	return {"input_event": {"type": event_type, "payload": payload}}


func _make_standard_initial_state() -> Dictionary:
	return {
		"width": 4,
		"height": 4,
		"mode": ShikakuLogic.RULE_SET_STANDARD,
		"anchors": {
			"0,0": {"area": 4, "shape": ShikakuLogic.SHAPE_ABSENT},
			"2,0": {"area": 4, "shape": ShikakuLogic.SHAPE_ABSENT},
			"0,2": {"area": 4, "shape": ShikakuLogic.SHAPE_ABSENT},
			"2,2": {"area": 4, "shape": ShikakuLogic.SHAPE_ABSENT},
		},
	}


func _make_shapes_initial_state() -> Dictionary:
	return {
		"width": 5,
		"height": 5,
		"mode": ShikakuLogic.RULE_SET_SHAPES,
		"anchors": {
			"0,0": {"area": 4, "shape": ShikakuLogic.SHAPE_SQUARE},
			"2,0": {"area": 0, "shape": ShikakuLogic.SHAPE_WIDE},
			"0,2": {"area": 6, "shape": ShikakuLogic.SHAPE_TALL},
			"3,3": {"area": 0, "shape": ShikakuLogic.SHAPE_ANY},
		},
	}


func _create_board(initial_state: Dictionary) -> ShikakuBoard:
	var visual := _adapter.setup_playback(initial_state)
	var board := visual as ShikakuBoard
	board.size = Vector2(300, 300)
	add_child_autofree(board)
	_adapter.reset_to_state(initial_state, board)
	return board


func before_each() -> void:
	_adapter = ShikakuReplayAdapter.new()


# ---------------------------------------------------------------------------
# setup_playback & get_initial_state (Standard, Shapes, Legacy migration)
# ---------------------------------------------------------------------------

func test_setup_playback_returns_shikaku_board_for_standard_and_shapes() -> void:
	var std_visual := _adapter.setup_playback(_make_standard_initial_state())
	assert_not_null(std_visual)
	assert_true(std_visual is ShikakuBoard, "Standard setup_playback must return a ShikakuBoard")
	std_visual.free()

	var shapes_visual := _adapter.setup_playback(_make_shapes_initial_state())
	assert_not_null(shapes_visual)
	assert_true(shapes_visual is ShikakuBoard, "Shapes setup_playback must return a ShikakuBoard")
	shapes_visual.free()


func test_get_initial_state_preserves_shapes_mode_anchors_as_deep_copy() -> void:
	var init_state := _make_shapes_initial_state()
	var replay := {"header": {"initial_state": init_state}}
	var extracted := _adapter.get_initial_state(replay)

	assert_eq(extracted["mode"], ShikakuLogic.RULE_SET_SHAPES)
	assert_eq(extracted["anchors"]["0,0"]["shape"], ShikakuLogic.SHAPE_SQUARE)
	assert_eq(extracted["anchors"]["2,0"]["area"], 0)
	assert_eq(extracted["anchors"]["2,0"]["shape"], ShikakuLogic.SHAPE_WIDE)

	extracted["anchors"]["0,0"]["area"] = 99
	assert_eq(init_state["anchors"]["0,0"]["area"], 4, "get_initial_state must return an independent copy")


func test_get_initial_state_migrates_legacy_numbers_to_standard_anchors() -> void:
	var replay := {
		"header": {
			"initial_state": {
				"width": 5,
				"height": 5,
				"numbers": {"0,0": 4, "3,2": 6},
			},
		},
	}
	var extracted := _adapter.get_initial_state(replay)
	assert_eq(extracted["mode"], ShikakuLogic.RULE_SET_STANDARD)
	assert_eq(extracted["anchors"]["0,0"], {"area": 4, "shape": ShikakuLogic.SHAPE_ABSENT})
	assert_eq(extracted["anchors"]["3,2"], {"area": 6, "shape": ShikakuLogic.SHAPE_ABSENT})


# ---------------------------------------------------------------------------
# reset_to_state — Standard, Shapes, resumed state & backward scrub
# ---------------------------------------------------------------------------

func test_reset_to_state_standard_mode_parses_anchors_and_clears_rects() -> void:
	var init_state := _make_standard_initial_state()
	var board := _create_board(init_state)

	assert_eq(board.grid_width, 4)
	assert_eq(board.grid_height, 4)
	assert_eq(board.anchors.size(), 4)
	assert_eq(board.numbers[Vector2i(0, 0)], 4)
	assert_eq(board.placed_rects.size(), 0)

	# Place a rectangle then scrub backward via reset_to_state.
	board.add_rect(Rect2i(0, 0, 2, 2))
	assert_eq(board.placed_rects.size(), 1)
	_adapter.reset_to_state(init_state, board)
	assert_eq(board.placed_rects.size(), 0, "Backward scrub must clear placed rectangles")
	# Flush queue_free() on detached accessible labels recreated by setup().
	await get_tree().process_frame


func test_reset_to_state_shapes_mode_preserves_shape_constraints_and_area_only_numbers() -> void:
	var board := _create_board(_make_shapes_initial_state())

	assert_eq(board.grid_width, 5)
	assert_eq(board.grid_height, 5)
	assert_eq(board.anchors.size(), 4)
	assert_eq(board.anchors[Vector2i(0, 0)]["shape"], ShikakuLogic.SHAPE_SQUARE)
	assert_eq(board.anchors[Vector2i(0, 0)]["area"], 4)
	assert_eq(board.anchors[Vector2i(2, 0)]["shape"], ShikakuLogic.SHAPE_WIDE)
	assert_eq(board.anchors[Vector2i(2, 0)]["area"], 0)
	assert_eq(board.anchors[Vector2i(0, 2)]["shape"], ShikakuLogic.SHAPE_TALL)
	assert_eq(board.anchors[Vector2i(3, 3)]["shape"], ShikakuLogic.SHAPE_ANY)

	# Backward-compat numbers property only exposes area-carrying anchors.
	assert_eq(board.numbers.size(), 2)
	assert_eq(board.numbers[Vector2i(0, 0)], 4)
	assert_eq(board.numbers[Vector2i(0, 2)], 6)
	assert_false(board.numbers.has(Vector2i(2, 0)))


func test_reset_to_state_supports_vector2i_anchor_keys_and_resumed_placed_rects() -> void:
	var init_state := {
		"width": 5,
		"height": 5,
		"anchors": {
			Vector2i(1, 1): {"area": 4, "shape": ShikakuLogic.SHAPE_SQUARE},
			"3,0": 6,
		},
		"placed_rects": [
			{"x": 0, "y": 0, "w": 2, "h": 2},
		],
	}
	var board := _create_board(init_state)

	assert_eq(board.anchors[Vector2i(1, 1)]["shape"], ShikakuLogic.SHAPE_SQUARE)
	assert_eq(board.anchors[Vector2i(3, 0)], {"area": 6, "shape": ShikakuLogic.SHAPE_ABSENT})
	assert_eq(board.placed_rects, [Rect2i(0, 0, 2, 2)])


# ---------------------------------------------------------------------------
# apply_frame — rectangle_placed, rectangle_removed, hint & undo sequences
# ---------------------------------------------------------------------------

func test_apply_frame_rectangle_placed_and_removed() -> void:
	var board := _create_board(_make_standard_initial_state())

	_adapter.apply_frame(_make_frame("rectangle_placed", {"x": 0, "y": 0, "w": 2, "h": 2}), board)
	_adapter.apply_frame(_make_frame("rectangle_placed", {"x": 2, "y": 0, "w": 2, "h": 2}), board)
	assert_eq(board.placed_rects, [Rect2i(0, 0, 2, 2), Rect2i(2, 0, 2, 2)])

	_adapter.apply_frame(_make_frame("rectangle_removed", {"index": 0}), board)
	assert_eq(board.placed_rects, [Rect2i(2, 0, 2, 2)])

	# Out-of-bounds removal indices are safely ignored.
	_adapter.apply_frame(_make_frame("rectangle_removed", {"index": -1}), board)
	_adapter.apply_frame(_make_frame("rectangle_removed", {"index": 5}), board)
	assert_eq(board.placed_rects, [Rect2i(2, 0, 2, 2)])


func test_apply_frame_hint_sequence_clears_blocking_rect_and_places_solution_rect() -> void:
	# Shikaku records hints as removal of blocking wrong rects followed by placing the hint rect.
	var board := _create_board(_make_shapes_initial_state())

	_adapter.apply_frame(_make_frame("rectangle_placed", {"x": 0, "y": 0, "w": 3, "h": 1}), board)
	_adapter.apply_frame(_make_frame("rectangle_removed", {"index": 0}), board)
	_adapter.apply_frame(_make_frame("rectangle_placed", {"x": 0, "y": 0, "w": 2, "h": 2}), board)

	assert_eq(board.placed_rects, [Rect2i(0, 0, 2, 2)])


func test_apply_frame_undo_and_redo_sequences_restore_board_state() -> void:
	# Shikaku records undo/redo as rectangle_removed / rectangle_placed frames.
	var board := _create_board(_make_standard_initial_state())

	# Place two rects, undo second, undo removal of first after removing it, then redo.
	_adapter.apply_frame(_make_frame("rectangle_placed", {"x": 0, "y": 0, "w": 2, "h": 2}), board)
	_adapter.apply_frame(_make_frame("rectangle_placed", {"x": 2, "y": 0, "w": 2, "h": 2}), board)
	# Undo second placement -> removes index 1.
	_adapter.apply_frame(_make_frame("rectangle_removed", {"index": 1}), board)
	assert_eq(board.placed_rects, [Rect2i(0, 0, 2, 2)])
	# Remove first placement, then undo removal -> re-places rect.
	_adapter.apply_frame(_make_frame("rectangle_removed", {"index": 0}), board)
	assert_eq(board.placed_rects.size(), 0)
	_adapter.apply_frame(_make_frame("rectangle_placed", {"x": 0, "y": 0, "w": 2, "h": 2}), board)
	assert_eq(board.placed_rects, [Rect2i(0, 0, 2, 2)])


func test_apply_frame_ignores_unknown_event_types() -> void:
	var board := _create_board(_make_standard_initial_state())
	_adapter.apply_frame(_make_frame("rectangle_placed", {"x": 0, "y": 0, "w": 2, "h": 2}), board)

	_adapter.apply_frame(_make_frame("hint_used", {"x": 2, "y": 0, "w": 2, "h": 2}), board)
	_adapter.apply_frame(_make_frame("undo", {"index": 0}), board)
	_adapter.apply_frame(_make_frame("game_completed", {}), board)

	assert_eq(board.placed_rects, [Rect2i(0, 0, 2, 2)])


# ---------------------------------------------------------------------------
# should_include_frame & get_visual_event_types
# ---------------------------------------------------------------------------

func test_should_include_frame_validates_rectangle_placed_and_removed_payloads() -> void:
	assert_true(_adapter.should_include_frame(
		_make_frame("rectangle_placed", {"x": 0, "y": 0, "w": 2, "h": 3})
	))
	assert_false(_adapter.should_include_frame(
		_make_frame("rectangle_placed", {"x": 0, "y": 0, "w": 0, "h": 2})
	))
	assert_false(_adapter.should_include_frame(
		_make_frame("rectangle_placed", {"x": 0, "y": 0, "w": 2, "h": -1})
	))
	assert_false(_adapter.should_include_frame(
		_make_frame("rectangle_placed", {"x": 0, "y": 0})
	))

	assert_true(_adapter.should_include_frame(_make_frame("rectangle_removed", {"index": 0})))
	assert_false(_adapter.should_include_frame(_make_frame("rectangle_removed", {"index": -1})))
	assert_false(_adapter.should_include_frame(_make_frame("rectangle_removed", {})))

	# Non-visual / raw meta event names are excluded.
	for non_visual in ["hint_used", "undo", "redo", "game_completed", ""]:
		assert_false(
			_adapter.should_include_frame(_make_frame(non_visual, {"x": 0, "y": 0, "w": 2, "h": 2})),
			"Non-visual event '%s' must be excluded" % non_visual
		)
	assert_false(_adapter.should_include_frame({}))


func test_get_visual_event_types_exact_and_consistent() -> void:
	var visual_types := _adapter.get_visual_event_types()
	assert_eq(Array(visual_types), ["rectangle_placed", "rectangle_removed"])
	var sample_payloads := {
		"rectangle_placed": {"x": 0, "y": 0, "w": 2, "h": 2},
		"rectangle_removed": {"index": 0},
	}
	for event_type in visual_types:
		assert_true(
			_adapter.should_include_frame(_make_frame(event_type, sample_payloads[event_type])),
			"Every visual event type must pass should_include_frame(): %s" % event_type
		)
