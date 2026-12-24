class_name BridgesGenerator
extends RefCounted

const AXES := [[0, 2, 4], [0, 2, 3, 4, 6]]
# The original playtest clues are a bounded fallback, not stored solutions.
const RESERVE := [
	[
		4, 0, 4, 0, 3,
		0, 0, 0, 0, 0,
		2, 0, 0, 0, 3,
		0, 0, 0, 0, 0,
		1, 0, 3, 0, 2,
	],
	[
		3, 0, 3, 0, 1, 0, 2,
		0, 0, 0, 0, 0, 0, 0,
		4, 0, 0, 4, 0, 0, 5,
		0, 0, 2, 0, 2, 0, 0,
		2, 0, 0, 1, 0, 0, 3,
		0, 0, 0, 0, 0, 0, 0,
		2, 0, 3, 0, 3, 0, 2,
	],
]


static func generate(tier: int, puzzle_seed: int) -> BridgesLogic:
	if tier < 0 or tier >= BridgesLogic.SIZES.size():
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	for _attempt in 64:
		var model := BridgesLogic.new(tier, _layout(tier, rng))
		var extra := model.routes.size() - model.points.size()
		if extra < (1 if tier == 0 else 4) or (tier == 1 and model.points.size() < 14):
			continue
		for _trial in 4:
			if _plant_network(model, rng) and model.solve_unique(1 if tier == 0 else 9):
				return model
	return BridgesLogic.from_puzzle({"clues": RESERVE[tier]}, tier)


static func _layout(tier: int, rng: RandomNumberGenerator) -> Array[int]:
	var n: int = BridgesLogic.SIZES[tier]
	var target := rng.randi_range(7, 9) if tier == 0 else rng.randi_range(14, 16)
	var cells: Array[int] = []
	cells.resize(n * n)
	var choices: Array[int] = []
	for y: int in AXES[tier]:
		for x: int in AXES[tier]:
			if tier == 1 and (x == 0 or x == n - 1) and (y == 0 or y == n - 1):
				cells[y * n + x] = 1
				target -= 1
			else:
				choices.append(y * n + x)
	while target > 0 and not choices.is_empty():
		var cell: int = choices.pop_at(rng.randi_range(0, choices.size() - 1))
		cells[cell] = 1
		target -= 1
		if cell % n > 0:
			choices.erase(cell - 1)
		if cell % n < n - 1:
			choices.erase(cell + 1)
		choices.erase(cell - n)
		choices.erase(cell + n)
	return cells


## Join disjoint groups in random route order, occasionally keeping a loop.
## Only the resulting island totals go to the independent solver.
static func _plant_network(model: BridgesLogic, rng: RandomNumberGenerator) -> bool:
	var groups := range(model.points.size())
	var remaining := groups.size() - 1
	var choices := range(model.routes.size())
	var singles := 0
	var doubles := 0
	var cuts_route := false
	model.needs.fill(0)
	while not choices.is_empty():
		var i: int = choices.pop_at(rng.randi_range(0, choices.size() - 1))
		var pair := model.routes[i]
		var a: int = groups[pair.x]
		var b: int = groups[pair.y]
		if a == b:
			if rng.randf() > 0.24:
				continue
		else:
			for island in groups.size():
				if groups[island] == b:
					groups[island] = a
			remaining -= 1
		for other: int in model.crossings[i]:
			choices.erase(other)
			cuts_route = true
		var count := 2 if rng.randf() < 0.38 else 1
		model.needs[pair.x] += count
		model.needs[pair.y] += count
		if count == 1:
			singles += 1
		else:
			doubles += 1
	var unused := model.routes.size() - singles - doubles
	if model.tier == 0:
		return remaining == 0 and singles >= 2 and doubles >= 1 and unused >= 1
	return remaining == 0 and singles >= 4 and doubles >= 3 and unused >= 3 and cuts_route
