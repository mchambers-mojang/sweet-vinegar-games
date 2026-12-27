extends "res://scripts/ui/guides/pipes.gd"


func build() -> void:
	mode_title = PipesPuzzle.MODE_NAMES[PipesPuzzle.RULE_SPLIT]
	var solution := PackedByteArray([
		2, 14, 8, 4,
		2, 13, 6, 13,
		2, 9, 5, 1,
		2, 10, 11, 8,
	])
	var initial := solution.duplicate()
	for index in [1, 6, 15]:
		initial[index] = PipesPuzzle.rotate_mask(solution[index], -1)
	_mount_pipes(PipesPuzzle.new(4, 5, solution, initial, PipesPuzzle.RULE_SPLIT, 14))

	_host.steps = [
		{
			"cell": 1,
			"instruction": "Turn the junction above A to power the top-left pipe.",
			"why": "Matching pipe ends carry power from A to the next tile.",
			"nudge": "Tap the pulsing junction just above A.",
		},
		{
			"cell": 6,
			"instruction": "Turn the elbow right of A to connect it to B below.",
			"why": "Trace each pipe back to its source. If A and B meet, both circuits short.",
			"nudge": "Tap the pulsing bend to the right of A.",
		},
		{
			"cell": 15,
			"instruction": "Turn the bottom-right pipe toward B.",
			"why": "Match the last two open ends to finish both circuits.",
			"nudge": "Tap the pipe just right of B.",
		},
	]
	_host.set_copy(
		"Every pipe has one source and no ends are open. Use Lock to pin a solved pipe.",
		"Tap to turn a pipe clockwise. Keep A and B apart."
	)


func update_status_strip() -> void:
	var model := _host.active_logic as PipesLogic
	_host.set_status_meters("A  %d   ·   B  %d" % [model.powered_a_count, model.powered_b_count],
			model.powered_count, model.puzzle.cell_count(), "%d open" % model.leak_count)
