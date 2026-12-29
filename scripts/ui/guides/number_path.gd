extends MicroTutorialGuides


func build() -> void:
	var checkpoints: Array[Dictionary] = [
		{"x": 0, "y": 0, "n": 1},
		{"x": 0, "y": 4, "n": 2},
		{"x": 4, "y": 4, "n": 3},
		{"x": 2, "y": 0, "n": 4},
	]
	var barriers: Array[Dictionary] = [
		{"r": 0, "c": 1, "dir": NumberPathLogic.DIR_RIGHT},
		{"r": 0, "c": 2, "dir": NumberPathLogic.DIR_DOWN},
		{"r": 1, "c": 3, "dir": NumberPathLogic.DIR_RIGHT},
		{"r": 3, "c": 3, "dir": NumberPathLogic.DIR_RIGHT},
	]
	var sol_coords: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(0, 2),
		Vector2i(1, 2), Vector2i(2, 2), Vector2i(2, 1), Vector2i(3, 1), Vector2i(3, 2),
		Vector2i(3, 3), Vector2i(2, 3), Vector2i(1, 3), Vector2i(0, 3), Vector2i(0, 4),
		Vector2i(1, 4), Vector2i(2, 4), Vector2i(3, 4), Vector2i(4, 4),
		Vector2i(4, 3), Vector2i(4, 2), Vector2i(4, 1), Vector2i(4, 0),
		Vector2i(3, 0), Vector2i(2, 0),
	]
	var sol_dicts: Array[Dictionary] = []
	for pt in sol_coords:
		sol_dicts.append({"x": pt.x, "y": pt.y})

	var model := NumberPathLogic.new()
	model.init_new_game(5, 5, NumberPathLogic.TIER_EASY, 1, {
		"checkpoints": checkpoints,
		"barriers": barriers,
		"solution_path": sol_dicts,
	})
	for i in range(1, 15):
		model.try_extend(sol_coords[i])

	var board := NumberPathBoard.new()
	_host.mount_board(board, model)
	board.setup(5, 5, checkpoints, barriers)
	board.set_path(model.current_path, false)
	board.path_drag_started.connect(_on_number_path_drag_started)
	board.path_cell_entered.connect(_on_number_path_cell_entered)

	_host.steps = [
		{
			"segment": [Vector2i(1, 4), Vector2i(2, 4), Vector2i(3, 4), Vector2i(4, 4)],
			"instruction": "Drag right from 2 across the bottom row to 3.",
			"why": "Connect checkpoints in strict order (1 → 2 → 3 → 4) by dragging along adjacent squares.",
			"nudge": "Drag from 2 all the way right into 3 along the bottom row.",
		},
		{
			"segment": [Vector2i(4, 3), Vector2i(4, 2), Vector2i(4, 1), Vector2i(4, 0)],
			"instruction": "Drag straight up the right column to the top corner.",
			"why": "Barriers seal off the left wall, and every single empty square on the grid must be visited once!",
			"nudge": "Drag from 3 straight up the right edge to the top-right corner.",
		},
		{
			"segment": [Vector2i(3, 0), Vector2i(2, 0)],
			"instruction": "Drag left into 4 to finish the path.",
			"why": "Walls block every other entrance to 4 — landing here visits all 25 squares and solves the puzzle!",
			"nudge": "Drag left from the top-right corner into 4 to complete the path.",
		},
	]
	_host.set_copy(
		"All 25 squares visited in one continuous trail from 1 to 4! Drag backward along your trail anytime to erase.",
		"Drag up, down, left, or right from the glowing path head."
	)


func _on_number_path_drag_started(cell: Vector2i) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var model := _host.active_logic as NumberPathLogic
	if model == null or cell == model.get_head():
		return
	var next_cell := _number_path_next_expected(model, _host.steps[_host.step_index])
	if cell == next_cell:
		_on_number_path_cell_entered(cell)


func _on_number_path_cell_entered(cell: Vector2i) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var model := _host.active_logic as NumberPathLogic
	var board := _host.active_board as NumberPathBoard
	if model == null or board == null:
		return
	var step := _host.steps[_host.step_index]
	var head := model.get_head()
	if cell == head:
		return
	var next_cell := _number_path_next_expected(model, step)
	if cell == next_cell:
		var res := model.try_extend(cell)
		if res.accepted:
			board.set_path(model.current_path)
			var seg: Array = step["segment"]
			if model.get_head() == seg[seg.size() - 1]:
				_host.advance_step(board.get_cell_center(cell.x, cell.y))
			else:
				_host._update_status_strip()
				_host.redraw_cue()
			return
	if model.has_barrier_between(head, cell):
		_host.show_nudge("A barrier blocks that edge — drag along the open arrow instead.")
	elif model.is_cell_in_path(cell):
		_host.show_nudge("Your path can't cross itself — keep dragging forward along the pulsing arrow.")
	else:
		_host.show_nudge(str(step["nudge"]))


static func _number_path_next_expected(model: NumberPathLogic, step: Dictionary) -> Vector2i:
	var seg: Array = step["segment"]
	for raw in seg:
		var pt: Vector2i = raw
		if not model.is_cell_in_path(pt):
			return pt
	return Vector2i(-1, -1)


func update_status_strip() -> void:
	var model := _host.active_logic as NumberPathLogic
	if model:
		var total := model.grid_width * model.grid_height
		var visited_cps := 0
		for cp in model.checkpoints:
			if model.is_cell_in_path(Vector2i(int(cp["x"]), int(cp["y"]))):
				visited_cps += 1
		_host.set_status_meters(
			"Squares  %d / %d" % [model.current_path.size(), total],
			model.current_path.size(),
			total,
			"Numbers  %d / %d" % [visited_cps, model.checkpoints.size()]
		)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as NumberPathBoard
	var model := _host.active_logic as NumberPathLogic
	if board == null or model == null or board.grid_rect().size.x < 10.0:
		return
	var seg: Array = step["segment"]
	if seg.is_empty():
		return
	var head := model.get_head()
	var dest: Vector2i = seg[seg.size() - 1]
	var side := board._get_cell_size()
	var dest_center := board.get_cell_center(dest.x, dest.y)
	var dest_rect := Rect2(dest_center - Vector2.ONE * side * 0.5, Vector2.ONE * side)
	_draw_cell_target(dest_rect, pulse, cue_color, backing)
	var start := board.get_cell_center(head.x, head.y)
	var dir := (dest_center - start).normalized()
	if start.distance_to(dest_center) > side * 0.45:
		var arrow_start := start + dir * side * 0.34
		var arrow_end := dest_center - dir * side * 0.34
		_host.draw_directional_arrow(arrow_start, arrow_end, cue_color, backing, maxf(3.0, side * 0.055), maxf(8.5, side * 0.15))
		if _host.animations_enabled():
			var t := fmod(_host.pulse_phase() / TAU, 1.0)
			var spark := arrow_start.lerp(arrow_end, t)
			var ov := _host.cue_overlay()
			ov.draw_circle(spark, maxf(4.0, side * 0.07), backing, true, -1, true)
			ov.draw_circle(spark, maxf(2.8, side * 0.048), cue_color, true, -1, true)
