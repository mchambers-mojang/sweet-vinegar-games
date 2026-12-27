class_name NonogramsGenerator
extends RefCounted

## New puzzles use the exact authored pixels. Every picture is checked for
## uniqueness and solvability by line deductions in test_nonograms_logic.gd.

static func generate(size: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> Dictionary:
	if cancel_check.is_valid() and cancel_check.call():
		return {}
	var n := size if size in NonogramsLogic.SIZES else 5
	var picture := NonogramsPicture.new(n, posmod(puzzle_seed, NonogramsPicture.count(n)))
	var puzzle := _build_puzzle_dict(n, picture.mask())
	puzzle["picture"] = picture
	return puzzle


## History is capped across all sizes. Persistent win counts let a size finish
## its whole catalog before repeating, even across restarts and size changes.
static func next_seed(n: int, counters: Dictionary, history: Array) -> int:
	var available: Array[int] = []
	var fewest := -1
	for id in NonogramsPicture.count(n):
		var wins: int = counters.get(NonogramsPicture.win_counter(n, id), 0)
		if fewest < 0 or wins < fewest:
			available.clear()
			fewest = wins
		if wins == fewest:
			available.append(id)

	# At the start of a new round prefer pictures not seen recently.
	for i in range(history.size() - 1, -1, -1):
		if available.size() == 1:
			break
		if history[i].get("size") == n:
			available.erase(history[i].get("picture_id", -1))
	# GameMenu reserves seed zero for random generation.
	var index: int = available.pick_random()
	return index if index != 0 else NonogramsPicture.count(n)


static func next_unsolved(n: int, picture_id: int, counters: Dictionary) -> int:
	var count := NonogramsPicture.count(n)
	for step in range(1, count):
		var id := (picture_id + step) % count
		if counters.get(NonogramsPicture.win_counter(n, id), 0) <= 0:
			return id
	return -1


## Keep the v1 generator for shared beta codes (C) only. Changing this
## sequence would silently open a different puzzle for an existing code.

const MAX_ATTEMPTS := 48
const MAX_REPAIR_STEPS := 6
const SOLVER_MAX_NODES := 5000


static func generate_legacy(size: int, puzzle_seed: int, cancel_check: Callable) -> Dictionary:
	var n := size if size in NonogramsLogic.SIZES else 5
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([n, puzzle_seed, "nonograms_v1"])

	for attempt in MAX_ATTEMPTS:
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		var grid := _synthesize_pattern(n, rng, attempt)
		var verified := _verify_or_repair(n, grid, rng, cancel_check)
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		if not verified.is_empty():
			return verified

	if cancel_check.is_valid() and cancel_check.call():
		return {}
	return fallback_puzzle(n)


static func has_unique_solution(
	size: int,
	row_clues: Array,
	col_clues: Array,
	cancel_check: Callable = Callable()
) -> bool:
	var res := NonogramsLogic.solve_solutions(size, row_clues, col_clues, 2, cancel_check, SOLVER_MAX_NODES * 2)
	return not res["cancelled"] and not res["capped"] and res["solutions"].size() == 1


## Verified deterministic fallback puzzles (each 100% unique via line propagation).
static func fallback_puzzle(size: int) -> Dictionary:
	var rows: Array[String]
	var n := size
	match size:
		5:
			# 5x5 Heart
			rows = [
				".#.#.",
				"#####",
				"#####",
				".###.",
				"..#..",
			]
		7:
			# 7x7 Lantern / Gem
			rows = [
				"..###..",
				".#####.",
				"##.#.##",
				"#######",
				".#.#.#.",
				".#####.",
				"..###..",
			]
		10:
			# 10x10 Spacecraft
			rows = [
				"....##....",
				"...####...",
				"..######..",
				"..##..##..",
				".########.",
				"###.##.###",
				"##########",
				"#.######.#",
				"#..####..#",
				"..##..##..",
			]
		_:
			n = 5
			rows = [
				".#.#.",
				"#####",
				"#####",
				".###.",
				"..#..",
			]
	var grid := _grid_from_strings(rows)
	return _build_puzzle_dict(n, grid)


# ---------------------------------------------------------------------------
# Pattern synthesis (coherent, playable silhouettes)
# ---------------------------------------------------------------------------

static func _synthesize_pattern(n: int, rng: RandomNumberGenerator, attempt: int) -> PackedByteArray:
	var style := (attempt + rng.randi_range(0, 3)) % 4
	match style:
		0:
			return _pattern_blocks(n, rng)
		1:
			return _pattern_symmetric_icon(n, rng)
		2:
			return _pattern_smoothed_blob(n, rng)
		_:
			return _pattern_stepped_motif(n, rng)


## Overlapping filled rectangles & carved cutouts — produces clean multi-run clues.
static func _pattern_blocks(n: int, rng: RandomNumberGenerator) -> PackedByteArray:
	var grid := PackedByteArray()
	grid.resize(n * n)
	var shape_count := 3 if n <= 5 else (4 if n <= 7 else 6)
	for i in shape_count:
		var w := rng.randi_range(maxi(2, n / 4), maxi(2, (n * 3) / 4))
		var h := rng.randi_range(maxi(2, n / 4), maxi(2, (n * 3) / 4))
		var x0 := rng.randi_range(0, n - w)
		var y0 := rng.randi_range(0, n - h)
		var val := 1 if (i < 2 or rng.randf() < 0.72) else 0
		for y in range(y0, y0 + h):
			var base := y * n
			for x in range(x0, x0 + w):
				grid[base + x] = val
	# Add a small crisp accent or punch-out to break pure rectangle symmetries.
	var tweaks := 2 if n <= 5 else (3 if n <= 7 else 5)
	for _t in tweaks:
		var idx := rng.randi_range(0, n * n - 1)
		grid[idx] = 1 - grid[idx]
	return _ensure_line_coverage(n, grid, rng)


## Horizontal mirror-symmetric sprite with slight asymmetry to deter 2x2 switches.
static func _pattern_symmetric_icon(n: int, rng: RandomNumberGenerator) -> PackedByteArray:
	var grid := PackedByteArray()
	grid.resize(n * n)
	var half := (n + 1) / 2
	for r in n:
		# Pick 1 or 2 contiguous horizontal segments on the left half.
		var start := rng.randi_range(0, half - 1)
		var stop := rng.randi_range(start, half - 1)
		if rng.randf() < 0.55:
			stop = half - 1
		for c in range(start, stop + 1):
			grid[r * n + c] = 1
			grid[r * n + (n - 1 - c)] = 1
	# Smooth isolated 1-cell holes or spikes vertically and inject a small detail.
	var details := 1 if n <= 5 else (2 if n <= 7 else 4)
	for _d in details:
		var r := rng.randi_range(0, n - 1)
		var c := rng.randi_range(0, n - 1)
		grid[r * n + c] = 1 - grid[r * n + c]
	return _ensure_line_coverage(n, grid, rng)


## Seeded noise smoothed by cellular majority filter into coherent pixel shapes.
static func _pattern_smoothed_blob(n: int, rng: RandomNumberGenerator) -> PackedByteArray:
	var grid := PackedByteArray()
	grid.resize(n * n)
	var density := rng.randf_range(0.50, 0.64)
	for i in n * n:
		grid[i] = 1 if rng.randf() < density else 0
	var next := PackedByteArray()
	next.resize(n * n)
	for r in n:
		for c in n:
			var sum := grid[r * n + c] * 2
			var weight := 2
			for dr: int in [-1, 0, 1]:
				for dc: int in [-1, 0, 1]:
					if dr == 0 and dc == 0:
						continue
					var nr: int = r + dr
					var nc: int = c + dc
					if nr >= 0 and nr < n and nc >= 0 and nc < n:
						sum += grid[nr * n + nc]
						weight += 1
			next[r * n + c] = 1 if sum * 2 >= weight else 0
	return _ensure_line_coverage(n, next, rng)


## Stepped / diagonal geometric bands with carved windows.
static func _pattern_stepped_motif(n: int, rng: RandomNumberGenerator) -> PackedByteArray:
	var grid := PackedByteArray()
	grid.resize(n * n)
	var slope := 1 if rng.randf() < 0.5 else -1
	var offset := rng.randi_range(0, n - 1)
	var band := maxi(2, n / 2)
	for r in n:
		for c in n:
			var d := posmod(c + slope * r + offset, n)
			if d < band:
				grid[r * n + c] = 1
	var edits := 2 if n <= 5 else (4 if n <= 7 else 7)
	for _e in edits:
		var r := rng.randi_range(0, n - 1)
		var c := rng.randi_range(0, n - 1)
		grid[r * n + c] = 1 - grid[r * n + c]
	return _ensure_line_coverage(n, grid, rng)


## Ensure every row and column has at least one filled cell and isn't all empty.
static func _ensure_line_coverage(n: int, grid: PackedByteArray, rng: RandomNumberGenerator) -> PackedByteArray:
	for r in n:
		var count := 0
		var base := r * n
		for c in n:
			count += grid[base + c]
		if count == 0:
			var c0 := rng.randi_range(0, n - 1)
			grid[base + c0] = 1
			if c0 + 1 < n and rng.randf() < 0.6:
				grid[base + c0 + 1] = 1
		elif count == n and rng.randf() < 0.65:
			grid[base + rng.randi_range(0, n - 1)] = 0
	for c in n:
		var count := 0
		for r in n:
			count += grid[r * n + c]
		if count == 0:
			grid[rng.randi_range(0, n - 1) * n + c] = 1
		elif count == n and rng.randf() < 0.65:
			grid[rng.randi_range(0, n - 1) * n + c] = 0
	return grid


# ---------------------------------------------------------------------------
# Quality filter, uniqueness verification, and switching-component repair
# ---------------------------------------------------------------------------

static func _verify_or_repair(
	n: int,
	initial_grid: PackedByteArray,
	rng: RandomNumberGenerator,
	cancel_check: Callable
) -> Dictionary:
	var grid := initial_grid.duplicate()
	for _step in MAX_REPAIR_STEPS + 1:
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		if not _passes_quality_check(n, grid):
			return {}
		var r_clues := NonogramsLogic.compute_row_clues(grid, n)
		var c_clues := NonogramsLogic.compute_col_clues(grid, n)
		var solved := NonogramsLogic.solve_solutions(n, r_clues, c_clues, 2, cancel_check, SOLVER_MAX_NODES)
		if solved["cancelled"]:
			return {}
		if solved["capped"]:
			# Capped searches never certify a puzzle; move to a fresh pattern.
			return {}
		var sols: Array = solved["solutions"]
		if sols.size() == 1:
			return {
				"size": n,
				"row_clues": r_clues,
				"col_clues": c_clues,
				"solution": sols[0],
			}
		if sols.size() < 2:
			return {}
		# Break ambiguity by flipping one cell inside the symmetric difference
		# of the two distinct solutions (destroys 2x2 switching rectangles).
		var diff: Array[int] = []
		var s0: PackedByteArray = sols[0]
		var s1: PackedByteArray = sols[1]
		for i in n * n:
			if s0[i] != s1[i]:
				diff.append(i)
		if diff.is_empty():
			return {}
		var pivot := diff[rng.randi_range(0, diff.size() - 1)]
		grid[pivot] = 1 - grid[pivot]
	return {}


static func _passes_quality_check(n: int, grid: PackedByteArray) -> bool:
	var total := 0
	var multi_run_lines := 0
	var full_lines := 0
	var line := PackedByteArray()
	line.resize(n)

	for r in n:
		var row_sum := 0
		var base := r * n
		for c in n:
			var v := grid[base + c]
			line[c] = v
			row_sum += v
		if row_sum == 0:
			return false
		if row_sum == n:
			full_lines += 1
		total += row_sum
		if NonogramsLogic.clues_of(line).size() >= 2:
			multi_run_lines += 1

	for c in n:
		var col_sum := 0
		for r in n:
			var v := grid[r * n + c]
			line[r] = v
			col_sum += v
		if col_sum == 0:
			return false
		if col_sum == n:
			full_lines += 1
		if NonogramsLogic.clues_of(line).size() >= 2:
			multi_run_lines += 1

	var ratio := float(total) / float(n * n)
	if ratio < 0.36 or ratio > 0.76:
		return false
	if full_lines > maxi(2, n / 2):
		return false
	var min_multi := 2 if n <= 5 else (4 if n <= 7 else 6)
	return multi_run_lines >= min_multi


static func _grid_from_strings(rows: Array[String]) -> PackedByteArray:
	var n := rows.size()
	var grid := PackedByteArray()
	grid.resize(n * n)
	for r in n:
		var row_str := rows[r]
		for c in n:
			grid[r * n + c] = 1 if row_str[c] == "#" else 0
	return grid


static func _build_puzzle_dict(n: int, grid: PackedByteArray) -> Dictionary:
	return {
		"size": n,
		"row_clues": NonogramsLogic.compute_row_clues(grid, n),
		"col_clues": NonogramsLogic.compute_col_clues(grid, n),
		"solution": grid,
	}
