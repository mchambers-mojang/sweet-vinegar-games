extends MicroTutorialGuides


func build() -> void:
	var anchors := {
		Vector2i(1, 0): {"area": 6, "shape": ShikakuLogic.SHAPE_ABSENT},
		Vector2i(0, 3): {"area": 6, "shape": ShikakuLogic.SHAPE_ABSENT},
		Vector2i(4, 0): {"area": 4, "shape": ShikakuLogic.SHAPE_ABSENT},
		Vector2i(4, 2): {"area": 6, "shape": ShikakuLogic.SHAPE_ABSENT},
		Vector2i(3, 4): {"area": 3, "shape": ShikakuLogic.SHAPE_ABSENT},
	}
	var solution: Array[Rect2i] = [
		Rect2i(0, 0, 3, 2),
		Rect2i(0, 2, 2, 3),
		Rect2i(3, 0, 2, 2),
		Rect2i(2, 2, 3, 2),
		Rect2i(2, 4, 3, 1),
	]
	_mount_puzzle(anchors, solution, ShikakuLogic.RULE_SET_STANDARD)

	_host.steps = [
		{
			"rect": Rect2i(3, 0, 2, 2),
			"instruction": "Drag a 2×2 square over the 4 in the top-right.",
			"why": "Every rectangle must contain one number matching its area. The 6 below blocks a 1×4 strip — forcing 2×2!",
			"nudge": "Drag across the pulsing 2×2 top-right corner to cover 4 squares around the 4.",
		},
		{
			"rect": Rect2i(2, 2, 3, 2),
			"instruction": "Drag a 3×2 rectangle covering the 6 in the middle-right.",
			"why": "Going vertically would swallow the 3 below — so this 6 must stretch 3 wide by 2 tall!",
			"nudge": "Drag from the pulsing top-left to bottom-right of the 3×2 outline around the 6.",
		},
		{
			"rect": Rect2i(2, 4, 3, 1),
			"instruction": "Drag across the final 3 squares along the bottom-right.",
			"why": "Every square on the grid is now covered once by a rectangle matching its number!",
			"nudge": "Drag across the last 3 pulsing squares at the bottom-right to finish.",
		},
	]
	_host.set_copy(
		"Every number owns a rectangle matching its exact area with zero gaps or overlaps! Tap any rectangle to erase it.",
		"Drag from one corner to the opposite corner to draw a rectangle."
	)


func _mount_puzzle(anchors: Dictionary, solution: Array[Rect2i], mode: int) -> void:
	var model := ShikakuLogic.new()
	model.init_from_generated({
		"width": 5, "height": 5, "anchors": anchors, "solution": solution,
	}, 1, mode)
	var board := ShikakuBoard.new()
	_host.mount_board(board, model)
	board.setup(5, 5, anchors, mode)
	for rect in solution.slice(0, 2):
		model.place_rectangle(rect.position.x, rect.position.y, rect.size.x, rect.size.y)
		board.add_rect(rect)
	board.rectangle_placed.connect(_on_shikaku_rect)
	board.rectangle_tapped.connect(_on_shikaku_rect_tapped)


func _on_shikaku_rect(rect: Rect2i) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var expected: Rect2i = step["rect"]
	var model := _host.active_logic as ShikakuLogic
	var board := _host.active_board as ShikakuBoard
	if rect == expected:
		var res := model.place_rectangle(rect.position.x, rect.position.y, rect.size.x, rect.size.y)
		if res.valid:
			board.add_rect(rect)
			var a := board.get_cell_screen_rect(rect.position.x, rect.position.y)
			var b := board.get_cell_screen_rect(rect.end.x - 1, rect.end.y - 1)
			_host.advance_step(a.merge(b).get_center())
			return
	# Explain why the dragged rectangle doesn't fit this move
	for existing in model.placed_rects:
		if existing.intersects(rect):
			_host.show_nudge("Rectangles can't overlap — drag inside the pulsing open squares.")
			return
	_nudge_size(rect, expected, step)


func _nudge_size(rect: Rect2i, expected: Rect2i, step: Dictionary) -> void:
	var expected_area := expected.size.x * expected.size.y
	var drawn_area := rect.size.x * rect.size.y
	if drawn_area != expected_area:
		_host.show_nudge("That covers %d square%s, but the clue needs %d — match the pulsing outline." % [
			drawn_area, "" if drawn_area == 1 else "s", expected_area
		])
	else:
		_host.show_nudge(str(step["nudge"]))


func _on_shikaku_rect_tapped(_index: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	_host.show_nudge("Keep the placed rectangles in place — drag inside the pulsing outline instead.")


func update_status_strip() -> void:
	var model := _host.active_logic as ShikakuLogic
	if model:
		var placed := model.placed_rects.size()
		var total := model.solution.size()
		_host.set_status_meters("Rectangles  %d / %d" % [placed, total], mini(placed, total), total)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as ShikakuBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var rect: Rect2i = step["rect"]
	var a := board.get_cell_screen_rect(rect.position.x, rect.position.y)
	var b := board.get_cell_screen_rect(rect.end.x - 1, rect.end.y - 1)
	var bounds := a.merge(b)
	var side := a.size.x
	_host.draw_rounded_cue_box(bounds.grow(-side * 0.05), maxi(6, roundi(side * 0.16)), cue_color, backing, 2.8 + 1.4 * pulse)
	if _host.animations_enabled():
		_host.draw_rounded_cue_box(bounds.grow(2.0 + 4.0 * pulse), maxi(8, roundi(side * 0.18)),
				Color(cue_color, 0.72 - 0.42 * pulse), Color.TRANSPARENT, 2.0)
	if board.mode == ShikakuLogic.RULE_SET_PERIMETERS:
		# Mark the two targets without drawing an arrow through the clue.
		for cell: Rect2 in [a, b]:
			_host.draw_rounded_cue_box(cell.grow(-side * 0.12), roundi(side * 0.15), cue_color, backing, 2.0)
		return
	var start := a.get_center()
	var end := b.get_center()
	var dir := (end - start).normalized()
	if start.distance_to(end) > side * 0.5:
		var arrow_start := start + dir * side * 0.18
		var arrow_end := end - dir * side * 0.18
		_host.draw_directional_arrow(arrow_start, arrow_end, cue_color, backing, maxf(2.8, side * 0.05), maxf(8.0, side * 0.14))
