extends "res://scripts/ui/guides/pipes.gd"


func build() -> void:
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
			"why": "A is the circle. Its solid lines carry power through matching ends.",
			"nudge": "Tap the pulsing junction just above the circle.",
		},
		{
			"cell": 6,
			"instruction": "Turn the elbow right of A to reach the dashed line.",
			"why": "B is the diamond. Keep its dashed circuit separate from A or both will short.",
			"nudge": "Tap the pulsing bend to the right of A.",
		},
		{
			"cell": 15,
			"instruction": "Turn the bottom-right pipe toward B.",
			"why": "The little rings mark open ends. Match the last pair to finish.",
			"nudge": "Tap the pipe just right of the diamond.",
		},
	]
	_host.set_copy(
		"Every pipe has one source and no ends are open. Use Lock to pin a solved pipe.",
		"Tap to turn a pipe clockwise. Keep A and B apart."
	)
