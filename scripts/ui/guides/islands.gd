extends MicroTutorialGuides


func build() -> void:
	var clues := PackedInt32Array([
		1, 0, 2, 0, 0,
		0, 0, 0, 0, 0,
		3, 0, 0, 0, 1,
		0, 0, 0, 0, 0,
		1, 0, 3, 0, 0,
	])
	var model := IslandsLogic.new(IslandsPuzzle.new(5, clues))
	# Pre-carve 11 of the 14 Sea cells, leaving 3 clear teaching moves: 1, 13, 21.
	var pre_sea: Array[int] = [4, 5, 6, 7, 8, 9, 15, 16, 17, 18, 19]
	var stroke: Array[Dictionary] = []
	for idx in pre_sea:
		stroke.append({"index": idx, "to": IslandsLogic.SEA})
	model.apply_stroke(stroke)

	var board := IslandsBoard.new()
	board.active_tool = IslandsBoard.TOOL_SEA
	_host.mount_board(board, model)
	board.setup(model)
	board.stroke_finished.connect(_on_islands_stroke)
	board.land_toggled.connect(func(_idx: int) -> void:
		if not _host.is_completed and _host.step_index < _host.steps.size():
			_host.show_nudge(str(_host.steps[_host.step_index]["nudge"]))
	)

	_host.steps = [
		{
			"cell": 1,
			"instruction": "Paint Sea between the 1 and the 2 at the top.",
			"why": "Every number shows its island's exact size, and two islands can never touch edge-to-edge.",
			"nudge": "Tap the pulsing square right between 1 and 2 to carve Sea water there.",
		},
		{
			"cell": 13,
			"instruction": "Carve Sea beside the 1 on the right.",
			"why": "This splits the 3-island from the 1-island AND connects the upper and lower ocean channels.",
			"nudge": "Tap the pulsing square to the left of the right-hand 1.",
		},
		{
			"cell": 21,
			"instruction": "Carve the last Sea square between bottom 1 and 3.",
			"why": "Every island matches its count and all Sea forms one connected ocean with no 2×2 pools.",
			"nudge": "Tap the pulsing bottom square between 1 and 3 to finish the archipelago.",
		},
	]
	_host.set_copy(
		"Every island matches its medallion, and all Sea flows in one pool-free ocean! Use Land dots to mark safe island cells.",
		"Tap or drag to carve Sea channels around islands."
	)


func _on_islands_stroke(recorded: Array) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as IslandsLogic
	var board := _host.active_board as IslandsBoard
	var hit_target := false
	for item in recorded:
		var idx := int(item["index"])
		var to_val := int(item["to"])
		if idx == target and to_val == IslandsLogic.SEA:
			hit_target = true
		else:
			# Revert any non-target cells painted during a drag.
			model.set_cell_direct(idx, int(item["from"]))
	if hit_target:
		model.commit_live_stroke([{"index": target, "from": IslandsLogic.EMPTY, "to": IslandsLogic.SEA}])
		board.refresh(target, _host.animations_enabled())
		var n := model.puzzle.size
		_host.advance_step(board.cell_rect(target % n, target / n).get_center())
	else:
		board.refresh(-1, _host.animations_enabled())
		_host.show_nudge(str(step["nudge"]))


func update_status_strip() -> void:
	var model := _host.active_logic as IslandsLogic
	if model:
		_host.set_status_meters(
			"Sea  %d / %d" % [model.sea_count, model.puzzle.target_sea],
			mini(model.sea_count, model.puzzle.target_sea),
			model.puzzle.target_sea,
			"Islands  %d / %d" % [model.satisfied_count, model.clue_count]
		)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as IslandsBoard
	if board and board.logic and board.grid_rect().size.x >= 10.0:
		var idx := int(step["cell"])
		var n := board.logic.puzzle.size
		_draw_cell_target(board.cell_rect(idx % n, idx / n), pulse, cue_color, backing)
