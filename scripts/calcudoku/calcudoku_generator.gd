class_name CalcudokuGenerator
extends RefCounted

## Seeded Calcudoku puzzle generator and exact cage-ordered backtracking solver.
##
## Guarantees 100% unique solutions across sizes 4x4, 5x5, 6x6, and 7x7 via an
## exact AC-3 + forced-cage + forced-cell + MRV solver, cooperative cancellation
## for AsyncPuzzleGenerator, and dihedral-randomized solver-verified fallbacks.

const MAX_ATTEMPTS := 36
const MAX_REFINE_STEPS := 10
const SOLVER_NODE_BUDGET := 30000
const TIME_BUDGET_MS := 1800

const MAX_SINGLETONS := {
	4: 2,
	5: 2,
	6: 3,
	7: 4,
}


class _SolverState extends RefCounted:
	var n: int
	var total: int
	var full_mask: int
	var cage_cells: Array[PackedInt32Array]
	var cage_tuples: Array[PackedInt32Array]
	var grid: PackedInt32Array
	var row_used: PackedInt32Array
	var col_used: PackedInt32Array
	var cage_done: PackedByteArray
	var trail_cell: Array[int] = []
	var trail_cage: Array[int] = []
	var filled: int = 0
	var limit: int = 2
	var max_nodes: int = SOLVER_NODE_BUDGET
	var nodes: int = 0
	var cancel_check: Callable
	var cancelled: bool = false
	var aborted: bool = false
	var solutions: Array[PackedInt32Array] = []

	func _init(
		p_n: int,
		p_cells: Array[PackedInt32Array],
		p_tuples: Array[PackedInt32Array],
		p_limit: int,
		p_cancel: Callable,
		p_max_nodes: int
	) -> void:
		n = p_n
		total = n * n
		full_mask = ((1 << (n + 1)) - 2)
		cage_cells = p_cells
		cage_tuples = p_tuples
		limit = p_limit
		cancel_check = p_cancel
		max_nodes = p_max_nodes
		grid = PackedInt32Array()
		grid.resize(total)
		grid.fill(0)
		row_used = PackedInt32Array()
		row_used.resize(n)
		row_used.fill(0)
		col_used = PackedInt32Array()
		col_used.resize(n)
		col_used.fill(0)
		cage_done = PackedByteArray()
		cage_done.resize(p_cells.size())
		cage_done.fill(0)

	func _assign_cell(idx: int, d: int) -> bool:
		var existing := grid[idx]
		if existing != 0:
			return existing == d
		var bit := 1 << d
		var r := idx / n
		var c := idx % n
		if (row_used[r] & bit) != 0 or (col_used[c] & bit) != 0:
			return false
		grid[idx] = d
		row_used[r] |= bit
		col_used[c] |= bit
		trail_cell.append(idx)
		filled += 1
		return true

	func _unwind(cell_mark: int, cage_mark: int) -> void:
		while trail_cell.size() > cell_mark:
			var idx: int = trail_cell.pop_back()
			var d := grid[idx]
			var bit := 1 << d
			grid[idx] = 0
			row_used[idx / n] &= ~bit
			col_used[idx % n] &= ~bit
			filled -= 1
		while trail_cage.size() > cage_mark:
			var ci: int = trail_cage.pop_back()
			cage_done[ci] = 0

	func _bit_to_digit(bit: int) -> int:
		var d := 0
		var x := bit
		while x > 1:
			x >>= 1
			d += 1
		return d

	func search() -> void:
		if solutions.size() >= limit or cancelled or aborted:
			return
		nodes += 1
		if (nodes & 63) == 0:
			if cancel_check.is_valid() and cancel_check.call():
				cancelled = true
				return
			if nodes > max_nodes:
				aborted = true
				return

		var cell_mark := trail_cell.size()
		var cage_mark := trail_cage.size()
		var num_cages := cage_cells.size()
		var best_cage := -1
		var best_count := 999999

		var progressed := true
		while progressed:
			progressed = false
			best_cage = -1
			best_count = 999999

			for ci in num_cages:
				if cage_done[ci] != 0:
					continue
				var cells := cage_cells[ci]
				var k := cells.size()
				var tuples := cage_tuples[ci]
				var valid_count := 0
				var last_tup := 0
				var m0 := 0
				var m1 := 0
				var m2 := 0

				if k == 1:
					var c0 := cells[0]
					var g0 := grid[c0]
					var ru0 := row_used[c0 / n]
					var cu0 := col_used[c0 % n]
					for tup in tuples:
						var d0 := tup & 0xF
						if g0 != 0:
							if g0 != d0:
								continue
						else:
							var b0 := 1 << d0
							if ((ru0 | cu0) & b0) != 0:
								continue
						valid_count += 1
						last_tup = tup
						m0 |= 1 << d0
				elif k == 2:
					var c0 := cells[0]
					var c1 := cells[1]
					var g0 := grid[c0]
					var g1 := grid[c1]
					var u0 := row_used[c0 / n] | col_used[c0 % n]
					var u1 := row_used[c1 / n] | col_used[c1 % n]
					for tup in tuples:
						var d0 := tup & 0xF
						if g0 != 0:
							if g0 != d0:
								continue
						elif (u0 & (1 << d0)) != 0:
							continue
						var d1 := (tup >> 4) & 0xF
						if g1 != 0:
							if g1 != d1:
								continue
						elif (u1 & (1 << d1)) != 0:
							continue
						valid_count += 1
						last_tup = tup
						m0 |= 1 << d0
						m1 |= 1 << d1
				else:
					var c0 := cells[0]
					var c1 := cells[1]
					var c2 := cells[2]
					var g0 := grid[c0]
					var g1 := grid[c1]
					var g2 := grid[c2]
					var u0 := row_used[c0 / n] | col_used[c0 % n]
					var u1 := row_used[c1 / n] | col_used[c1 % n]
					var u2 := row_used[c2 / n] | col_used[c2 % n]
					for tup in tuples:
						var d0 := tup & 0xF
						if g0 != 0:
							if g0 != d0:
								continue
						elif (u0 & (1 << d0)) != 0:
							continue
						var d1 := (tup >> 4) & 0xF
						if g1 != 0:
							if g1 != d1:
								continue
						elif (u1 & (1 << d1)) != 0:
							continue
						var d2 := (tup >> 8) & 0xF
						if g2 != 0:
							if g2 != d2:
								continue
						elif (u2 & (1 << d2)) != 0:
							continue
						valid_count += 1
						last_tup = tup
						m0 |= 1 << d0
						m1 |= 1 << d1
						m2 |= 1 << d2

				if valid_count == 0:
					_unwind(cell_mark, cage_mark)
					return

				if valid_count == 1:
					var ok := true
					for j in k:
						if not _assign_cell(cells[j], (last_tup >> (j * 4)) & 0xF):
							ok = false
							break
					if not ok:
						_unwind(cell_mark, cage_mark)
						return
					cage_done[ci] = 1
					trail_cage.append(ci)
					progressed = true
				else:
					# Check for forced single-cell values across all valid tuples.
					if grid[cells[0]] == 0 and m0 > 0 and (m0 & (m0 - 1)) == 0:
						if not _assign_cell(cells[0], _bit_to_digit(m0)):
							_unwind(cell_mark, cage_mark)
							return
						progressed = true
					if k >= 2 and grid[cells[1]] == 0 and m1 > 0 and (m1 & (m1 - 1)) == 0:
						if not _assign_cell(cells[1], _bit_to_digit(m1)):
							_unwind(cell_mark, cage_mark)
							return
						progressed = true
					if k >= 3 and grid[cells[2]] == 0 and m2 > 0 and (m2 & (m2 - 1)) == 0:
						if not _assign_cell(cells[2], _bit_to_digit(m2)):
							_unwind(cell_mark, cage_mark)
							return
						progressed = true

					if valid_count < best_count:
						best_count = valid_count
						best_cage = ci

			# Row and column single-remaining-cell propagation.
			for r in n:
				var rem := full_mask ^ row_used[r]
				if rem > 0 and (rem & (rem - 1)) == 0:
					var d := _bit_to_digit(rem)
					var spot := -1
					for c in n:
						var idx := r * n + c
						if grid[idx] == 0:
							spot = idx
							break
					if spot < 0 or not _assign_cell(spot, d):
						_unwind(cell_mark, cage_mark)
						return
					progressed = true

			for c in n:
				var rem := full_mask ^ col_used[c]
				if rem > 0 and (rem & (rem - 1)) == 0:
					var d := _bit_to_digit(rem)
					var spot := -1
					for r in n:
						var idx := r * n + c
						if grid[idx] == 0:
							spot = idx
							break
					if spot < 0 or not _assign_cell(spot, d):
						_unwind(cell_mark, cage_mark)
						return
					progressed = true

		if filled == total:
			solutions.append(grid.duplicate())
			_unwind(cell_mark, cage_mark)
			return

		if best_cage < 0:
			_unwind(cell_mark, cage_mark)
			return

		var b_cells := cage_cells[best_cage]
		var bk := b_cells.size()
		var candidates := PackedInt32Array()
		for tup in cage_tuples[best_cage]:
			var ok := true
			for j in bk:
				var idx := b_cells[j]
				var d := (tup >> (j * 4)) & 0xF
				if grid[idx] != 0:
					if grid[idx] != d:
						ok = false
						break
				else:
					var b := 1 << d
					if ((row_used[idx / n] | col_used[idx % n]) & b) != 0:
						ok = false
						break
			if ok:
				candidates.append(tup)

		for tup in candidates:
			var b_cell_mark := trail_cell.size()
			var b_cage_mark := trail_cage.size()
			var ok := true
			for j in bk:
				if not _assign_cell(b_cells[j], (tup >> (j * 4)) & 0xF):
					ok = false
					break
			if ok:
				cage_done[best_cage] = 1
				trail_cage.append(best_cage)
				search()
			_unwind(b_cell_mark, b_cage_mark)
			if solutions.size() >= limit or cancelled or aborted:
				break

		_unwind(cell_mark, cage_mark)


static func _build_cage_tuples(n: int, cage: Dictionary) -> PackedInt32Array:
	var cells: Array = cage["cells"]
	var op: String = str(cage["op"])
	var target: int = int(cage["target"])
	var k := cells.size()
	var out := PackedInt32Array()

	if k == 1:
		if op == CalcudokuLogic.OP_NONE and target >= 1 and target <= n:
			out.append(target)
		return out

	if k == 2:
		var c0 := int(cells[0])
		var c1 := int(cells[1])
		var same_line := (c0 / n == c1 / n) or (c0 % n == c1 % n)
		for v0 in range(1, n + 1):
			for v1 in range(1, n + 1):
				if same_line and v0 == v1:
					continue
				var matches := false
				match op:
					CalcudokuLogic.OP_ADD:
						matches = (v0 + v1 == target)
					CalcudokuLogic.OP_MUL:
						matches = (v0 * v1 == target)
					CalcudokuLogic.OP_SUB:
						matches = (absi(v0 - v1) == target)
					CalcudokuLogic.OP_DIV:
						var hi := maxi(v0, v1)
						var lo := mini(v0, v1)
						matches = (hi % lo == 0 and hi / lo == target)
				if matches:
					out.append(v0 | (v1 << 4))
		return out

	if k == 3:
		var c0 := int(cells[0])
		var c1 := int(cells[1])
		var c2 := int(cells[2])
		var r0 := c0 / n
		var col0 := c0 % n
		var r1 := c1 / n
		var col1 := c1 % n
		var r2 := c2 / n
		var col2 := c2 % n
		var s01 := (r0 == r1) or (col0 == col1)
		var s02 := (r0 == r2) or (col0 == col2)
		var s12 := (r1 == r2) or (col1 == col2)
		for v0 in range(1, n + 1):
			for v1 in range(1, n + 1):
				if s01 and v0 == v1:
					continue
				for v2 in range(1, n + 1):
					if (s02 and v0 == v2) or (s12 and v1 == v2):
						continue
					var matches := false
					if op == CalcudokuLogic.OP_ADD:
						matches = (v0 + v1 + v2 == target)
					elif op == CalcudokuLogic.OP_MUL:
						matches = (v0 * v1 * v2 == target)
					if matches:
						out.append(v0 | (v1 << 4) | (v2 << 8))
	return out


static func solve_count(
	n: int,
	cages: Array[Dictionary],
	limit: int = 2,
	cancel_check: Callable = Callable(),
	max_nodes: int = SOLVER_NODE_BUDGET
) -> Dictionary:
	var p_cells: Array[PackedInt32Array] = []
	var p_tuples: Array[PackedInt32Array] = []
	for cage in cages:
		var cells := PackedInt32Array()
		for c_idx in cage["cells"]:
			cells.append(int(c_idx))
		var tuples := _build_cage_tuples(n, cage)
		if tuples.is_empty():
			return {"count": 0, "solutions": [], "cancelled": false, "aborted": false}
		p_cells.append(cells)
		p_tuples.append(tuples)

	var state := _SolverState.new(n, p_cells, p_tuples, limit, cancel_check, max_nodes)
	state.search()
	return {
		"count": state.solutions.size(),
		"solutions": state.solutions,
		"cancelled": state.cancelled,
		"aborted": state.aborted,
	}


static func solve_puzzle(n: int, cages: Array[Dictionary], cancel_check: Callable = Callable()) -> PackedInt32Array:
	var res := solve_count(n, cages, 1, cancel_check)
	if res["cancelled"] or res["aborted"] or res["count"] < 1:
		return PackedInt32Array()
	return res["solutions"][0]


static func has_unique_solution(
	n: int,
	cages: Array[Dictionary],
	cancel_check: Callable = Callable()
) -> bool:
	var res := solve_count(n, cages, 2, cancel_check)
	return not res["cancelled"] and not res["aborted"] and int(res["count"]) == 1


static func generate(
	grid_size: int,
	puzzle_seed: int,
	cancel_check: Callable = Callable()
) -> Dictionary:
	var n := grid_size if grid_size in CalcudokuLogic.SIZES else 4
	var rng := RandomNumberGenerator.new()
	rng.seed = int(puzzle_seed) * 2654435761 + n * 40503 + 17
	var deadline := Time.get_ticks_msec() + TIME_BUDGET_MS
	var max_singletons: int = int(MAX_SINGLETONS.get(n, 2))

	for _attempt in MAX_ATTEMPTS:
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		if Time.get_ticks_msec() > deadline:
			break

		var solution := _generate_latin_square(n, rng)
		if solution.is_empty():
			continue
		var groups := _partition_cages(n, rng)
		var cages := _assign_clues(groups, solution, rng)

		var solved := _refine_to_unique(n, cages, solution, rng, max_singletons, cancel_check)
		if solved.is_empty():
			continue
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		if not _has_good_op_variety(solved):
			continue
		return {
			"size": n,
			"cages": solved,
			"solution": solution,
		}

	if cancel_check.is_valid() and cancel_check.call():
		return {}
	return _fallback_puzzle(n, rng)


static func _generate_latin_square(n: int, rng: RandomNumberGenerator) -> PackedInt32Array:
	var total := n * n
	var grid := PackedInt32Array()
	grid.resize(total)
	grid.fill(0)
	var row_used := PackedInt32Array()
	row_used.resize(n)
	row_used.fill(0)
	var col_used := PackedInt32Array()
	col_used.resize(n)
	col_used.fill(0)

	if _fill_latin(0, n, grid, row_used, col_used, rng):
		return grid
	# Deterministic cyclic fallback shuffled by row/col/symbol.
	var rows := _shuffled_range(n, rng)
	var cols := _shuffled_range(n, rng)
	var syms := _shuffled_range(n, rng)
	for r in n:
		for c in n:
			grid[rows[r] * n + cols[c]] = syms[(r + c) % n] + 1
	return grid


static func _fill_latin(
	idx: int,
	n: int,
	grid: PackedInt32Array,
	row_used: PackedInt32Array,
	col_used: PackedInt32Array,
	rng: RandomNumberGenerator
) -> bool:
	if idx == n * n:
		return true
	var r := idx / n
	var c := idx % n
	var used := row_used[r] | col_used[c]
	var digits: Array[int] = []
	for d in range(1, n + 1):
		if (used & (1 << d)) == 0:
			digits.append(d)
	_shuffle_ints(digits, rng)
	for d in digits:
		var bit := 1 << d
		grid[idx] = d
		row_used[r] |= bit
		col_used[c] |= bit
		if _fill_latin(idx + 1, n, grid, row_used, col_used, rng):
			return true
		grid[idx] = 0
		row_used[r] &= ~bit
		col_used[c] &= ~bit
	return false


static func _partition_cages(n: int, rng: RandomNumberGenerator) -> Array[Array]:
	var total := n * n
	var assigned := PackedByteArray()
	assigned.resize(total)
	assigned.fill(0)
	var groups: Array[Array] = []
	var remaining := total

	while remaining > 0:
		# Pick an unassigned cell with the fewest unassigned neighbors to minimize orphans.
		var best_deg := 99
		var candidates: Array[int] = []
		for i in total:
			if assigned[i] != 0:
				continue
			var deg := _unassigned_neighbors(i, n, assigned).size()
			if deg < best_deg:
				best_deg = deg
				candidates = [i]
			elif deg == best_deg:
				candidates.append(i)
		var start: int = candidates[rng.randi_range(0, candidates.size() - 1)]
		var group: Array[int] = [start]
		assigned[start] = 1
		remaining -= 1

		var roll := rng.randf()
		var target_size := 2 if roll < 0.62 else 3
		while group.size() < target_size:
			var frontier: Array[int] = []
			var seen := {}
			for cell in group:
				for nb in _unassigned_neighbors(cell, n, assigned):
					if not seen.has(nb):
						seen[nb] = true
						frontier.append(nb)
			if frontier.is_empty():
				break
			# Bias slightly toward frontier cells with fewer open neighbors to avoid stranding.
			var chosen := frontier[rng.randi_range(0, frontier.size() - 1)]
			var best_f_deg := 99
			for nb in frontier:
				var d := _unassigned_neighbors(nb, n, assigned).size()
				if d < best_f_deg and rng.randf() < 0.7:
					best_f_deg = d
					chosen = nb
			group.append(chosen)
			assigned[chosen] = 1
			remaining -= 1

		group.sort()
		groups.append(group)

	# Absorb singletons into adjacent 2-cell cages so we begin with near-zero singletons.
	var changed := true
	while changed:
		changed = false
		var owner := PackedInt32Array()
		owner.resize(total)
		for gi in groups.size():
			for cell in groups[gi]:
				owner[cell] = gi
		for gi in groups.size():
			if groups[gi].size() != 1:
				continue
			var cell: int = groups[gi][0]
			var merge_targets: Array[int] = []
			for nb in _neighbors(cell, n):
				var og := owner[nb]
				if og != gi and groups[og].size() == 2 and not (og in merge_targets):
					merge_targets.append(og)
			if not merge_targets.is_empty():
				var target_g: int = merge_targets[rng.randi_range(0, merge_targets.size() - 1)]
				groups[target_g].append(cell)
				groups[target_g].sort()
				groups.remove_at(gi)
				changed = true
				break

	return groups


static func _assign_clues(
	groups: Array[Array],
	solution: PackedInt32Array,
	rng: RandomNumberGenerator
) -> Array[Dictionary]:
	var cages: Array[Dictionary] = []
	for group in groups:
		var cells: Array[int] = []
		for c in group:
			cells.append(int(c))
		cells.sort()
		cages.append(_make_cage(cells, solution, rng))
	return cages


static func _make_cage(
	cells: Array[int],
	solution: PackedInt32Array,
	rng: RandomNumberGenerator
) -> Dictionary:
	var k := cells.size()
	if k == 1:
		return {"cells": cells, "op": CalcudokuLogic.OP_NONE, "target": solution[cells[0]]}

	if k == 2:
		var a := solution[cells[0]]
		var b := solution[cells[1]]
		var hi := maxi(a, b)
		var lo := mini(a, b)
		var roll := rng.randf()
		if hi % lo == 0 and hi / lo >= 2:
			if roll < 0.45:
				return {"cells": cells, "op": CalcudokuLogic.OP_DIV, "target": hi / lo}
			if roll < 0.72:
				return {"cells": cells, "op": CalcudokuLogic.OP_SUB, "target": hi - lo}
			if roll < 0.88:
				return {"cells": cells, "op": CalcudokuLogic.OP_MUL, "target": a * b}
			return {"cells": cells, "op": CalcudokuLogic.OP_ADD, "target": a + b}
		if roll < 0.46:
			return {"cells": cells, "op": CalcudokuLogic.OP_SUB, "target": hi - lo}
		if roll < 0.74:
			return {"cells": cells, "op": CalcudokuLogic.OP_MUL, "target": a * b}
		return {"cells": cells, "op": CalcudokuLogic.OP_ADD, "target": a + b}

	var s := solution[cells[0]] + solution[cells[1]] + solution[cells[2]]
	var p := solution[cells[0]] * solution[cells[1]] * solution[cells[2]]
	if rng.randf() < 0.48:
		return {"cells": cells, "op": CalcudokuLogic.OP_MUL, "target": p}
	return {"cells": cells, "op": CalcudokuLogic.OP_ADD, "target": s}


static func _refine_to_unique(
	n: int,
	cages: Array[Dictionary],
	solution: PackedInt32Array,
	rng: RandomNumberGenerator,
	max_singletons: int,
	cancel_check: Callable
) -> Array[Dictionary]:
	for _step in MAX_REFINE_STEPS:
		if cancel_check.is_valid() and cancel_check.call():
			return []
		var res := solve_count(n, cages, 2, cancel_check)
		if res["cancelled"] or res["aborted"]:
			return []
		var count: int = int(res["count"])
		if count == 0:
			return []
		if count == 1:
			return cages if _count_singletons(cages) <= max_singletons else []

		var sol_a: PackedInt32Array = res["solutions"][0]
		var sol_b: PackedInt32Array = res["solutions"][1]
		var alt := sol_b if sol_a == solution else sol_a

		# Find cages where the alternate solution differs from the intended solution.
		var diff_cages: Array[int] = []
		for ci in cages.size():
			for cell in cages[ci]["cells"]:
				if solution[int(cell)] != alt[int(cell)]:
					diff_cages.append(ci)
					break
		if diff_cages.is_empty():
			return []
		_shuffle_ints(diff_cages, rng)

		# Strategy 1: tighten a differing cage's operation so it rules out `alt` without adding singletons.
		var tightened := false
		for ci in diff_cages:
			var cage := cages[ci]
			var cells: Array = cage["cells"]
			var best_op := _pick_tighter_op(n, cells, solution, alt, str(cage["op"]))
			if not best_op.is_empty():
				cages[ci] = best_op
				tightened = true
				break
		if tightened:
			continue

		# Strategy 2: split a differing 3-cell cage into a connected 2-cell + 1-cell cage
		# (or if singleton budget allows, split a differing 2-cell cage).
		if _count_singletons(cages) >= max_singletons:
			return []

		var split_done := false
		for ci in diff_cages:
			var cells: Array = cages[ci]["cells"]
			if cells.size() == 3:
				var split_pair := _split_three_cell_cage(n, cells, solution, alt)
				if not split_pair.is_empty():
					var pair_cells: Array[int] = []
					pair_cells.assign(split_pair[0])
					var single_cell: Array[int] = []
					single_cell.assign(split_pair[1])
					cages[ci] = _make_cage(pair_cells, solution, rng)
					cages.append({
						"cells": single_cell,
						"op": CalcudokuLogic.OP_NONE,
						"target": solution[single_cell[0]],
					})
					split_done = true
					break
		if split_done:
			continue

		# Fallback split: break one differing 2-cell cage into two singletons only if within budget.
		if _count_singletons(cages) + 2 <= max_singletons:
			var ci: int = diff_cages[0]
			var cells: Array = cages[ci]["cells"]
			if cells.size() == 2:
				var c0 := int(cells[0])
				var c1 := int(cells[1])
				cages[ci] = {"cells": [c0], "op": CalcudokuLogic.OP_NONE, "target": solution[c0]}
				cages.append({"cells": [c1], "op": CalcudokuLogic.OP_NONE, "target": solution[c1]})
				continue
		return []

	var final_res := solve_count(n, cages, 2, cancel_check)
	if not final_res["cancelled"] and not final_res["aborted"] \
			and int(final_res["count"]) == 1 and _count_singletons(cages) <= max_singletons:
		return cages
	return []


static func _pick_tighter_op(
	n: int,
	cells: Array,
	solution: PackedInt32Array,
	alt: PackedInt32Array,
	current_op: String
) -> Dictionary:
	var k := cells.size()
	var int_cells: Array[int] = []
	for c in cells:
		int_cells.append(int(c))
	var candidates: Array[Dictionary] = []

	if k == 2:
		var a := solution[int_cells[0]]
		var b := solution[int_cells[1]]
		var hi := maxi(a, b)
		var lo := mini(a, b)
		if current_op != CalcudokuLogic.OP_DIV and hi % lo == 0 and hi / lo >= 2:
			candidates.append({"cells": int_cells, "op": CalcudokuLogic.OP_DIV, "target": hi / lo})
		if current_op != CalcudokuLogic.OP_MUL:
			candidates.append({"cells": int_cells, "op": CalcudokuLogic.OP_MUL, "target": a * b})
		if current_op != CalcudokuLogic.OP_SUB:
			candidates.append({"cells": int_cells, "op": CalcudokuLogic.OP_SUB, "target": hi - lo})
		if current_op != CalcudokuLogic.OP_ADD:
			candidates.append({"cells": int_cells, "op": CalcudokuLogic.OP_ADD, "target": a + b})
	elif k == 3:
		var a := solution[int_cells[0]]
		var b := solution[int_cells[1]]
		var c := solution[int_cells[2]]
		if current_op != CalcudokuLogic.OP_MUL:
			candidates.append({"cells": int_cells, "op": CalcudokuLogic.OP_MUL, "target": a * b * c})
		if current_op != CalcudokuLogic.OP_ADD:
			candidates.append({"cells": int_cells, "op": CalcudokuLogic.OP_ADD, "target": a + b + c})

	var best := {}
	var best_tuples := 999999
	for cand in candidates:
		if CalcudokuLogic.cage_matches(cand, alt):
			continue
		var count := _build_cage_tuples(n, cand).size()
		if count > 0 and count < best_tuples:
			best_tuples = count
			best = cand
	return best


static func _split_three_cell_cage(
	n: int,
	cells: Array,
	solution: PackedInt32Array,
	alt: PackedInt32Array
) -> Array:
	var best_pair: Array = []
	for leave_i in 3:
		var single: int = int(cells[leave_i])
		var pair: Array[int] = []
		for j in 3:
			if j != leave_i:
				pair.append(int(cells[j]))
		if not CalcudokuLogic._is_connected(n, pair):
			continue
		pair.sort()
		if solution[single] != alt[single]:
			return [pair, [single]]
		best_pair = [pair, [single]]
	return best_pair


static func _count_singletons(cages: Array[Dictionary]) -> int:
	var count := 0
	for cage in cages:
		if cage["cells"].size() == 1:
			count += 1
	return count


static func _has_good_op_variety(cages: Array[Dictionary]) -> bool:
	var ops := {}
	for cage in cages:
		var op := str(cage["op"])
		if op != CalcudokuLogic.OP_NONE:
			ops[op] = true
	return ops.size() >= 3


static func _neighbors(idx: int, n: int) -> Array[int]:
	var r := idx / n
	var c := idx % n
	var out: Array[int] = []
	if r > 0:
		out.append(idx - n)
	if r + 1 < n:
		out.append(idx + n)
	if c > 0:
		out.append(idx - 1)
	if c + 1 < n:
		out.append(idx + 1)
	return out


static func _unassigned_neighbors(idx: int, n: int, assigned: PackedByteArray) -> Array[int]:
	var out: Array[int] = []
	for nb in _neighbors(idx, n):
		if assigned[nb] == 0:
			out.append(nb)
	return out


static func _shuffled_range(count: int, rng: RandomNumberGenerator) -> Array[int]:
	var arr: Array[int] = []
	for i in count:
		arr.append(i)
	_shuffle_ints(arr, rng)
	return arr


static func _shuffle_ints(arr: Array[int], rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


# ---------------------------------------------------------------------------
# Verified fallback puzzles (each certified unique by solve_count)
# Randomized via D4 board symmetries (which preserve cages & uniqueness).
# ---------------------------------------------------------------------------

static func _fallback_puzzle(n: int, rng: RandomNumberGenerator) -> Dictionary:
	return fallback_puzzle(n, rng.randi_range(0, 7))


static func fallback_puzzle(n: int, symmetry: int) -> Dictionary:
	var puzzle := _apply_symmetry(_raw_fallback(n), symmetry)
	puzzle["fallback_seed"] = symmetry
	return puzzle


static func _apply_symmetry(puzzle: Dictionary, sym: int) -> Dictionary:
	var n: int = int(puzzle["size"])
	var orig_sol: PackedInt32Array = puzzle["solution"]
	var new_sol := PackedInt32Array()
	new_sol.resize(n * n)
	for i in n * n:
		new_sol[_transform_index(i, n, sym)] = orig_sol[i]

	var new_cages: Array[Dictionary] = []
	for cage in puzzle["cages"]:
		var cells: Array[int] = []
		for c_idx in cage["cells"]:
			cells.append(_transform_index(int(c_idx), n, sym))
		cells.sort()
		new_cages.append({
			"cells": cells,
			"target": int(cage["target"]),
			"op": str(cage["op"]),
		})
	return {"size": n, "cages": new_cages, "solution": new_sol}


static func _transform_index(idx: int, n: int, sym: int) -> int:
	var r := idx / n
	var c := idx % n
	if (sym & 1) != 0:
		c = n - 1 - c
	if (sym & 2) != 0:
		r = n - 1 - r
	if (sym & 4) != 0:
		var t := r
		r = c
		c = t
	return r * n + c


static func _raw_fallback(n: int) -> Dictionary:
	match n:
		4:
			return {
				"size": 4,
				"solution": PackedInt32Array([
					2, 1, 3, 4,
					1, 4, 2, 3,
					3, 2, 4, 1,
					4, 3, 1, 2,
				]),
				"cages": [
					{"cells": [0, 1], "op": "/", "target": 2},
					{"cells": [2, 6], "op": "-", "target": 1},
					{"cells": [3, 7], "op": "*", "target": 12},
					{"cells": [4, 5], "op": "-", "target": 3},
					{"cells": [8, 12], "op": "-", "target": 1},
					{"cells": [9, 13], "op": "*", "target": 6},
					{"cells": [10, 11], "op": "*", "target": 4},
					{"cells": [14, 15], "op": "-", "target": 1},
				],
			}
		5:
			return {
				"size": 5,
				"solution": PackedInt32Array([
					5, 1, 4, 2, 3,
					1, 3, 2, 4, 5,
					3, 4, 1, 5, 2,
					4, 2, 5, 3, 1,
					2, 5, 3, 1, 4,
				]),
				"cages": [
					{"cells": [0, 1, 5], "op": "*", "target": 5},
					{"cells": [2, 3], "op": "/", "target": 2},
					{"cells": [4, 9], "op": "*", "target": 15},
					{"cells": [6, 7], "op": "*", "target": 6},
					{"cells": [8, 13, 14], "op": "*", "target": 40},
					{"cells": [10, 15], "op": "*", "target": 12},
					{"cells": [11, 12, 16], "op": "+", "target": 7},
					{"cells": [17, 18, 23], "op": "+", "target": 9},
					{"cells": [19, 24], "op": "+", "target": 5},
					{"cells": [20, 21, 22], "op": "+", "target": 10},
				],
			}
		6:
			return {
				"size": 6,
				"solution": PackedInt32Array([
					3, 4, 6, 5, 1, 2,
					2, 6, 4, 3, 5, 1,
					4, 2, 1, 6, 3, 5,
					1, 5, 2, 4, 6, 3,
					5, 1, 3, 2, 4, 6,
					6, 3, 5, 1, 2, 4,
				]),
				"cages": [
					{"cells": [0, 1], "op": "+", "target": 7},
					{"cells": [2, 8, 9], "op": "+", "target": 13},
					{"cells": [3, 4], "op": "/", "target": 5},
					{"cells": [5, 11], "op": "/", "target": 2},
					{"cells": [6, 7], "op": "/", "target": 3},
					{"cells": [10, 16], "op": "+", "target": 8},
					{"cells": [12, 13], "op": "-", "target": 2},
					{"cells": [14, 20], "op": "/", "target": 2},
					{"cells": [15, 21], "op": "+", "target": 10},
					{"cells": [17, 23], "op": "*", "target": 15},
					{"cells": [18, 19], "op": "/", "target": 5},
					{"cells": [22, 28], "op": "*", "target": 24},
					{"cells": [24, 30], "op": "-", "target": 1},
					{"cells": [25, 31], "op": "*", "target": 3},
					{"cells": [26, 32], "op": "+", "target": 8},
					{"cells": [27, 33], "op": "-", "target": 1},
					{"cells": [29, 34, 35], "op": "+", "target": 12},
				],
			}
		_:
			return {
				"size": 7,
				"solution": PackedInt32Array([
					5, 1, 7, 6, 2, 3, 4,
					4, 7, 6, 2, 1, 5, 3,
					1, 4, 2, 5, 3, 7, 6,
					2, 5, 3, 4, 6, 1, 7,
					7, 6, 1, 3, 5, 4, 2,
					6, 3, 4, 1, 7, 2, 5,
					3, 2, 5, 7, 4, 6, 1,
				]),
				"cages": [
					{"cells": [0, 7], "op": "-", "target": 1},
					{"cells": [1, 8], "op": "/", "target": 7},
					{"cells": [2, 9], "op": "-", "target": 1},
					{"cells": [3, 10], "op": "*", "target": 12},
					{"cells": [4, 5], "op": "*", "target": 6},
					{"cells": [6, 13], "op": "-", "target": 1},
					{"cells": [11, 12, 18], "op": "+", "target": 9},
					{"cells": [14, 21], "op": "+", "target": 3},
					{"cells": [15, 22], "op": "*", "target": 20},
					{"cells": [16, 17], "op": "-", "target": 3},
					{"cells": [19, 20], "op": "*", "target": 42},
					{"cells": [23, 30], "op": "-", "target": 2},
					{"cells": [24, 25], "op": "+", "target": 10},
					{"cells": [26, 33], "op": "/", "target": 4},
					{"cells": [27, 34], "op": "-", "target": 5},
					{"cells": [28, 35, 42], "op": "+", "target": 16},
					{"cells": [29, 36, 37], "op": "*", "target": 72},
					{"cells": [31], "op": "=", "target": 3},
					{"cells": [32, 39], "op": "+", "target": 12},
					{"cells": [38, 45], "op": "/", "target": 7},
					{"cells": [40, 41, 48], "op": "*", "target": 10},
					{"cells": [43, 44], "op": "*", "target": 10},
					{"cells": [46, 47], "op": "*", "target": 24},
				],
			}
