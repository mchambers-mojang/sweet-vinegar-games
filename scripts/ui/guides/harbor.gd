extends MicroTutorialGuides


func build() -> void:
	var model := HarborLogic.new(HarborGenerator.example(5))
	var board := HarborBoard.new()
	var fleet := HarborFleet.new()
	_host.mount_board_with_dock(board, fleet, model, 0.12, 44.0, 52.0)
	fleet.setup(model.puzzle.fleet)
	board.setup(model)
	board.cell_tapped.connect(_tap)
	board.line_tapped.connect(_tap_line)
	_host.steps = [
		{
			"cell": 2,
			"instruction": "Tap just right of the bow to add a ship square.",
			"why": "The bow already counts as one square. Its arrow points along the ship.",
			"nudge": "Follow the arrow one square to the right. Use Ship, not Water.",
		},
		{
			"cell": 3,
			"instruction": "Extend the ship one more square to the right.",
			"why": "The top row needs three ship squares. Waves in a porthole are fixed water.",
			"nudge": "Tap the gap between the ship and the waves.",
		},
		{
			"line": 1,
			"instruction": "Tap the 0 to the left of the second row.",
			"why": "Zero means no ships. Tap any checked number to fill its line with water.",
			"nudge": "Tap the checked 0 on the left, not a square inside the row.",
		},
	]
	_host.set_copy(
			"One ship found! A pair and two singles remain. Ships cannot touch, even at corners. Water marks are optional.",
			"Tap a ship in the checklist to cross it off or restore it. This doesn't check your chart.")


func board_aspect_ratio() -> float:
	return 1.15


func apply_theme() -> void:
	_host.board_dock.modulate = MenuStyle.content_tint()


func _tap(index: int, water: bool) -> void:
	if _host.is_completed:
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as HarborLogic
	var board := _host.active_board as HarborBoard
	if water or index != step.get("cell", -1) or not model.mark(index, HarborLogic.SHIP):
		_host.show_nudge(step.nudge)
		return
	board.queue_redraw()
	_host.advance_step(board.cell_rect(index).get_center())


func _tap_line(line: int) -> void:
	if _host.is_completed:
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as HarborLogic
	var board := _host.active_board as HarborBoard
	if line != step.get("line", -1) or not model.fill_line(line):
		_host.show_nudge(step.nudge)
		return
	board.queue_redraw()
	_host.advance_step(board.line_rect(line).get_center())


func update_status_strip() -> void:
	var model := _host.active_logic as HarborLogic
	_host.set_status_meters("Ship squares  %d / 7" % model.ship_count, model.ship_count, 7)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as HarborBoard
	if board and board.grid_rect().size.x >= 10.0:
		var rect := board.cell_rect(step.cell) if step.has("cell") else board.line_rect(step.line)
		_draw_cell_target(rect, pulse, cue_color, backing)
