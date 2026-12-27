class_name PipesGenerator
extends RefCounted

## Classic and Torus grow one degree-3 tree. Split Circuit grows two disjoint
## trees, allowing four-way junctions and checking for a unique orientation.

const MAX_TREE_ATTEMPTS := 120


static func generate(
	size: int,
	seed_value: int,
	cancel_check := Callable(),
	rule_set: int = PipesPuzzle.RULE_CLASSIC
) -> PipesPuzzle:
	if size not in PipesPuzzle.SIZES or rule_set not in PipesPuzzle.RULES:
		return null
	var n := size
	var wrap := rule_set == PipesPuzzle.RULE_TORUS
	var split := rule_set == PipesPuzzle.RULE_SPLIT
	var total := n * n
	var source_index := (n / 2) * n + (n / 2)
	var source_b := -1
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var solution := PackedByteArray()
	for _attempt in MAX_TREE_ATTEMPTS:
		if cancel_check.is_valid() and cancel_check.call():
			return null
		if split:
			source_index = rng.randi_range(0, n / 4) * n + rng.randi_range(1, n - 2)
			source_b = total - 1 - source_index
		var candidate := _grow_tree(n, source_index, rng, wrap, source_b)
		if candidate.size() != total:
			continue
		if split:
			if not _deducible(n, candidate):
				continue
		elif not _is_interesting_tree(n, source_index, candidate, wrap):
			continue
		solution = candidate
		break

	if cancel_check.is_valid() and cancel_check.call():
		return null

	# Guaranteed deterministic fallback if all random trees missed the variety threshold.
	if solution.size() != total:
		solution = _build_fallback_tree(n, source_index, wrap)
		if split:
			# Cut the middle link of the comb's vertical spine.
			source_b = (n / 2) * n + n / 2
			source_index = source_b - n
			solution[source_index] &= ~PipesPuzzle.SOUTH
			solution[source_b] &= ~PipesPuzzle.NORTH

	var initial := _scramble(n, source_index, solution, rng, wrap, source_b)
	return PipesPuzzle.new(n, source_index, solution, initial, rule_set, source_b)


static func _grow_tree(
	n: int,
	source_index: int,
	rng: RandomNumberGenerator,
	wrap: bool,
	source_b: int
) -> PackedByteArray:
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

	# In Torus mode, seed growth from a random border tile so branches immediately cross
	# wrapped seams before interior tiles saturate the opposite edge.
	var start_idx := source_index
	if wrap:
		var edge_pick := rng.randi_range(0, 3)
		var pos := rng.randi_range(0, n - 1)
		match edge_pick:
			0: start_idx = pos
			1: start_idx = (n - 1) * n + pos
			2: start_idx = pos * n
			_: start_idx = pos * n + (n - 1)

	visited[start_idx] = 1
	var active: Array[int] = [start_idx]
	var visited_count := 1
	var split := source_b >= 0
	if split:
		visited[source_b] = 2
		active.append(source_b)
		visited_count += 1

	while not active.is_empty():
		# Give both roots equal access to the frontier in Split Circuit.
		var pick_idx := active.size() - 1 if not split and rng.randf() < 0.6 else rng.randi_range(0, active.size() - 1)
		var u := active[pick_idx]
		if not split and deg[u] >= 3:
			active.remove_at(pick_idx)
			continue

		var candidates: Array[Array] = []
		for d in PipesPuzzle.DIRS:
			var v := PipesPuzzle.neighbor_index(u, d, n, wrap)
			if v >= 0 and visited[v] == 0:
				candidates.append([v, d])
				# Bias Torus growth toward wrap-around boundary transitions.
				if wrap and PipesPuzzle.is_border_edge(u, d, n):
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
		visited[v] = visited[u]
		visited_count += 1
		active.append(v)

	if visited_count != total:
		return PackedByteArray()
	if split and (deg[source_index] < 2 or deg[source_b] < 2 \
			or mini(visited.count(1), visited.count(2)) < total / 4):
		return PackedByteArray()
	return masks


## A tile is forced if every alternative rotation disagrees with a wall or
## an already forced neighbor. Never accept a guess when propagation stalls.
static func _deducible(n: int, solution: PackedByteArray) -> bool:
	var fixed := PackedByteArray()
	fixed.resize(solution.size())
	var remaining := solution.size()
	while remaining > 0:
		var before := remaining
		for i in solution.size():
			if fixed[i]:
				continue
			var constrained := 0
			for d in PipesPuzzle.DIRS:
				var nb := PipesPuzzle.neighbor_index(i, d, n)
				if nb < 0 or fixed[nb]:
					constrained |= d
			var forced := true
			for step in range(1, 4):
				var changed := solution[i] ^ PipesPuzzle.rotate_mask(solution[i], step)
				if changed != 0 and (changed & constrained) == 0:
					forced = false
					break
			if forced:
				fixed[i] = 1
				remaining -= 1
		if remaining == before:
			return false
	return true


static func _is_interesting_tree(
	n: int,
	source_index: int,
	masks: PackedByteArray,
	wrap: bool = false
) -> bool:
	var total := n * n
	if PipesPuzzle.bit_count(masks[source_index]) < 2:
		return false
	var tees := 0
	var elbows := 0
	var wrap_h := 0
	var wrap_v := 0
	for i in total:
		var m := masks[i]
		var deg := PipesPuzzle.bit_count(m)
		if deg == 0 or deg > 3:
			return false
		if deg == 3:
			tees += 1
		elif deg == 2 and not PipesPuzzle.is_straight(m):
			elbows += 1
		if wrap:
			if (i % n) == (n - 1) and (m & PipesPuzzle.EAST) != 0:
				wrap_h += 1
			if (i / n) == (n - 1) and (m & PipesPuzzle.SOUTH) != 0:
				wrap_v += 1
	if wrap and (wrap_h < 1 or wrap_v < 1 or (wrap_h + wrap_v) < maxi(2, n / 2)):
		return false
	return tees >= maxi(1, n / 2) and elbows >= maxi(2, n)


## Deterministic comb-like spanning tree (max degree 3) used only as a safety fallback.
static func _build_fallback_tree(
	n: int,
	_source_index: int,
	wrap: bool = false
) -> PackedByteArray:
	var total := n * n
	var masks := PackedByteArray()
	masks.resize(total)
	masks.fill(0)
	var spine_col := n / 2
	if wrap:
		# Vertical spine wraps SOUTH from bottom row to row 0 (break between row 0 and row 1).
		for y in range(1, n):
			var spine := y * n + spine_col
			var next_y := (y + 1) % n
			var below := next_y * n + spine_col
			masks[spine] |= PipesPuzzle.SOUTH
			masks[below] |= PipesPuzzle.NORTH
		# Each row extends EAST from spine_col, wrapping across right<->left to spine_col - 1.
		for y in n:
			var x := spine_col
			for _step in n - 1:
				var next_x := (x + 1) % n
				var u := y * n + x
				var v := y * n + next_x
				masks[u] |= PipesPuzzle.EAST
				masks[v] |= PipesPuzzle.WEST
				x = next_x
		return masks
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
	rng: RandomNumberGenerator,
	wrap: bool = false,
	source_b: int = -1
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
		if changed < min_changed:
			continue
		if source_b >= 0:
			# A different orientation is unsolved by construction. Avoid opening on a short.
			if not PipesPuzzle.trace_power(n, initial, source_index, false, source_b).has(PipesPuzzle.SHORT):
				return initial
		elif not PipesPuzzle.is_spanning_tree(n, source_index, initial, wrap):
			return initial

	# Guarantee scrambled and unsolved.
	for i in total:
		var sol := solution[i]
		var steps := 1 if PipesPuzzle.is_straight(sol) else rng.randi_range(1, 3)
		initial[i] = PipesPuzzle.rotate_mask(sol, steps)
	return initial
