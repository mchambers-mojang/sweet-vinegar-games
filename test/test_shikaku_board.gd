extends GutTest

## Unit tests for ShikakuBoard — rect placement, removal, coverage.

const BoardScript := preload("res://scripts/shikaku/shikaku_board.gd")

var board: Control


func before_each() -> void:
	board = Control.new()
	board.set_script(BoardScript)
	board.size = Vector2(300, 300)
	add_child_autofree(board)
	board.setup(5, 5, {
		Vector2i(1, 1): {"area": 6, "shape": ShikakuLogic.SHAPE_ABSENT},
		Vector2i(3, 0): {"area": 4, "shape": ShikakuLogic.SHAPE_ABSENT},
	})


# --- Setup ---

func test_setup_dimensions() -> void:
	assert_eq(board.grid_width, 5)
	assert_eq(board.grid_height, 5)


func test_setup_numbers() -> void:
	assert_eq(board.numbers[Vector2i(1, 1)], 6)
	assert_eq(board.numbers[Vector2i(3, 0)], 4)


func test_setup_anchors() -> void:
	var a11: Dictionary = board.anchors.get(Vector2i(1, 1), {})
	assert_eq(int(a11.get("area", 0)), 6)
	assert_eq(int(a11.get("shape", -1)), ShikakuLogic.SHAPE_ABSENT)


func test_setup_empty_rects() -> void:
	assert_eq(board.placed_rects.size(), 0)


func test_reverse_drag_previews_dimensions_without_placing_until_release() -> void:
	var spans: Array[Vector2i] = []
	var placements: Array[Rect2i] = []
	board.preview_changed.connect(func(span: Vector2i) -> void: spans.append(span))
	board.rectangle_placed.connect(func(rect: Rect2i) -> void: placements.append(rect))
	var tap := InputEventScreenTouch.new()
	tap.position = board.get_cell_center(2, 1)
	tap.pressed = true
	board._gui_input(tap)
	var drag := InputEventScreenDrag.new()
	drag.position = board.get_cell_center(0, 0)
	board._gui_input(drag)
	assert_eq(spans.back(), Vector2i(3, 2))
	assert_true(placements.is_empty())
	tap.position = drag.position
	tap.pressed = false
	board._gui_input(tap)
	assert_eq(placements, [Rect2i(0, 0, 3, 2)])
	assert_eq(spans.back(), Vector2i.ZERO)


func test_precision_lens_tracks_large_board_drag_and_cancels_without_placing() -> void:
	var original := PlatformSettings.precision_lens_enabled
	var placements: Array[Rect2i] = []
	board.rectangle_placed.connect(func(rect: Rect2i) -> void: placements.append(rect))
	board.position = Vector2(32, 210)
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	PlatformSettings.precision_lens_enabled = false
	board.setup(15, 15, {})
	touch.position = board.get_cell_center(0, 0)
	board._gui_input(touch)
	assert_null(board.get_node_or_null("PrecisionLens"))
	PlatformSettings.precision_lens_enabled = true
	board.setup(12, 12, {})
	board._gui_input(touch)
	assert_null(board.get_node_or_null("PrecisionLens"))

	board.setup(15, 15, {Vector2i.ZERO: {"shape": ShikakuLogic.SHAPE_WIDE}})
	board._gui_input(touch)
	var lens := board.get_node("PrecisionLens") as ColorRect
	assert_true(lens.visible)
	assert_eq(lens.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_true(board.get_viewport_rect().encloses(lens.get_global_rect()))
	assert_lt(lens.get_global_rect().end.y, board.global_position.y + touch.position.y)
	var drag := InputEventScreenDrag.new()
	drag.position = board.get_cell_center(14, 14)
	board._gui_input(drag)
	assert_true(board.get_viewport_rect().encloses(lens.get_global_rect()))
	assert_gt(lens.position.x, board.size.x * 0.5)
	assert_true(placements.is_empty())
	touch.pressed = false
	touch.canceled = true
	board._gui_input(touch)
	assert_false(lens.visible)
	assert_true(placements.is_empty())
	assert_false(board._dragging)

	board.setup(15, 15, {Vector2i.ZERO: 3})
	touch.canceled = false
	touch.pressed = true
	board._gui_input(touch)
	assert_true(lens.visible)
	touch.position = board.get_cell_center(2, 0)
	touch.pressed = false
	board._gui_input(touch)
	assert_false(lens.visible)
	assert_eq(placements, [Rect2i(0, 0, 3, 1)])

	board.setup(15, 15, {Vector2i(14, 14): {"perimeter": 12}}, ShikakuLogic.RULE_SET_PERIMETERS)
	touch.position = board.get_cell_center(14, 14)
	touch.pressed = true
	board._gui_input(touch)
	assert_true(lens.visible)
	assert_true(board.get_viewport_rect().encloses(lens.get_global_rect()))
	touch.pressed = false
	board._gui_input(touch)
	assert_false(lens.visible)
	assert_true(board.has_corner())
	touch.position = board.get_cell_center(12, 12)
	touch.pressed = true
	board._gui_input(touch)
	assert_true(lens.visible)
	assert_true(board._preview_feedback_state().valid_match)
	touch.pressed = false
	board._gui_input(touch)
	assert_false(lens.visible)
	assert_eq(placements.back(), Rect2i(12, 12, 3, 3))
	PlatformSettings.precision_lens_enabled = original
	await wait_process_frames(1)


# --- Legacy format auto-detection ---

func test_setup_legacy_int_format() -> void:
	board.setup(5, 5, {Vector2i(2, 3): 8, Vector2i(0, 0): 4})
	assert_eq(board.numbers[Vector2i(2, 3)], 8)
	assert_eq(board.numbers[Vector2i(0, 0)], 4)


# --- Shape-only anchor ---

func test_setup_shape_only_anchor() -> void:
	board.setup(4, 4, {Vector2i(0, 0): {"area": 0, "shape": ShikakuLogic.SHAPE_TALL}})
	var a: Dictionary = board.anchors.get(Vector2i(0, 0), {})
	assert_eq(int(a.get("area", -1)), 0)
	assert_eq(int(a.get("shape", -1)), ShikakuLogic.SHAPE_TALL)
	# Numbers property only shows area-carrying anchors.
	assert_false(board.numbers.has(Vector2i(0, 0)))


# --- Placement ---

func test_add_rect() -> void:
	board.add_rect(Rect2i(0, 0, 3, 2))
	assert_eq(board.placed_rects.size(), 1)
	assert_eq(board.placed_rects[0], Rect2i(0, 0, 3, 2))


func test_add_multiple_rects() -> void:
	board.add_rect(Rect2i(0, 0, 2, 2))
	board.add_rect(Rect2i(2, 0, 3, 1))
	assert_eq(board.placed_rects.size(), 2)


# --- Removal ---

func test_remove_rect_by_index() -> void:
	board.add_rect(Rect2i(0, 0, 2, 2))
	board.add_rect(Rect2i(2, 0, 3, 1))
	board.remove_rect(0)
	assert_eq(board.placed_rects.size(), 1)
	assert_eq(board.placed_rects[0], Rect2i(2, 0, 3, 1))


func test_remove_rect_shifts_indices() -> void:
	board.add_rect(Rect2i(0, 0, 1, 1))
	board.add_rect(Rect2i(1, 0, 1, 1))
	board.add_rect(Rect2i(2, 0, 1, 1))
	board.remove_rect(1)
	assert_eq(board.placed_rects[1], Rect2i(2, 0, 1, 1))


# --- Coverage ---

func test_not_fully_covered_empty() -> void:
	assert_false(board.is_fully_covered())


func test_fully_covered() -> void:
	board.add_rect(Rect2i(0, 0, 5, 5))
	assert_true(board.is_fully_covered())


func test_partially_covered() -> void:
	board.add_rect(Rect2i(0, 0, 5, 4))
	assert_false(board.is_fully_covered())


# --- Replay index consistency ---

func test_remove_add_sequence_indices() -> void:
	board.add_rect(Rect2i(0, 0, 2, 2))  # index 0 = A
	board.add_rect(Rect2i(2, 0, 2, 2))  # index 1 = B
	board.remove_rect(0)                  # Remove A, B shifts to 0
	board.add_rect(Rect2i(0, 2, 2, 2))  # index 1 = C
	assert_eq(board.placed_rects.size(), 2)
	assert_eq(board.placed_rects[0], Rect2i(2, 0, 2, 2))  # B
	assert_eq(board.placed_rects[1], Rect2i(0, 2, 2, 2))  # C


# --- Numbers deserialization (legacy compat) ---

func test_numbers_from_string_keys() -> void:
	# Simulates what the replay viewer does after JSON parse (old format)
	var numbers_data := {"2,3": 8.0, "0,0": 4.0}
	var numbers: Dictionary = {}
	for key in numbers_data.keys():
		var parts := str(key).split(",")
		if parts.size() == 2:
			numbers[Vector2i(int(parts[0]), int(parts[1]))] = int(numbers_data[key])
	board.setup(5, 5, numbers)
	assert_eq(board.numbers[Vector2i(2, 3)], 8)
	assert_eq(board.numbers[Vector2i(0, 0)], 4)


# --- Public coordinate API ---

func test_get_cell_screen_rect_steps_by_cell_size() -> void:
	var rect_00: Rect2 = board.get_cell_screen_rect(0, 0)
	var rect_10: Rect2 = board.get_cell_screen_rect(1, 0)
	var rect_01: Rect2 = board.get_cell_screen_rect(0, 1)
	assert_true(absf((rect_10.position.x - rect_00.position.x) - rect_00.size.x) < 0.001)
	assert_true(absf((rect_01.position.y - rect_00.position.y) - rect_00.size.y) < 0.001)


func test_get_cell_center_matches_rect_center() -> void:
	var rect: Rect2 = board.get_cell_screen_rect(2, 3)
	var center: Vector2 = board.get_cell_center(2, 3)
	assert_true(center.distance_to(rect.get_center()) < 0.001)


# ---------------------------------------------------------------------------
# Fix 4 — accessible tooltip set at setup time
# ---------------------------------------------------------------------------

func test_setup_sets_tooltip_text_non_empty() -> void:
	# Board was set up with area-only anchors in before_each — tooltip must not be empty.
	assert_false(board.tooltip_text.is_empty(),
		"tooltip_text must be set at setup() time for screen-reader accessibility")


func test_setup_tooltip_contains_area_description() -> void:
	# The tooltip for area-only anchors should mention cell counts.
	assert_true(board.tooltip_text.contains("cells"),
		"tooltip_text must describe area anchors ('cells')")


func test_setup_shape_only_anchor_tooltip_contains_shape_name() -> void:
	board.setup(5, 5, {Vector2i(2, 2): {"area": 0, "shape": ShikakuLogic.SHAPE_TALL}})
	assert_true(board.tooltip_text.contains("Tall"),
		"tooltip_text must include shape name for shape-only anchors")


func test_setup_combined_anchor_tooltip_contains_both() -> void:
	board.setup(5, 5, {Vector2i(1, 1): {"area": 4, "shape": ShikakuLogic.SHAPE_SQUARE}})
	assert_true(board.tooltip_text.contains("Square"),
		"tooltip_text must include shape name for combined anchors")
	assert_true(board.tooltip_text.contains("4"),
		"tooltip_text must include area for combined anchors")


func test_setup_clears_tooltip_when_no_anchors() -> void:
	board.setup(5, 5, {})
	assert_true(board.tooltip_text.is_empty(),
		"tooltip_text must be empty when there are no anchors")


# ---------------------------------------------------------------------------
# Fix 6 — contradiction highlighting via refresh_error_state
# ---------------------------------------------------------------------------

func test_add_rect_sets_rect_is_wrong_false_by_default() -> void:
	board.add_rect(Rect2i(0, 0, 2, 2))
	assert_eq(board.rect_is_wrong.size(), 1)
	assert_false(board.rect_is_wrong[0], "Newly added rect must default to not-wrong")


func test_refresh_error_state_marks_wrong_rects() -> void:
	board.add_rect(Rect2i(0, 0, 2, 2))
	board.add_rect(Rect2i(2, 0, 3, 1))
	# Use explicit typed-array construction: array literals are untyped in GDScript
	# 4.6.3 and cause a silent type-mismatch through dynamic dispatch.
	var wrong: Array[Rect2i] = []
	wrong.append(Rect2i(0, 0, 2, 2))
	board.refresh_error_state(wrong)
	assert_true(board.rect_is_wrong[0], "Rect matching wrong list must be flagged")
	assert_false(board.rect_is_wrong[1], "Rect not in wrong list must not be flagged")


func test_refresh_error_state_clears_previous_errors() -> void:
	board.add_rect(Rect2i(0, 0, 2, 2))
	var wrong: Array[Rect2i] = []
	wrong.append(Rect2i(0, 0, 2, 2))
	board.refresh_error_state(wrong)
	assert_true(board.rect_is_wrong[0])
	var empty: Array[Rect2i] = []
	board.refresh_error_state(empty)
	assert_false(board.rect_is_wrong[0], "After clearing wrong list, rect must no longer be flagged")


func test_remove_rect_removes_from_error_tracking() -> void:
	board.add_rect(Rect2i(0, 0, 2, 2))
	board.add_rect(Rect2i(2, 0, 3, 1))
	var wrong: Array[Rect2i] = []
	wrong.append(Rect2i(0, 0, 2, 2))
	board.refresh_error_state(wrong)
	board.remove_rect(0)
	assert_eq(board.rect_is_wrong.size(), 1,
		"rect_is_wrong must be kept in sync with placed_rects after remove")


func test_setup_clears_error_state() -> void:
	board.add_rect(Rect2i(0, 0, 2, 2))
	var wrong: Array[Rect2i] = []
	wrong.append(Rect2i(0, 0, 2, 2))
	board.refresh_error_state(wrong)
	board.setup(5, 5, {Vector2i(1, 1): {"area": 4, "shape": ShikakuLogic.SHAPE_ABSENT}})
	assert_true(board.rect_is_wrong.is_empty(),
		"rect_is_wrong must be cleared on setup()")


# ---------------------------------------------------------------------------
# Fix 3 — per-anchor accessible Label controls for screen readers
# ---------------------------------------------------------------------------

func test_setup_creates_per_anchor_accessible_labels() -> void:
	# before_each sets up with 2 anchors at (1,1) and (3,0).
	var labels: Array = []
	for child in board.get_children():
		if child.is_in_group("shikaku_accessible_label"):
			labels.append(child)
	assert_eq(labels.size(), 2, "setup must create exactly one accessible Label per anchor")


func test_accessible_labels_have_focus_mode_all() -> void:
	for child in board.get_children():
		if not child.is_in_group("shikaku_accessible_label"):
			continue
		var lbl: Label = child as Label
		assert_eq(lbl.focus_mode, Control.FOCUS_ALL,
			"Per-anchor accessible label must be keyboard-focusable (FOCUS_ALL)")


func test_accessible_labels_text_is_non_empty() -> void:
	for child in board.get_children():
		if not child.is_in_group("shikaku_accessible_label"):
			continue
		var lbl: Label = child as Label
		assert_false(lbl.text.is_empty(),
			"Per-anchor accessible label must carry a non-empty description text")


func test_accessible_labels_recreated_on_setup() -> void:
	# Calling setup() again must replace the old labels with new ones.
	board.setup(4, 4, {
		Vector2i(0, 0): {"area": 4, "shape": ShikakuLogic.SHAPE_ABSENT},
		Vector2i(2, 2): {"area": 4, "shape": ShikakuLogic.SHAPE_SQUARE},
		Vector2i(3, 3): {"area": 0, "shape": ShikakuLogic.SHAPE_TALL},
	})
	var labels: Array = []
	for child in board.get_children():
		if child.is_in_group("shikaku_accessible_label"):
			labels.append(child)
	assert_eq(labels.size(), 3,
		"Calling setup() again must create exactly one label per new anchor")
