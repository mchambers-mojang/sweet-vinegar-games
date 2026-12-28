class_name EclipseGridGenerator
extends RefCounted

## Generates Eclipse Grid puzzles deterministically from a size and seed.
##
## generate(size, seed, cancel_check) → Dictionary with keys:
##   size, seed, givens (Array[int]), h_relations (Dictionary), v_relations (Dictionary),
##   solution (Array[int]), analysis (EclipseGridSolver.Analysis), max_rank (int)
## Returns {} on failure or cancellation.

const EMPTY := EclipseGridSolver.EMPTY
const PLUS  := EclipseGridSolver.PLUS
const MINUS := EclipseGridSolver.MINUS
const EQ    := EclipseGridSolver.EQ
const NEQ   := EclipseGridSolver.NEQ

## Maximum attempts to find an acceptable puzzle per call.
## Expert (10×10) puzzles require Rank-4 reasoning, which occurs less
## frequently; allow more attempts so generation succeeds reliably.
const MAX_ATTEMPTS := 30
const MAX_ATTEMPTS_EXPERT := 100
const TARGET_DECISIONS := {4: 2, 6: 4, 8: 8, 10: 12}


## Minimum peak rank. Original C codes used this as an exact rank.
static func required_rank(size: int, legacy := false) -> int:
	match size:
		4:  return 1 if legacy else 2
		6:  return 2
		8:  return 3
		_:  return 4


## Generate a puzzle.
##
## [param cancel_check] callable → bool; return true to abort generation.
## Returns a non-empty Dictionary on success, or {} on failure/cancellation.
static func generate(size: int, seed: int, cancel_check: Callable = Callable(), legacy := false) -> Dictionary:
	if not TARGET_DECISIONS.has(size):
		push_error("Eclipse Grid: invalid size %d" % size)
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var minimum := required_rank(size, legacy)
	var ceiling := minimum if legacy else EclipseGridSolver.RANK_4
	var best := {}
	var pacing := SolvePacing.new(10 if size <= 6 else 4)

	# Precompute valid rows once for this size.
	var valid_rows: Array[Array] = _get_valid_rows(size)
	var valid_masks: Array[int] = EclipseGridSolver._valid_line_masks(size)

	var attempts := MAX_ATTEMPTS if legacy and size < 10 else MAX_ATTEMPTS_EXPERT
	for _attempt in attempts:
		if cancel_check.is_valid() and cancel_check.call():
			return {}

		# Step 1: Build a complete valid board row-by-row (fast).
		var solution: Array[int] = _build_complete_board(size, valid_rows, rng, cancel_check)
		if solution.is_empty():
			continue

		# Step 2: Select relation clues.
		var h_relations: Dictionary = {}
		var v_relations: Dictionary = {}
		_add_relation_clues(size, solution, h_relations, v_relations, rng, legacy)

		if cancel_check.is_valid() and cancel_check.call():
			return {}

		# Step 3: Minimize clues using human-solver as oracle (fast).
		var givens: Array[int] = _minimize_givens(
				size, solution, h_relations, v_relations, rng,
				ceiling, cancel_check, valid_masks)
		if givens.is_empty():
			continue

		if cancel_check.is_valid() and cancel_check.call():
			return {}

		# Step 3b: Minimize relation clues with the same oracle.
		_minimize_relations(
				size, givens, h_relations, v_relations, cancel_check,
				valid_masks)
		if cancel_check.is_valid() and cancel_check.call():
			return {}

		# Step 4: Analyse difficulty rank before the more expensive exhaustive
		# uniqueness proof, so rejected difficulty tiers do not pay for it.
		var analysis: EclipseGridSolver.Analysis = EclipseGridSolver.analyze(
				size, givens, h_relations, v_relations, cancel_check, valid_masks)
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		if not analysis.is_unique or analysis.max_rank < minimum or analysis.max_rank > ceiling:
			continue

		# Step 5: Prove uniqueness exhaustively after applying the already
		# established non-branching deductions.
		var unique := EclipseGridSolver.count_solutions(
				size, givens, h_relations, v_relations, 2, cancel_check,
				analysis.steps) == 1
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		if not unique:
			continue

		var result := {
			"size": size,
			"seed": seed,
			"givens": givens,
			"h_relations": h_relations,
			"v_relations": v_relations,
			"solution": solution,
			"analysis": analysis,
			"max_rank": analysis.max_rank,
		}
		if legacy:
			return result
		var decisions := SolvePacing.ranked_positions(analysis.steps, EclipseGridSolver.RANK_1)
		if decisions.size() < 2:
			continue
		var target: int = TARGET_DECISIONS[size]
		var run_limit := maxi(4, analysis.steps.size() / 4)
		if pacing.improves(SolvePacing.penalty(analysis.steps.size(), decisions, target, run_limit)):
			best = result
		if pacing.finished():
			break
	return {} if cancel_check.is_valid() and cancel_check.call() else best


# ---------------------------------------------------------------------------
# Valid row enumeration
# ---------------------------------------------------------------------------

## Enumerate all valid row patterns for a given size.
## A valid row has exactly size/2 PLUS and size/2 MINUS with no 3 consecutive.
static func _get_valid_rows(size: int) -> Array[Array]:
	var result: Array[Array] = []
	var current: Array[int] = []
	_enumerate_rows(size, current, 0, 0, result)
	return result


static func _enumerate_rows(
		size: int,
		current: Array[int],
		plus_count: int,
		minus_count: int,
		result: Array[Array]) -> void:
	if current.size() == size:
		if plus_count == size / 2 and minus_count == size / 2:
			result.append(current.duplicate())
		return
	var remaining := size - current.size()
	var half := size / 2
	for val in [PLUS, MINUS]:
		var np := plus_count + (1 if val == PLUS else 0)
		var nm := minus_count + (1 if val == MINUS else 0)
		# Prune: can't meet quota
		if np > half or nm > half:
			continue
		# Prune: remaining cells not enough for quota
		if (half - np) > (remaining - 1) or (half - nm) > (remaining - 1):
			continue
		# No-three check
		var n := current.size()
		if n >= 2 and current[n - 1] == val and current[n - 2] == val:
			continue
		current.append(val)
		_enumerate_rows(size, current, np, nm, result)
		current.pop_back()


# ---------------------------------------------------------------------------
# Board construction (row-by-row)
# ---------------------------------------------------------------------------

static func _build_complete_board(
		size: int,
		valid_rows: Array[Array],
		rng: RandomNumberGenerator,
		cancel_check: Callable = Callable()) -> Array[int]:
	var cells: Array[int] = []
	cells.resize(size * size)
	cells.fill(EMPTY)
	if _place_rows(size, cells, 0, valid_rows, rng, cancel_check):
		return cells
	return []


static func _place_rows(
		size: int,
		cells: Array[int],
		row: int,
		valid_rows: Array[Array],
		rng: RandomNumberGenerator,
		cancel_check: Callable = Callable()) -> bool:
	if cancel_check.is_valid() and cancel_check.call():
		return false
	if row == size:
		return true  # Board complete

	# Shuffle valid rows for randomness
	var shuffled: Array[Array] = valid_rows.duplicate()
	_shuffle_array(shuffled, rng)

	for row_pattern in shuffled:
		if cancel_check.is_valid() and cancel_check.call():
			return false
		# Place the row
		for c in size:
			cells[row * size + c] = row_pattern[c]
		# Check column consistency up to this row
		if _columns_consistent_through_row(size, cells, row):
			if _place_rows(size, cells, row + 1, valid_rows, rng, cancel_check):
				return true
		# Undo
		for c in size:
			cells[row * size + c] = EMPTY

	return false


## Check that all columns are locally consistent through the given row.
static func _columns_consistent_through_row(size: int, cells: Array[int], through_row: int) -> bool:
	var half := size / 2
	for c in size:
		var plus := 0
		var minus := 0
		var run := 0
		var prev := EMPTY
		for r in range(through_row + 1):
			var v: int = cells[r * size + c]
			if v == PLUS:
				plus += 1
			else:
				minus += 1
			if plus > half or minus > half:
				return false
			if v == prev:
				run += 1
			else:
				run = 1
			if run >= 3:
				return false
			prev = v
	return true


# ---------------------------------------------------------------------------
# Relation clue selection
# ---------------------------------------------------------------------------

static func _add_relation_clues(
		size: int,
		solution: Array[int],
		h_relations: Dictionary,
		v_relations: Dictionary,
		rng: RandomNumberGenerator,
		legacy := false) -> void:
	var all_h: Array[Vector2i] = []
	var all_v: Array[Vector2i] = []
	for r in size:
		for c in range(size - 1):
			all_h.append(Vector2i(c, r))
	for r in range(size - 1):
		for c in size:
			all_v.append(Vector2i(c, r))

	_shuffle_array(all_h, rng)
	_shuffle_array(all_v, rng)

	# A sparse relation set gives the minimizers a useful starting point without
	# making them repeatedly re-analyse dozens of clues that will be discarded.
	var min_density := 0.02 if size >= 10 else 0.08
	var max_density := 0.02 if size >= 10 else 0.15
	if size == 4 and not legacy:
		# Give the minimizer enough relations to retain interacting clues.
		min_density = 0.25
		max_density = 0.42
	var num_h := rng.randi_range(
			maxi(1, int(all_h.size() * min_density)),
			maxi(1, int(all_h.size() * max_density)))
	var num_v := rng.randi_range(
			maxi(1, int(all_v.size() * min_density)),
			maxi(1, int(all_v.size() * max_density)))
	num_h = mini(num_h, all_h.size())
	num_v = mini(num_v, all_v.size())

	for i in num_h:
		var pos: Vector2i = all_h[i]
		var lv: int = solution[pos.y * size + pos.x]
		var rv: int = solution[pos.y * size + (pos.x + 1)]
		h_relations[pos] = EQ if lv == rv else NEQ

	for i in num_v:
		var pos: Vector2i = all_v[i]
		var tv: int = solution[pos.y * size + pos.x]
		var bv: int = solution[(pos.y + 1) * size + pos.x]
		v_relations[pos] = EQ if tv == bv else NEQ


# ---------------------------------------------------------------------------
# Clue minimization (human-solver guided)
# ---------------------------------------------------------------------------

## Minimize given cells using the human solver as the primary oracle.
## A cell is kept if removing it makes the human solver unable to finish or
## raises the puzzle above its size's difficulty tier.
static func _minimize_givens(
		size: int,
		solution: Array[int],
		h_relations: Dictionary,
		v_relations: Dictionary,
		rng: RandomNumberGenerator,
		max_rank: int,
		cancel_check: Callable,
		valid_masks: Array[int]) -> Array[int]:
	var indices: Array[int] = []
	for i in solution.size():
		indices.append(i)
	_shuffle_array(indices, rng)

	# Start from a deterministic sparse superset instead of proving that every
	# cell on a fully revealed board is redundant. Grow it only until the human
	# solver has a valid baseline, then greedily minimize that smaller set.
	var givens: Array[int] = []
	givens.resize(solution.size())
	givens.fill(EMPTY)
	var initial_given_count := size * 2 if size >= 10 else size * 4
	var revealed := mini(solution.size(), initial_given_count)
	for i in revealed:
		var idx: int = indices[i]
		givens[idx] = solution[idx]
	while true:
		var baseline: EclipseGridSolver.Analysis = EclipseGridSolver.analyze(
				size, givens, h_relations, v_relations, cancel_check, valid_masks)
		if cancel_check.is_valid() and cancel_check.call():
			return []
		if baseline.is_unique and baseline.max_rank <= max_rank:
			break
		if revealed == solution.size():
			return []
		var next_revealed := mini(solution.size(), revealed + size)
		for i in range(revealed, next_revealed):
			var idx: int = indices[i]
			givens[idx] = solution[idx]
		revealed = next_revealed
	indices = indices.slice(0, revealed)

	# One greedy pass is sufficient: removing additional clues cannot make a
	# previously necessary given become human-solvable within the rank ceiling.
	for idx in indices:
		if cancel_check.is_valid() and cancel_check.call():
			return []
		var saved: int = givens[idx]
		givens[idx] = EMPTY
		var recoverable := EclipseGridSolver.can_recover_cells(
				size, givens, h_relations, v_relations, [idx],
				max_rank, cancel_check, valid_masks)
		if cancel_check.is_valid() and cancel_check.call():
			return []
		if not recoverable:
			givens[idx] = saved

	return givens


## Minimize relation clues using the human solver as oracle.
## A relation is removed only if the human solver can still uniquely determine
## the full solution without it.
static func _minimize_relations(
		size: int,
		givens: Array[int],
		h_relations: Dictionary,
		v_relations: Dictionary,
		cancel_check: Callable,
		valid_masks: Array[int]) -> void:
	var clues: Array = []
	for key in h_relations:
		var pos: Vector2i = key
		clues.append([h_relations, key,
				pos.y * size + pos.x, pos.y * size + pos.x + 1])
	for key in v_relations:
		var pos: Vector2i = key
		clues.append([v_relations, key,
				pos.y * size + pos.x, (pos.y + 1) * size + pos.x])
	for clue in clues:
		if cancel_check.is_valid() and cancel_check.call():
			return
		var dict: Dictionary = clue[0]
		var key: Vector2i = clue[1]
		var saved: int = dict[key]
		dict.erase(key)
		var recoverable := EclipseGridSolver.can_recover_cells(
				size, givens, h_relations, v_relations,
				[clue[2], clue[3]], EclipseGridSolver.RANK_4, cancel_check,
				valid_masks)
		if cancel_check.is_valid() and cancel_check.call():
			return
		if not recoverable:
			dict[key] = saved


# ---------------------------------------------------------------------------
# Utility
# ---------------------------------------------------------------------------

static func _shuffle_array(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
