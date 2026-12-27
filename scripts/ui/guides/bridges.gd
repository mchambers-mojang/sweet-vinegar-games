extends "res://scripts/ui/guides/deduction.gd"


func build() -> void:
	var clues: Array[int] = []
	clues.resize(25)
	clues[0] = 2   # Island 0 (top-left)
	clues[4] = 3   # Island 1 (top-right)
	clues[20] = 1  # Island 2 (bottom-left)
	clues[24] = 2  # Island 3 (bottom-right)
	var model := BridgesLogic.new(0, clues)
	# Routes: 0=(0,1), 1=(0,2), 2=(1,3), 3=(2,3). Pre-build route 1 (0<->2).
	model.configure(0, [0, 1, 0, 0], [1, 1, 2, 0])
	var board := BridgesBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.move_requested.connect(_on_bridges_move)
	board.notice_changed.connect(_on_deduction_notice)

	_host.steps = [
		{
			"route": 0,
			"value": 1,
			"instruction": "Build a bridge between the top 2 and 3.",
			"why": "Tap the water between two islands (or drag from one island to the other). The 2 is now satisfied!",
			"nudge": "Tap along the pulsing top route (or drag between the top 2 and 3).",
		},
		{
			"route": 2,
			"value": 1,
			"instruction": "Connect the top-right 3 down to the bottom-right 2.",
			"why": "All islands must connect into one single network without crossing other bridges.",
			"nudge": "Tap along the pulsing right-hand route (or drag between 3 and 2).",
		},
		{
			"route": 2,
			"value": 2,
			"instruction": "Add a second bridge on the right route.",
			"why": "Two islands can share up to 2 parallel bridges — matching both the 3 and the 2 to solve the map!",
			"nudge": "Tap the pulsing right-hand bridge once more (or drag between 3 and 2 again) to double it.",
		},
	]
	_host.set_copy(
		"Every island matches its bridge count in one connected network! Tap a double bridge again to clear it.",
		"Tap between two islands, or drag from island to island."
	)


func _on_bridges_move(index: int, value: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as BridgesLogic
	var board := _host.active_board as BridgesBoard
	if index == int(step["route"]) and value == int(step["value"]):
		if model.move(index, value):
			board.refresh(index)
			var pair := model.routes[index]
			var grid := board.grid_rect()
			var mid := (board._center(pair.x, grid) + board._center(pair.y, grid)) * 0.5
			_host.advance_step(mid)
	else:
		_host.show_nudge(str(step["nudge"]))


func update_status_strip() -> void:
	var model := _host.active_logic as BridgesLogic
	if model:
		var p := model.progress()
		_host.set_status_meters("Islands  %d / %d" % [p.x, p.y], p.x, p.y)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as BridgesBoard
	var model := _host.active_logic as BridgesLogic
	if board == null or model == null or board.grid_rect().size.x < 10.0:
		return
	var route := int(step["route"])
	var pair := model.routes[route]
	var grid := board.grid_rect()
	var a := board._center(pair.x, grid)
	var b := board._center(pair.y, grid)
	var dir := (b - a).normalized()
	var gap := grid.size.x / (model.side + 0.8)
	var p1 := a + dir * gap * 0.48
	var p2 := b - dir * gap * 0.48
	var mid := (p1 + p2) * 0.5
	var ov := _host.cue_overlay()
	ov.draw_line(p1, p2, Color(cue_color, 0.25 + 0.2 * pulse), maxf(10.0, gap * 0.22), true)
	ov.draw_line(p1, p2, backing, 5.5, true)
	ov.draw_line(p1, p2, cue_color, 3.2, true)
	var r := maxf(8.0, gap * 0.16)
	ov.draw_arc(mid, r, 0.0, TAU, 28, backing, 4.2, true)
	ov.draw_arc(mid, r, 0.0, TAU, 28, cue_color, 2.5, true)
	ov.draw_arc(mid, r + 4.0 + 6.0 * pulse, 0.0, TAU, 28, Color(cue_color, 0.72 - 0.42 * pulse), 2.0, true)
