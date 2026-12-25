class_name TentsGenerator
extends RefCounted

## Seeded Tents & Trees generator with exact bipartite-matching uniqueness
## certification, cooperative cancellation, and verified fallback boards.

const SIZE_SPECS := {
	5: {"min_tents": 5, "max_tents": 6, "max_zero_lines": 1, "budget_ms": 400, "screen_nodes": 500},
	7: {"min_tents": 9, "max_tents": 11, "max_zero_lines": 2, "budget_ms": 900, "screen_nodes": 1000},
	9: {"min_tents": 15, "max_tents": 18, "max_zero_lines": 2, "budget_ms": 1500, "screen_nodes": 1600},
}


static func generate(size: int, seed_value: int, cancel_check: Callable = Callable()) -> TentsPuzzle:
	var n := size if size in TentsPuzzle.SIZES else 5
	var spec: Dictionary = SIZE_SPECS[n]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value if seed_value >= 0 else 1

	var deadline := Time.get_ticks_msec() + int(spec["budget_ms"])
	var attempts := 0
	while attempts < 220:
		if cancel_check.is_valid() and cancel_check.call():
			return null
		if attempts > 10 and Time.get_ticks_msec() >= deadline:
			break
		attempts += 1

		var built := _build_candidate(n, spec, rng)
		if built.is_empty():
			continue
		var puzzle := _refine_trees_for_uniqueness(
			n,
			built["tents"],
			built["tree_for_tent"],
			spec,
			rng,
			cancel_check
		)
		if puzzle != null:
			return puzzle

	if cancel_check.is_valid() and cancel_check.call():
		return null
	return fallback_puzzle(n, seed_value)


static func fallback_puzzle(size: int, seed_value: int = 0) -> TentsPuzzle:
	var n := size if size in TentsPuzzle.SIZES else 5
	var base_seed: int = int({5: 105, 7: 207, 9: 309}[n])
	var spec: Dictionary = SIZE_SPECS[n]
	var rng := RandomNumberGenerator.new()
	rng.seed = base_seed
	for _attempt in 500:
		var built := _build_candidate(n, spec, rng)
		if built.is_empty():
			continue
		var puzzle := _refine_trees_for_uniqueness(
			n,
			built["tents"],
			built["tree_for_tent"],
			spec,
			rng,
			Callable()
		)
		if puzzle != null:
			var symmetry := absi(seed_value) % 8
			var result := _apply_symmetry(puzzle, symmetry)
			result.fallback_seed = symmetry
			return result
	return null


static func _build_candidate(n: int, spec: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var count := n * n
	var target_tents := rng.randi_range(int(spec["min_tents"]), int(spec["max_tents"]))
	var order: Array[int] = []
	for i in count:
		order.append(i)
	_shuffle_ints(order, rng)

	var tent_mask := PackedByteArray()
	tent_mask.resize(count)
	var tents := PackedInt32Array()
	for cell in order:
		if tents.size() >= target_tents:
			break
		if _has_king_tent(n, tent_mask, cell):
			continue
		tent_mask[cell] = 1
		tents.append(cell)

	if tents.size() < int(spec["min_tents"]):
		return {}

	# Check row/col zero-line variety before assigning trees.
	var row_zeros := 0
	var col_zeros := 0
	for r in n:
		var s := 0
		for c in n:
			s += tent_mask[r * n + c]
		if s == 0:
			row_zeros += 1
	for c in n:
		var s := 0
		for r in n:
			s += tent_mask[r * n + c]
		if s == 0:
			col_zeros += 1
	if row_zeros > int(spec["max_zero_lines"]) or col_zeros > int(spec["max_zero_lines"]):
		return {}

	# Assign each tent a distinct orthogonally adjacent empty cell for its tree.
	var used := tent_mask.duplicate()
	var tree_for_tent := PackedInt32Array()
	tree_for_tent.resize(tents.size())
	tree_for_tent.fill(-1)
	if not _assign_trees_dfs(0, n, tents, used, tree_for_tent, rng):
		return {}

	return {"tents": tents, "tree_for_tent": tree_for_tent}


static func _assign_trees_dfs(
		idx: int,
		n: int,
		tents: PackedInt32Array,
		used: PackedByteArray,
		tree_for_tent: PackedInt32Array,
		rng: RandomNumberGenerator) -> bool:
	if idx == tents.size():
		return true
	var cell := tents[idx]
	var r := cell / n
	var c := cell % n
	var cands: Array[int] = []
	if r > 0 and used[cell - n] == 0:
		cands.append(cell - n)
	if r + 1 < n and used[cell + n] == 0:
		cands.append(cell + n)
	if c > 0 and used[cell - 1] == 0:
		cands.append(cell - 1)
	if c + 1 < n and used[cell + 1] == 0:
		cands.append(cell + 1)
	_shuffle_ints(cands, rng)
	for nb in cands:
		used[nb] = 1
		tree_for_tent[idx] = nb
		if _assign_trees_dfs(idx + 1, n, tents, used, tree_for_tent, rng):
			return true
		used[nb] = 0
		tree_for_tent[idx] = -1
	return false


static func _refine_trees_for_uniqueness(
		n: int,
		tents: PackedInt32Array,
		tree_for_tent_in: PackedInt32Array,
		spec: Dictionary,
		rng: RandomNumberGenerator,
		cancel_check: Callable) -> TentsPuzzle:
	var count := n * n
	var tent_mask := PackedByteArray()
	tent_mask.resize(count)
	var row_clues := PackedInt32Array()
	var col_clues := PackedInt32Array()
	row_clues.resize(n)
	col_clues.resize(n)
	for t in tents:
		tent_mask[t] = 1
		row_clues[t / n] += 1
		col_clues[t % n] += 1

	var tree_for_tent := tree_for_tent_in.duplicate()
	var screen_nodes: int = int(spec["screen_nodes"])

	for _round in 7:
		if cancel_check.is_valid() and cancel_check.call():
			return null
		var trees := PackedByteArray()
		trees.resize(count)
		for tr in tree_for_tent:
			trees[tr] = 1

		var candidate := TentsPuzzle.new(n, trees, row_clues, col_clues)
		var res := TentsSolver.count_solutions(candidate, 2, cancel_check, screen_nodes)
		if res.cancelled:
			return null
		if res.capped:
			return null
		if res.solutions.size() == 1:
			var certified := TentsSolver.count_solutions(candidate, 2, cancel_check, 0)
			if certified.cancelled:
				return null
			if certified.solutions.size() == 1 and not certified.capped:
				return TentsPuzzle.new(n, trees, row_clues, col_clues, certified.solutions[0])
			res = certified
		if res.solutions.size() < 2:
			return null

		var rival: PackedByteArray = res.solutions[0]
		if rival == tent_mask:
			rival = res.solutions[1]

		# Relocate one tree adjacent to a rival-only tent to a different empty
		# neighbor of its true tent (preserving tent_mask while breaking rival).
		var moved := false
		var order: Array[int] = []
		for k in tents.size():
			order.append(k)
		_shuffle_ints(order, rng)

		for k in order:
			var tr := tree_for_tent[k]
			var touches_rival_only := false
			for nb in candidate.ortho_neighbors[tr]:
				if rival[nb] == 1 and tent_mask[nb] == 0:
					touches_rival_only = true
					break
			if not touches_rival_only:
				continue
			var t_cell := tents[k]
			var alt_spots: Array[int] = []
			for nb in candidate.ortho_neighbors[t_cell]:
				if nb != tr and trees[nb] == 0 and tent_mask[nb] == 0:
					alt_spots.append(nb)
			if alt_spots.is_empty():
				continue
			# Prefer spots NOT adjacent to any rival-only tent.
			var best_spots: Array[int] = []
			for spot in alt_spots:
				var bad := false
				for nb in candidate.ortho_neighbors[spot]:
					if rival[nb] == 1 and tent_mask[nb] == 0:
						bad = true
						break
				if not bad:
					best_spots.append(spot)
			var pool := best_spots if not best_spots.is_empty() else alt_spots
			tree_for_tent[k] = pool[rng.randi_range(0, pool.size() - 1)]
			moved = true
			break

		if not moved:
			return null
	return null


static func _has_king_tent(n: int, mask: PackedByteArray, cell: int) -> bool:
	var r := cell / n
	var c := cell % n
	for dr: int in [-1, 0, 1]:
		for dc: int in [-1, 0, 1]:
			var rr := r + dr
			var cc := c + dc
			if rr >= 0 and rr < n and cc >= 0 and cc < n:
				if mask[rr * n + cc] == 1:
					return true
	return false


static func _apply_symmetry(puzzle: TentsPuzzle, sym: int) -> TentsPuzzle:
	if sym == 0:
		return puzzle
	var n := puzzle.size
	var count := n * n
	var new_trees := PackedByteArray()
	new_trees.resize(count)
	var old_sol := puzzle.solve()
	var new_sol := PackedByteArray()
	if old_sol.size() == count:
		new_sol.resize(count)
	var new_rows := PackedInt32Array()
	var new_cols := PackedInt32Array()
	new_rows.resize(n)
	new_cols.resize(n)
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
			new_trees[dst] = puzzle.trees[src]
			if new_sol.size() == count:
				new_sol[dst] = old_sol[src]
				if new_sol[dst] == 1:
					new_rows[rr] += 1
					new_cols[cc] += 1
	return TentsPuzzle.new(n, new_trees, new_rows, new_cols, new_sol)


static func _shuffle_ints(arr: Array[int], rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
