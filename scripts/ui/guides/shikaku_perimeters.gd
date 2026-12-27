extends "res://scripts/ui/guides/shikaku.gd"


func build() -> void:
	mode_title = ShikakuLogic.MODE_NAMES[ShikakuLogic.RULE_SET_PERIMETERS]
	var anchors := {
		Vector2i(0, 0): {"perimeter": 12},
		Vector2i(1, 1): {"perimeter": 8},
		Vector2i(3, 2): {"perimeter": 12},
		Vector2i(0, 3): {"perimeter": 8},
		Vector2i(2, 4): {"perimeter": 8},
	}
	var solution: Array[Rect2i] = [
		Rect2i(0, 1, 2, 2), Rect2i(0, 3, 2, 2),
		Rect2i(0, 0, 5, 1), Rect2i(2, 1, 3, 3), Rect2i(2, 4, 3, 1),
	]
	_mount_puzzle(anchors, solution, ShikakuLogic.RULE_SET_PERIMETERS)
	_host.steps = [
		{
			"rect": solution[2],
			"instruction": "Drag across the top row, or tap its two ends.",
			"why": "The strip has 5 edges on top, 5 below and 1 at each end. That's 12 outside edges!",
			"nudge": "Join the first and last squares of the top row.",
		},
		{
			"rect": solution[3],
			"instruction": "Draw a 3×3 square around the other 12.",
			"why": "Four sides of 3 make 12 too. Same perimeter, different area.",
			"nudge": "Use the three rows between the top strip and the bottom 8.",
		},
		{
			"rect": solution[4],
			"instruction": "Join the last three squares along the bottom.",
			"why": "3 + 1 + 3 + 1 = 8. Every square is covered once, with one clue per rectangle.",
			"nudge": "Start at the bottom 8 and finish at the bottom-right corner.",
		},
	]
	_host.set_copy("Count the edges around each rectangle, not the squares inside.",
			"Drag or tap opposite corners. Tap a rectangle to erase it.")


func _nudge_size(rect: Rect2i, expected: Rect2i, step: Dictionary) -> void:
	var edges := ShikakuLogic.perimeter(rect.size)
	var target := ShikakuLogic.perimeter(expected.size)
	if edges != target:
		_host.show_nudge("That has %d outside edges. The clue needs %d." % [edges, target])
	else:
		_host.show_nudge(str(step.nudge))
