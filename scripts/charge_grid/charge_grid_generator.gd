class_name ChargeGridGenerator
extends RefCounted


## Grow two disjoint trees from the batteries. Each new number contributes
## to its own root's goal, leaving unclaimed squares as holes.
static func generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> ChargeGridLogic:
	if tier < 0 or tier >= ChargeGridLogic.SIZES.size():
		push_error("Charge Grid: invalid tier %d" % tier)
		return null
	if cancel_check.is_valid() and cancel_check.call():
		return null
	var size: Vector2i = ChargeGridLogic.SIZES[tier]
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	var cells: Array[int] = []
	cells.resize(size.x * size.y)
	var last := cells.size() - 1
	var fronts := [ChargeGridLogic.neighbors(0, size.x, cells.size()),
			ChargeGridLogic.neighbors(last, size.x, cells.size())]
	var count := cells.size() - 2 - ChargeGridLogic.HOLES[tier]
	for i in count:
		if cancel_check.is_valid() and cancel_check.call():
			return null
		var side := rng.randi_range(0, 1) if i % 2 == 0 else int(cells[0] < cells[last])
		if fronts[side].is_empty():
			side = 1 - side
		var options: Array[int] = fronts[side]
		var cell := options[rng.randi_range(0, options.size() - 1)]
		fronts[0].erase(cell)
		fronts[1].erase(cell)
		cells[cell] = rng.randi_range(1, 5 if tier == 0 else 9)
		cells[0 if side == 0 else last] -= cells[cell]
		for neighbor in ChargeGridLogic.neighbors(cell, size.x, cells.size()):
			if neighbor != 0 and neighbor != last and cells[neighbor] == 0 and neighbor not in options:
				options.append(neighbor)
	if cancel_check.is_valid() and cancel_check.call():
		return null
	return ChargeGridLogic.new(tier, cells)
