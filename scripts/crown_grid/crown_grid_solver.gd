class_name CrownGridSolver
extends RefCounted

## Human-style solver for Crown Grid puzzles.
##
## Cell states:
##   EMPTY    = 0
##   EXCLUDED = 1
##   CROWN    = 2
##
## Reasoning ranks:
##   1 - single row/column/region/adjacency constraint determines a cell
##   2 - combining two constraint types
##   3 - locked candidate set or region-line interaction
##   4 - non-branching chain of 3+ dependent eliminations

const CELL_EMPTY := 0
const CELL_EXCLUDED := 1
const CELL_CROWN := 2

const RANK_NONE := 0
const RANK_SINGLE := 1
const RANK_COMBINED := 2
const RANK_LOCKED := 3
const RANK_CHAIN := 4


## A single human-logic deduction step.
class SolveStep:
	var reason: String = ""
	var affected_cells: Array[Vector2i] = []
	var result: int = CELL_EXCLUDED  # CELL_CROWN or CELL_EXCLUDED
	var rank: int = RANK_NONE

	func _init(r: String = "", cells: Array[Vector2i] = [], res: int = CELL_EXCLUDED, rk: int = RANK_NONE) -> void:
		reason = r
		affected_cells = cells
		result = res
		rank = rk


## Validate that the given crown positions are a complete, correct solution.
## size: board dimension
## regions: PackedInt32Array of length size*size, regions[r*size+c] = region_id
## crown_cols: one or two columns per row, in row-major order.
static func validate_solution(size: int, regions: PackedInt32Array, crown_cols: Array, quota := 1) -> bool:
	if crown_cols.size() != size * quota or regions.size() != size * size:
		return false
	var col_used := PackedByteArray()
	var region_used := PackedByteArray()
	col_used.resize(size)
	region_used.resize(size)
	for i in crown_cols.size():
		var r := i / quota
		var c := int(crown_cols[i])
		if c < 0 or c >= size:
			return false
		col_used[c] += 1
		if col_used[c] > quota:
			return false
		var reg: int = regions[r * size + c]
		if reg < 0 or reg >= size:
			return false
		region_used[reg] += 1
		if region_used[reg] > quota:
			return false
		for j in range(maxi(0, (r - 1) * quota), i):
			if absi(c - int(crown_cols[j])) <= 1:
				return false
	return true


## Counts are indexed by row, then column, then region.
static func group_counts(size: int, regions: PackedInt32Array, cells: PackedByteArray) -> PackedInt32Array:
	var counts := PackedInt32Array()
	counts.resize(3 * size)
	for i in cells.size():
		if cells[i] == CELL_CROWN:
			counts[i / size] += 1
			counts[size + i % size] += 1
			counts[2 * size + regions[i]] += 1
	return counts


## A blocked empty cell is an automatic X. A blocked crown is a conflict:
## discount the crown itself when checking whether its groups are already full.
static func blocked_cells(size: int, regions: PackedInt32Array, cells: PackedByteArray,
		counts: PackedInt32Array, quota: int) -> PackedByteArray:
	var blocked := PackedByteArray()
	blocked.resize(cells.size())
	for i in cells.size():
		var row := i / size
		var col := i % size
		var crown := cells[i] == CELL_CROWN
		var limit := quota + int(crown)
		if counts[row] >= limit or counts[size + col] >= limit or counts[2 * size + regions[i]] >= limit:
			blocked[i] = 1
		if crown:
			for y in range(maxi(0, row - 1), mini(size, row + 2)):
				for x in range(maxi(0, col - 1), mini(size, col + 2)):
					if y != row or x != col:
						blocked[y * size + x] = 1
	return blocked


## Count solutions using backtracking. Returns 0, 1, or 2 (stops at 2 for speed).
## regions: PackedInt32Array of length size*size
## fixed_crowns: Dictionary[int -> int] row->col for pre-placed crowns (optional)
## cancel_check: Callable() -> bool, return true to abort (returns -1 on cancel)
static func count_solutions(size: int, regions: PackedInt32Array, fixed_crowns: Dictionary = {}, cancel_check: Callable = Callable()) -> int:
	if cancel_check.is_valid() and cancel_check.call():
		return -1
	if size <= 0 or regions.size() != size * size:
		return 0
	if size > 30:
		# Fallback for oversized boards beyond bitmask width
		var candidates := _build_candidates(size, regions, fixed_crowns)
		var count_state := [0]
		_count_backtrack(size, regions, candidates, 0, count_state, fixed_crowns, cancel_check)
		if cancel_check.is_valid() and cancel_check.call():
			return -1
		return count_state[0]

	var reg_row_mask := PackedInt32Array()
	reg_row_mask.resize(size * size)
	reg_row_mask.fill(0)

	var all_bits := (1 << size) - 1
	var mask_stack := PackedInt32Array()
	mask_stack.resize((size + 1) * size)
	for r in range(size):
		mask_stack[r] = all_bits

	for r in range(size):
		var base := r * size
		for c in range(size):
			var reg := regions[base + c]
			if reg < 0 or reg >= size:
				mask_stack[r] &= ~(1 << c)
			else:
				reg_row_mask[reg * size + r] |= (1 << c)

	var used_rows := 0
	var used_cols := 0
	var used_regs := 0
	var placed := 0

	for row_k in fixed_crowns:
		var r := int(row_k)
		var c := int(fixed_crowns[row_k])
		if r < 0 or r >= size or c < 0 or c >= size:
			return 0
		var r_bit := 1 << r
		var c_bit := 1 << c
		if (used_rows & r_bit) != 0 or (used_cols & c_bit) != 0:
			return 0
		if (mask_stack[r] & c_bit) == 0:
			return 0
		var reg := regions[r * size + c]
		if reg < 0 or reg >= size:
			return 0
		var reg_bit := 1 << reg
		if (used_regs & reg_bit) != 0:
			return 0
		used_rows |= r_bit
		used_cols |= c_bit
		used_regs |= reg_bit
		placed += 1

		var rbase := reg * size
		var diag_bits := 0
		if c > 0:
			diag_bits |= (1 << (c - 1))
		if c + 1 < size:
			diag_bits |= (1 << (c + 1))
		for rr in range(size):
			if (used_rows & (1 << rr)) != 0:
				continue
			var nm := mask_stack[rr] & ~c_bit & ~reg_row_mask[rbase + rr]
			if rr == r - 1 or rr == r + 1:
				nm &= ~diag_bits
			mask_stack[rr] = nm

	if placed == size:
		return 1

	for rr in range(size):
		if (used_rows & (1 << rr)) == 0 and mask_stack[rr] == 0:
			return 0

	# Copy initial masks to slot `placed * size` if placed > 0
	if placed > 0:
		var off := placed * size
		for rr in range(size):
			mask_stack[off + rr] = mask_stack[rr]

	var state := [0, 0, 0]  # [count, nodes_visited, cancelled]
	_count_bt_mrv(size, regions, reg_row_mask, placed, used_rows, used_regs, mask_stack, state, cancel_check)
	if int(state[2]) != 0 or (cancel_check.is_valid() and cancel_check.call()):
		return -1
	return state[0]


## Find one valid solution that differs from `planted_sol`, or [] if `planted_sol`
## is the unique solution (or on cancellation).
static func find_alternate_solution(
		size: int,
		regions: PackedInt32Array,
		planted_sol: Array[int],
		cancel_check: Callable = Callable()) -> Array[int]:

	if cancel_check.is_valid() and cancel_check.call():
		return []
	if size <= 0 or size > 30 or regions.size() != size * size or planted_sol.size() != size:
		return []

	var reg_row_mask := PackedInt32Array()
	reg_row_mask.resize(size * size)
	reg_row_mask.fill(0)

	var all_bits := (1 << size) - 1
	var mask_stack := PackedInt32Array()
	mask_stack.resize((size + 1) * size)
	for r in range(size):
		mask_stack[r] = all_bits

	for r in range(size):
		var base := r * size
		for c in range(size):
			var reg := regions[base + c]
			if reg < 0 or reg >= size:
				mask_stack[r] &= ~(1 << c)
			else:
				reg_row_mask[reg * size + r] |= (1 << c)

	var cur := PackedInt32Array()
	cur.resize(size)
	cur.fill(-1)
	var found: Array[int] = []
	var nodes := [0]
	_find_alt_bt_mrv(size, regions, reg_row_mask, planted_sol, 0, 0, 0, mask_stack, cur, found, nodes, cancel_check)
	if cancel_check.is_valid() and cancel_check.call():
		return []
	return found


## Find the next human-logic deduction step given current board state.
## Returns null if no logical step found (puzzle requires guessing or is solved).
## crowns_by_row: Array[int] length size, -1 = no crown in that row
## excluded: Dictionary[Vector2i -> bool] of excluded cells
## cancel_check: Callable() -> bool, return true to abort (returns null on cancel)
static func find_next_step(
		size: int,
		regions: PackedInt32Array,
		crowns_by_row: Array,
		excluded: Dictionary,
		cancel_check: Callable = Callable()) -> SolveStep:

	# Honour cancellation before doing any work.
	if cancel_check.is_valid() and cancel_check.call():
		return null

	# Build candidate set: cells that could still have a crown
	var cands := _compute_candidates(size, regions, crowns_by_row, excluded)
	if cands.is_empty():
		return null

	# Try deductions in rank order, re-checking cancellation before each
	# potentially expensive rank.
	var step: SolveStep

	step = _try_rank1_singles(size, regions, cands)
	if step:
		return step

	if cancel_check.is_valid() and cancel_check.call():
		return null

	step = _try_rank2_combined(size, regions, cands)
	if step:
		return step

	if cancel_check.is_valid() and cancel_check.call():
		return null

	step = _try_rank3_locked(size, regions, cands, cancel_check)
	if step:
		return step

	step = _try_rank4_chain(size, regions, cands, crowns_by_row, excluded, cancel_check)
	if step:
		return step

	return null


## Perform a full human-style solve and return the maximum rank needed.
## Returns RANK_NONE if the puzzle cannot be solved without guessing.
## cancel_check: Callable() -> bool, return true to abort (returns RANK_NONE on cancel)
static func analyze_difficulty(size: int, regions: PackedInt32Array, cancel_check: Callable = Callable()) -> int:
	var crowns_by_row: Array = []
	crowns_by_row.resize(size)
	crowns_by_row.fill(-1)
	var excluded: Dictionary = {}
	var max_rank := RANK_NONE

	for _iter in range(size * size * 4):
		if cancel_check.is_valid() and cancel_check.call():
			return RANK_NONE
		var step := find_next_step(size, regions, crowns_by_row, excluded, cancel_check)
		if step == null:
			break
		max_rank = maxi(max_rank, step.rank)
		_apply_step(size, regions, crowns_by_row, excluded, step)
		if _is_solved(size, crowns_by_row):
			return max_rank

	if _is_solved(size, crowns_by_row):
		return max_rank
	return RANK_NONE  # Could not solve without guessing


## Detailed difficulty analysis used by CrownGridGenerator to guide boundary refinement.
## Returns:
##   rank: int (max rank needed, or RANK_NONE if stuck or cancelled)
##   chains: int (rank-4 deductions in a completed solve)
##   first_chain_at: int (crowns already placed at the first chain, or size if none)
##   phases: crown counts at which the solver needed more than a single
##   final_run: placements after the last such deduction, including the crown it unlocked
##   stuck_cands: Dictionary[Vector2i -> bool] (remaining candidates if stalled)
##   excess_cands: Dictionary[Vector2i -> bool] (candidates at first step with rank > target_max_rank)
static func analyze_difficulty_detailed(
		size: int,
		regions: PackedInt32Array,
		target_max_rank: int = RANK_CHAIN,
		cancel_check: Callable = Callable()) -> Dictionary:

	var crowns_by_row: Array = []
	crowns_by_row.resize(size)
	crowns_by_row.fill(-1)
	var excluded: Dictionary = {}
	var max_rank := RANK_NONE
	var excess_cands: Dictionary = {}
	var chains := 0
	var first_chain_at := size
	var placed := 0
	var phases := PackedInt32Array()

	for _iter in range(size * size * 4):
		if cancel_check.is_valid() and cancel_check.call():
			return {"rank": RANK_NONE, "stuck_cands": {}, "excess_cands": {}}
		var step := find_next_step(size, regions, crowns_by_row, excluded, cancel_check)
		if step == null:
			var stuck := _compute_candidates(size, regions, crowns_by_row, excluded)
			return {"rank": RANK_NONE, "stuck_cands": stuck, "excess_cands": excess_cands}
		if step.rank > target_max_rank and excess_cands.is_empty():
			excess_cands = _compute_candidates(size, regions, crowns_by_row, excluded)
		# Several eliminations that unlock the same crown are one breakthrough.
		if step.rank > RANK_SINGLE and (phases.is_empty() or phases[-1] != placed):
			phases.append(placed)
		if step.rank == RANK_CHAIN:
			if chains == 0:
				first_chain_at = placed
			chains += 1
		max_rank = maxi(max_rank, step.rank)
		_apply_step(size, regions, crowns_by_row, excluded, step)
		if step.result == CELL_CROWN:
			placed += step.affected_cells.size()
		if _is_solved(size, crowns_by_row):
			return {
				"rank": max_rank, "chains": chains, "first_chain_at": first_chain_at,
				"phases": phases, "final_run": size if phases.is_empty() else size - phases[-1],
				"stuck_cands": {}, "excess_cands": excess_cands,
			}
	return {
		"rank": RANK_NONE,
		"stuck_cands": _compute_candidates(size, regions, crowns_by_row, excluded),
		"excess_cands": excess_cands,
	}


## Apply a solve step to the mutable crown/excluded state.
static func _apply_step(
		size: int,
		regions: PackedInt32Array,
		crowns_by_row: Array,
		excluded: Dictionary,
		step: SolveStep) -> void:

	for cell in step.affected_cells:
		if step.result == CELL_CROWN:
			crowns_by_row[cell.y] = cell.x
			# Propagate crown placement: exclude row, col, region, diagonals
			_exclude_from_crown(size, regions, crowns_by_row, excluded, cell)
		else:
			excluded[cell] = true


## Check whether all rows have a crown placed.
static func _is_solved(size: int, crowns_by_row: Array) -> bool:
	for r in range(size):
		if int(crowns_by_row[r]) < 0:
			return false
	return true


# ---------------------------------------------------------------------------
# Rank 1 — Singles
# ---------------------------------------------------------------------------

static func _try_rank1_singles(size: int, regions: PackedInt32Array, cands: Dictionary) -> SolveStep:
	# Count all units in one pass, preserving row, column, then region priority.
	var counts := PackedInt32Array()
	counts.resize(3 * size)
	var last: Array[Vector2i] = []
	last.resize(3 * size)
	for cell: Vector2i in cands:
		var col := size + cell.x
		var reg := 2 * size + regions[cell.y * size + cell.x]
		counts[cell.y] += 1
		counts[col] += 1
		counts[reg] += 1
		last[cell.y] = cell
		last[col] = cell
		last[reg] = cell
	var single := counts.find(1)
	if single >= 0:
		var unit: String = ["row", "column", "region"][single / size]
		return SolveStep.new("Only one open square remains in %s %d — place a crown here." % [unit, single % size + 1],
				[last[single]], CELL_CROWN, RANK_SINGLE)
	return null


# ---------------------------------------------------------------------------
# Rank 2 — Two constraint types combined
# ---------------------------------------------------------------------------

static func _try_rank2_combined(size: int, regions: PackedInt32Array, cands: Dictionary) -> SolveStep:
	# Region-line lock: all candidates in a region are in the same row →
	#   that row's crown is in this region → exclude other regions' cells in that row
	for reg in range(size):
		var reg_cands := _cands_in_region(cands, reg, size, regions)
		if reg_cands.is_empty():
			continue
		var rows := _unique_rows(reg_cands)
		if rows.size() == 1:
			var locked_row: int = rows[0]
			var to_exclude: Array[Vector2i] = []
			for cell in _cands_in_row(cands, locked_row):
				if regions[cell.y * size + cell.x] != reg:
					to_exclude.append(cell)
			if not to_exclude.is_empty():
				return SolveStep.new(
					"Region %d's crown must be in row %d — marked the other squares in row %d." % [
						reg + 1, locked_row + 1, locked_row + 1,
					],
					to_exclude, CELL_EXCLUDED, RANK_COMBINED)

	# Region-column lock: all candidates in a region are in the same col
	for reg in range(size):
		var reg_cands := _cands_in_region(cands, reg, size, regions)
		if reg_cands.is_empty():
			continue
		var cols := _unique_cols(reg_cands)
		if cols.size() == 1:
			var locked_col: int = cols[0]
			var to_exclude: Array[Vector2i] = []
			for cell in _cands_in_col(cands, locked_col, size):
				if regions[cell.y * size + cell.x] != reg:
					to_exclude.append(cell)
			if not to_exclude.is_empty():
				return SolveStep.new(
					"Region %d's crown must be in column %d — marked the other squares in column %d." % [
						reg + 1, locked_col + 1, locked_col + 1,
					],
					to_exclude, CELL_EXCLUDED, RANK_COMBINED)

	# Row-region lock: all candidates in a row are in the same region →
	#   that region's crown is in this row → exclude other rows in that region
	for r in range(size):
		var row_cands := _cands_in_row(cands, r)
		if row_cands.is_empty():
			continue
		var regs := _unique_regions(row_cands, size, regions)
		if regs.size() == 1:
			var locked_reg: int = regs[0]
			var to_exclude: Array[Vector2i] = []
			for cell in _cands_in_region(cands, locked_reg, size, regions):
				if cell.y != r:
					to_exclude.append(cell)
			if not to_exclude.is_empty():
				return SolveStep.new(
					"Row %d's crown must be in region %d — marked the other squares in region %d." % [
						r + 1, locked_reg + 1, locked_reg + 1,
					],
					to_exclude, CELL_EXCLUDED, RANK_COMBINED)

	# Col-region lock
	for c in range(size):
		var col_cands := _cands_in_col(cands, c, size)
		if col_cands.is_empty():
			continue
		var regs := _unique_regions(col_cands, size, regions)
		if regs.size() == 1:
			var locked_reg: int = regs[0]
			var to_exclude: Array[Vector2i] = []
			for cell in _cands_in_region(cands, locked_reg, size, regions):
				if cell.x != c:
					to_exclude.append(cell)
			if not to_exclude.is_empty():
				return SolveStep.new(
					"Column %d's crown must be in region %d — marked the other squares in region %d." % [
						c + 1, locked_reg + 1, locked_reg + 1,
					],
					to_exclude, CELL_EXCLUDED, RANK_COMBINED)

	return null


# ---------------------------------------------------------------------------
# Rank 3 — Locked candidate sets / region-line & line-line interactions
# ---------------------------------------------------------------------------

static func _try_rank3_locked(size: int, regions: PackedInt32Array, cands: Dictionary, cancel_check: Callable = Callable()) -> SolveStep:
	if size <= 0 or size > 30:
		return null

	var reg_row_m: Array[int] = []
	var reg_col_m: Array[int] = []
	var row_reg_m: Array[int] = []
	var row_col_m: Array[int] = []
	var col_reg_m: Array[int] = []
	var col_row_m: Array[int] = []
	reg_row_m.resize(size); reg_col_m.resize(size)
	row_reg_m.resize(size); row_col_m.resize(size)
	col_reg_m.resize(size); col_row_m.resize(size)

	for cell in cands.keys():
		var v := cell as Vector2i
		var reg := regions[v.y * size + v.x]
		reg_row_m[reg] |= (1 << v.y)
		reg_col_m[reg] |= (1 << v.x)
		row_reg_m[v.y] |= (1 << reg)
		row_col_m[v.y] |= (1 << v.x)
		col_reg_m[v.x] |= (1 << reg)
		col_row_m[v.x] |= (1 << v.y)

	var active_regs: Array[int] = []
	var active_rows: Array[int] = []
	var active_cols: Array[int] = []
	for i in range(size):
		if reg_row_m[i] != 0:
			active_regs.append(i)
		if row_col_m[i] != 0:
			active_rows.append(i)
		if col_row_m[i] != 0:
			active_cols.append(i)

	# 0: k regions → k rows, 1: k regions → k cols,
	# 2: k rows → k regions, 3: k cols → k regions,
	# 4: k rows → k cols (X-Wing/Swordfish), 5: k cols → k rows.
	var step := _find_locked_bitmask(size, regions, cands, active_regs, reg_row_m, 0, cancel_check)
	if step:
		return step
	step = _find_locked_bitmask(size, regions, cands, active_regs, reg_col_m, 1, cancel_check)
	if step:
		return step
	step = _find_locked_bitmask(size, regions, cands, active_rows, row_reg_m, 2, cancel_check)
	if step:
		return step
	step = _find_locked_bitmask(size, regions, cands, active_cols, col_reg_m, 3, cancel_check)
	if step:
		return step
	step = _find_locked_bitmask(size, regions, cands, active_rows, row_col_m, 4, cancel_check)
	if step:
		return step
	step = _find_locked_bitmask(size, regions, cands, active_cols, col_row_m, 5, cancel_check)
	if step:
		return step

	return null


static func _find_locked_bitmask(
		size: int,
		regions: PackedInt32Array,
		cands: Dictionary,
		units: Array[int],
		masks: Array[int],
		mode: int,
		cancel_check: Callable = Callable()) -> SolveStep:

	var n := units.size()
	if n < 3:
		return null

	var eligible: Array[int] = []
	for k in range(2, n):
		if cancel_check.is_valid() and cancel_check.call():
			return null
		# A unit spanning more than k targets can't be in a k-lock. Keep the
		# original order so the first deduction (and seeded generation) is stable.
		eligible.clear()
		for unit in units:
			if _popcount(masks[unit]) <= k:
				eligible.append(unit)
		var max_mask := (1 << eligible.size()) - 1
		var sub := (1 << k) - 1
		while sub <= max_mask:
			var union_m := 0
			var src_bits := 0
			var tmp := sub
			while tmp != 0:
				var lsb := tmp & -tmp
				tmp ^= lsb
				var u := eligible[_bit_index(lsb)]
				union_m |= masks[u]
				src_bits |= (1 << u)
			if _popcount(union_m) == k:
				var to_exclude: Array[Vector2i] = []
				for cell in cands.keys():
					var v := cell as Vector2i
					var reg := regions[v.y * size + v.x]
					var in_target := false
					var in_source := false
					match mode:
						0:
							in_target = (union_m & (1 << v.y)) != 0
							in_source = (src_bits & (1 << reg)) != 0
						1:
							in_target = (union_m & (1 << v.x)) != 0
							in_source = (src_bits & (1 << reg)) != 0
						2:
							in_target = (union_m & (1 << reg)) != 0
							in_source = (src_bits & (1 << v.y)) != 0
						3:
							in_target = (union_m & (1 << reg)) != 0
							in_source = (src_bits & (1 << v.x)) != 0
						4:
							in_target = (union_m & (1 << v.x)) != 0
							in_source = (src_bits & (1 << v.y)) != 0
						5:
							in_target = (union_m & (1 << v.y)) != 0
							in_source = (src_bits & (1 << v.x)) != 0
					if in_target and not in_source:
						to_exclude.append(v)
				if not to_exclude.is_empty():
					var reason: String
					match mode:
						0: reason = "%d regions share only %d rows — marked the other squares in those rows." % [k, k]
						1: reason = "%d regions share only %d columns — marked the other squares in those columns." % [k, k]
						2: reason = "%d rows fit inside %d regions — marked the other squares in those regions." % [k, k]
						3: reason = "%d columns fit inside %d regions — marked the other squares in those regions." % [k, k]
						4: reason = "%d rows share only %d columns — marked the other squares in those columns." % [k, k]
						_: reason = "%d columns share only %d rows — marked the other squares in those rows." % [k, k]
					return SolveStep.new(reason, to_exclude, CELL_EXCLUDED, RANK_LOCKED)
			var c := sub & -sub
			var r := sub + c
			sub = (((r ^ sub) >> 2) / c) | r
	return null


# ---------------------------------------------------------------------------
# Rank 4 — Alternating Inference Chain / X-chain (non-speculative, 3+ links)
# ---------------------------------------------------------------------------

## An Alternating Inference Chain (AIC) of odd length L ≥ 3 alternates strong
## and weak links:
##   C0 NOT crown  ⟹  C1 IS  crown  (link 1, strong: only 2 cands in a unit)
##                 ⟹  C2 NOT crown  (link 2, weak:   C1 sees C2)
##                 ⟹  …
##                 ⟹  Cn IS  crown  (link L, strong)
##   ∴ "C0 IS crown  OR  Cn IS crown"
##
## If Cn == C0, then "C0 NOT crown ⟹ C0 IS crown", so C0 MUST hold a Crown and
## every candidate seeing C0 is excluded.  Otherwise, any candidate Z seeing
## both C0 and Cn is excluded.
##
## Pass 1 searches pure strong-link X-chains first (simplest bilocal chains).
## Pass 2 searches full alternating strong–weak–strong AICs.
static func _try_rank4_chain(
		size: int,
		regions: PackedInt32Array,
		cands: Dictionary,
		_crowns_by_row: Array,
		_excluded: Dictionary,
		cancel_check: Callable = Callable()) -> SolveStep:

	var cand_list: Array[Vector2i] = []
	for k in cands.keys():
		cand_list.append(k as Vector2i)
	var m := cand_list.size()
	if m < 4:
		return null

	var idx_of: Dictionary = {}
	for i in range(m):
		idx_of[cand_list[i]] = i

	# Build strong-link adjacency (bilocal pairs in a row, column, or region)
	var strong_adj: Array = []
	var weak_adj: Array = []
	for _i in range(m):
		strong_adj.append([])
		weak_adj.append([])

	var strong_pairs: Dictionary = {}
	var has_strong := false
	for r in range(size):
		var rc := _cands_in_row(cands, r)
		if rc.size() == 2:
			_add_strong_edge(idx_of[rc[0]], idx_of[rc[1]], strong_adj, strong_pairs)
			has_strong = true
	for c in range(size):
		var cc := _cands_in_col(cands, c, size)
		if cc.size() == 2:
			_add_strong_edge(idx_of[cc[0]], idx_of[cc[1]], strong_adj, strong_pairs)
			has_strong = true
	for reg in range(size):
		var rc := _cands_in_region(cands, reg, size, regions)
		if rc.size() == 2:
			_add_strong_edge(idx_of[rc[0]], idx_of[rc[1]], strong_adj, strong_pairs)
			has_strong = true

	if not has_strong:
		return null

	# Build weak-link adjacency (all pairs of candidates that see each other)
	for i in range(m):
		for j in range(i + 1, m):
			if _cell_sees(cand_list[i], cand_list[j], size, regions):
				weak_adj[i].append(j)
				weak_adj[j].append(i)

	# Pass 1: pure strong-link X-chains (odd depth 3..7)
	var step := _search_aic_bfs(size, regions, cand_list, strong_adj, strong_adj, weak_adj, cancel_check)
	if step:
		return step

	if cancel_check.is_valid() and cancel_check.call():
		return null

	# Pass 2: full alternating strong–weak–strong AICs (odd depth 3..7)
	return _search_aic_bfs(size, regions, cand_list, strong_adj, weak_adj, weak_adj, cancel_check)


static func _add_strong_edge(a: int, b: int, strong_adj: Array, strong_pairs: Dictionary) -> void:
	var key := mini(a, b) * 1000 + maxi(a, b)
	if strong_pairs.has(key):
		return
	strong_pairs[key] = true
	strong_adj[a].append(b)
	strong_adj[b].append(a)


## BFS over literal states (node, parity) where:
##   parity 0 = node is NOT a crown (reached after even links)
##   parity 1 = node IS a crown     (reached after odd links)
## Odd links follow `strong_adj`; even links follow `even_adj` (`strong_adj` in
## Pass 1, `weak_adj` in Pass 2).  `see_adj` (`weak_adj`) is used to find common
## peers of endpoints.
static func _search_aic_bfs(
		size: int,
		regions: PackedInt32Array,
		cand_list: Array[Vector2i],
		strong_adj: Array,
		even_adj: Array,
		see_adj: Array,
		cancel_check: Callable) -> SolveStep:

	const MAX_CHAIN_LINKS := 7
	var m := cand_list.size()

	for s in range(m):
		if cancel_check.is_valid() and cancel_check.call():
			return null
		if (strong_adj[s] as Array).is_empty():
			continue

		var visited := PackedByteArray()
		visited.resize(m * 2)
		visited[s * 2 + 0] = 1
		var q_node: Array[int] = [s]
		var q_par: Array[int] = [0]
		var q_dep: Array[int] = [0]
		var qh := 0

		while qh < q_node.size():
			var u: int = q_node[qh]
			var p: int = q_par[qh]
			var d: int = q_dep[qh]
			qh += 1

			if p == 1 and d >= 3:
				if u == s:
					# ¬s ⟹ s  ∴  s MUST be a crown → exclude every candidate seeing s.
					var to_exclude: Array[Vector2i] = []
					for z_v in see_adj[s]:
						to_exclude.append(cand_list[int(z_v)])
					if not to_exclude.is_empty():
						var start_cell := cand_list[s]
						return SolveStep.new(
							"A forced chain requires a crown at Row %d, Col %d — marked its conflicting squares." % [
								start_cell.y + 1, start_cell.x + 1,
							],
							to_exclude, CELL_EXCLUDED, RANK_CHAIN)
				else:
					var to_exclude: Array[Vector2i] = []
					var u_cell := cand_list[u]
					for z_v in see_adj[s]:
						var zi: int = int(z_v)
						if zi == u:
							continue
						if _cell_sees(cand_list[zi], u_cell, size, regions):
							to_exclude.append(cand_list[zi])
					if not to_exclude.is_empty():
						var start_cell := cand_list[s]
						return SolveStep.new(
							"A forced chain places a crown at Row %d, Col %d or Row %d, Col %d — marked squares seen by both." % [
								start_cell.y + 1, start_cell.x + 1, u_cell.y + 1, u_cell.x + 1,
							],
							to_exclude, CELL_EXCLUDED, RANK_CHAIN)

			if d >= MAX_CHAIN_LINKS:
				continue

			if p == 0:
				for nxt_v in strong_adj[u]:
					var nxt: int = int(nxt_v)
					var key: int = nxt * 2 + 1
					if visited[key] == 0:
						visited[key] = 1
						q_node.append(nxt)
						q_par.append(1)
						q_dep.append(d + 1)
			else:
				for nxt_v in even_adj[u]:
					var nxt: int = int(nxt_v)
					var key: int = nxt * 2 + 0
					if visited[key] == 0:
						visited[key] = 1
						q_node.append(nxt)
						q_par.append(0)
						q_dep.append(d + 1)

	return null


## Return true if cell `a` "sees" cell `b`: they share a row, column, region,
## or are diagonally adjacent (|Δrow| = |Δcol| = 1).  A cell does not see itself.
static func _cell_sees(a: Vector2i, b: Vector2i, size: int, regions: PackedInt32Array) -> bool:
	if a == b:
		return false
	if a.y == b.y or a.x == b.x:
		return true
	if regions[a.y * size + a.x] == regions[b.y * size + b.x]:
		return true
	return absi(a.y - b.y) == 1 and absi(a.x - b.x) == 1


# ---------------------------------------------------------------------------
# Candidate helpers
# ---------------------------------------------------------------------------

## Build initial candidates from fixed crowns (used for count_solutions).
static func _build_candidates(size: int, regions: PackedInt32Array, fixed_crowns: Dictionary) -> Dictionary:
	var cands: Dictionary = {}
	for r in range(size):
		for c in range(size):
			cands[Vector2i(c, r)] = true
	for row in fixed_crowns:
		var col: int = int(fixed_crowns[row])
		var crown_cell := Vector2i(col, int(row))
		var dummy_excluded: Dictionary = {}
		var dummy_crowns: Array = []
		dummy_crowns.resize(size)
		dummy_crowns.fill(-1)
		dummy_crowns[int(row)] = col
		_exclude_from_crown(size, regions, dummy_crowns, dummy_excluded, crown_cell)
		cands.erase(crown_cell)
		for cell in dummy_excluded:
			cands.erase(cell)
	return cands


## Compute candidate cells given current board state.
## Filters out cells in used rows/cols/regions, explicitly excluded cells,
## and cells diagonally adjacent to already-placed crowns.
static func _compute_candidates(
		size: int,
		regions: PackedInt32Array,
		crowns_by_row: Array,
		excluded: Dictionary) -> Dictionary:

	# Build sets of used rows, cols, regions, and diagonal-adjacent cells
	var used_rows: Dictionary = {}
	var used_cols: Dictionary = {}
	var used_regions: Dictionary = {}
	var diag_adjacent: Dictionary = {}
	for r in range(size):
		var c: int = int(crowns_by_row[r])
		if c >= 0:
			used_rows[r] = true
			used_cols[c] = true
			used_regions[regions[r * size + c]] = true
			for dr in [-1, 1]:
				for dc in [-1, 1]:
					var nr: int = r + dr
					var nc: int = c + dc
					if nr >= 0 and nr < size and nc >= 0 and nc < size:
						diag_adjacent[Vector2i(nc, nr)] = true

	var cands: Dictionary = {}
	for r in range(size):
		if used_rows.has(r):
			continue
		for c in range(size):
			if used_cols.has(c):
				continue
			var reg: int = regions[r * size + c]
			if used_regions.has(reg):
				continue
			var cell := Vector2i(c, r)
			if excluded.has(cell):
				continue
			if diag_adjacent.has(cell):
				continue
			cands[cell] = true
	return cands


## When a crown is placed at (cc, rc), exclude all conflicting cells.
static func _exclude_from_crown(
		size: int,
		regions: PackedInt32Array,
		crowns_by_row: Array,
		excluded: Dictionary,
		crown_cell: Vector2i) -> void:

	var cc: int = crown_cell.x
	var rc: int = crown_cell.y
	var reg: int = regions[rc * size + cc]

	# Exclude rest of row
	for c in range(size):
		if c != cc:
			excluded[Vector2i(c, rc)] = true

	# Exclude rest of col
	for r in range(size):
		if r != rc:
			excluded[Vector2i(cc, r)] = true

	# Exclude rest of region
	for r in range(size):
		for c in range(size):
			if regions[r * size + c] == reg and not (r == rc and c == cc):
				excluded[Vector2i(c, r)] = true

	# Exclude diagonal neighbors
	for dr in [-1, 1]:
		for dc in [-1, 1]:
			var nr: int = rc + dr
			var nc: int = cc + dc
			if nr >= 0 and nr < size and nc >= 0 and nc < size:
				excluded[Vector2i(nc, nr)] = true


static func _cands_in_row(cands: Dictionary, r: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell in cands:
		if (cell as Vector2i).y == r:
			result.append(cell)
	return result


static func _cands_in_col(cands: Dictionary, c: int, _size: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell in cands:
		if (cell as Vector2i).x == c:
			result.append(cell)
	return result


static func _cands_in_region(cands: Dictionary, reg: int, size: int, regions: PackedInt32Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell in cands:
		var v := cell as Vector2i
		if regions[v.y * size + v.x] == reg:
			result.append(v)
	return result


static func _unique_rows(cells: Array[Vector2i]) -> Array[int]:
	var seen: Dictionary = {}
	for cell in cells:
		seen[cell.y] = true
	var result: Array[int] = []
	for r in seen:
		result.append(r)
	return result


static func _unique_cols(cells: Array[Vector2i]) -> Array[int]:
	var seen: Dictionary = {}
	for cell in cells:
		seen[cell.x] = true
	var result: Array[int] = []
	for c in seen:
		result.append(c)
	return result


static func _unique_regions(cells: Array[Vector2i], size: int, regions: PackedInt32Array) -> Array[int]:
	var seen: Dictionary = {}
	for cell in cells:
		seen[regions[cell.y * size + cell.x]] = true
	var result: Array[int] = []
	for reg in seen:
		result.append(reg)
	return result


static func _clone_cands(cands: Dictionary) -> Dictionary:
	return cands.duplicate()


# ---------------------------------------------------------------------------
# Bitmask helpers & MRV backtracking (uniqueness / alternate solution)
# ---------------------------------------------------------------------------

static var _bit_counts := _build_bit_counts()


static func _build_bit_counts() -> PackedByteArray:
	# All ten columns fit in the lookup, including Master. Build once before
	# menu workers or hints can observe a partially initialized table.
	var counts := PackedByteArray([0])
	for i in range(1, 1 << 10):
		counts.append(counts[i >> 1] + (i & 1))
	return counts


static func _popcount(x: int) -> int:
	if x >= 0 and x < _bit_counts.size():
		return _bit_counts[x]
	var c := 0
	var v := x
	while v != 0:
		v &= (v - 1)
		c += 1
	return c


static func _bit_index(lsb: int) -> int:
	match lsb:
		1: return 0
		2: return 1
		4: return 2
		8: return 3
		16: return 4
		32: return 5
		64: return 6
		128: return 7
		256: return 8
		512: return 9
		_:
			var i := 0
			var x := lsb
			while x > 1:
				x >>= 1
				i += 1
			return i


static func _count_bt_mrv(
		size: int,
		regions: PackedInt32Array,
		reg_row_mask: PackedInt32Array,
		depth: int,
		used_rows: int,
		used_regs: int,
		mask_stack: PackedInt32Array,
		state: Array,
		cancel_check: Callable) -> void:

	if state[0] >= 2 or int(state[2]) != 0:
		return
	state[1] = int(state[1]) + 1
	if (int(state[1]) & 63) == 0 and cancel_check.is_valid() and cancel_check.call():
		state[2] = 1
		return

	if depth == size:
		state[0] = int(state[0]) + 1
		return

	var off := depth * size
	var best_is_row := true
	var best_id := -1
	var best_cnt := 999

	for r in range(size):
		if (used_rows & (1 << r)) != 0:
			continue
		var m := mask_stack[off + r]
		if m == 0:
			return
		var cnt := _popcount(m)
		if cnt < best_cnt:
			best_cnt = cnt
			best_is_row = true
			best_id = r
			if cnt == 1:
				break

	if best_cnt > 1:
		for reg in range(size):
			if (used_regs & (1 << reg)) != 0:
				continue
			var cnt := 0
			var rbase := reg * size
			for r in range(size):
				if (used_rows & (1 << r)) == 0:
					var available := mask_stack[off + r] & reg_row_mask[rbase + r]
					if available:
						cnt += _popcount(available)
						if cnt >= best_cnt:
							break
			if cnt == 0:
				return
			if cnt < best_cnt:
				best_cnt = cnt
				best_is_row = false
				best_id = reg
				if cnt == 1:
					break

	var next_off := (depth + 1) * size

	if best_is_row:
		var r := best_id
		var m := mask_stack[off + r]
		var new_used_rows := used_rows | (1 << r)
		while m != 0:
			if state[0] >= 2:
				return
			var lsb := m & -m
			m ^= lsb
			var c := _bit_index(lsb)
			var reg := regions[r * size + c]
			var rbase := reg * size
			var diag_bits := 0
			if c > 0:
				diag_bits |= (1 << (c - 1))
			if c + 1 < size:
				diag_bits |= (1 << (c + 1))
			var dead := false
			for rr in range(size):
				if (new_used_rows & (1 << rr)) != 0:
					continue
				var nm := mask_stack[off + rr] & ~lsb & ~reg_row_mask[rbase + rr]
				if rr == r - 1 or rr == r + 1:
					nm &= ~diag_bits
				if nm == 0:
					dead = true
					break
				mask_stack[next_off + rr] = nm
			if dead:
				continue
			_count_bt_mrv(size, regions, reg_row_mask, depth + 1, new_used_rows, used_regs | (1 << reg), mask_stack, state, cancel_check)
	else:
		var reg := best_id
		var rbase := reg * size
		var new_used_regs := used_regs | (1 << reg)
		for r in range(size):
			if state[0] >= 2:
				return
			if (used_rows & (1 << r)) != 0:
				continue
			var m := mask_stack[off + r] & reg_row_mask[rbase + r]
			if m == 0:
				continue
			var new_used_rows := used_rows | (1 << r)
			while m != 0:
				if state[0] >= 2:
					return
				var lsb := m & -m
				m ^= lsb
				var c := _bit_index(lsb)
				var diag_bits := 0
				if c > 0:
					diag_bits |= (1 << (c - 1))
				if c + 1 < size:
					diag_bits |= (1 << (c + 1))
				var dead := false
				for rr in range(size):
					if (new_used_rows & (1 << rr)) != 0:
						continue
					var nm := mask_stack[off + rr] & ~lsb & ~reg_row_mask[rbase + rr]
					if rr == r - 1 or rr == r + 1:
						nm &= ~diag_bits
					if nm == 0:
						dead = true
						break
					mask_stack[next_off + rr] = nm
				if dead:
					continue
				_count_bt_mrv(size, regions, reg_row_mask, depth + 1, new_used_rows, new_used_regs, mask_stack, state, cancel_check)


static func _find_alt_bt_mrv(
		size: int,
		regions: PackedInt32Array,
		reg_row_mask: PackedInt32Array,
		planted_sol: Array[int],
		depth: int,
		used_rows: int,
		used_regs: int,
		mask_stack: PackedInt32Array,
		cur: PackedInt32Array,
		found: Array[int],
		nodes: Array,
		cancel_check: Callable) -> bool:

	nodes[0] = int(nodes[0]) + 1
	if (int(nodes[0]) & 63) == 0 and cancel_check.is_valid() and cancel_check.call():
		return true

	if depth == size:
		for r in range(size):
			if cur[r] != planted_sol[r]:
				for i in range(size):
					found.append(cur[i])
				return true
		return false

	var off := depth * size
	var best_is_row := true
	var best_id := -1
	var best_cnt := 999

	for r in range(size):
		if (used_rows & (1 << r)) != 0:
			continue
		var m := mask_stack[off + r]
		if m == 0:
			return false
		var cnt := _popcount(m)
		if cnt < best_cnt:
			best_cnt = cnt
			best_is_row = true
			best_id = r
			if cnt == 1:
				break

	if best_cnt > 1:
		for reg in range(size):
			if (used_regs & (1 << reg)) != 0:
				continue
			var cnt := 0
			var rbase := reg * size
			for r in range(size):
				if (used_rows & (1 << r)) == 0:
					var available := mask_stack[off + r] & reg_row_mask[rbase + r]
					if available:
						cnt += _popcount(available)
						if cnt >= best_cnt:
							break
			if cnt == 0:
				return false
			if cnt < best_cnt:
				best_cnt = cnt
				best_is_row = false
				best_id = reg
				if cnt == 1:
					break

	var next_off := (depth + 1) * size

	if best_is_row:
		var r := best_id
		var m := mask_stack[off + r]
		var new_used_rows := used_rows | (1 << r)
		while m != 0:
			var lsb := m & -m
			m ^= lsb
			var c := _bit_index(lsb)
			var reg := regions[r * size + c]
			var rbase := reg * size
			var diag_bits := 0
			if c > 0:
				diag_bits |= (1 << (c - 1))
			if c + 1 < size:
				diag_bits |= (1 << (c + 1))
			var dead := false
			for rr in range(size):
				if (new_used_rows & (1 << rr)) != 0:
					continue
				var nm := mask_stack[off + rr] & ~lsb & ~reg_row_mask[rbase + rr]
				if rr == r - 1 or rr == r + 1:
					nm &= ~diag_bits
				if nm == 0:
					dead = true
					break
				mask_stack[next_off + rr] = nm
			if dead:
				continue
			cur[r] = c
			if _find_alt_bt_mrv(size, regions, reg_row_mask, planted_sol, depth + 1, new_used_rows, used_regs | (1 << reg), mask_stack, cur, found, nodes, cancel_check):
				return true
			cur[r] = -1
	else:
		var reg := best_id
		var rbase := reg * size
		var new_used_regs := used_regs | (1 << reg)
		for r in range(size):
			if (used_rows & (1 << r)) != 0:
				continue
			var m := mask_stack[off + r] & reg_row_mask[rbase + r]
			if m == 0:
				continue
			var new_used_rows := used_rows | (1 << r)
			while m != 0:
				var lsb := m & -m
				m ^= lsb
				var c := _bit_index(lsb)
				var diag_bits := 0
				if c > 0:
					diag_bits |= (1 << (c - 1))
				if c + 1 < size:
					diag_bits |= (1 << (c + 1))
				var dead := false
				for rr in range(size):
					if (new_used_rows & (1 << rr)) != 0:
						continue
					var nm := mask_stack[off + rr] & ~lsb & ~reg_row_mask[rbase + rr]
					if rr == r - 1 or rr == r + 1:
						nm &= ~diag_bits
					if nm == 0:
						dead = true
						break
					mask_stack[next_off + rr] = nm
				if dead:
					continue
				cur[r] = c
				if _find_alt_bt_mrv(size, regions, reg_row_mask, planted_sol, depth + 1, new_used_rows, new_used_regs, mask_stack, cur, found, nodes, cancel_check):
					return true
				cur[r] = -1

	return false


# ---------------------------------------------------------------------------
# Backtracking solver fallback (for size > 30)
# ---------------------------------------------------------------------------

static func _count_backtrack(
		size: int,
		regions: PackedInt32Array,
		cands: Dictionary,
		row: int,
		count_state: Array,
		fixed_crowns: Dictionary,
		cancel_check: Callable = Callable()) -> void:

	if count_state[0] >= 2:
		return

	if cancel_check.is_valid() and cancel_check.call():
		return

	if row >= size:
		count_state[0] += 1
		return

	# Skip row if already has a fixed crown
	if fixed_crowns.has(row):
		_count_backtrack(size, regions, cands, row + 1, count_state, fixed_crowns, cancel_check)
		return

	var row_cands: Array[Vector2i] = _cands_in_row(cands, row)
	for cell in row_cands:
		if count_state[0] >= 2:
			return
		if cancel_check.is_valid() and cancel_check.call():
			return
		# Save and apply
		var newly_removed: Array[Vector2i] = []
		for c2 in cands.keys():
			var v := c2 as Vector2i
			if v == cell:
				continue
			var same_row := v.y == cell.y
			var same_col := v.x == cell.x
			var same_reg := regions[v.y * size + v.x] == regions[cell.y * size + cell.x]
			var diag_adj := absi(v.y - cell.y) == 1 and absi(v.x - cell.x) == 1
			if same_row or same_col or same_reg or diag_adj:
				newly_removed.append(v)
		for v2 in newly_removed:
			cands.erase(v2)
		cands.erase(cell)

		_count_backtrack(size, regions, cands, row + 1, count_state, fixed_crowns, cancel_check)

		# Restore
		cands[cell] = true
		for v2 in newly_removed:
			cands[v2] = true

