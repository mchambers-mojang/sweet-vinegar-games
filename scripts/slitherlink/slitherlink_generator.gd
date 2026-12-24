class_name SlitherlinkGenerator
extends RefCounted


static func generate(tier: int, puzzle_seed: int) -> SlitherlinkLogic:
	if tier < 0 or tier >= SlitherlinkLogic.SIZES.size():
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	var model := SlitherlinkLogic.new(tier)
	for attempt in 32:
		_grow(model, rng)
		if not model.prove() or model.solution.count(SlitherlinkLogic.LINE) < 4 * model.size:
			continue
		# Remove clues only while the entire loop is still forced.
		var cells := range(model.clues.size())
		var remaining := 4 if tier == 0 else 9
		while remaining > 0 and not cells.is_empty():
			var cell: int = cells.pop_at(rng.randi_range(0, cells.size() - 1))
			var clue := model.clues[cell]
			model.clues[cell] = SlitherlinkLogic.BLANK
			if model.prove():
				remaining -= 1
			else:
				model.clues[cell] = clue
		return model
	# The playtest layouts also pass through the uniqueness check.
	var fallback := [
		[3, 3, -1, 3, -1, 2, -1, 3, 3, 3, 2, 2, 1, 0, -1, 3],
		[3, 2, 1, 0, -1, -1, 1, -1, 3, 3, 2, 1, 1, -1, -1, -1, -1, 3, 2, 2, 3, -1, 2, 3, -1],
	]
	return SlitherlinkLogic.from_puzzle({"clues": fallback[tier]}, tier)


static func _grow(model: SlitherlinkLogic, rng: RandomNumberGenerator) -> void:
	var n := model.size
	var boundary := PackedByteArray()
	boundary.resize(model.edges.size())
	var seen := PackedByteArray()
	seen.resize(n * n)
	var frontier := [rng.randi_range(0, n * n - 1)]
	seen[frontier[0]] = 1
	# Adding a neighboring square cancels each shared edge of its perimeter.
	for i in rng.randi_range(n * n / 2, n * n * 2 / 3):
		var cell: int = frontier.pop_at(rng.randi_range(0, frontier.size() - 1))
		for edge in model.sides[cell]:
			boundary[edge] ^= 1
		for neighbor: int in [cell - n, cell + n, cell - 1, cell + 1]:
			if neighbor < 0 or neighbor >= n * n or absi(neighbor % n - cell % n) > 1:
				continue
			if not seen[neighbor]:
				seen[neighbor] = 1
				frontier.append(neighbor)
	model.clues.clear()
	for group in model.sides:
		var count := 0
		for edge in group:
			count += boundary[edge]
		model.clues.append(count)
