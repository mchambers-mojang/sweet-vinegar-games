class_name SlitherlinkGenerator
extends RefCounted


const BLANKS := [4, 9, 22, 40]
const TARGET_BREAKS := [2, 3, 5, 7]
const FALLBACK := [
	[3, 3, -1, 3, -1, 2, -1, 3, 3, 3, 2, 2, 1, 0, -1, 3],
	[3, 2, 1, 0, -1, -1, 1, -1, 3, 3, 2, 1, 1, -1, -1, -1, -1, 3, 2, 2, 3, -1, 2, 3, -1],
	[
		-1, -1, -1, -1, 3, -1, 1,
		0, 1, 3, 1, -1, -1, -1,
		-1, -1, 3, 2, 2, 2, -1,
		0, -1, 3, 0, 1, -1, 2,
		-1, 1, 3, 1, -1, -1, -1,
		2, 1, -1, -1, -1, 1, 3,
		-1, 2, 3, 2, -1, 2, 1,
	],
	[
		-1, -1, -1, 2, 2, -1, -1, 1, 0,
		3, 2, -1, 2, 3, -1, -1, -1, 0,
		2, 0, 1, 1, -1, -1, -1, 2, 0,
		-1, 0, -1, 3, -1, 1, -1, -1, 1,
		1, -1, 3, -1, 1, -1, -1, -1, -1,
		-1, 0, 2, 2, 2, -1, 0, 0, 0,
		3, -1, 2, -1, -1, 1, -1, 0, 0,
		3, -1, 3, 0, 1, -1, -1, -1, 0,
		-1, -1, -1, -1, -1, 0, -1, 0, -1,
	],
]


static func generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable(),
		legacy := false) -> SlitherlinkLogic:
	if tier < 0 or tier >= SlitherlinkLogic.SIZES.size():
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	var model := SlitherlinkLogic.new(tier)
	var min_loop := 4 * model.size + (0 if tier <= 1 else (4 if tier == 2 else 8))
	var attempts := 32 if tier <= 1 else 24
	if not legacy and tier <= 1:
		attempts = 72
	var pacing := SolvePacing.new(24 if tier <= 1 else 5)
	var best: SlitherlinkLogic
	for _attempt in attempts:
		if cancel_check.is_valid() and cancel_check.call():
			return null
		if tier <= 1:
			_grow(model, rng)
		else:
			_grow_simple_loop(model, rng)
		if not model.prove() or model.solution.count(SlitherlinkLogic.LINE) < min_loop:
			continue
		# Remove clues only while the entire loop is still forced.
		var cells := range(model.clues.size())
		var remaining: int = BLANKS[tier]
		var removed := 0
		if tier <= 1:
			while remaining > 0 and not cells.is_empty():
				if cancel_check.is_valid() and cancel_check.call():
					return null
				var cell: int = cells.pop_at(rng.randi_range(0, cells.size() - 1))
				var clue := model.clues[cell]
				model.clues[cell] = SlitherlinkLogic.BLANK
				if model.prove():
					remaining -= 1
					removed += 1
				else:
					model.clues[cell] = clue
		else:
			# Try pairs first on larger boards to cut solver calls nearly in half.
			while remaining > 0 and not cells.is_empty():
				if cancel_check.is_valid() and cancel_check.call():
					return null
				if remaining >= 2 and cells.size() >= 2:
					var c1: int = cells.pop_at(rng.randi_range(0, cells.size() - 1))
					var c2: int = cells.pop_at(rng.randi_range(0, cells.size() - 1))
					var k1 := model.clues[c1]
					var k2 := model.clues[c2]
					model.clues[c1] = SlitherlinkLogic.BLANK
					model.clues[c2] = SlitherlinkLogic.BLANK
					if model.prove():
						remaining -= 2
						removed += 2
						continue
					model.clues[c2] = k2
					if model.prove():
						remaining -= 1
						removed += 1
					else:
						model.clues[c1] = k1
					if remaining > 0:
						model.clues[c2] = SlitherlinkLogic.BLANK
						if model.prove():
							remaining -= 1
							removed += 1
						else:
							model.clues[c2] = k2
				else:
					var cell: int = cells.pop_at(rng.randi_range(0, cells.size() - 1))
					var clue := model.clues[cell]
					model.clues[cell] = SlitherlinkLogic.BLANK
					if model.prove():
						remaining -= 1
						removed += 1
					else:
						model.clues[cell] = clue
		if tier <= 1 or removed >= BLANKS[tier] / 2:
			if legacy:
				return model
			var length := model.solution.count(SlitherlinkLogic.LINE)
			var decisions := model.reasoning_breaks()
			var target: int = TARGET_BREAKS[tier]
			if pacing.improves(SolvePacing.penalty(length, decisions, target, ceili(length / 4.0))):
				best = model
				model = SlitherlinkLogic.new(tier)
			if pacing.finished():
				break
	if cancel_check.is_valid() and cancel_check.call():
		return null
	if best:
		return best
	# The playtest layouts also pass through the uniqueness check.
	return SlitherlinkLogic.from_puzzle({"clues": FALLBACK[tier]}, tier)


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
	_clues_from_boundary(model, boundary)


# Grow a hole-free, pinch-free polyomino whose boundary is guaranteed to be a
# single simple loop regardless of board size.
static func _grow_simple_loop(model: SlitherlinkLogic, rng: RandomNumberGenerator) -> void:
	var n := model.size
	var inside := PackedByteArray()
	inside.resize(n * n)
	var boundary := PackedByteArray()
	boundary.resize(model.edges.size())
	var in_frontier := PackedByteArray()
	in_frontier.resize(n * n)
	var start := rng.randi_range(0, n * n - 1)
	inside[start] = 1
	for edge in model.sides[start]:
		boundary[edge] ^= 1
	var frontier: Array[int] = []
	_enqueue_neighbors(start, n, inside, in_frontier, frontier)
	var target := rng.randi_range(int(n * n * 0.44), int(n * n * 0.62))
	var count := 1
	while count < target and not frontier.is_empty():
		var valid: Array[int] = []
		var snaky: Array[int] = []
		var next_frontier: Array[int] = []
		for cell in frontier:
			if inside[cell]:
				continue
			var ortho := _simple_add_ortho_count(cell, n, inside)
			if ortho > 0:
				valid.append(cell)
				if ortho == 1:
					snaky.append(cell)
				next_frontier.append(cell)
			else:
				# A currently blocked cell may become valid if surrounding bays fill.
				next_frontier.append(cell)
		frontier = next_frontier
		if valid.is_empty():
			break
		var pool := snaky if not snaky.is_empty() and rng.randf() < 0.68 else valid
		var chosen := pool[rng.randi_range(0, pool.size() - 1)]
		inside[chosen] = 1
		frontier.erase(chosen)
		for edge in model.sides[chosen]:
			boundary[edge] ^= 1
		count += 1
		_enqueue_neighbors(chosen, n, inside, in_frontier, frontier)
	_clues_from_boundary(model, boundary)


static func _enqueue_neighbors(cell: int, n: int, inside: PackedByteArray, in_frontier: PackedByteArray, frontier: Array[int]) -> void:
	var x := cell % n
	var y := cell / n
	if x > 0 and not inside[cell - 1] and not in_frontier[cell - 1]:
		in_frontier[cell - 1] = 1
		frontier.append(cell - 1)
	if x < n - 1 and not inside[cell + 1] and not in_frontier[cell + 1]:
		in_frontier[cell + 1] = 1
		frontier.append(cell + 1)
	if y > 0 and not inside[cell - n] and not in_frontier[cell - n]:
		in_frontier[cell - n] = 1
		frontier.append(cell - n)
	if y < n - 1 and not inside[cell + n] and not in_frontier[cell + n]:
		in_frontier[cell + n] = 1
		frontier.append(cell + n)


# Returns the number of inside orthogonal neighbors if adding `cell` keeps the
# region simply-connected and pinch-free (8-neighbor ring has exactly 2 IN/OUT
# transitions), or 0 if adding `cell` would create a hole or degree-4 vertex.
static func _simple_add_ortho_count(cell: int, n: int, inside: PackedByteArray) -> int:
	var x := cell % n
	var y := cell / n
	var r0 := 1 if y > 0 and inside[cell - n] else 0
	var r1 := 1 if y > 0 and x < n - 1 and inside[cell - n + 1] else 0
	var r2 := 1 if x < n - 1 and inside[cell + 1] else 0
	var r3 := 1 if y < n - 1 and x < n - 1 and inside[cell + n + 1] else 0
	var r4 := 1 if y < n - 1 and inside[cell + n] else 0
	var r5 := 1 if y < n - 1 and x > 0 and inside[cell + n - 1] else 0
	var r6 := 1 if x > 0 and inside[cell - 1] else 0
	var r7 := 1 if y > 0 and x > 0 and inside[cell - n - 1] else 0
	var ortho := r0 + r2 + r4 + r6
	if ortho == 0:
		return 0
	var transitions := int(r0 != r1) + int(r1 != r2) + int(r2 != r3) + int(r3 != r4) \
			+ int(r4 != r5) + int(r5 != r6) + int(r6 != r7) + int(r7 != r0)
	return ortho if transitions == 2 else 0


static func _clues_from_boundary(model: SlitherlinkLogic, boundary: PackedByteArray) -> void:
	model.clues.clear()
	for group in model.sides:
		var count := 0
		for edge in group:
			count += boundary[edge]
		model.clues.append(count)
