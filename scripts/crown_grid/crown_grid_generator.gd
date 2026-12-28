class_name CrownGridGenerator
extends RefCounted

## Deterministic generator for Crown Grid puzzles.
##
## generate(tier, seed, cancel_check, version) → Dictionary or {} on failure.
##
## Returned dict:
##   size: int
##   regions: PackedInt32Array (flat, regions[r*size+c] = region_id 0..N-1)
##   solution: Array[int] (crown_cols[row] = col)
##   seed: int
##   rank: int (max reasoning rank needed to solve)
##
## Tier → size map:
##   TIER_EASY   → 6×6
##   TIER_MEDIUM → 7×7
##   TIER_HARD   → 8×8
##   TIER_EXPERT → 9×9
##   TIER_MASTER → 10×10

const TIER_EASY := 0
const TIER_MEDIUM := 1
const TIER_HARD := 2
const TIER_EXPERT := 3
const TIER_MASTER := 4
const GENERATOR_VERSION := 3

const TIER_SIZES := {
	TIER_EASY: 6,
	TIER_MEDIUM: 7,
	TIER_HARD: 8,
	TIER_EXPERT: 9,
	TIER_MASTER: 10,
}

# C3 allows a stronger technique on Medium and Hard when it sustains the solve.
const TIER_MIN_RANK := {
	TIER_EASY: CrownGridSolver.RANK_COMBINED,
	TIER_MEDIUM: CrownGridSolver.RANK_COMBINED,
	TIER_HARD: CrownGridSolver.RANK_LOCKED,
	TIER_EXPERT: CrownGridSolver.RANK_CHAIN,  # must require at least one rank-4 step
	TIER_MASTER: CrownGridSolver.RANK_CHAIN,
}

const TIER_MAX_RANK := {
	TIER_EASY: CrownGridSolver.RANK_COMBINED,
	TIER_MEDIUM: CrownGridSolver.RANK_LOCKED,
	TIER_HARD: CrownGridSolver.RANK_CHAIN,
	TIER_EXPERT: CrownGridSolver.RANK_CHAIN,
	TIER_MASTER: CrownGridSolver.RANK_CHAIN,
}

const MAX_OUTER_ATTEMPTS := 150
const MAX_MASTER_ATTEMPTS := 750
const MAX_REGION_ATTEMPTS := 50
const MAX_REFINE_STEPS := 25
const MAX_MOVES_PER_REFINE_STEP := 14
const TARGET_PHASES := [2, 2, 2, 3, 4]
const MAX_GRADED_BOARDS := 10
const TARGET_RUN := 4


## Generate a puzzle for the given tier and seed.
## cancel_check: Callable() -> bool, return true to abort.
## Returns {} on cancellation or exhaustion.
static func generate(tier: int, seed: int, cancel_check: Callable = Callable(),
		version := GENERATOR_VERSION) -> Dictionary:
	if not TIER_SIZES.has(tier) or version < 1 or version > GENERATOR_VERSION:
		push_error("Crown Grid: invalid tier %d or generator version %d" % [tier, version])
		return {}
	var size: int = TIER_SIZES[tier]
	var grade_whole_solve := version >= 3
	var min_rank: int = TIER_MIN_RANK[tier]
	var max_rank: int = TIER_MAX_RANK[tier]
	if not grade_whole_solve:
		if tier == TIER_EASY:
			min_rank = CrownGridSolver.RANK_SINGLE
		max_rank = min_rank
	var rng := RandomNumberGenerator.new()
	# Incorporate tier into the RNG seed so each tier explores a distinct board
	# space for the same user-visible seed.  TIER_EASY (0) is unchanged; each
	# higher tier is offset by a multiple of 2^32 within the 64-bit seed space.
	rng.seed = int(seed) + int(tier) * 4294967296

	var pref_min_reg := 1 if min_rank <= CrownGridSolver.RANK_SINGLE else 2
	var max_singles := 0
	if version == 1:
		max_singles = size
	elif version == 2 and tier < TIER_HARD:
		max_singles = 1

	var attempts := MAX_MASTER_ATTEMPTS if tier == TIER_MASTER else MAX_OUTER_ATTEMPTS
	var best := {}
	var pacing := SolvePacing.new(MAX_GRADED_BOARDS)
	for _attempt in range(attempts):
		if cancel_check.is_valid() and cancel_check.call():
			return {}

		# 1. Generate a valid planted crown solution (no diagonal adjacency conflicts)
		var crown_cols := _gen_crown_solution(size, rng)
		if crown_cols.is_empty():
			continue

		# 2. Build connected regions seeded around each planted crown
		var regions := _gen_regions(size, crown_cols, rng)
		if regions.is_empty():
			continue

		# 3. Conflict-driven repair: eliminate alternate solutions while preserving
		#    connectivity and the planted solution.
		if not _repair_to_unique(size, regions, crown_cols, rng, pref_min_reg, -1, cancel_check):
			if cancel_check.is_valid() and cancel_check.call():
				return {}
			continue
		if not _within_singleton_limit(regions, size, max_singles):
			continue

		# 4. Analyze difficulty and refine region boundaries toward [min_rank, max_rank]
		if version >= 2 or tier == TIER_MASTER:
			_shuffle_region_ids(size, regions, rng)
		var info := CrownGridSolver.analyze_difficulty_detailed(size, regions, max_rank, cancel_check)
		if cancel_check.is_valid() and cancel_check.call():
			return {}

		if not _meets_difficulty(size, info, min_rank, max_rank):
			var refined := _refine_to_rank(
					size, regions, crown_cols, rng, info, min_rank, max_rank, max_singles, cancel_check)
			if cancel_check.is_valid() and cancel_check.call():
				return {}
			if refined.is_empty():
				continue
			regions = refined.regions
			info = refined.info
		# No opening, however intricate, should solve the whole puzzle.
		if grade_whole_solve and info.phases.size() < 2:
			continue

		# C and C2 stop at the first qualifying board. C3 compares whole
		# solves, with a fixed work limit so a code never races a clock.
		var verified := _finalize_puzzle(size, regions, crown_cols, seed, info.rank, cancel_check)
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		if verified.is_empty():
			continue
		if not grade_whole_solve:
			return verified
		if pacing.improves(_pace_penalty(tier, regions, info)):
			best = verified
		if pacing.finished():
			break
	return {} if cancel_check.is_valid() and cancel_check.call() else best


static func _pace_penalty(tier: int, regions: PackedInt32Array, info: Dictionary) -> int:
	var size: int = TIER_SIZES[tier]
	var pairs := 0
	for r in size:
		if regions.count(r) == 2:
			pairs += 1
	return SolvePacing.penalty(size, info.phases, TARGET_PHASES[tier], TARGET_RUN) + maxi(0, pairs - 2)


## Region numbers are visible in Inspect. Don't disclose the planted row.
static func _shuffle_region_ids(size: int, regions: PackedInt32Array, rng: RandomNumberGenerator) -> void:
	var ids := range(size)
	_shuffle_array(ids, rng)
	for i in regions.size():
		regions[i] = ids[regions[i]]


static func _meets_difficulty(size: int, info: Dictionary, min_rank: int, max_rank: int) -> bool:
	return info.rank >= min_rank and info.rank <= max_rank \
			and (size != TIER_SIZES[TIER_MASTER] or (info.chains >= 2 and info.first_chain_at < size / 2))


static func _within_singleton_limit(regions: PackedInt32Array, size: int, limit: int) -> bool:
	if limit >= size:
		return true
	for r in size:
		if regions.count(r) == 1:
			limit -= 1
			if limit < 0:
				return false
	return true


## Final safety check ensuring connectivity, uniqueness, and solution validity.
static func _finalize_puzzle(
		size: int,
		regions: PackedInt32Array,
		crown_cols: Array[int],
		seed: int,
		rank: int,
		cancel_check: Callable) -> Dictionary:

	if cancel_check.is_valid() and cancel_check.call():
		return {}
	if not _verify_connectivity(size, regions):
		return {}
	if not CrownGridSolver.validate_solution(size, regions, crown_cols):
		return {}
	if CrownGridSolver.count_solutions(size, regions, {}, cancel_check) != 1:
		return {}
	return {
		"size": size,
		"regions": regions,
		"solution": crown_cols,
		"seed": seed,
		"rank": rank,
	}


## Iteratively eliminate alternate solutions by reassigning non-crown boundary
## cells from `alt \ planted_sol` to an adjacent region while keeping every
## region orthogonally connected.
static func _repair_to_unique(
		size: int,
		regions: PackedInt32Array,
		planted_sol: Array[int],
		rng: RandomNumberGenerator,
		min_reg_size: int = 1,
		max_steps: int = -1,
		cancel_check: Callable = Callable()) -> bool:

	if max_steps < 0:
		max_steps = size * size * 2

	var master := size == TIER_SIZES[TIER_MASTER]
	if master:
		for reg in size:
			if regions.count(reg) < 2:
				return false

	for _step in range(max_steps):
		if cancel_check.is_valid() and cancel_check.call():
			return false
		var alt := CrownGridSolver.find_alternate_solution(size, regions, planted_sol, cancel_check)
		if cancel_check.is_valid() and cancel_check.call():
			return false
		if alt.is_empty():
			return true

		var diff_cells: Array[Vector2i] = []
		for r in range(size):
			if alt[r] != planted_sol[r]:
				diff_cells.append(Vector2i(alt[r], r))
		_shuffle_array(diff_cells, rng)

		var reg_sizes := PackedInt32Array()
		reg_sizes.resize(size)
		for v in regions:
			reg_sizes[v] += 1

		var moved := false
		# Master restarts rather than using a repair that can leave a singleton.
		for pass_idx in range(1 if master else 2):
			var req_min := min_reg_size if pass_idx == 0 else 1
			for cell in diff_cells:
				var idx := cell.y * size + cell.x
				var old_reg: int = regions[idx]
				if reg_sizes[old_reg] - 1 < req_min:
					continue
				var adj_regs := _adjacent_other_regions(cell, old_reg, size, regions)
				if adj_regs.is_empty():
					continue
				if not _is_region_connected_without(size, regions, old_reg, idx):
					continue
				regions[idx] = adj_regs[rng.randi_range(0, adj_regs.size() - 1)]
				moved = true
				break
			if moved:
				break

		if not moved and not master:
			# Fallback: carve any non-crown boundary cell from a region involved in diff_cells.
			var target_regs: Dictionary = {}
			for cell in diff_cells:
				target_regs[regions[cell.y * size + cell.x]] = true
			var candidates: Array = []
			for r in range(size):
				for c in range(size):
					if planted_sol[r] == c:
						continue
					var idx := r * size + c
					var reg: int = regions[idx]
					if not target_regs.has(reg):
						continue
					for nr in _adjacent_other_regions(Vector2i(c, r), reg, size, regions):
						candidates.append([idx, reg, nr])
			_shuffle_array(candidates, rng)
			for cand in candidates:
				if _is_region_connected_without(size, regions, int(cand[1]), int(cand[0])):
					regions[int(cand[0])] = int(cand[2])
					moved = true
					break

		if not moved:
			return false

	if cancel_check.is_valid() and cancel_check.call():
		return false
	return CrownGridSolver.find_alternate_solution(size, regions, planted_sol, cancel_check).is_empty()


## Hill-climb region boundaries while preserving uniqueness until solver rank
## falls within [min_rank, max_rank]. Return the grading trace for the final layout.
static func _refine_to_rank(
		size: int,
		initial_regions: PackedInt32Array,
		planted_sol: Array[int],
		rng: RandomNumberGenerator,
		initial_info: Dictionary,
		min_rank: int,
		max_rank: int,
		max_singles: int,
		cancel_check: Callable) -> Dictionary:

	var regions := initial_regions.duplicate()
	var info := initial_info
	var cur_rank: int = int(info["rank"])

	for _mut in range(MAX_REFINE_STEPS):
		if cancel_check.is_valid() and cancel_check.call():
			return {}

		var moves := _collect_boundary_moves(size, regions, planted_sol)
		if moves.is_empty():
			break
		_shuffle_array(moves, rng)

		var reg_sizes := PackedInt32Array()
		reg_sizes.resize(size)
		for v in regions:
			reg_sizes[v] += 1

		var prioritized: Array = []
		if cur_rank == CrownGridSolver.RANK_NONE or cur_rank > max_rank:
			# Too hard: shrink regions involved at the stall/excess point to tighten constraints.
			var focus: Dictionary = (
				info["stuck_cands"] if cur_rank == CrownGridSolver.RANK_NONE
				else info["excess_cands"])
			var focus_regs: Dictionary = {}
			for cell in focus.keys():
				var v := cell as Vector2i
				focus_regs[regions[v.y * size + v.x]] = true
			for mv in moves:
				var cell_idx: int = int(mv[0])
				if focus.has(Vector2i(cell_idx % size, cell_idx / size)):
					prioritized.append(mv)
			for mv in moves:
				if focus_regs.has(int(mv[1])) and not prioritized.has(mv):
					prioritized.append(mv)
		else:
			# Too easy (1 <= cur_rank < min_rank): grow smaller regions to remove giveaways.
			for mv in moves:
				if reg_sizes[int(mv[2])] <= 3 and reg_sizes[int(mv[1])] >= 3:
					prioritized.append(mv)
			for mv in moves:
				if reg_sizes[int(mv[2])] < reg_sizes[int(mv[1])] and not prioritized.has(mv):
					prioritized.append(mv)
			for mv in moves:
				if not prioritized.has(mv):
					prioritized.append(mv)

		var improved := false
		var tried := 0
		for mv in prioritized:
			if tried >= MAX_MOVES_PER_REFINE_STEP:
				break
			if cancel_check.is_valid() and cancel_check.call():
				return {}

			var idx: int = int(mv[0])
			var old_reg: int = int(mv[1])
			var new_reg: int = int(mv[2])
			if size == TIER_SIZES[TIER_MASTER] and reg_sizes[old_reg] <= 2:
				continue
			if not _is_region_connected_without(size, regions, old_reg, idx):
				continue
			tried += 1

			var backup := regions.duplicate()
			regions[idx] = new_reg
			var is_uniq := CrownGridSolver.find_alternate_solution(
					size, regions, planted_sol, cancel_check).is_empty()
			if cancel_check.is_valid() and cancel_check.call():
				return {}

			if not is_uniq and cur_rank > CrownGridSolver.RANK_NONE and cur_rank < min_rank:
				# Allow a short micro-repair so relaxing a small region can discover
				# harder unique configurations nearby.
				is_uniq = _repair_to_unique(size, regions, planted_sol, rng, 2, 3, cancel_check)
				if cancel_check.is_valid() and cancel_check.call():
					return {}

			if not is_uniq or not _within_singleton_limit(regions, size, max_singles):
				regions = backup
				continue

			var ninfo := CrownGridSolver.analyze_difficulty_detailed(size, regions, max_rank, cancel_check)
			if cancel_check.is_valid() and cancel_check.call():
				return {}
			var nrk: int = int(ninfo["rank"])
			if _meets_difficulty(size, ninfo, min_rank, max_rank):
				return {"regions": regions, "info": ninfo}

			var accept := false
			if cur_rank == CrownGridSolver.RANK_NONE:
				if nrk == CrownGridSolver.RANK_NONE and (ninfo["stuck_cands"] as Dictionary).size() < (info["stuck_cands"] as Dictionary).size():
					accept = true
				elif nrk > max_rank:
					accept = true
			elif cur_rank > max_rank:
				if nrk > CrownGridSolver.RANK_NONE and nrk < cur_rank and nrk >= min_rank:
					accept = true
			else:
				# cur_rank < min_rank: move toward harder boards (including overshooting to
				# RANK_NONE on Hard/Expert, from which tightening drops into Rank 3/4).
				if nrk > cur_rank and nrk <= max_rank:
					accept = true
				elif nrk == CrownGridSolver.RANK_NONE and min_rank >= CrownGridSolver.RANK_LOCKED:
					accept = true
				elif nrk == cur_rank and reg_sizes[new_reg] < reg_sizes[old_reg]:
					accept = true

			if accept:
				info = ninfo
				cur_rank = nrk
				improved = true
				break
			else:
				regions = backup

		if not improved:
			break

	return {}


## Collect all non-crown boundary transfer moves [cell_idx, old_reg, new_reg].
static func _collect_boundary_moves(size: int, regions: PackedInt32Array, planted_sol: Array[int]) -> Array:
	var moves: Array = []
	for r in range(size):
		for c in range(size):
			if planted_sol[r] == c:
				continue
			var idx := r * size + c
			var reg := regions[idx]
			for nr in _adjacent_other_regions(Vector2i(c, r), reg, size, regions):
				moves.append([idx, reg, nr])
	return moves


static func _adjacent_other_regions(cell: Vector2i, own_reg: int, size: int, regions: PackedInt32Array) -> Array[int]:
	var result: Array[int] = []
	var seen_mask := 0
	var idx := cell.y * size + cell.x
	if cell.y > 0:
		var nr := regions[idx - size]
		if nr != own_reg and (seen_mask & (1 << nr)) == 0:
			seen_mask |= (1 << nr)
			result.append(nr)
	if cell.y + 1 < size:
		var nr := regions[idx + size]
		if nr != own_reg and (seen_mask & (1 << nr)) == 0:
			seen_mask |= (1 << nr)
			result.append(nr)
	if cell.x > 0:
		var nr := regions[idx - 1]
		if nr != own_reg and (seen_mask & (1 << nr)) == 0:
			seen_mask |= (1 << nr)
			result.append(nr)
	if cell.x + 1 < size:
		var nr := regions[idx + 1]
		if nr != own_reg and (seen_mask & (1 << nr)) == 0:
			seen_mask |= (1 << nr)
			result.append(nr)
	return result


## Return true if `reg` remains non-empty and 4-connected after removing `exclude_idx`.
static func _is_region_connected_without(size: int, regions: PackedInt32Array, reg: int, exclude_idx: int) -> bool:
	var total := size * size
	var count := 0
	var start := -1
	for i in range(total):
		if i != exclude_idx and regions[i] == reg:
			count += 1
			if start < 0:
				start = i
	if count == 0:
		return false
	if count == 1:
		return true

	var visited := PackedByteArray()
	visited.resize(total)
	var queue: Array[int] = [start]
	visited[start] = 1
	var seen := 1
	var q_idx := 0
	while q_idx < queue.size():
		var idx: int = queue[q_idx]
		q_idx += 1
		var r := idx / size
		var c := idx % size
		if r > 0:
			var ni := idx - size
			if ni != exclude_idx and regions[ni] == reg and visited[ni] == 0:
				visited[ni] = 1
				seen += 1
				queue.append(ni)
		if r + 1 < size:
			var ni := idx + size
			if ni != exclude_idx and regions[ni] == reg and visited[ni] == 0:
				visited[ni] = 1
				seen += 1
				queue.append(ni)
		if c > 0:
			var ni := idx - 1
			if ni != exclude_idx and regions[ni] == reg and visited[ni] == 0:
				visited[ni] = 1
				seen += 1
				queue.append(ni)
		if c + 1 < size:
			var ni := idx + 1
			if ni != exclude_idx and regions[ni] == reg and visited[ni] == 0:
				visited[ni] = 1
				seen += 1
				queue.append(ni)
	return seen == count


## Generate a valid crown solution: one crown per row and column,
## no two crowns diagonally adjacent (|row_diff|==1 AND |col_diff|==1).
static func _gen_crown_solution(size: int, rng: RandomNumberGenerator) -> Array[int]:
	# Build a random permutation and backtrack if diagonal adjacency found
	var cols: Array[int] = []
	cols.resize(size)
	# Initialize with identity permutation
	var available: Array[int] = []
	for i in range(size):
		available.append(i)

	if _solve_crowns(size, 0, cols, available, rng):
		return cols
	return []


static func _solve_crowns(size: int, row: int, cols: Array[int], available: Array[int], rng: RandomNumberGenerator) -> bool:
	if row >= size:
		return true

	# Shuffle available columns for randomness
	var shuffled := available.duplicate()
	_shuffle_array(shuffled, rng)

	for col in shuffled:
		# Check diagonal adjacency with previous row
		if row > 0 and absi(cols[row - 1] - col) == 1:
			continue
		cols[row] = col
		var next_available := available.duplicate()
		next_available.erase(col)
		if _solve_crowns(size, row + 1, cols, next_available, rng):
			return true

	return false


## Generate N connected regions, each containing exactly one crown.
## Returns empty PackedInt32Array on failure.
static func _gen_regions(size: int, crown_cols: Array[int], rng: RandomNumberGenerator) -> PackedInt32Array:
	for _attempt in range(MAX_REGION_ATTEMPTS):
		var result := _try_gen_regions(size, crown_cols, rng)
		if not result.is_empty():
			return result
	return PackedInt32Array()


static func _try_gen_regions(size: int, crown_cols: Array[int], rng: RandomNumberGenerator) -> PackedInt32Array:
	var total := size * size
	var region_map := PackedInt32Array()
	region_map.resize(total)
	region_map.fill(-1)

	# Seed each region from its crown cell
	for r in range(size):
		var c := crown_cols[r]
		region_map[r * size + c] = r

	# BFS frontier expansion (randomised Voronoi growth)
	# Build a list of frontier cells: cells adjacent to an assigned cell
	# that are themselves unassigned.
	var frontier: Array[Vector2i] = []
	for r in range(size):
		var c := crown_cols[r]
		_add_unassigned_neighbors(Vector2i(c, r), size, region_map, frontier)

	while not frontier.is_empty():
		# Pick a random frontier cell
		var idx := rng.randi_range(0, frontier.size() - 1)
		var cell: Vector2i = frontier[idx]
		frontier.remove_at(idx)

		# Skip if already assigned (could have been reached by multiple paths)
		if region_map[cell.y * size + cell.x] >= 0:
			continue

		# Find which regions are adjacent to this cell
		var neighbor_regions: Array[int] = _adjacent_regions(cell, size, region_map)
		if neighbor_regions.is_empty():
			continue

		# Assign to a random adjacent region
		var chosen_reg: int = neighbor_regions[rng.randi_range(0, neighbor_regions.size() - 1)]
		region_map[cell.y * size + cell.x] = chosen_reg

		# Add new unassigned neighbors to frontier
		_add_unassigned_neighbors(cell, size, region_map, frontier)

	# Verify all cells assigned and all regions connected
	for i in range(total):
		if region_map[i] < 0:
			return PackedInt32Array()

	if not _verify_connectivity(size, region_map):
		return PackedInt32Array()

	return region_map


static func _add_unassigned_neighbors(cell: Vector2i, size: int, region_map: PackedInt32Array, frontier: Array[Vector2i]) -> void:
	for delta in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var n: Vector2i = cell + delta
		if n.x >= 0 and n.x < size and n.y >= 0 and n.y < size:
			if region_map[n.y * size + n.x] < 0:
				frontier.append(n)


static func _adjacent_regions(cell: Vector2i, size: int, region_map: PackedInt32Array) -> Array[int]:
	var seen: Dictionary = {}
	for delta in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var n: Vector2i = cell + delta
		if n.x >= 0 and n.x < size and n.y >= 0 and n.y < size:
			var reg: int = region_map[n.y * size + n.x]
			if reg >= 0:
				seen[reg] = true
	var result: Array[int] = []
	for reg in seen:
		result.append(reg)
	return result


static func _verify_connectivity(size: int, region_map: PackedInt32Array) -> bool:
	# For each region, BFS from its crown cell and check all cells of that region are reachable
	for reg in range(size):
		var cells_in_reg: Array[Vector2i] = []
		for r in range(size):
			for c in range(size):
				if region_map[r * size + c] == reg:
					cells_in_reg.append(Vector2i(c, r))
		if cells_in_reg.is_empty():
			return false
		# BFS from first cell
		var visited: Dictionary = {}
		var queue: Array[Vector2i] = [cells_in_reg[0]]
		visited[cells_in_reg[0]] = true
		while not queue.is_empty():
			var cur: Vector2i = queue.pop_front()
			for delta in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
				var n: Vector2i = cur + delta
				if n.x >= 0 and n.x < size and n.y >= 0 and n.y < size:
					if region_map[n.y * size + n.x] == reg and not visited.has(n):
						visited[n] = true
						queue.append(n)
		if visited.size() != cells_in_reg.size():
			return false
	return true


static func _shuffle_array(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
