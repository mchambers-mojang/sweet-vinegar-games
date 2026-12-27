extends MicroTutorialGuides


func build() -> void:
	# 4×4 max-degree-3 spanning tree with source at (1,1)=5.
	var sol := PackedByteArray([
		2, 14, 10, 8,
		6, 11, 12, 4,
		5, 6, 11, 13,
		1, 1, 2, 9,
	])
	var init_masks := sol.duplicate()
	# Rotate 3 tiles 1 click CCW so 1 CW tap energizes each wing!
	init_masks[6] = PipesPuzzle.rotate_mask(sol[6], 3)
	init_masks[4] = PipesPuzzle.rotate_mask(sol[4], 3)
	init_masks[15] = PipesPuzzle.rotate_mask(sol[15], 3)

	_mount_pipes(PipesPuzzle.new(4, 5, sol, init_masks))

	_host.steps = [
		{
			"cell": 6,
			"instruction": "Tap the elbow right of the power hub to rotate it.",
			"why": "Every tap turns a pipe 90° clockwise — aligning open ends lets power surge through.",
			"nudge": "Tap the pulsing pipe right beside the glowing hub to link it up.",
		},
		{
			"cell": 4,
			"instruction": "Rotate the left pipe to energize the left branch.",
			"why": "Notice the whole column lights up at once as soon as it connects to the hub!",
			"nudge": "Tap the pulsing pipe to the left of the hub to connect the left column.",
		},
		{
			"cell": 15,
			"instruction": "Rotate the bottom-right corner to power the final branch.",
			"why": "Lighting every pipe with zero loose ends and zero closed loops solves the network.",
			"nudge": "Tap the pulsing bottom-right corner once to connect the last two pipes.",
		},
	]
	_host.set_copy(
		"100% energized with zero loops! Right-click (or use Lock mode) on solved tiles so you don't bump them.",
		"Tap any tile to rotate it 90° clockwise."
	)


func _mount_pipes(puzzle: PipesPuzzle) -> void:
	var model := PipesLogic.new(puzzle)
	var board := PipesBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.tile_tapped.connect(_on_pipes_tap)


func _on_pipes_tap(index: int, lock_action: bool) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as PipesLogic
	var board := _host.active_board as PipesBoard
	if index == target and not lock_action:
		var res := model.rotate(index, 1)
		if res.get("changed", false):
			board.animate_tile(index, 1, _host.animations_enabled())
			_host.advance_step(board.cell_rect(index).get_center())
	elif index == target and lock_action:
		_host.show_nudge("Left-click or tap this pipe to rotate it first (right-click locks tiles).")
	else:
		_host.show_nudge(str(step["nudge"]))


func update_status_strip() -> void:
	var model := _host.active_logic as PipesLogic
	if model:
		_host.set_status_meters(
			"Powered  %d / %d" % [model.powered_count, model.puzzle.cell_count()],
			model.powered_count,
			model.puzzle.cell_count()
		)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as PipesBoard
	if board and board.grid_rect().size.x >= 10.0:
		_draw_cell_target(board.cell_rect(int(step["cell"])), pulse, cue_color, backing)
