class_name PipesGenerator
extends RefCounted

## Seeded spanning-tree generator for Pipes (Netwalk).
## Builds a connected loop-free spanning tree covering every grid cell while
## forbidding 4-way crosses (max vertex degree <= 3), then scrambles tiles so
## the puzzle never begins solved.

const MAX_TREE_ATTEMPTS := 120


static func generate(size: int, seed_value: int, cancel_check := Callable()) -> PipesPuzzle:
	var n := size if size in PipesPuzzle.SIZES else 4
	var total := n * n
	var source_index := (n / 2) * n + (n / 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var solution := PackedByteArray()
	for _attempt in MAX_TREE_ATTEMPTS:
		if cancel_check.is_valid() and cancel_check.call():
			return null
		var candidate := _grow_degree3_tree(n, source_index, rng)
		if candidate.size() == total and _is_interesting_tree(n, source_index, candidate):
			solution = candidate
			break

	if cancel_check.is_valid() and cancel_check.call():
		return null

	# Guaranteed deterministic fallback if all random trees missed the variety threshold.
	if solution.size() != total:
		solution = _build_fallback_tree(n, source_index)

	var initial := _scramble(n, source_index, solution, rng)
	return PipesPuzzle.new(n, source_index, solution, initial)


static func _grow_degree3_tree(n: int, source_index: int, rng: RandomNumberGenerator) -> PackedByteArray:
	var total := n * n
	var masks := PackedByteArray()
	masks.resize(total)
	masks.fill(0)
	var deg := PackedByteArray()
	deg.resize(total)
	deg.fill(0)
	var visited := PackedByteArray()
	visited.resize(total)
	visited.fill(0)

	visited[source_index] = 1
	var active: Array[int] = [source_index]
	var visited_count := 1

	while not active.is_empty():
		# Mix newest (60%) and random (40%) frontier picks for winding branches + T-junctions.
		var pick_idx := active.size() - 1 if rng.randf() < 0.6 else rng.randi_range(0, active.size() - 1)
		var u := active[pick_idx]
		if deg[u] >= 3:
			active.remove_at(pick_idx)
			continue

		var candidates: Array[Array] = []
		for d in PipesPuzzle.DIRS:
			var v := PipesPuzzle.neighbor_index(u, d, n)
			if v >= 0 and visited[v] == 0:
				candidates.append([v, d])

		if candidates.is_empty():
			active.remove_at(pick_idx)
			continue

		var chosen: Array = candidates[rng.randi_range(0, candidates.size() - 1)]
		var v: int = chosen[0]
		var dir: int = chosen[1]
		masks[u] |= dir
		masks[v] |= PipesPuzzle.opposite(dir)
		deg[u] += 1
		deg[v] += 1
		visited[v] = 1
		visited_count += 1
		active.append(v)

	if visited_count != total:
		return PackedByteArray()
	return masks


static func _is_interesting_tree(n: int, source_index: int, masks: PackedByteArray) -> bool:
	var total := n * n
	if PipesPuzzle.bit_count(masks[source_index]) < 2:
		return false
	var tees := 0
	var elbows := 0
	for i in total:
		var m := masks[i]
		var deg := PipesPuzzle.bit_count(m)
		if deg == 0 or deg > 3:
			return false
		if deg == 3:
			tees += 1
		elif deg == 2 and not PipesPuzzle.is_straight(m):
			elbows += 1
	return tees >= maxi(1, n / 2) and elbows >= maxi(2, n)


## Deterministic comb-like spanning tree (max degree 3) used only as a safety fallback.
static func _build_fallback_tree(n: int, _source_index: int) -> PackedByteArray:
	var total := n * n
	var masks := PackedByteArray()
	masks.resize(total)
	masks.fill(0)
	var spine_col := n / 2
	for y in n:
		var spine := y * n + spine_col
		if y + 1 < n:
			var below := (y + 1) * n + spine_col
			masks[spine] |= PipesPuzzle.SOUTH
			masks[below] |= PipesPuzzle.NORTH
		# Branch left on even rows, right on odd rows (or both from alternating rows) so degree <= 3.
		if y % 2 == 0:
			for x in range(spine_col, 0, -1):
				var u := y * n + x
				var v := y * n + (x - 1)
				masks[u] |= PipesPuzzle.WEST
				masks[v] |= PipesPuzzle.EAST
			if y + 1 < n:
				var tip_left := y * n
				var below_left := (y + 1) * n
				masks[tip_left] |= PipesPuzzle.SOUTH
				masks[below_left] |= PipesPuzzle.NORTH
				for x in range(0, spine_col - 1):
					var u := (y + 1) * n + x
					var v := (y + 1) * n + (x + 1)
					masks[u] |= PipesPuzzle.EAST
					masks[v] |= PipesPuzzle.WEST
		else:
			for x in range(spine_col, n - 1):
				var u := y * n + x
				var v := y * n + (x + 1)
				masks[u] |= PipesPuzzle.EAST
				masks[v] |= PipesPuzzle.WEST
			if y - 1 >= 0:
				var tip_right := y * n + (n - 1)
				var above_right := (y - 1) * n + (n - 1)
				masks[tip_right] |= PipesPuzzle.NORTH
				masks[above_right] |= PipesPuzzle.SOUTH
				for x in range(n - 1, spine_col + 1, -1):
					var u := (y - 1) * n + x
					var v := (y - 1) * n + (x - 1)
					masks[u] |= PipesPuzzle.WEST
					masks[v] |= PipesPuzzle.EAST
	return masks


static func _scramble(
	n: int,
	source_index: int,
	solution: PackedByteArray,
	rng: RandomNumberGenerator
) -> PackedByteArray:
	var total := n * n
	var initial := PackedByteArray()
	initial.resize(total)
	var min_changed := maxi(2, int(ceil(total * 0.65)))

	for _pass in 24:
		var changed := 0
		for i in total:
			var sol := solution[i]
			var steps := rng.randi_range(0, 1) if PipesPuzzle.is_straight(sol) else rng.randi_range(0, 3)
			var rot := PipesPuzzle.rotate_mask(sol, steps)
			initial[i] = rot
			if rot != sol:
				changed += 1
		if changed >= min_changed and not PipesPuzzle.is_spanning_tree(n, source_index, initial):
			return initial

	# Guarantee scrambled and unsolved.
	for i in total:
		var sol := solution[i]
		var steps := 1 if PipesPuzzle.is_straight(sol) else rng.randi_range(1, 3)
		initial[i] = PipesPuzzle.rotate_mask(sol, steps)
	return initial
