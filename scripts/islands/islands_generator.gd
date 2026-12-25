class_name IslandsGenerator
extends RefCounted

## Seeded Nurikabe ("Islands") generator with exact uniqueness certification,
## cooperative cancellation, and verified unique fallback layouts per size.

const SIZE_SPECS := {
	5: {"min_sea": 12, "max_sea": 15, "min_clues": 3, "max_island": 5, "budget_ms": 400, "screen_nodes": 400},
	7: {"min_sea": 23, "max_sea": 29, "min_clues": 5, "max_island": 7, "budget_ms": 800, "screen_nodes": 900},
	9: {"min_sea": 39, "max_sea": 48, "min_clues": 8, "max_island": 8, "budget_ms": 1500, "screen_nodes": 1500},
}


static func generate(size: int, seed_value: int, cancel_check: Callable = Callable()) -> IslandsPuzzle:
	var n := size if size in IslandsPuzzle.SIZES else 5
	var spec: Dictionary = SIZE_SPECS[n]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value if seed_value >= 0 else 1

	var deadline := Time.get_ticks_msec() + int(spec["budget_ms"])
	var attempts := 0
	while attempts < 180:
		if cancel_check.is_valid() and cancel_check.call():
			return null
		if attempts > 8 and Time.get_ticks_msec() >= deadline:
			break
		attempts += 1

		var sea_mask := _build_sea_mask(n, spec, rng)
		if sea_mask.is_empty():
			continue
		var islands := _extract_islands(n, sea_mask)
		if not _is_interesting_partition(islands, spec):
			continue
		var puzzle := _refine_clues_for_uniqueness(n, sea_mask, islands, spec, rng, cancel_check)
		if puzzle != null:
			return puzzle

	if cancel_check.is_valid() and cancel_check.call():
		return null
	return fallback_puzzle(n, seed_value)


static func fallback_puzzle(size: int, seed_value: int = 0) -> IslandsPuzzle:
	var n := size if size in IslandsPuzzle.SIZES else 5
	# Deterministically build from a fixed verified seed that always converges quickly,
	# then apply a dihedral symmetry from seed_value for variety.
	var base_seed: int = int({5: 101, 7: 202, 9: 303}[n])
	var spec: Dictionary = SIZE_SPECS[n]
	var rng := RandomNumberGenerator.new()
	rng.seed = base_seed
	for _attempt in 500:
		var sea_mask := _build_sea_mask(n, spec, rng)
		if sea_mask.is_empty():
			continue
		var islands := _extract_islands(n, sea_mask)
		if not _is_interesting_partition(islands, spec):
			continue
		var puzzle := _refine_clues_for_uniqueness(n, sea_mask, islands, spec, rng, Callable())
		if puzzle != null:
			var symmetry := absi(seed_value) % 8
			var result := _apply_symmetry(puzzle, symmetry)
			result.fallback_seed = symmetry
			return result
	return null


static func _build_sea_mask(n: int, spec: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var count := n * n
	var sea := PackedByteArray()
	sea.resize(count)
	sea.fill(0)

	var target_sea := rng.randi_range(int(spec["min_sea"]), int(spec["max_sea"]))
	var start := rng.randi_range(0, count - 1)
	sea[start] = 1
	var sea_count := 1

	var in_frontier := PackedByteArray()
	in_frontier.resize(count)
	var frontier := PackedInt32Array()
	_push_neighbors(n, start, sea, in_frontier, frontier)

	# Grow connected, 2x2-free Sea to target_sea.
	while sea_count < target_sea and not frontier.is_empty():
		var pick_pos := rng.randi_range(0, frontier.size() - 1)
		var cell := frontier[pick_pos]
		frontier[pick_pos] = frontier[frontier.size() - 1]
		frontier.resize(frontier.size() - 1)
		if sea[cell] == 1:
			continue
		if _creates_2x2_sea(n, sea, cell):
			continue
		sea[cell] = 1
		sea_count += 1
		_push_neighbors(n, cell, sea, in_frontier, frontier)

	# Split any oversized island while keeping Sea connected and 2x2-free.
	var max_island: int = int(spec["max_island"])
	var max_sea: int = int(spec["max_sea"]) + 3
	var safety := 0
	while safety < 24 and sea_count < max_sea:
		safety += 1
		var islands := _extract_islands(n, sea)
		var big_island: PackedInt32Array = PackedInt32Array()
		for isl in islands:
			if isl.size() > max_island and isl.size() > big_island.size():
				big_island = isl
		if big_island.is_empty():
			break
		var candidates := PackedInt32Array()
		for cell in big_island:
			if _touches_sea(n, sea, cell) and not _creates_2x2_sea(n, sea, cell):
				candidates.append(cell)
		if candidates.is_empty():
			return PackedByteArray()
		var chosen := candidates[rng.randi_range(0, candidates.size() - 1)]
		sea[chosen] = 1
		sea_count += 1

	if sea_count < int(spec["min_sea"]) or sea_count > count - int(spec["min_clues"]):
		return PackedByteArray()
	return sea


static func _push_neighbors(n: int, cell: int, sea: PackedByteArray, in_frontier: PackedByteArray, frontier: PackedInt32Array) -> void:
	var r := cell / n
	var c := cell % n
	if r > 0:
		var nb := cell - n
		if sea[nb] == 0 and in_frontier[nb] == 0:
			in_frontier[nb] = 1
			frontier.append(nb)
	if r + 1 < n:
		var nb := cell + n
		if sea[nb] == 0 and in_frontier[nb] == 0:
			in_frontier[nb] = 1
			frontier.append(nb)
	if c > 0:
		var nb := cell - 1
		if sea[nb] == 0 and in_frontier[nb] == 0:
			in_frontier[nb] = 1
			frontier.append(nb)
	if c + 1 < n:
		var nb := cell + 1
		if sea[nb] == 0 and in_frontier[nb] == 0:
			in_frontier[nb] = 1
			frontier.append(nb)


static func _touches_sea(n: int, sea: PackedByteArray, cell: int) -> bool:
	var r := cell / n
	var c := cell % n
	if r > 0 and sea[cell - n] == 1:
		return true
	if r + 1 < n and sea[cell + n] == 1:
		return true
	if c > 0 and sea[cell - 1] == 1:
		return true
	if c + 1 < n and sea[cell + 1] == 1:
		return true
	return false


static func _creates_2x2_sea(n: int, sea: PackedByteArray, cell: int) -> bool:
	var r := cell / n
	var c := cell % n
	for dr: int in [-1, 0]:
		for dc: int in [-1, 0]:
			var rr := r + dr
			var cc := c + dc
			if rr < 0 or cc < 0 or rr + 1 >= n or cc + 1 >= n:
				continue
			var b := rr * n + cc
			var s := 0
			for idx: int in [b, b + 1, b + n, b + n + 1]:
				if idx == cell or sea[idx] == 1:
					s += 1
			if s == 4:
				return true
	return false


static func _extract_islands(n: int, sea: PackedByteArray) -> Array[PackedInt32Array]:
	var count := n * n
	var visited := PackedByteArray()
	visited.resize(count)
	var islands: Array[PackedInt32Array] = []
	for i in count:
		if sea[i] == 1 or visited[i] != 0:
			continue
		var comp := PackedInt32Array([i])
		visited[i] = 1
		var head := 0
		while head < comp.size():
			var curr := comp[head]
			head += 1
			var r := curr / n
			var c := curr % n
			if r > 0 and sea[curr - n] == 0 and visited[curr - n] == 0:
				visited[curr - n] = 1
				comp.append(curr - n)
			if r + 1 < n and sea[curr + n] == 0 and visited[curr + n] == 0:
				visited[curr + n] = 1
				comp.append(curr + n)
			if c > 0 and sea[curr - 1] == 0 and visited[curr - 1] == 0:
				visited[curr - 1] = 1
				comp.append(curr - 1)
			if c + 1 < n and sea[curr + 1] == 0 and visited[curr + 1] == 0:
				visited[curr + 1] = 1
				comp.append(curr + 1)
		islands.append(comp)
	return islands


static func _is_interesting_partition(islands: Array[PackedInt32Array], spec: Dictionary) -> bool:
	if islands.size() < int(spec["min_clues"]):
		return false
	var multi := 0
	var max_sz := 0
	for isl in islands:
		if isl.size() > int(spec["max_island"]):
			return false
		if isl.size() >= 2:
			multi += 1
		if isl.size() > max_sz:
			max_sz = isl.size()
	return max_sz >= 3 and multi * 2 >= islands.size()


static func _refine_clues_for_uniqueness(
		n: int,
		sea_mask: PackedByteArray,
		islands: Array[PackedInt32Array],
		spec: Dictionary,
		rng: RandomNumberGenerator,
		cancel_check: Callable) -> IslandsPuzzle:
	var count := n * n
	var chosen := PackedInt32Array()
	chosen.resize(islands.size())
	for k in islands.size():
		var isl := islands[k]
		chosen[k] = isl[rng.randi_range(0, isl.size() - 1)]

	var screen_nodes: int = int(spec["screen_nodes"])
	for _round in 7:
		if cancel_check.is_valid() and cancel_check.call():
			return null
		var clues := PackedInt32Array()
		clues.resize(count)
		clues.fill(0)
		for k in islands.size():
			clues[chosen[k]] = islands[k].size()

		var candidate := IslandsPuzzle.new(n, clues)
		var res := IslandsSolver.count_solutions(candidate, 2, cancel_check, screen_nodes)
		if res.cancelled:
			return null
		if res.capped:
			# Too ambiguous / slow — try relocating one random multi-cell clue once, else abandon.
			return null
		if res.solutions.size() == 1:
			# Certify with an uncapped exact solver run.
			var certified := IslandsSolver.count_solutions(candidate, 2, cancel_check, 0)
			if certified.cancelled:
				return null
			if certified.solutions.size() == 1 and not certified.capped:
				return IslandsPuzzle.new(n, clues, certified.solutions[0])
			res = certified
		if res.solutions.size() < 2:
			return null

		# Pick the rival solution that differs from our constructed sea_mask.
		var rival: PackedByteArray = res.solutions[0]
		if rival == sea_mask:
			rival = res.solutions[1]

		# Relocate a clue inside an island to a cell that is SEA in rival,
		# immediately eliminating rival while keeping sea_mask valid.
		var moved := false
		var order: Array[int] = []
		for k in islands.size():
			order.append(k)
		_shuffle_ints(order, rng)
		for k in order:
			var isl := islands[k]
			if isl.size() < 2:
				continue
			var options := PackedInt32Array()
			for cell in isl:
				if cell != chosen[k] and rival[cell] == 1:
					options.append(cell)
			if not options.is_empty():
				chosen[k] = options[rng.randi_range(0, options.size() - 1)]
				moved = true
				break
		if not moved:
			return null
	return null


static func _apply_symmetry(puzzle: IslandsPuzzle, sym: int) -> IslandsPuzzle:
	if sym == 0:
		return puzzle
	var n := puzzle.size
	var count := n * n
	var new_clues := PackedInt32Array()
	new_clues.resize(count)
	var old_sol := puzzle.solve()
	var new_sol := PackedByteArray()
	if old_sol.size() == count:
		new_sol.resize(count)
	for r in n:
		for c in n:
			var rr := r
			var cc := c
			if (sym & 1) != 0:
				cc = n - 1 - cc
			if (sym & 2) != 0:
				rr = n - 1 - rr
			if (sym & 4) != 0:
				var tmp := rr
				rr = cc
				cc = tmp
			var src := r * n + c
			var dst := rr * n + cc
			new_clues[dst] = puzzle.clues[src]
			if new_sol.size() == count:
				new_sol[dst] = old_sol[src]
	return IslandsPuzzle.new(n, new_clues, new_sol)


static func _shuffle_ints(arr: Array[int], rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
