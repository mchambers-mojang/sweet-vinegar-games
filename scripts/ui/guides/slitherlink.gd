extends "res://scripts/ui/guides/deduction.gd"


func build() -> void:
	var model := SlitherlinkLogic.new(0)
	var blank := SlitherlinkLogic.BLANK
	model.clues = [
		blank, 2, 2, blank,
		blank, blank, 0, 3,
		blank, 2, 2, 2,
		blank, blank, blank, blank,
	]
	var prefilled_pairs: Array[Vector2i] = [
		Vector2i(1, 2), Vector2i(2, 3), Vector2i(3, 8), Vector2i(8, 9), Vector2i(9, 14),
		Vector2i(1, 6), Vector2i(6, 11), Vector2i(11, 16), Vector2i(16, 17),
	]
	var cross_pairs: Array[Vector2i] = [Vector2i(8, 13), Vector2i(12, 13)]
	var step_pairs: Array[Vector2i] = [Vector2i(13, 14), Vector2i(13, 18), Vector2i(17, 18)]

	var start: Array[int] = []
	start.resize(model.edges.size())
	var answer: Array[int] = []
	answer.resize(model.edges.size())

	for pair in prefilled_pairs:
		var idx := model.edge_between(pair.x, pair.y)
		start[idx] = SlitherlinkLogic.LINE
		answer[idx] = SlitherlinkLogic.LINE
	for pair in cross_pairs:
		var idx := model.edge_between(pair.x, pair.y)
		start[idx] = SlitherlinkLogic.CROSS
	var target_edges: Array[int] = []
	for pair in step_pairs:
		var idx := model.edge_between(pair.x, pair.y)
		answer[idx] = SlitherlinkLogic.LINE
		target_edges.append(idx)

	model.configure(0, start, answer)
	var board := SlitherlinkBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.highlight = target_edges[0]
	board.move_requested.connect(_on_slitherlink_move)
	board.notice_changed.connect(_on_deduction_notice)

	_host.steps = [
		{
			"edge": target_edges[0],
			"dots": step_pairs[0],
			"instruction": "Tap the bottom edge of the 3.",
			"why": "A 3 needs three lines around its square — the 0 next door rules out the left side.",
			"nudge": "Tap the pulsing edge right beneath the 3 to complete its three lines.",
		},
		{
			"edge": target_edges[1],
			"dots": step_pairs[1],
			"instruction": "Continue the line straight down from that dot.",
			"why": "Every active dot needs exactly 2 lines — a path can't end early or branch.",
			"nudge": "Tap the pulsing vertical edge below the corner dot to keep the path going.",
		},
		{
			"edge": target_edges[2],
			"dots": step_pairs[2],
			"instruction": "Close the final gap to finish one loop.",
			"why": "Joining the last two loose ends satisfies every clue in a single continuous loop.",
			"nudge": "Tap the pulsing bottom edge to connect both loose ends.",
		},
	]
	_host.set_copy(
		"You built one continuous loop matching every clue. Tap any edge twice if you want an optional X mark.",
		"Tap between two dots to draw a line."
	)


func _on_slitherlink_move(index: int, value: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as SlitherlinkLogic
	var board := _host.active_board as SlitherlinkBoard
	if index == int(step["edge"]) and value == SlitherlinkLogic.LINE:
		if model.move(index, value):
			var mid := _slitherlink_edge_midpoint(index)
			_host.advance_step(mid)
			board.refresh(int(_host.steps[_host.step_index]["edge"]) if not _host.is_completed else -1)
	elif index == int(step["edge"]):
		_host.show_nudge("Tap or left-click the pulsing edge to draw a line (not an X).")
	else:
		_host.show_nudge(str(step["nudge"]))


func _slitherlink_dot_pos(dot: int) -> Vector2:
	var board := _host.active_board as SlitherlinkBoard
	var model := _host.active_logic as SlitherlinkLogic
	if board == null or model == null:
		return Vector2.ZERO
	var grid := board.grid_rect()
	var step := grid.size.x / float(model.size + 1)
	var width := model.size + 1
	return grid.position + Vector2(dot % width + 0.5, dot / width + 0.5) * step


func _slitherlink_edge_midpoint(edge_idx: int) -> Vector2:
	var model := _host.active_logic as SlitherlinkLogic
	if model == null or edge_idx < 0 or edge_idx >= model.edges.size():
		return Vector2.ZERO
	var pair := model.edges[edge_idx]
	return (_slitherlink_dot_pos(pair.x) + _slitherlink_dot_pos(pair.y)) * 0.5


func update_status_strip() -> void:
	var model := _host.active_logic as SlitherlinkLogic
	if model:
		var p := model.progress()
		_host.set_status_meters("Clues  %d / %d" % [p.x, p.y], p.x, p.y)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as SlitherlinkBoard
	var model := _host.active_logic as SlitherlinkLogic
	if board == null or model == null or board.grid_rect().size.x < 10.0:
		return
	var cell_step := board.grid_rect().size.x / float(model.size + 1)
	var pair: Vector2i = step["dots"]
	var a := _slitherlink_dot_pos(pair.x)
	var b := _slitherlink_dot_pos(pair.y)
	var mid := (a + b) * 0.5
	var ov := _host.cue_overlay()
	ov.draw_line(a, b, Color(cue_color, 0.28 + 0.22 * pulse), maxf(cell_step * 0.24, 9.0), true)
	ov.draw_line(a, b, backing, maxf(cell_step * 0.13, 5.0), true)
	ov.draw_line(a, b, cue_color, maxf(cell_step * 0.085, 3.2), true)
	var r_inner := maxf(cell_step * 0.16, 7.0)
	var r_outer := r_inner + (4.0 + 7.0 * pulse)
	ov.draw_arc(mid, r_inner, 0.0, TAU, 32, backing, 4.2, true)
	ov.draw_arc(mid, r_inner, 0.0, TAU, 32, cue_color, 2.6, true)
	ov.draw_arc(mid, r_outer, 0.0, TAU, 32, Color(cue_color, 0.75 - 0.45 * pulse), 2.2, true)
