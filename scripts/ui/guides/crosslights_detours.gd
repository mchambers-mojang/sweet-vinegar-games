extends "res://scripts/ui/guides/crosslights.gd"


func build() -> void:
	mode_title = "Detours"
	var model := CrosslightsGenerator.generate(CrosslightsLogic.DETOURS, 0)
	for index in [0, 5, 7]:
		model.move(index, CrosslightsLogic.BACKSLASH)
	_mount_crosslights(model)
	_host.steps = [
		{
			"cell": 15, "value": CrosslightsLogic.SLASH,
			"instruction": "Tap where A and C cross.",
			"why": "A is hitting C’s ring. A single mirror can turn both beams.",
			"nudge": "Tap the first tile just to the right of A.",
		},
		{
			"cell": 10, "value": CrosslightsLogic.SLASH,
			"instruction": "Turn A to the right.",
			"why": "C is linked. Keep the shared mirror and bend A again above it.",
			"nudge": "Tap one tile above the mirror you placed.",
		},
		{
			"cell": 13, "value": CrosslightsLogic.SLASH,
			"instruction": "Turn A up before the striped wall.",
			"why": "Walls stop light. Turn A in the same column as its ring.",
			"nudge": "Tap the tile just left of the wall on A’s path.",
		},
	]
	_host.set_copy("All three rings are lit! A longer route can leave room for another beam.",
			"Tap to place, turn, then clear. Striped walls block beams.")
