extends "res://scripts/ui/guides/deduction.gd"


func _mount_crosslights(model: CrosslightsLogic) -> void:
	var board := CrosslightsBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.move_requested.connect(_on_move)
	board.notice_changed.connect(_on_deduction_notice)


func build() -> void:
	_mount_crosslights(CrosslightsGenerator.generate(0, 0))
	_host.steps = [
		{
			"cell": 7, "value": CrosslightsLogic.SLASH,
			"instruction": "Tap the last tile on beam A.",
			"why": "Solid letters send light. The / mirror turns A up, away from its ring.",
			"nudge": "Tap once at the right end of the second row.",
		},
		{
			"cell": 7, "value": CrosslightsLogic.BACKSLASH,
			"instruction": "Tap that mirror again to turn it.",
			"why": "A needs to go down. The matching ring lights up and gets a check.",
			"nudge": "Tap the same mirror once more, not the ring.",
		},
		{
			"cell": 10, "value": CrosslightsLogic.SLASH,
			"instruction": "Turn beam B left into its ring.",
			"why": "Leave the crossing empty so both beams pass straight through.",
			"nudge": "Tap on B, one tile below the crossing.",
		},
	]
	_host.set_copy("Both rings are lit! A mirror bends every beam that hits it. On harder boards, try sharing one.",
			"Tap to place, turn, then clear. Right-click cycles backwards.")


func _on_move(index: int, value: int) -> void:
	if _host.is_completed:
		return
	var step := _host.steps[_host.step_index]
	var board := _host.active_board as CrosslightsBoard
	if index != step.cell or value != step.value or not board.logic.move(index, value):
		_host.show_nudge(step.nudge)
		return
	board.refresh()
	_host.advance_step(board.cell_rect(index).get_center())


func update_status_strip() -> void:
	var model := _host.active_logic as CrosslightsLogic
	var counts := model.progress()
	_host.set_status_meters("%d / %d linked" % [counts.x, counts.y], counts.x, counts.y,
			"Mirrors left  %d" % model.mirrors_left())


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as CrosslightsBoard
	if board and board.grid_rect().size.x >= 10.0:
		_draw_cell_target(board.cell_rect(step.cell), pulse, cue_color, backing)
