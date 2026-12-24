class_name DoubleCrownGenerator
extends RefCounted

## Plant two crowns per line, join nearby crowns by disjoint paths, then
## flood-fill from the paths. Only keep boards solved entirely by deduction.

const TIER_SIZES := {0: 8, 1: 9, 2: 10}
const MAX_ATTEMPTS := 96
const MAX_ROW_NODES := 256

var _size: int
var _rng := RandomNumberGenerator.new()
var _pairs: Array[Vector2i] = []
var _neighbors: Array[PackedInt32Array] = []
var _remaining_nodes: int


static func generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> Dictionary:
	if not TIER_SIZES.has(tier):
		push_error("Double Crown: invalid tier %d" % tier)
		return {}
	return DoubleCrownGenerator.new(TIER_SIZES[tier], puzzle_seed)._generate(cancel_check)


func _generate(cancel_check: Callable) -> Dictionary:
	for attempt in MAX_ATTEMPTS:
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		var crowns: Array[int] = []
		var counts := PackedInt32Array()
		counts.resize(_size)
		_remaining_nodes = MAX_ROW_NODES
		if not _place_row(crowns, counts):
			continue
		var regions := _grow_regions(crowns, attempt)
		if regions.is_empty():
			continue
		var solution := DoubleCrownSolver.new(_size, regions).solve(cancel_check)
		if not solution.is_empty():
			return {"size": _size, "regions": regions, "solution": solution, "seed": _rng.seed}
	return {}


func _init(size: int, puzzle_seed: int) -> void:
	_size = size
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


func _grow_regions(crowns: Array[int], attempt: int) -> PackedInt32Array:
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

	# Leave some short paths as opening clues. After repeated stalls, give
	# the solver an extra small region rather than increasing the search cap.
	paths.sort_custom(func(a: PackedInt32Array, b: PackedInt32Array) -> bool: return a.size() < b.size())
	var keep_small := _size / 3 + int(attempt >= 24)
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
