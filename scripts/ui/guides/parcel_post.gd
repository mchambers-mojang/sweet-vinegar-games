extends MicroTutorialGuides


func build() -> void:
	var model := ParcelPostLogic.new(0, ".b..Ba.A.", [[1, 2], [1, 4], [2, 5], [3, 4], [3, 6],
			[4, 5], [4, 7], [5, 8], [6, 7], [7, 8]], [6, 7, 4, 5, 2, 1])
	var board := ParcelPostBoard.new()
	_host.mount_board(board, model)
	board.bind_bag(_host.get_node("%StatusSecondary"))
	board.setup(model)
	board.drive_requested.connect(_drive)
	_host.steps = [
		{
			"cell": 7,
			"instruction": "Drive right to pick up box A.",
			"why": "Tap the next stop or drag from the van. Pickups are automatic.",
			"nudge": "Take the dotted street to box A, just right of the van.",
		},
		{
			"cell": 4,
			"instruction": "Drive up to collect box B.",
			"why": "You can carry two parcels. The arrow marks a spent street.",
			"nudge": "Take the street up to the box in the middle.",
		},
		{
			"cell": 5,
			"instruction": "Drive right to house A.",
			"why": "The matching house takes A, leaving room for another box.",
			"nudge": "Visit the house to the right of the van to deliver A.",
		},
	]
	_host.set_copy("A delivered! Only B is still in your bag. Revisit junctions, but never reuse a street.",
			"Take each box to its matching house.")


func _drive(index: int) -> void:
	if _host.is_completed:
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as ParcelPostLogic
	var board := _host.active_board as ParcelPostBoard
	if index != step.cell or not model.drive(index):
		_host.show_nudge(step.nudge)
		return
	board.refresh()
	_host.advance_step(board.cell_rect(index).get_center())


func handle_key_input(event: InputEventKey) -> bool:
	return (_host.active_board as ParcelPostBoard).drive_key(event.keycode)


func update_status_strip() -> void:
	var model := _host.active_logic as ParcelPostLogic
	var done := model.delivered.length()
	_host.set_status_meters("Delivered  %d / 2" % done, done, 2, "Bag")


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as ParcelPostBoard
	if board and board.grid_rect().size.x >= 10.0:
		_draw_cell_target(board.cell_rect(step.cell), pulse, cue_color, backing)
