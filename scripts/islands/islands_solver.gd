class_name IslandsSolver
extends RefCounted

const UNKNOWN := 0
const SEA := 1
const LAND := 2


class SolveResult extends RefCounted:
	var solutions: Array[PackedByteArray] = []
	var nodes: int = 0
	var capped: bool = false
	var cancelled: bool = false


static func solve_up_to_two(
		puzzle: IslandsPuzzle,
		cancel_check: Callable = Callable(),
		max_nodes: int = 0) -> SolveResult:
	return count_solutions(puzzle, 2, cancel_check, max_nodes)


static func count_solutions(
		puzzle: IslandsPuzzle,
		max_solutions: int = 2,
		cancel_check: Callable = Callable(),
		max_nodes: int = 0) -> SolveResult:
	var result := SolveResult.new()
	if puzzle == null or not puzzle.is_valid():
		return result
	var count := puzzle.size * puzzle.size
	var grid := PackedByteArray()
	grid.resize(count)
	grid.fill(UNKNOWN)
	for c_idx in puzzle.clue_indices:
		grid[c_idx] = LAND
	_search(puzzle, grid, max_solutions, cancel_check, max_nodes, result)
	return result


static func _search(
		puzzle: IslandsPuzzle,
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
		if _verify_complete(puzzle, grid):
			var sol := PackedByteArray()
			sol.resize(grid.size())
			for i in grid.size():
				sol[i] = 1 if grid[i] == SEA else 0
			result.solutions.append(sol)
		return

	# Try the more constrained value first (SEA vs LAND).
	var try_order := _branch_order(puzzle, grid, branch_idx)
	for val: int in try_order:
		var next_grid := grid.duplicate()
		next_grid[branch_idx] = val
		_search(puzzle, next_grid, max_solutions, cancel_check, max_nodes, result)
		if result.solutions.size() >= max_solutions or result.capped or result.cancelled:
			return


static func _propagate(puzzle: IslandsPuzzle, grid: PackedByteArray) -> bool:
	var n := puzzle.size
	var count := n * n
	var neighbors := puzzle.neighbors
	var clues := puzzle.clues
	var visited := PackedByteArray()
	visited.resize(count)
	var owner := PackedInt32Array()
	owner.resize(count)
	var unnum_id := PackedInt32Array()
	unnum_id.resize(count)
	var reach_any := PackedByteArray()
	reach_any.resize(count)
	var dist := PackedInt32Array()
	dist.resize(count)

	var changed := true
	while changed:
		changed = false

		# 1. No 2x2 Sea pools.
		for r in n - 1:
			var row_base := r * n
			for c in n - 1:
				var i0 := row_base + c
				var i1 := i0 + 1
				var i2 := i0 + n
				var i3 := i2 + 1
				var sea_c := 0
				var unk_c := 0
				var last_unk := -1
				for idx: int in [i0, i1, i2, i3]:
					var v := grid[idx]
					if v == SEA:
						sea_c += 1
					elif v == UNKNOWN:
						unk_c += 1
						last_unk = idx
				if sea_c == 4:
					return false
				if sea_c == 3 and unk_c == 1:
					grid[last_unk] = LAND
					changed = true

		# 2. Global Sea/Land count bounds.
		var sea_count := 0
		var land_count := 0
		var unk_count := 0
		var first_sea := -1
		for i in count:
			var v := grid[i]
			if v == SEA:
				sea_count += 1
				if first_sea < 0:
					first_sea = i
			elif v == LAND:
				land_count += 1
			else:
				unk_count += 1
		if sea_count > puzzle.target_sea or land_count > puzzle.total_land:
			return false
		if unk_count > 0:
			if sea_count == puzzle.target_sea:
				for i in count:
					if grid[i] == UNKNOWN:
						grid[i] = LAND
				changed = true
				continue
			if land_count == puzzle.total_land:
				for i in count:
					if grid[i] == UNKNOWN:
						grid[i] = SEA
				changed = true
				continue

		# 3. Land components: clue size, separation, single-exit forced expansion.
		#    Defer grid mutations until after the component scan so newly forced
		#    cells at index > i are never misread as separate components.
		visited.fill(0)
		owner.fill(-1)
		unnum_id.fill(-1)
		var comp_sizes: Dictionary = {}
		var unnum_sizes: Array[int] = []
		var clue_comps: Array[Dictionary] = []
		var pending_sea := PackedInt32Array()
		var pending_land := PackedInt32Array()

		for i in count:
			if grid[i] != LAND or visited[i] != 0:
				continue
			var comp := PackedInt32Array()
			var queue := PackedInt32Array([i])
			visited[i] = 1
			var head := 0
			var clue_found := -1
			var exits := PackedInt32Array()
			var exit_seen: Dictionary = {}
			while head < queue.size():
				var curr := queue[head]
				head += 1
				comp.append(curr)
				if clues[curr] > 0:
					if clue_found >= 0 and clue_found != curr:
						return false
					clue_found = curr
				for nb in neighbors[curr]:
					var nv := grid[nb]
					if nv == LAND:
						if visited[nb] == 0:
							visited[nb] = 1
							queue.append(nb)
					elif nv == UNKNOWN:
						if not exit_seen.has(nb):
							exit_seen[nb] = true
							exits.append(nb)
			if clue_found >= 0:
				var target := clues[clue_found]
				if comp.size() > target:
					return false
				for cell in comp:
					owner[cell] = clue_found
				comp_sizes[clue_found] = comp.size()
				if comp.size() == target:
					for u in exits:
						pending_sea.append(u)
				else:
					if exits.is_empty():
						return false
					if exits.size() == 1:
						pending_land.append(exits[0])
					clue_comps.append({"clue": clue_found, "cells": comp, "target": target})
			else:
				var uid := unnum_sizes.size()
				unnum_sizes.append(comp.size())
				for cell in comp:
					unnum_id[cell] = uid
				if exits.is_empty():
					return false
				if exits.size() == 1:
					pending_land.append(exits[0])

		for u in pending_sea:
			if grid[u] == LAND:
				return false
			if grid[u] == UNKNOWN:
				grid[u] = SEA
				changed = true
		for u in pending_land:
			if grid[u] == SEA:
				return false
			if grid[u] == UNKNOWN:
				grid[u] = LAND
				changed = true

		if changed:
			continue

		# 4. Unknown cells touching two distinct clues (or overshooting a clue via unnumbered land) must be SEA.
		for u in count:
			if grid[u] != UNKNOWN:
				continue
			var touched_clue := -1
			var multi_clue := false
			var touched_unnum: Dictionary = {}
			for nb in neighbors[u]:
				var ow := owner[nb]
				if ow >= 0:
					if touched_clue >= 0 and touched_clue != ow:
						multi_clue = true
						break
					touched_clue = ow
				elif unnum_id[nb] >= 0:
					touched_unnum[unnum_id[nb]] = true
			if multi_clue:
				grid[u] = SEA
				changed = true
				continue
			if touched_clue >= 0 and not touched_unnum.is_empty():
				var combined: int = int(comp_sizes[touched_clue]) + 1
				for uid in touched_unnum.keys():
					combined += unnum_sizes[uid]
				if combined > clues[touched_clue]:
					grid[u] = SEA
					changed = true

		if changed:
			continue

		# 5. Reachability from each clue component:
		#    - Cells unreachable by any clue must be SEA (contradiction if already LAND).
		#    - Incomplete clues with total reachable cells < target fail; == target force all reachable to LAND.
		reach_any.fill(0)
		for i in count:
			if owner[i] >= 0:
				reach_any[i] = 1

		for entry in clue_comps:
			var c_idx: int = entry["clue"]
			var comp: PackedInt32Array = entry["cells"]
			var target: int = entry["target"]
			var rem := target - comp.size()
			dist.fill(-1)
			var queue := PackedInt32Array()
			for cell in comp:
				dist[cell] = 0
				queue.append(cell)
			var head := 0
			var reachable := PackedInt32Array()
			while head < queue.size():
				var curr := queue[head]
				head += 1
				var d := dist[curr]
				if d >= rem:
					continue
				for nb in neighbors[curr]:
					if dist[nb] != -1 or grid[nb] == SEA:
						continue
					if owner[nb] >= 0 and owner[nb] != c_idx:
						continue
					var touches_other := false
					for nb2 in neighbors[nb]:
						if owner[nb2] >= 0 and owner[nb2] != c_idx:
							touches_other = true
							break
					if touches_other:
						continue
					dist[nb] = d + 1
					reach_any[nb] = 1
					reachable.append(nb)
					queue.append(nb)
			var total_reach := comp.size() + reachable.size()
			if total_reach < target:
				return false
			if total_reach == target:
				for cell in reachable:
					if grid[cell] == UNKNOWN:
						grid[cell] = LAND
						changed = true

		if changed:
			continue

		for i in count:
			if reach_any[i] == 0:
				if grid[i] == LAND:
					return false
				if grid[i] == UNKNOWN:
					grid[i] = SEA
					changed = true

		if changed:
			continue

		# 6. Sea connectivity & single-exit expansion.
		if first_sea >= 0:
			visited.fill(0)
			var queue := PackedInt32Array([first_sea])
			visited[first_sea] = 1
			var head := 0
			var reached_sea := 0
			while head < queue.size():
				var curr := queue[head]
				head += 1
				if grid[curr] == SEA:
					reached_sea += 1
				for nb in neighbors[curr]:
					if visited[nb] == 0 and grid[nb] != LAND:
						visited[nb] = 1
						queue.append(nb)
			if reached_sea < sea_count or queue.size() < puzzle.target_sea:
				return false
			for i in count:
				if grid[i] == UNKNOWN and visited[i] == 0:
					grid[i] = LAND
					changed = true
			if queue.size() == puzzle.target_sea:
				for cell in queue:
					if grid[cell] == UNKNOWN:
						grid[cell] = SEA
						changed = true

		if changed:
			continue

		# Each SEA component smaller than target_sea must have >= 1 UNKNOWN exit.
		# Defer grid mutations until after scanning all SEA components.
		visited.fill(0)
		var sea_forced := PackedInt32Array()
		for i in count:
			if grid[i] != SEA or visited[i] != 0:
				continue
			var queue := PackedInt32Array([i])
			visited[i] = 1
			var head := 0
			var exits := PackedInt32Array()
			var exit_seen: Dictionary = {}
			while head < queue.size():
				var curr := queue[head]
				head += 1
				for nb in neighbors[curr]:
					var nv := grid[nb]
					if nv == SEA:
						if visited[nb] == 0:
							visited[nb] = 1
							queue.append(nb)
					elif nv == UNKNOWN:
						if not exit_seen.has(nb):
							exit_seen[nb] = true
							exits.append(nb)
			if queue.size() < puzzle.target_sea:
				if exits.is_empty():
					return false
				if exits.size() == 1:
					sea_forced.append(exits[0])
		for u in sea_forced:
			if grid[u] == LAND:
				return false
			if grid[u] == UNKNOWN:
				grid[u] = SEA
				changed = true

	return true


static func _pick_branch_cell(puzzle: IslandsPuzzle, grid: PackedByteArray) -> int:
	var n := puzzle.size
	var best_idx := -1
	var best_score := -1
	for i in grid.size():
		if grid[i] != UNKNOWN:
			continue
		var score := 0
		var sea_nb := 0
		var land_nb := 0
		for nb in puzzle.neighbors[i]:
			if grid[nb] == SEA:
				sea_nb += 1
			elif grid[nb] == LAND:
				land_nb += 1
		score += sea_nb * 4 + land_nb * 5
		# Cells inside a 2x2 containing 2 SEA cells are strongly constrained.
		var r := i / n
		var c := i % n
		for dr: int in [-1, 0]:
			for dc: int in [-1, 0]:
				var rr := r + dr
				var cc := c + dc
				if rr < 0 or cc < 0 or rr + 1 >= n or cc + 1 >= n:
					continue
				var b := rr * n + cc
				var s := int(grid[b] == SEA) + int(grid[b + 1] == SEA) + int(grid[b + n] == SEA) + int(grid[b + n + 1] == SEA)
				if s == 2:
					score += 6
		if score > best_score:
			best_score = score
			best_idx = i
	return best_idx


static func _branch_order(puzzle: IslandsPuzzle, grid: PackedByteArray, idx: int) -> Array[int]:
	var land_nb := 0
	var sea_nb := 0
	for nb in puzzle.neighbors[idx]:
		if grid[nb] == LAND:
			land_nb += 1
		elif grid[nb] == SEA:
			sea_nb += 1
	if sea_nb > land_nb:
		return [SEA, LAND]
	return [LAND, SEA]


static func _verify_complete(puzzle: IslandsPuzzle, grid: PackedByteArray) -> bool:
	var n := puzzle.size
	var count := n * n
	var neighbors := puzzle.neighbors

	# No UNKNOWNs, no 2x2 SEA pools.
	var sea_count := 0
	var first_sea := -1
	for i in count:
		if grid[i] == UNKNOWN:
			return false
		if grid[i] == SEA:
			sea_count += 1
			if first_sea < 0:
				first_sea = i
	if sea_count != puzzle.target_sea or first_sea < 0:
		return false

	for r in n - 1:
		var base := r * n
		for c in n - 1:
			var b := base + c
			if grid[b] == SEA and grid[b + 1] == SEA and grid[b + n] == SEA and grid[b + n + 1] == SEA:
				return false

	# Single connected Sea.
	var visited := PackedByteArray()
	visited.resize(count)
	var queue := PackedInt32Array([first_sea])
	visited[first_sea] = 1
	var head := 0
	while head < queue.size():
		var curr := queue[head]
		head += 1
		for nb in neighbors[curr]:
			if grid[nb] == SEA and visited[nb] == 0:
				visited[nb] = 1
				queue.append(nb)
	if queue.size() != sea_count:
		return false

	# Every Land component contains exactly one clue and matches its size.
	var clues_matched := 0
	for i in count:
		if grid[i] != LAND or visited[i] != 0:
			continue
		queue = PackedInt32Array([i])
		visited[i] = 1
		head = 0
		var clue_val := -1
		while head < queue.size():
			var curr := queue[head]
			head += 1
			if puzzle.clues[curr] > 0:
				if clue_val != -1:
					return false
				clue_val = puzzle.clues[curr]
			for nb in neighbors[curr]:
				if grid[nb] == LAND and visited[nb] == 0:
					visited[nb] = 1
					queue.append(nb)
		if clue_val <= 0 or queue.size() != clue_val:
			return false
		clues_matched += 1

	return clues_matched == puzzle.clue_indices.size()
