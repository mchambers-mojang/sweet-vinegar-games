class_name DoubleCrownGenerator
extends RefCounted

## Plant two crowns per line, join nearby crowns by disjoint paths and widen
## each path until neither crown is forced. Keep only deduction-solvable boards.

const TIER_SIZES := {0: 8, 1: 9, 2: 10}
const GENERATOR_VERSION := 2
const MAX_ATTEMPTS := 1536
const LEGACY_ATTEMPTS := 96
const EXTRA_SHAPE_ATTEMPTS := 96
const MAX_ROW_NODES := 256
# Keep some regions compact so the solver can start with exclusions.
const COMPACT_REGIONS := {8: 2, 9: 4, 10: 6}
const MIN_JOINT_STEPS := {8: 0, 9: 1, 10: 2}

var _size: int
var _rng := RandomNumberGenerator.new()
var _pairs: Array[Vector2i] = []
var _neighbors: Array[PackedInt32Array] = []
var _remaining_nodes: int
var _solver: DoubleCrownSolver


static func generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable(),
		legacy := false) -> Dictionary:
	if not TIER_SIZES.has(tier):
		push_error("Double Crown: invalid tier %d" % tier)
		return {}
	return DoubleCrownGenerator.new(TIER_SIZES[tier], puzzle_seed)._generate(cancel_check, legacy)


func _generate(cancel_check: Callable, legacy: bool) -> Dictionary:
	var attempts := LEGACY_ATTEMPTS if legacy else MAX_ATTEMPTS
	var required: int = 0 if legacy else MIN_JOINT_STEPS[_size]
	var stop_at := attempts
	var alternate := {}
	for attempt in attempts:
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		if attempt >= stop_at:
			break
		var crowns: Array[int] = []
		var counts := PackedInt32Array()
		counts.resize(_size)
		_remaining_nodes = MAX_ROW_NODES
		if not _place_row(crowns, counts):
			continue
		var regions := _grow_regions(crowns, attempt, legacy)
		if regions.is_empty():
			continue
		_solver.set_regions(regions)
		var solution := _solver.solve(cancel_check, required > 0)
		if solution.is_empty():
			continue
		if not legacy and not _balance_regions(regions, solution, cancel_check):
			continue
		if required > 0:
			_solver.set_regions(regions)
			if _solver.solve(cancel_check).is_empty() or _solver.locks + _solver.bands < required:
				continue
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		var puzzle := {"size": _size, "regions": regions, "solution": solution, "seed": _rng.seed}
		if legacy or not _has_long_strip(regions):
			return puzzle
		# Keep a fully graded board while we look for a less elongated layout.
		# Do not let this aesthetic preference cost a playable puzzle.
		if alternate.is_empty():
			alternate = puzzle
			stop_at = attempt + EXTRA_SHAPE_ATTEMPTS + 1
	return alternate


func _init(size: int, puzzle_seed: int) -> void:
	_size = size
	_solver = DoubleCrownSolver.new(size)
	_rng.seed = puzzle_seed
	for a in size:
		for b in range(a + 2, size):
			_pairs.append(Vector2i(a, b))
	_neighbors.resize(size * size)
	for i in _neighbors.size():
		var cell := Vector2i(i % size, i / size)
		for dir: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := cell + dir
			if Rect2i(0, 0, size, size).has_point(next):
				_neighbors[i].append(next.y * size + next.x)


func _place_row(crowns: Array[int], counts: PackedInt32Array) -> bool:
	var row := crowns.size() / 2
	if row == _size:
		return true
	_remaining_nodes -= 1
	var pairs := _pairs.duplicate()
	CrownGridGenerator._shuffle_array(pairs, _rng)
	for pair in pairs:
		if _remaining_nodes <= 0:
			return false
		if counts[pair.x] == 2 or counts[pair.y] == 2:
			continue
		if row > 0:
			var left := crowns[-2] % _size
			var right := crowns[-1] % _size
			if absi(left - pair.x) <= 1 or absi(left - pair.y) <= 1 \
					or absi(right - pair.x) <= 1 or absi(right - pair.y) <= 1:
				continue
		counts[pair.x] += 1
		counts[pair.y] += 1
		if _can_fill_columns(counts, _size - row - 1):
			crowns.append(row * _size + pair.x)
			crowns.append(row * _size + pair.y)
			if _place_row(crowns, counts):
				return true
			crowns.resize(crowns.size() - 2)
		counts[pair.x] -= 1
		counts[pair.y] -= 1
	return false


func _can_fill_columns(counts: PackedInt32Array, rows_left: int) -> bool:
	# A two-column strip fits at most one crown in any two consecutive rows.
	for col in _size - 1:
		if counts[col] + counts[col + 1] + (rows_left + 1) / 2 < 4:
			return false
	return true


func _grow_regions(crowns: Array[int], attempt: int, legacy: bool) -> PackedInt32Array:
	var regions := PackedInt32Array()
	regions.resize(_size * _size)
	regions.fill(-1)
	CrownGridGenerator._shuffle_array(crowns, _rng)
	var paths: Array[PackedInt32Array] = []
	for r in _size:
		var start: int = crowns.pop_back()
		var path := _path_to_partner(start, crowns, regions)
		if path.is_empty():
			return PackedInt32Array()
		crowns.erase(path[-1])
		for i in path:
			regions[i] = r
		paths.append(path)

	paths.sort_custom(func(a: PackedInt32Array, b: PackedInt32Array) -> bool: return a.size() < b.size())
	var keep_small: int = COMPACT_REGIONS[_size]
	if legacy:
		# Original D codes froze the shortest paths before flooding.
		keep_small = _size / 3 + int(attempt >= 24)
	else:
		for path in paths:
			if not _widen_path(path, regions):
				return PackedInt32Array()
	var frontier: Array[int] = []
	for r in range(keep_small, _size):
		for i in paths[r]:
			frontier.append(i)
	while not frontier.is_empty():
		var index := _rng.randi_range(0, frontier.size() - 1)
		var cell := frontier[index]
		frontier.remove_at(index)
		for i in _neighbors[cell]:
			if regions[i] < 0:
				regions[i] = regions[cell]
				frontier.append(i)
	return PackedInt32Array() if regions.has(-1) else regions


# The planted pair is legal, so only its endpoints could be mandatory. A
# second legal pair still gives away a crown if both pairs share an endpoint.
func _widen_path(path: PackedInt32Array, regions: PackedInt32Array) -> bool:
	var first := path[0]
	var last := path[-1]
	while not _can_omit(path, first) or not _can_omit(path, last):
		var best := 3
		var choices := PackedInt32Array()
		for cell in path:
			for neighbor in _neighbors[cell]:
				if regions[neighbor] != -1:
					continue
				var trial := path + PackedInt32Array([neighbor])
				var forced := int(not _can_omit(trial, first)) + int(not _can_omit(trial, last))
				if forced < best:
					choices.clear()
					best = forced
				if forced == best:
					choices.append(neighbor)
		if choices.is_empty():
			return false
		var next := choices[_rng.randi_range(0, choices.size() - 1)]
		regions[next] = regions[first]
		path.append(next)
	return true


# Two squares can hold non-touching crowns iff they span at least three
# rows or columns. Adding more cells during the flood cannot undo that.
func _can_omit(path: PackedInt32Array, omitted: int) -> bool:
	var min_x := _size
	var max_x := -1
	var min_y := _size
	var max_y := -1
	for i in path:
		if i == omitted:
			continue
		min_x = mini(min_x, i % _size)
		max_x = maxi(max_x, i % _size)
		min_y = mini(min_y, i / _size)
		max_y = maxi(max_y, i / _size)
		if max_x - min_x >= 2 or max_y - min_y >= 2:
			return true
	return false


# Grow entire territories, not just a single bump on each line. Prioritize
# filling concave corners and moving spare cells towards the smallest groups.
func _balance_regions(regions: PackedInt32Array, solution: Array[int], cancel_check: Callable) -> bool:
	var sizes := PackedInt32Array()
	sizes.resize(_size)
	for r in regions:
		sizes[r] += 1
	var pinned := PackedByteArray()
	pinned.resize(regions.size())
	for j in solution.size():
		pinned[j / 2 * _size + solution[j]] = 1

	var tried: Dictionary[Vector2i, bool] = {}
	var budget := 4 * _size
	for sweep in 6:
		var moves: Array[Vector3i] = []
		for i in regions.size():
			if pinned[i] or sizes[regions[i]] < 7:
				continue
			for neighbor in _neighbors[i]:
				var to := regions[neighbor]
				if to == regions[i] or tried.has(Vector2i(i, to)):
					continue
				var score := _transfer_score(regions, sizes, i, to)
				if score > 0:
					moves.append(Vector3i(score, i, to))
		moves.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return a.x > b.x)
		var changed := false
		for move in moves:
			if cancel_check.is_valid() and cancel_check.call():
				return false
			var i := move.y
			var to := move.z
			var donor := regions[i]
			var key := Vector2i(i, to)
			if pinned[i] or tried.has(key) or _transfer_score(regions, sizes, i, to) <= 0:
				continue
			if not CrownGridGenerator._is_region_connected_without(_size, regions, donor, i):
				continue
			tried[key] = true
			regions[i] = to
			_solver.set_regions(regions)
			if _solver.solve(cancel_check, MIN_JOINT_STEPS[_size] > 0).is_empty():
				regions[i] = donor
			else:
				sizes[to] += 1
				sizes[donor] -= 1
				pinned[i] = 1
				changed = true
			budget -= 1
			if budget == 0:
				break
		if not changed or budget == 0:
			break
	return _balanced(regions, sizes)


func _transfer_score(regions: PackedInt32Array, sizes: PackedInt32Array, cell: int, to: int) -> int:
	var donor := regions[cell]
	# Leave at least six cells: omitting any one still leaves five squares,
	# which cannot fit in a 2x2 block and therefore contain a legal pair.
	if sizes[donor] < 7 or sizes[to] > _size:
		return 0
	var before := 0
	var after := 0
	for j in _neighbors[cell]:
		before += int(regions[j] == donor)
		after += int(regions[j] == to)
	var difference := sizes[donor] - sizes[to] - 1
	if after == 0 or (difference < 1 and after <= before):
		return 0
	var score := mini(12, difference) + 6 * (after - before)
	if sizes[to] <= 5:
		score += 16
	elif sizes[to] == 6:
		score += 4
	if sizes[donor] == 7:
		score -= 5
	if sizes[donor] > _size + 7:
		score += 3
	return score


func _balanced(regions: PackedInt32Array, sizes: PackedInt32Array) -> bool:
	var solid := PackedByteArray()
	solid.resize(_size)
	for i in range(_size + 1, regions.size()):
		var r := regions[i]
		if i % _size != 0 and regions[i - 1] == r and regions[i - _size] == r and regions[i - _size - 1] == r:
			solid[r] = 1
	for r in _size:
		if sizes[r] < 5 or sizes[r] > 2 * _size:
			return false
		var first := regions.find(r)
		var last := regions.rfind(r)
		if first / _size == last / _size or last - first == (sizes[r] - 1) * _size:
			return false
	return sizes.count(5) <= 2 and solid.count(0) <= 3


func _has_long_strip(regions: PackedInt32Array) -> bool:
	var rows := PackedByteArray()
	var columns := PackedByteArray()
	var limits := PackedByteArray()
	rows.resize(regions.size())
	columns.resize(regions.size())
	for r in _size:
		limits.append(mini(_size - 2, regions.count(r) - 2))
	for i in regions.size():
		var r := regions[i]
		var row := r * _size + i / _size
		var col := r * _size + i % _size
		rows[row] += 1
		columns[col] += 1
		# A single bump on a long strip still reads as a strip.
		if rows[row] > limits[r] or columns[col] > limits[r]:
			return true
	return false


func _path_to_partner(start: int, crowns: Array[int], regions: PackedInt32Array) -> PackedInt32Array:
	var parent := PackedInt32Array()
	parent.resize(regions.size())
	parent.fill(-1)
	parent[start] = start
	var queue := [start]
	while not queue.is_empty():
		var cell: int = queue.pop_front()
		if crowns.has(cell):
			var path := PackedInt32Array([cell])
			while cell != start:
				cell = parent[cell]
				path.append(cell)
			path.reverse()
			return path
		var neighbors := Array(_neighbors[cell])
		CrownGridGenerator._shuffle_array(neighbors, _rng)
		for i: int in neighbors:
			if regions[i] == -1 and parent[i] == -1:
				parent[i] = cell
				queue.append(i)
	return PackedInt32Array()
