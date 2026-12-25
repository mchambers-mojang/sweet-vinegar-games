class_name MinesweeperSolver
extends RefCounted

## Pure-deduction solver and explainable hint engine for Minesweeper.
## Uses strictly three human-explainable logical rule families:
##   1. Single-cell rules (remaining == 0 -> safe; remaining == unknowns -> mines)
##   2. Subset & overlap-difference rules between coupled frontier clues
##   3. Global remaining mine-count rules (including disjoint frontier packing)
## Zero guessing is ever performed during solvability verification.

const HIDDEN := 0
const REVEALED := 1
const FLAGGED := 2


## Returns true iff the entire safe field can be revealed starting from
## puzzle.start_index using only Rules 1, 2, and 3 (zero guessing).
static func is_purely_solvable(puzzle: MinesweeperPuzzle) -> bool:
	if puzzle == null or not puzzle.is_valid():
		return false
	var total := puzzle.cell_count()
	var safe_target := puzzle.safe_count()
	var state := PackedByteArray()
	state.resize(total)
	state.fill(HIDDEN)

	var revealed := _flood_reveal_sim(puzzle, state, puzzle.start_index)
	var flagged := 0
	if revealed == safe_target:
		return true

	while revealed < safe_target:
		var progressed := false

		# Rule 1: Batch all single-cell deductions.
		for i in total:
			if state[i] != REVEALED or puzzle.counts[i] == 0:
				continue
			var f_count := 0
			var unknowns := PackedInt32Array()
			for nb in puzzle.neighbors[i]:
				if state[nb] == FLAGGED:
					f_count += 1
				elif state[nb] == HIDDEN:
					unknowns.append(nb)
			if unknowns.is_empty():
				continue
			var rem := puzzle.counts[i] - f_count
			if rem == 0:
				for u in unknowns:
					if state[u] == HIDDEN:
						if puzzle.mines[u] != 0:
							return false
						revealed += _flood_reveal_sim(puzzle, state, u)
						progressed = true
			elif rem == unknowns.size():
				for u in unknowns:
					if state[u] == HIDDEN:
						if puzzle.mines[u] == 0:
							return false
						state[u] = FLAGGED
						flagged += 1
						progressed = true
		if progressed:
			continue

		# Rule 2: Subset & overlap-difference rules across nearby active clues.
		var constraints := _build_constraints(puzzle, state)
		var r2 := _find_overlap_deduction(puzzle, constraints)
		if not r2.is_empty():
			for u in r2["safe"]:
				if state[u] == HIDDEN:
					if puzzle.mines[u] != 0:
						return false
					revealed += _flood_reveal_sim(puzzle, state, u)
					progressed = true
			for u in r2["mines"]:
				if state[u] == HIDDEN:
					if puzzle.mines[u] == 0:
						return false
					state[u] = FLAGGED
					flagged += 1
					progressed = true
		if progressed:
			continue

		# Rule 3: Global remaining mine-count rules (trivial + disjoint frontier packing).
		var r3 := _find_global_deduction(puzzle, state, constraints, flagged)
		if not r3.is_empty():
			for u in r3["safe"]:
				if state[u] == HIDDEN:
					if puzzle.mines[u] != 0:
						return false
					revealed += _flood_reveal_sim(puzzle, state, u)
					progressed = true
			for u in r3["mines"]:
				if state[u] == HIDDEN:
					if puzzle.mines[u] == 0:
						return false
					state[u] = FLAGGED
					flagged += 1
					progressed = true
		if not progressed:
			break

	return revealed == safe_target


## Finds the clearest next logical step on the player's current board.
## Checks wrong flags first, then opening cell, then Rules 1 -> 2 -> 3.
## When allow_flags is false (No-Flag Mode), simulates virtual mine deductions
## so hints always reveal a logically proven safe square instead of placing a flag.
static func find_hint(puzzle: MinesweeperPuzzle, cells: PackedByteArray, allow_flags: bool = true) -> Dictionary:
	if puzzle == null or cells.size() != puzzle.cell_count():
		return {"found": false}
	if not allow_flags:
		return _find_no_flag_hint(puzzle, cells)
	var total := puzzle.cell_count()

	# 0. Fix wrong flags first (preferring one that directly over-flags a revealed clue).
	var wrong_flag := -1
	var wrong_clue := -1
	for i in total:
		if cells[i] == FLAGGED and puzzle.mines[i] == 0:
			if wrong_flag < 0:
				wrong_flag = i
			for nb in puzzle.neighbors[i]:
				if cells[nb] == REVEALED and puzzle.counts[nb] > 0:
					var f_cnt := 0
					for n2 in puzzle.neighbors[nb]:
						if cells[n2] == FLAGGED:
							f_cnt += 1
					if f_cnt > puzzle.counts[nb]:
						wrong_flag = i
						wrong_clue = nb
						break
			if wrong_clue >= 0:
				break
	if wrong_flag >= 0:
		var clues := PackedInt32Array([wrong_clue]) if wrong_clue >= 0 else PackedInt32Array()
		var msg := (
			"Hint: Removed wrong flag — clue %d has too many flags." % puzzle.counts[wrong_clue]
			if wrong_clue >= 0
			else "Hint: Removed wrong flag — that square is safe."
		)
		return {
			"found": true,
			"action": "unflag",
			"index": wrong_flag,
			"rule": "wrong_flag",
			"clues": clues,
			"message": msg,
		}

	# Count revealed & flagged cells.
	var revealed_count := 0
	var flagged_count := 0
	for i in total:
		if cells[i] == REVEALED:
			revealed_count += 1
		elif cells[i] == FLAGGED:
			flagged_count += 1

	# Opening hint when no cells have been revealed yet.
	if revealed_count == 0:
		return {
			"found": true,
			"action": "reveal",
			"index": puzzle.start_index,
			"rule": "opening",
			"clues": PackedInt32Array(),
			"message": "Hint: Opened the marked safe starting square (✦).",
		}

	# Rule 1: Single-cell safe (prefer revealing safe cells first) or forced mine.
	var first_single_mine: Dictionary = {}
	for i in total:
		if cells[i] != REVEALED or puzzle.counts[i] == 0:
			continue
		var f_count := 0
		var unknowns := PackedInt32Array()
		for nb in puzzle.neighbors[i]:
			if cells[nb] == FLAGGED:
				f_count += 1
			elif cells[nb] == HIDDEN:
				unknowns.append(nb)
		if unknowns.is_empty():
			continue
		var clue := puzzle.counts[i]
		var rem := clue - f_count
		if rem == 0:
			var mine_word := "mine" if clue == 1 else "mines"
			return {
				"found": true,
				"action": "reveal",
				"index": unknowns[0],
				"rule": "single_safe",
				"clues": PackedInt32Array([i]),
				"message": "Hint: Clue %d already has %d %s flagged — revealed safe square." % [clue, clue, mine_word],
			}
		elif rem == unknowns.size() and first_single_mine.is_empty():
			var mine_word := "mine" if rem == 1 else "mines"
			var sq_word := "square" if rem == 1 else "squares"
			first_single_mine = {
				"found": true,
				"action": "flag",
				"index": unknowns[0],
				"rule": "single_mine",
				"clues": PackedInt32Array([i]),
				"message": "Hint: Clue %d needs %d more %s in %d %s — flagged mine." % [clue, rem, mine_word, rem, sq_word],
			}
	if not first_single_mine.is_empty():
		return first_single_mine

	# Rule 2: Subset & overlap-difference deduction between coupled clues.
	var constraints := _build_constraints(puzzle, cells)
	var r2 := _find_overlap_deduction(puzzle, constraints)
	if not r2.is_empty():
		var c_a: int = r2["clue_a"]
		var c_b: int = r2["clue_b"]
		var val_a := puzzle.counts[c_a]
		var val_b := puzzle.counts[c_b]
		if not r2["safe"].is_empty():
			var msg := (
				"Hint: Clue %d's remaining mines all lie inside clue %d — revealed safe square." % [val_b, val_a]
				if r2["mines"].is_empty()
				else "Hint: Comparing clues %d and %d proves this square is safe." % [val_a, val_b]
			)
			return {
				"found": true,
				"action": "reveal",
				"index": r2["safe"][0],
				"rule": "subset_safe",
				"clues": PackedInt32Array([c_a, c_b]),
				"message": msg,
			}
		if not r2["mines"].is_empty():
			var msg := (
				"Hint: Clue %d forces the extra square outside clue %d to be a mine." % [val_b, val_a]
				if r2["safe"].is_empty()
				else "Hint: Comparing clues %d and %d forces a mine here." % [val_a, val_b]
			)
			return {
				"found": true,
				"action": "flag",
				"index": r2["mines"][0],
				"rule": "subset_mine",
				"clues": PackedInt32Array([c_a, c_b]),
				"message": msg,
			}

	# Rule 3: Global remaining mine count.
	var r3 := _find_global_deduction(puzzle, cells, constraints, flagged_count)
	if not r3.is_empty():
		var rem_mines := puzzle.mine_count - flagged_count
		if not r3["safe"].is_empty():
			var msg: String
			if rem_mines == 0:
				msg = "Hint: All %d mines are flagged — revealed remaining safe square." % puzzle.mine_count
			else:
				var mw := "mine" if rem_mines == 1 else "mines"
				msg = "Hint: Frontier clues account for all %d remaining %s — revealed safe square." % [rem_mines, mw]
			return {
				"found": true,
				"action": "reveal",
				"index": r3["safe"][0],
				"rule": "global_safe",
				"clues": r3["clues"],
				"message": msg,
			}
		if not r3["mines"].is_empty():
			var mw := "mine" if rem_mines == 1 else "mines"
			var msg := (
				"Hint: Only enough unrevealed squares remain for the last %d %s — flagged mine." % [rem_mines, mw]
				if r3["clues"].is_empty()
				else "Hint: Remaining mine count outside frontier clues forces a mine here."
			)
			return {
				"found": true,
				"action": "flag",
				"index": r3["mines"][0],
				"rule": "global_mine",
				"clues": r3["clues"],
				"message": msg,
			}

	# If the player opened somewhere other than start_index and stalled before opening start_index:
	if cells[puzzle.start_index] == HIDDEN:
		return {
			"found": true,
			"action": "reveal",
			"index": puzzle.start_index,
			"rule": "opening",
			"clues": PackedInt32Array(),
			"message": "Hint: Opened the marked safe starting square (✦).",
		}

	# Defensive fallback (never reached on generator-certified boards).
	for i in total:
		if cells[i] == HIDDEN and puzzle.mines[i] == 0:
			return {
				"found": true,
				"action": "reveal",
				"index": i,
				"rule": "fallback",
				"clues": PackedInt32Array(),
				"message": "Hint: Revealed a safe square.",
			}
	return {"found": false}


static func _find_no_flag_hint(puzzle: MinesweeperPuzzle, cells: PackedByteArray) -> Dictionary:
	var total := puzzle.cell_count()
	var revealed_count := 0
	var sim := cells.duplicate()
	var sim_flagged := 0
	for i in total:
		if sim[i] == REVEALED:
			revealed_count += 1
		elif sim[i] == FLAGGED:
			sim_flagged += 1

	if revealed_count == 0:
		return {
			"found": true,
			"action": "reveal",
			"index": puzzle.start_index,
			"rule": "opening",
			"clues": PackedInt32Array(),
			"message": "Hint: Opened the marked safe starting square (✦).",
		}

	var safety_guard := 0
	while safety_guard < total:
		safety_guard += 1
		var progressed := false

		for i in total:
			if sim[i] != REVEALED or puzzle.counts[i] == 0:
				continue
			var f_count := 0
			var unknowns := PackedInt32Array()
			for nb in puzzle.neighbors[i]:
				if sim[nb] == FLAGGED:
					f_count += 1
				elif sim[nb] == HIDDEN:
					unknowns.append(nb)
			if unknowns.is_empty():
				continue
			var rem := puzzle.counts[i] - f_count
			if rem == 0:
				for u in unknowns:
					if cells[u] == HIDDEN and puzzle.mines[u] == 0:
						return {
							"found": true,
							"action": "reveal",
							"index": u,
							"rule": "single_safe",
							"clues": PackedInt32Array([i]),
							"message": "Hint: Clue %d's mines are accounted for — revealed safe square." % puzzle.counts[i],
						}
			elif rem == unknowns.size():
				for u in unknowns:
					if sim[u] == HIDDEN:
						sim[u] = FLAGGED
						sim_flagged += 1
						progressed = true
		if progressed:
			continue

		var constraints := _build_constraints(puzzle, sim)
		var r2 := _find_overlap_deduction(puzzle, constraints)
		if not r2.is_empty():
			for u in r2["safe"]:
				if cells[u] == HIDDEN and puzzle.mines[u] == 0:
					return {
						"found": true,
						"action": "reveal",
						"index": u,
						"rule": "subset_safe",
						"clues": PackedInt32Array([r2["clue_a"], r2["clue_b"]]),
						"message": "Hint: Comparing clues %d and %d proves this square is safe." % [
							puzzle.counts[r2["clue_a"]], puzzle.counts[r2["clue_b"]]
						],
					}
			for u in r2["mines"]:
				if sim[u] == HIDDEN:
					sim[u] = FLAGGED
					sim_flagged += 1
					progressed = true
		if progressed:
			continue

		var r3 := _find_global_deduction(puzzle, sim, constraints, sim_flagged)
		if not r3.is_empty():
			for u in r3["safe"]:
				if cells[u] == HIDDEN and puzzle.mines[u] == 0:
					return {
						"found": true,
						"action": "reveal",
						"index": u,
						"rule": "global_safe",
						"clues": r3["clues"],
						"message": "Hint: Remaining mine count proves this square is safe — revealed.",
					}
			for u in r3["mines"]:
				if sim[u] == HIDDEN:
					sim[u] = FLAGGED
					sim_flagged += 1
					progressed = true
		if not progressed:
			break

	if cells[puzzle.start_index] == HIDDEN:
		return {
			"found": true,
			"action": "reveal",
			"index": puzzle.start_index,
			"rule": "opening",
			"clues": PackedInt32Array(),
			"message": "Hint: Opened the marked safe starting square (✦).",
		}
	for i in total:
		if cells[i] == HIDDEN and puzzle.mines[i] == 0:
			return {
				"found": true,
				"action": "reveal",
				"index": i,
				"rule": "fallback",
				"clues": PackedInt32Array(),
				"message": "Hint: Revealed a safe square.",
			}
	return {"found": false}


static func _flood_reveal_sim(puzzle: MinesweeperPuzzle, state: PackedByteArray, start: int) -> int:
	if state[start] != HIDDEN:
		return 0
	var count := 0
	var queue: Array[int] = [start]
	state[start] = REVEALED
	var head := 0
	while head < queue.size():
		var curr := queue[head]
		head += 1
		count += 1
		if puzzle.counts[curr] == 0:
			for nb in puzzle.neighbors[curr]:
				if state[nb] == HIDDEN:
					state[nb] = REVEALED
					queue.append(nb)
	return count


static func _build_constraints(puzzle: MinesweeperPuzzle, state: PackedByteArray) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var total := puzzle.cell_count()
	for i in total:
		if state[i] != REVEALED or puzzle.counts[i] == 0:
			continue
		var f_count := 0
		var unknowns := PackedInt32Array()
		for nb in puzzle.neighbors[i]:
			if state[nb] == FLAGGED:
				f_count += 1
			elif state[nb] == HIDDEN:
				unknowns.append(nb)
		var rem := puzzle.counts[i] - f_count
		if unknowns.size() > 0 and rem > 0 and rem < unknowns.size():
			result.append({
				"cell": i,
				"x": i % puzzle.size,
				"y": i / puzzle.size,
				"unknowns": unknowns,
				"rem": rem,
			})
	return result


static func _find_overlap_deduction(_puzzle: MinesweeperPuzzle, constraints: Array[Dictionary]) -> Dictionary:
	var n := constraints.size()
	for a in n:
		var ca := constraints[a]
		var ax: int = ca["x"]
		var ay: int = ca["y"]
		var ua: PackedInt32Array = ca["unknowns"]
		var ra: int = ca["rem"]
		for b in range(a + 1, n):
			var cb := constraints[b]
			if absi(ax - int(cb["x"])) > 2 or absi(ay - int(cb["y"])) > 2:
				continue
			var ub: PackedInt32Array = cb["unknowns"]
			var rb: int = cb["rem"]

			var only_a := PackedInt32Array()
			var shared := 0
			for cell_a in ua:
				if ub.has(cell_a):
					shared += 1
				else:
					only_a.append(cell_a)
			if shared == 0:
				continue

			var only_b := PackedInt32Array()
			for cell_b in ub:
				if not ua.has(cell_b):
					only_b.append(cell_b)
			if only_a.is_empty() and only_b.is_empty():
				continue

			# rb - ra = mines(only_b) - mines(only_a) <= |only_b|
			# Equality holds iff every cell in only_b is a mine AND every cell in only_a is safe.
			if rb - ra == only_b.size():
				return {
					"clue_a": ca["cell"],
					"clue_b": cb["cell"],
					"safe": only_a,
					"mines": only_b,
				}
			if ra - rb == only_a.size():
				return {
					"clue_a": cb["cell"],
					"clue_b": ca["cell"],
					"safe": only_b,
					"mines": only_a,
				}
	return {}


static func _find_global_deduction(
	puzzle: MinesweeperPuzzle,
	state: PackedByteArray,
	constraints: Array[Dictionary],
	flagged_count: int
) -> Dictionary:
	var total := puzzle.cell_count()
	var unknowns_all := PackedInt32Array()
	for i in total:
		if state[i] == HIDDEN:
			unknowns_all.append(i)
	if unknowns_all.is_empty():
		return {}

	var rem_mines := puzzle.mine_count - flagged_count
	if rem_mines < 0 or rem_mines > unknowns_all.size():
		return {}

	# 3a: Direct global remaining count.
	if rem_mines == 0:
		return {"safe": unknowns_all, "mines": PackedInt32Array(), "clues": PackedInt32Array()}
	if rem_mines == unknowns_all.size():
		return {"safe": PackedInt32Array(), "mines": unknowns_all, "clues": PackedInt32Array()}

	# 3b & 3c: Disjoint frontier packing against global remaining mines / safe cells.
	if constraints.is_empty():
		return {}

	var total_safe_left := unknowns_all.size() - rem_mines

	# Try to pack pairwise-disjoint constraints whose rem sum == rem_mines (all outside are SAFE).
	var mine_pack := _find_disjoint_packing(constraints, rem_mines, unknowns_all.size(), true)
	if not mine_pack.is_empty():
		var covered: Dictionary = {}
		var clues := PackedInt32Array()
		for idx in mine_pack:
			clues.append(int(constraints[idx]["cell"]))
			for u in constraints[idx]["unknowns"]:
				covered[u] = true
		var outside_safe := PackedInt32Array()
		for u in unknowns_all:
			if not covered.has(u):
				outside_safe.append(u)
		if not outside_safe.is_empty():
			return {"safe": outside_safe, "mines": PackedInt32Array(), "clues": clues}

	# Try to pack pairwise-disjoint constraints whose safe sum == total_safe_left (all outside are MINES).
	var safe_pack := _find_disjoint_packing(constraints, total_safe_left, unknowns_all.size(), false)
	if not safe_pack.is_empty():
		var covered: Dictionary = {}
		var clues := PackedInt32Array()
		for idx in safe_pack:
			clues.append(int(constraints[idx]["cell"]))
			for u in constraints[idx]["unknowns"]:
				covered[u] = true
		var outside_mines := PackedInt32Array()
		for u in unknowns_all:
			if not covered.has(u):
				outside_mines.append(u)
		if not outside_mines.is_empty():
			return {"safe": PackedInt32Array(), "mines": outside_mines, "clues": clues}

	return {}


## Searches for a pairwise-disjoint subset of constraints whose weight sum reaches
## target_sum while covering strictly fewer than total_unknowns cells.
## Bounded search keeps worst-case cost negligible even on 12x12 boards.
static func _find_disjoint_packing(
	constraints: Array[Dictionary],
	target_sum: int,
	total_unknowns: int,
	maximize_mines: bool
) -> PackedInt32Array:
	var n := constraints.size()
	var weights := PackedInt32Array()
	weights.resize(n)
	var sizes := PackedInt32Array()
	sizes.resize(n)
	var order: Array[int] = []
	for i in n:
		var u_size: int = (constraints[i]["unknowns"] as PackedInt32Array).size()
		var r: int = constraints[i]["rem"]
		weights[i] = r if maximize_mines else (u_size - r)
		sizes[i] = u_size
		if weights[i] > 0 and u_size < total_unknowns:
			order.append(i)
	if order.is_empty():
		return PackedInt32Array()

	# Sort descending by weight so single-constraint and small packings hit immediately.
	order.sort_custom(func(a: int, b: int) -> bool:
		if weights[a] != weights[b]:
			return weights[a] > weights[b]
		return sizes[a] < sizes[b]
	)

	# Quick check for a single constraint matching target_sum.
	if weights[order[0]] == target_sum:
		return PackedInt32Array([order[0]])

	# Suffix upper bound for fast pruning.
	var m := mini(order.size(), 24)
	var suffix := PackedInt32Array()
	suffix.resize(m + 1)
	suffix[m] = 0
	for i in range(m - 1, -1, -1):
		suffix[i] = suffix[i + 1] + weights[order[i]]
	if suffix[0] < target_sum:
		return PackedInt32Array()

	var used_cells: Dictionary = {}
	var chosen := PackedInt32Array()
	var budget := [160]
	var found := _pack_dfs(constraints, order, weights, sizes, suffix, m, 0, 0, 0, target_sum, total_unknowns, used_cells, chosen, budget)
	return chosen if found else PackedInt32Array()


static func _pack_dfs(
	constraints: Array[Dictionary],
	order: Array[int],
	weights: PackedInt32Array,
	sizes: PackedInt32Array,
	suffix: PackedInt32Array,
	m: int,
	pos: int,
	cur_sum: int,
	cur_cells: int,
	target_sum: int,
	total_unknowns: int,
	used_cells: Dictionary,
	chosen: PackedInt32Array,
	budget: Array
) -> bool:
	if cur_sum == target_sum:
		return cur_cells < total_unknowns
	if pos >= m or cur_sum + suffix[pos] < target_sum or budget[0] <= 0:
		return false
	budget[0] -= 1

	var idx := order[pos]
	var w := weights[idx]
	var sz := sizes[idx]
	if cur_sum + w <= target_sum and cur_cells + sz < total_unknowns:
		var unknowns: PackedInt32Array = constraints[idx]["unknowns"]
		var disjoint := true
		for u in unknowns:
			if used_cells.has(u):
				disjoint = false
				break
		if disjoint:
			for u in unknowns:
				used_cells[u] = true
			chosen.append(idx)
			if _pack_dfs(constraints, order, weights, sizes, suffix, m, pos + 1, cur_sum + w, cur_cells + sz, target_sum, total_unknowns, used_cells, chosen, budget):
				return true
			chosen.remove_at(chosen.size() - 1)
			for u in unknowns:
				used_cells.erase(u)

	return _pack_dfs(constraints, order, weights, sizes, suffix, m, pos + 1, cur_sum, cur_cells, target_sum, total_unknowns, used_cells, chosen, budget)
