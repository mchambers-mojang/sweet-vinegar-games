extends MicroTutorialGuides


func build() -> void:
	var data := {
		"size": 5,
		"tanks": [
			0, 0, 1, 1, 2,
			0, 0, 1, 1, 2,
			3, 3, 3, 2, 2,
			3, 4, 4, 5, 5,
			4, 4, 4, 5, 5,
		],
		"row_targets": [0, 2, 2, 3, 5],
		"column_targets": [3, 2, 1, 3, 3],
		# Tanks 3 & 4 pre-filled; tanks 0, 2, 5 empty -> 3 clean water-fill moves!
		"levels": [2, 2, 3, 3, 4, 5],
	}
	var model := AquariumLogic.new()
	model.setup(data)
	var board := AquariumBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.cell_tapped.connect(_on_aquarium_tap)

	_host.steps = [
		{
			"tank": 0,
			"row": 1,
			"cells": [5, 6],
			"instruction": "Tap the bottom row of the top-left tank.",
			"why": "Water spreads horizontally across the entire tank at the row you tap — matching Row 2's target of 2!",
			"nudge": "Tap either pulsing square in the bottom row of the top-left tank.",
		},
		{
			"tank": 2,
			"row": 2,
			"cells": [13, 14],
			"instruction": "Fill the bottom row of the tall right tank.",
			"why": "Row 3 needs 2 wet squares, and the bottom of this L-shaped tank holds exactly 2.",
			"nudge": "Tap either pulsing square along the bottom of the right-hand L tank.",
		},
		{
			"tank": 5,
			"row": 3,
			"cells": [18, 19],
			"instruction": "Tap the top row of the bottom-right tank.",
			"why": "Gravity fills every row beneath your tap inside a tank — filling both Rows 4 and 5 at once!",
			"nudge": "Tap either pulsing square in the upper row of the bottom-right tank.",
		},
	]
	_host.set_copy(
		"Every row and column target is matched! Remember: water always settles flat across a tank and fills everything below it.",
		"Tap a row inside a tank to set its water level."
	)


func _on_aquarium_tap(index: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as AquariumLogic
	var board := _host.active_board as AquariumBoard
	var tank := model.tanks[index]
	var row := index / model.size
	if tank == int(step["tank"]) and row == int(step["row"]):
		if model.tap(index) >= 0:
			board.update_level(tank, _host.animations_enabled(), index)
			var grid := board.grid_rect()
			var cs := grid.size.x / float(model.size)
			var center := grid.position + Vector2((index % model.size) + 0.5, row + 0.5) * cs
			_host.advance_step(center)
	else:
		_host.show_nudge(str(step["nudge"]))


static func _aquarium_matched_lines(model: AquariumLogic) -> int:
	var matched := 0
	for i in model.size:
		if model.row_counts[i] == model.row_targets[i]:
			matched += 1
		if model.column_counts[i] == model.column_targets[i]:
			matched += 1
	return matched


func update_status_strip() -> void:
	var model := _host.active_logic as AquariumLogic
	if model:
		var matched := _aquarium_matched_lines(model)
		_host.set_status_meters("Lines  %d / %d" % [matched, model.size * 2], matched, model.size * 2)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as AquariumBoard
	var model := _host.active_logic as AquariumLogic
	if board == null or model == null or board.grid_rect().size.x < 10.0:
		return
	var grid := board.grid_rect()
	var cs := grid.size.x / float(model.size)
	var cells: Array = step["cells"]
	if cells.is_empty():
		return
	var first := int(cells[0])
	var merged := Rect2(grid.position + Vector2((first % model.size) * cs, (first / model.size) * cs), Vector2(cs, cs))
	for raw_idx in cells:
		var idx := int(raw_idx)
		merged = merged.merge(Rect2(grid.position + Vector2((idx % model.size) * cs, (idx / model.size) * cs), Vector2(cs, cs)))
	_draw_cell_target(merged, pulse, cue_color, backing)
