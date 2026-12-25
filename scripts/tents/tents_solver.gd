class_name TentsSolver
extends RefCounted

const UNKNOWN := 0
const GRASS := 1
const TENT := 2
const TREE := 3


class SolveResult extends RefCounted:
	var solutions: Array[PackedByteArray] = []
	var nodes: int = 0
	var capped: bool = false
	var cancelled: bool = false


## Exact bipartite matching between all trees and cells where eligible[idx] == 1.
## Returns the maximum number of trees that can be paired 1-to-1 with distinct
## orthogonally adjacent eligible cells.
static func max_tree_matching(puzzle: TentsPuzzle, eligible: PackedByteArray) -> int:
	var count := puzzle.size * puzzle.size
	var match_cell := PackedInt32Array()
	match_cell.resize(count)
	match_cell.fill(-1)
	var seen := PackedInt32Array()
	seen.resize(count)
	var stamp := 0
	var matched := 0
	for t_pos in puzzle.tree_indices.size():
		stamp += 1
		if _augment_tree(t_pos, puzzle, eligible, match_cell, seen, stamp):
			matched += 1
	return matched


static func has_perfect_matching(puzzle: TentsPuzzle, tent_mask: PackedByteArray) -> bool:
	return max_tree_matching(puzzle, tent_mask) == puzzle.tree_indices.size()


## Exact bipartite matching from a subset of placed tents into distinct adjacent trees.
static func max_tent_to_tree_matching(puzzle: TentsPuzzle, tent_indices: PackedInt32Array) -> int:
	var t_count := puzzle.tree_indices.size()
	var count := puzzle.size * puzzle.size
	var cell_to_tree := PackedInt32Array()
	cell_to_tree.resize(count)
	cell_to_tree.fill(-1)
	for tp in t_count:
		cell_to_tree[puzzle.tree_indices[tp]] = tp
	var match_tree := PackedInt32Array()
	match_tree.resize(t_count)
	match_tree.fill(-1)
	var seen := PackedInt32Array()
	seen.resize(t_count)
	var stamp := 0
	var matched := 0
	for p_pos in tent_indices.size():
		stamp += 1
		if _augment_tent(p_pos, tent_indices, puzzle, cell_to_tree, match_tree, seen, stamp):
			matched += 1
	return matched


static func _augment_tree(
		t_pos: int,
		puzzle: TentsPuzzle,
		eligible: PackedByteArray,
		match_cell: PackedInt32Array,
		seen: PackedInt32Array,
		stamp: int) -> bool:
	var t_cell := puzzle.tree_indices[t_pos]
	for nb in puzzle.ortho_neighbors[t_cell]:
		if eligible[nb] == 0 or seen[nb] == stamp:
			continue
		seen[nb] = stamp
		if match_cell[nb] == -1 or _augment_tree(match_cell[nb], puzzle, eligible, match_cell, seen, stamp):
			match_cell[nb] = t_pos
			return true
	return false


static func _augment_tent(
		p_pos: int,
		tent_indices: PackedInt32Array,
		puzzle: TentsPuzzle,
		cell_to_tree: PackedInt32Array,
		match_tree: PackedInt32Array,
		seen: PackedInt32Array,
		stamp: int) -> bool:
	var cell := tent_indices[p_pos]
	for nb in puzzle.ortho_neighbors[cell]:
		var tp := cell_to_tree[nb]
		if tp < 0 or seen[tp] == stamp:
			continue
		seen[tp] = stamp
		if match_tree[tp] == -1 or _augment_tent(match_tree[tp], tent_indices, puzzle, cell_to_tree, match_tree, seen, stamp):
			match_tree[tp] = p_pos
			return true
	return false


static func solve_up_to_two(
		puzzle: TentsPuzzle,
		cancel_check: Callable = Callable(),
		max_nodes: int = 0) -> SolveResult:
	return count_solutions(puzzle, 2, cancel_check, max_nodes)


static func count_solutions(
		puzzle: TentsPuzzle,
		max_solutions: int = 2,
		cancel_check: Callable = Callable(),
		max_nodes: int = 0) -> SolveResult:
	var result := SolveResult.new()
	if puzzle == null or not puzzle.is_valid():
		return result
	var count := puzzle.size * puzzle.size
	var grid := PackedByteArray()
	grid.resize(count)
	for i in count:
		if puzzle.trees[i] == 1:
			grid[i] = TREE
		elif puzzle.has_adjacent_tree[i] == 0:
			grid[i] = GRASS
		else:
			grid[i] = UNKNOWN
	_search(puzzle, grid, max_solutions, cancel_check, max_nodes, result)
	return result


static func _search(
		puzzle: TentsPuzzle,
		grid: PackedByteArray,
		max_solutions: int,
		cancel_check: Callable,
		max_nodes: int,
		result: SolveResult) -> void:
	if result.solutions.size() >= max_solutions or result.capped or result.cancelled:
		return
	if cancel_check.is_valid() and cancel_check.call():
		result.cancelled = true
		return
	result.nodes += 1
	if max_nodes > 0 and result.nodes > max_nodes:
		result.capped = true
		return

	if not _propagate(puzzle, grid):
		return

	var branch_idx := _pick_branch_cell(puzzle, grid)
	if branch_idx < 0:
		var sol := _extract_valid_solution(puzzle, grid)
		if not sol.is_empty():
			result.solutions.append(sol)
		return

	for val: int in [TENT, GRASS]:
		var next_grid := grid.duplicate()
		if val == TENT:
			if not _place_tent(puzzle, next_grid, branch_idx):
				continue
		else:
			next_grid[branch_idx] = GRASS
		_search(puzzle, next_grid, max_solutions, cancel_check, max_nodes, result)
		if result.solutions.size() >= max_solutions or result.capped or result.cancelled:
			return


static func _place_tent(puzzle: TentsPuzzle, grid: PackedByteArray, idx: int) -> bool:
	if grid[idx] == GRASS or grid[idx] == TREE:
		return false
	for nb in puzzle.king_neighbors[idx]:
		if grid[nb] == TENT:
			return false
	grid[idx] = TENT
	for nb in puzzle.king_neighbors[idx]:
		if grid[nb] == UNKNOWN:
			grid[nb] = GRASS
	return true


static func _propagate(puzzle: TentsPuzzle, grid: PackedByteArray) -> bool:
	var n := puzzle.size
	var count := n * n
	var changed := true
	while changed:
		changed = false

		# 1. Enforce 8-neighbor exclusion around every placed tent.
		for i in count:
			if grid[i] == TENT:
				for nb in puzzle.king_neighbors[i]:
					if grid[nb] == TENT:
						return false
					if grid[nb] == UNKNOWN:
						grid[nb] = GRASS
						changed = true

		# 2. Row constraints with contiguous-run max independent set bounds.
		for r in n:
			var status := _propagate_line(puzzle, grid, r * n, 1, n, puzzle.row_clues[r])
			if status < 0:
				return false
			if status > 0:
				changed = true

		# 3. Column constraints with contiguous-run max independent set bounds.
		for c in n:
			var status := _propagate_line(puzzle, grid, c, n, n, puzzle.col_clues[c])
			if status < 0:
				return false
			if status > 0:
				changed = true

		# 4. Each tree must have at least one orthogonal TENT or UNKNOWN neighbor.
		for t_cell in puzzle.tree_indices:
			var options := 0
			var only_unk := -1
			for nb in puzzle.ortho_neighbors[t_cell]:
				var v := grid[nb]
				if v == TENT:
					options += 1
				elif v == UNKNOWN:
					options += 1
					only_unk = nb
			if options == 0:
				return false
			if options == 1 and only_unk >= 0:
				if not _place_tent(puzzle, grid, only_unk):
					return false
				changed = true

	# 5. Exact bipartite matching pruning once propagation settles.
	var eligible := PackedByteArray()
	eligible.resize(count)
	var placed := PackedInt32Array()
	for i in count:
		if grid[i] == TENT:
			eligible[i] = 1
			placed.append(i)
		elif grid[i] == UNKNOWN:
			eligible[i] = 1
	if max_tree_matching(puzzle, eligible) < puzzle.tree_indices.size():
		return false
	if not placed.is_empty() and max_tent_to_tree_matching(puzzle, placed) < placed.size():
		return false
	return true


## Returns -1 on contradiction, 1 if grid changed, 0 if unchanged.
static func _propagate_line(
		puzzle: TentsPuzzle,
		grid: PackedByteArray,
		start: int,
		step: int,
		length: int,
		target: int) -> int:
	var tents := 0
	var unk_count := 0
	var max_cap := 0
	var run_len := 0
	var runs: Array[Vector2i] = []  # (run_start_k, run_len)

	for k in length:
		var idx := start + k * step
		var v := grid[idx]
		if v == TENT:
			tents += 1
			if run_len > 0:
				max_cap += (run_len + 1) / 2
				runs.append(Vector2i(k - run_len, run_len))
				run_len = 0
		elif v == UNKNOWN:
			unk_count += 1
			run_len += 1
		else:
			if run_len > 0:
				max_cap += (run_len + 1) / 2
				runs.append(Vector2i(k - run_len, run_len))
				run_len = 0
	if run_len > 0:
		max_cap += (run_len + 1) / 2
		runs.append(Vector2i(length - run_len, run_len))

	if tents > target:
		return -1
	var needed := target - tents
	if max_cap < needed:
		return -1
	if unk_count == 0:
		return 0

	var did_change := 0
	if needed == 0:
		for k in length:
			var idx := start + k * step
			if grid[idx] == UNKNOWN:
				grid[idx] = GRASS
				did_change = 1
		return did_change

	# When max_cap == needed, every odd-length contiguous UNKNOWN run is completely forced.
	if max_cap == needed:
		for run in runs:
			if (run.y & 1) == 1:
				for offset in run.y:
					var idx := start + (run.x + offset) * step
					if (offset & 1) == 0:
						if not _place_tent(puzzle, grid, idx):
							return -1
						did_change = 1
					elif grid[idx] == UNKNOWN:
						grid[idx] = GRASS
						did_change = 1
	return did_change


static func _pick_branch_cell(puzzle: TentsPuzzle, grid: PackedByteArray) -> int:
	var n := puzzle.size
	var best_idx := -1
	var best_score := 999999

	# Score UNKNOWN cells by minimum slack in their row/col and adjacent trees.
	var row_slack := PackedInt32Array()
	var col_slack := PackedInt32Array()
	row_slack.resize(n)
	col_slack.resize(n)
	for r in n:
		var t := 0
		var u := 0
		for c in n:
			var v := grid[r * n + c]
			if v == TENT:
				t += 1
			elif v == UNKNOWN:
				u += 1
		row_slack[r] = maxi(0, u - (puzzle.row_clues[r] - t))
	for c in n:
		var t := 0
		var u := 0
		for r in n:
			var v := grid[r * n + c]
			if v == TENT:
				t += 1
			elif v == UNKNOWN:
				u += 1
		col_slack[c] = maxi(0, u - (puzzle.col_clues[c] - t))

	for i in grid.size():
		if grid[i] != UNKNOWN:
			continue
		var r := i / n
		var c := i % n
		var score := mini(row_slack[r], col_slack[c]) * 10 + (row_slack[r] + col_slack[c])
		if score < best_score:
			best_score = score
			best_idx = i
	return best_idx


static func _extract_valid_solution(puzzle: TentsPuzzle, grid: PackedByteArray) -> PackedByteArray:
	var n := puzzle.size
	var count := n * n
	var sol := PackedByteArray()
	sol.resize(count)
	var tent_count := 0
	for i in count:
		if grid[i] == UNKNOWN:
			return PackedByteArray()
		if grid[i] == TENT:
			sol[i] = 1
			tent_count += 1
			for nb in puzzle.king_neighbors[i]:
				if grid[nb] == TENT:
					return PackedByteArray()
	if tent_count != puzzle.tree_indices.size():
		return PackedByteArray()
	for r in n:
		var rc := 0
		for c in n:
			rc += sol[r * n + c]
		if rc != puzzle.row_clues[r]:
			return PackedByteArray()
	for c in n:
		var cc := 0
		for r in n:
			cc += sol[r * n + c]
		if cc != puzzle.col_clues[c]:
			return PackedByteArray()
	if not has_perfect_matching(puzzle, sol):
		return PackedByteArray()
	return sol
