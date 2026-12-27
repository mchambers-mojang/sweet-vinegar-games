class_name ShikakuGenerator
extends RefCounted

## Generates Shikaku puzzles by building a valid partition then deriving anchor clues.
## Standard mode: area-only anchors.
## Shapes mode: mix of area-only, shape-only, and combined anchors with uniqueness guarantee.
## Perimeters mode: outside edge counts, without constraining the area.

const MIN_AREA := 2
## Maximum partitions to try for Shapes and large Perimeters puzzles.
const MAX_OUTER_ATTEMPTS := 8
## Maximum attempts to find a uniquely-solvable Standard puzzle.
const MAX_STANDARD_ATTEMPTS := 50
const MAX_PERIMETER_CLUE_ATTEMPTS := 12


## Size-dependent maximum rectangle area for the partition step.
## Larger grids use larger caps to keep anchor counts manageable: a 15×15 grid
## with MAX_AREA=8 yields ~45 anchors while MAX_AREA=15 gives ~25-28, which
## dramatically reduces is_human_solvable call count and candidate enumeration.
static func max_area_for_size(grid_w: int, grid_h: int) -> int:
	var cells := grid_w * grid_h
	if cells <= 64:   # ≤ 8×8
		return 8
	if cells <= 100:  # 10×10
		return 10
	if cells <= 144:  # 12×12
		return 12
	return 15         # 15×15


## Generate a puzzle for the given grid size and rule set.
## Returns { "width", "height", "anchors": Dictionary, "solution": Array[Rect2i] }
## anchors: { Vector2i -> {area: int, shape: int} or {perimeter: int} }
##   area == 0 means no area constraint; shape == ShikakuLogic.SHAPE_ABSENT means no shape constraint.
##
## Pass [param cancel_check] to abort early (e.g. when the owning scene exits).
## Returns an empty Dictionary if cancelled.
static func generate(width: int, height: int, seed: int = -1, rule_set: int = ShikakuLogic.RULE_SET_STANDARD, cancel_check: Callable = Callable()) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	if seed >= 0:
		rng.seed = seed
	else:
		rng.randomize()

	var max_area := max_area_for_size(width, height)

	if rule_set == ShikakuLogic.RULE_SET_SHAPES:
		return _generate_shapes(width, height, rng, cancel_check, max_area)
	var perimeters := rule_set == ShikakuLogic.RULE_SET_PERIMETERS
	if perimeters:
		if width != height or width not in ShikakuLogic.PERIMETER_SIZES:
			return {}
		max_area = maxi(9, max_area)  # Include 3x3 as well as 1x5 and 2x4 for clue 12.
	elif rule_set != ShikakuLogic.RULE_SET_STANDARD:
		return {}

	# As in Shapes, a complete solve using only forced placements proves
	# uniqueness. Exhaustive counting would repeat that proof by backtracking.
	var large_perimeters := perimeters and width > 7
	for _attempt in range(MAX_OUTER_ATTEMPTS if large_perimeters else MAX_STANDARD_ATTEMPTS):
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		var solution := _generate_partition(width, height, rng, cancel_check, max_area)
		if solution.is_empty():
			if cancel_check.is_valid() and cancel_check.call():
				return {}
			continue
		var anchors: Dictionary
		if large_perimeters:
			anchors = _derive_perimeter_anchors(solution, rng, width, cancel_check)
			if anchors.is_empty():
				continue
		else:
			# Preserve the original Standard and 5P/7P seed sequences.
			anchors = _derive_numbered_anchors(solution, rng, perimeters)
			if not ShikakuSolver.is_human_solvable(width, height, anchors, cancel_check):
				continue
		if not ShikakuSolver.validate_anchors(width, height, anchors, solution):
			continue
		return {
			"width": width,
			"height": height,
			"anchors": anchors,
			"solution": solution,
		}
	return {}


## Generate a Shapes mode puzzle, retrying until the result is uniquely and
## human-solvable (or until MAX_OUTER_ATTEMPTS exhausted).
## Returns {} if all attempts fail or if cancelled.
## Human-solvability is maintained throughout _derive_shapes_anchors (which
## commits each minimization only when it preserves human-solvability), so no
## separate final check is needed.
static func _generate_shapes(width: int, height: int, rng: RandomNumberGenerator, cancel_check: Callable, max_area: int) -> Dictionary:
	for _outer in range(MAX_OUTER_ATTEMPTS):
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		var solution := _generate_partition(width, height, rng, cancel_check, max_area)
		if solution.is_empty():
			if cancel_check.is_valid() and cancel_check.call():
				return {}
			continue
		# _derive_shapes_anchors returns {} when the initial full-clue puzzle is
		# not human-solvable (and therefore cannot be minimised safely), or when cancelled.
		# On success it guarantees the returned anchors dict is human-solvable, which
		# also implies uniqueness (forced placements lead to exactly one solution).
		var anchors := _derive_shapes_anchors(solution, rng, width, height, cancel_check)
		if anchors.is_empty():
			if cancel_check.is_valid() and cancel_check.call():
				return {}
			continue
		return {
			"width": width,
			"height": height,
			"anchors": anchors,
			"solution": solution,
		}
	# All attempts exhausted without a human-solvable uniquely-solvable puzzle.
	return {}


static func _random_cell(rect: Rect2i, rng: RandomNumberGenerator) -> Vector2i:
	return rect.position + Vector2i(rng.randi_range(0, rect.size.x - 1), rng.randi_range(0, rect.size.y - 1))


static func _derive_numbered_anchors(solution: Array[Rect2i], rng: RandomNumberGenerator, perimeters: bool) -> Dictionary:
	var anchors: Dictionary = {}
	for rect in solution:
		var pos := _random_cell(rect, rng)
		if perimeters:
			anchors[pos] = {"perimeter": ShikakuLogic.perimeter(rect.size)}
		else:
			anchors[pos] = {"area": rect.get_area(), "shape": ShikakuLogic.SHAPE_ABSENT}
	return anchors


## When deductions stall, only redraw the clues the solver couldn't place.
## All positions stay eligible. Moving one clue can invalidate a deduction
## elsewhere, so each attempt solves the whole board again from scratch.
static func _derive_perimeter_anchors(
		solution: Array[Rect2i], rng: RandomNumberGenerator, size: int, cancel_check: Callable) -> Dictionary:
	var entries: Array[Dictionary] = []
	var candidates: Array = []
	entries.resize(solution.size())
	candidates.resize(solution.size())
	var placed := PackedByteArray()
	for attempt in range(MAX_PERIMETER_CLUE_ATTEMPTS):
		for i in solution.size():
			if attempt > 0 and placed[i]:
				continue
			if cancel_check.is_valid() and cancel_check.call():
				return {}
			var rect := solution[i]
			var pos := _random_cell(rect, rng)
			var anchor := {"perimeter": ShikakuLogic.perimeter(rect.size)}
			entries[i] = {"pos": pos, "anchor": anchor}
			candidates[i] = ShikakuSolver._enumerate_rects_for_anchor_empty(pos, anchor, size, size)
		if ShikakuSolver._is_human_solvable_from_entries(size, size, entries, candidates, cancel_check, placed):
			var anchors := {}
			for entry in entries:
				anchors[entry.pos] = entry.anchor
			return anchors
	return {}


## Derive generalized anchors for Shapes mode.
## Each anchor gets its rectangle's shape class, then tries to minimize clues while
## preserving human-solvability (which implies a unique solution).
## Pre-computes candidate rectangles on the empty grid once (using the fast
## _enumerate_rects_for_anchor_empty), then for each minimisation test updates only
## the one changed anchor's candidates — reducing total enumeration work from
## O(n_anchors × n_minimisation_steps) to O(n_anchors + n_minimisation_steps).
##
## On large grids (>8×8), TALL and WIDE anchors are kept combined (area+shape)
## without any minimisation attempt.  Both shape-only and area-only tests for
## TALL/WIDE anchors are expensive on large grids: area-only removes the shape
## constraint and adds many divisor-pair candidates, causing _is_human_solvable_from_entries
## to run many propagation iterations on each (typically failing) test.  SQUARE
## anchors are still fully minimised at all sizes (bounded candidate counts).
##
## Returns {} if the initial full-clue puzzle is not human-solvable, or if cancelled.
static func _derive_shapes_anchors(
		solution: Array[Rect2i], rng: RandomNumberGenerator,
		width: int, height: int, cancel_check: Callable = Callable()) -> Dictionary:
	# First pass: assign positions and full area+shape clues.
	var anchor_data: Array[Dictionary] = []
	for rect in solution:
		var rect_area := rect.size.x * rect.size.y
		var rect_shape := _classify_rect_shape(rect)
		var col := rect.position.x + rng.randi_range(0, rect.size.x - 1)
		var row := rect.position.y + rng.randi_range(0, rect.size.y - 1)
		anchor_data.append({
			"pos": Vector2i(col, row),
			"area": rect_area,
			"shape": rect_shape,
		})

	# Shuffle order for diversity in which anchors get minimized.
	_shuffle_array(anchor_data, rng)

	# Build current anchors dict (start: all combined area+shape).
	var anchors: Dictionary = {}
	for d in anchor_data:
		anchors[d["pos"]] = {"area": d["area"], "shape": d["shape"]}

	# Build entries and base_candidates parallel arrays (same index as anchor_data).
	# Entries are read-only by _is_human_solvable_from_entries; we mutate them
	# here only to update the anchor clue before each incremental test call.
	var entries: Array[Dictionary] = []
	var base_candidates: Array = []
	for d in anchor_data:
		entries.append({"pos": d["pos"], "anchor": {"area": d["area"], "shape": d["shape"]}})
	if cancel_check.is_valid() and cancel_check.call():
		return {}
	# Pre-compute all candidates on the empty grid once.  Only the changed
	# anchor's candidates are re-computed per minimisation step below.
	for i in range(entries.size()):
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		base_candidates.append(ShikakuSolver._enumerate_rects_for_anchor_empty(
			entries[i]["pos"], entries[i]["anchor"], width, height))

	# Verify that the initial full-clue puzzle is human-solvable.
	if not ShikakuSolver._is_human_solvable_from_entries(width, height, entries, base_candidates, cancel_check):
		return {}

	# On large grids (more than 8×8) restrict minimisation to SQUARE anchors only.
	# TALL and WIDE anchors are kept combined because:
	#   shape-only (area=0): O(100+) unconstrained candidates on large grids.
	#   area-only (shape=ABSENT): adds extra divisor-pair candidates; each failing
	#   propagation test runs many iterations before concluding non-solvability.
	# SQUARE candidates are bounded (1×1, 2×2, …, k×k) and remain fast at any size.
	var large_grid := width * height > 64

	# Second pass: try to minimize each anchor.
	# Commit a minimization only when the resulting puzzle remains human-solvable.
	for i in range(anchor_data.size()):
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		var pos: Vector2i = anchor_data[i]["pos"]
		var orig_area: int = anchor_data[i]["area"]
		var orig_shape: int = anchor_data[i]["shape"]
		# Save originals so we can restore if both minimisations fail.
		var orig_anchor: Dictionary = entries[i]["anchor"]
		var orig_cands: Array = base_candidates[i]

		# Try shape-only (drop area).
		# Skip TALL/WIDE shape-only on large grids: their unconstrained candidate
		# sets are too large for efficient propagation and uniqueness checking.
		var try_shape_only := (
			orig_shape != ShikakuLogic.SHAPE_ABSENT
			and orig_shape != ShikakuLogic.SHAPE_ANY
			and (not large_grid or orig_shape == ShikakuLogic.SHAPE_SQUARE)
		)
		if try_shape_only:
			var test_anchor := {"area": 0, "shape": orig_shape}
			entries[i]["anchor"] = test_anchor
			base_candidates[i] = ShikakuSolver._enumerate_rects_for_anchor_empty(
				pos, test_anchor, width, height)
			if ShikakuSolver._is_human_solvable_from_entries(width, height, entries, base_candidates, cancel_check):
				anchors[pos] = test_anchor
				# entries[i] and base_candidates[i] already hold the committed state.
				continue
			# Restore before trying area-only.
			entries[i]["anchor"] = orig_anchor
			base_candidates[i] = orig_cands

		# Try area-only (drop shape).
		# On large grids, skip area-only for TALL and WIDE anchors: removing the
		# shape constraint greatly expands the candidate set (all divisor pairs vs.
		# only the tall-or-wide subset).  Each failing test runs many propagation
		# iterations before confirming non-solvability, making 15×15 generation
		# prohibitively slow.  SQUARE area-only is still tried at all sizes because
		# its candidate count is bounded by the anchor's area divisors.
		if not large_grid or orig_shape == ShikakuLogic.SHAPE_SQUARE:
			var test_anchor_ao := {"area": orig_area, "shape": ShikakuLogic.SHAPE_ABSENT}
			entries[i]["anchor"] = test_anchor_ao
			base_candidates[i] = ShikakuSolver._enumerate_rects_for_anchor_empty(
				pos, test_anchor_ao, width, height)
			if ShikakuSolver._is_human_solvable_from_entries(width, height, entries, base_candidates, cancel_check):
				anchors[pos] = test_anchor_ao
				continue
			# Restore before keeping combined.
			entries[i]["anchor"] = orig_anchor
			base_candidates[i] = orig_cands
		anchors[pos] = {"area": orig_area, "shape": orig_shape}

	return anchors


## Classify a rectangle as square, tall, or wide.
static func _classify_rect_shape(rect: Rect2i) -> int:
	if rect.size.x == rect.size.y:
		return ShikakuLogic.SHAPE_SQUARE
	elif rect.size.y > rect.size.x:
		return ShikakuLogic.SHAPE_TALL
	else:
		return ShikakuLogic.SHAPE_WIDE


static func _shuffle_array(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


static func _generate_partition(width: int, height: int, rng: RandomNumberGenerator, cancel_check: Callable = Callable(), max_area: int = 8) -> Array[Rect2i]:
	for _attempt in range(200):
		if cancel_check.is_valid() and cancel_check.call():
			return []
		var result := _try_partition(width, height, rng, cancel_check, max_area)
		if result.size() > 0:
			return result
	return _try_partition(width, height, rng, cancel_check, max_area)


static func _try_partition(width: int, height: int, rng: RandomNumberGenerator, cancel_check: Callable = Callable(), max_area: int = 8) -> Array[Rect2i]:
	var do_cancel := cancel_check.is_valid()
	var covered := PackedByteArray()
	covered.resize(width * height)
	covered.fill(0)
	var rectangles: Array[Rect2i] = []

	while true:
		if do_cancel and cancel_check.call():
			return []
		var start := -1
		for i in covered.size():
			if covered[i] == 0:
				start = i
				break
		if start < 0:
			break

		var start_col := start % width
		var start_row := start / width

		var candidates: Array[Rect2i] = []
		var weights: Array[float] = []
		for w in range(1, width - start_col + 1):
			for h in range(1, height - start_row + 1):
				var area := w * h
				if area < MIN_AREA or area > max_area:
					continue
				if _rect_fits(start_col, start_row, w, h, width, covered):
					if not _would_isolate(start_col, start_row, w, h, width, height, covered):
						candidates.append(Rect2i(start_col, start_row, w, h))
						weights.append(1.0 / float(area))

		if candidates.is_empty():
			return []

		var rect := _weighted_pick(candidates, weights, rng)
		rectangles.append(rect)

		for r in range(rect.position.y, rect.position.y + rect.size.y):
			for c in range(rect.position.x, rect.position.x + rect.size.x):
				covered[r * width + c] = 1

	return rectangles


static func _would_isolate(col: int, row: int, w: int, h: int, grid_w: int, grid_h: int, covered: PackedByteArray) -> bool:
	var temp := covered.duplicate()
	for r in range(row, row + h):
		for c in range(col, col + w):
			temp[r * grid_w + c] = 1

	var check_min_r := maxi(0, row - 1)
	var check_max_r := mini(grid_h - 1, row + h)
	var check_min_c := maxi(0, col - 1)
	var check_max_c := mini(grid_w - 1, col + w)

	for r in range(check_min_r, check_max_r + 1):
		for c in range(check_min_c, check_max_c + 1):
			if temp[r * grid_w + c] == 0:
				if not _cell_can_pair(c, r, grid_w, grid_h, temp):
					return true
	return false


static func _cell_can_pair(col: int, row: int, grid_w: int, grid_h: int, covered: PackedByteArray) -> bool:
	if col + 1 < grid_w and covered[row * grid_w + col + 1] == 0:
		return true
	if row + 1 < grid_h and covered[(row + 1) * grid_w + col] == 0:
		return true
	if col - 1 >= 0 and covered[row * grid_w + col - 1] == 0:
		return true
	if row - 1 >= 0 and covered[(row - 1) * grid_w + col] == 0:
		return true
	return false


static func _rect_fits(col: int, row: int, w: int, h: int, grid_width: int, covered: PackedByteArray) -> bool:
	for r in range(row, row + h):
		for c in range(col, col + w):
			if covered[r * grid_width + c] != 0:
				return false
	return true


static func _weighted_pick(items: Array[Rect2i], weights: Array[float], rng: RandomNumberGenerator) -> Rect2i:
	var total := 0.0
	for w in weights:
		total += w
	var roll := rng.randf() * total
	var accum := 0.0
	for i in range(items.size()):
		accum += weights[i]
		if roll <= accum:
			return items[i]
	return items[items.size() - 1]
