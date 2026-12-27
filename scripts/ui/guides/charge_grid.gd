extends MicroTutorialGuides


func build() -> void:
	var cells: Array[int] = [
		-7, 4, 0, 0,
		0, 3, 0, 5,
		0, 0, 0, -5,
	]
	var model := ChargeGridLogic.new(0, cells)
	var board := ChargeGridBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.move_requested.connect(_on_charge_grid_move)
	board.selection_changed.connect(_on_charge_grid_selection)

	_host.steps = [
		{
			"source": 5,
			"target": 1,
			"instruction": "Move 3 up onto 4 to combine them into 7.",
			"why": "Combining adds both numbers together — and the square you leave goes dark.",
			"nudge": "Drag 3 up onto 4, or tap 3 and then tap 4.",
		},
		{
			"source": 1,
			"target": 0,
			"instruction": "Deliver 7 left into Battery A.",
			"why": "Battery A needs exactly 7 — it locks in with a ✓ as soon as it's full.",
			"nudge": "Drag 7 left into Battery A, or tap 7 and then tap A.",
		},
		{
			"source": 7,
			"target": 11,
			"instruction": "Send 5 down into Battery B to solve the circuit.",
			"why": "Filling both batteries with zero charge left over completes the grid.",
			"nudge": "Drag 5 down into Battery B, or tap 5 and then tap B.",
		},
	]
	_host.set_copy(
		"Both batteries are full with no charge wasted. Merge leaves first so a dark square never strands a number.",
		"Drag along a wire, or tap a number then its neighbor."
	)


func _on_charge_grid_move(source: int, target: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as ChargeGridLogic
	var board := _host.active_board as ChargeGridBoard
	if source == int(step["source"]) and target == int(step["target"]):
		if model.move(source, target):
			var center := board.cell_rect(target).get_center()
			board.refresh(target)
			_host.advance_step(center)
	else:
		board.clear_selection()
		if _host.step_index == 0 and source == 1 and target == 0:
			_host.show_nudge("Combine 3 onto 4 first — moving 4 early would leave 3 stranded behind a dark square!")
		elif _host.step_index == 0 and source == 1 and target == 5:
			_host.show_nudge("Move 3 up onto 4 instead so the combined 7 stays next to Battery A.")
		else:
			_host.show_nudge(str(step["nudge"]))


func _on_charge_grid_selection() -> void:
	if _host.is_completed:
		return
	var board := _host.active_board as ChargeGridBoard
	if board and not board.notice.is_empty():
		_host.show_nudge(board.notice)
	_host.redraw_cue()


func meter_colors() -> PackedColorArray:
	return [ChargeGridBoard.battery_color(true), ChargeGridBoard.battery_color(false)]


func board_aspect_ratio() -> float:
	return 0.78


func update_status_strip() -> void:
	var model := _host.active_logic as ChargeGridLogic
	if model:
		var goal_a := -model.initial[0]
		var goal_b := -model.initial[-1]
		var fill_a := goal_a + model.values[0]
		var fill_b := goal_b + model.values[-1]
		_host.set_dual_meters("A  %d / %d" % [fill_a, goal_a], fill_a, goal_a,
				"B  %d / %d" % [fill_b, goal_b], fill_b, goal_b)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as ChargeGridBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var source := int(step["source"])
	var target := int(step["target"])
	var src_rect := board.cell_rect(source)
	var dst_rect := board.cell_rect(target)
	var side := src_rect.size.x
	if board.selected != source:
		_host.draw_rounded_cue_box(src_rect.grow(-side * 0.05), roundi(side * 0.22), cue_color, backing, 2.6 + 1.0 * pulse)
	_host.draw_rounded_cue_box(dst_rect.grow(-side * 0.04), roundi(side * 0.22), cue_color, backing, 3.0 + 1.4 * pulse)
	var start := src_rect.get_center()
	var end := dst_rect.get_center()
	var dir := (end - start).normalized()
	var arrow_start := start + dir * side * 0.31
	var arrow_end := end - dir * side * 0.31
	_host.draw_directional_arrow(arrow_start, arrow_end, cue_color, backing, maxf(3.0, side * 0.052), maxf(8.5, side * 0.145))
	if _host.animations_enabled():
		var t := fmod(_host.pulse_phase() / TAU, 1.0)
		var spark_pos := arrow_start.lerp(arrow_end, t)
		var ov := _host.cue_overlay()
		ov.draw_circle(spark_pos, maxf(4.0, side * 0.075), backing, true, -1, true)
		ov.draw_circle(spark_pos, maxf(2.8, side * 0.05), cue_color, true, -1, true)
