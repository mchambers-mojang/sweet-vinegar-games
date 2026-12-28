class_name HarborGenerator
extends RefCounted

# Require the fleet lengths to distinguish multiple plausible arrangements.
# Keep Starter and Challenge's original selection for published codes.
const MIN_GRIDS := {5: 1, 7: 1, 9: 4, 10: 8}


static func generate(n: int, puzzle_seed: int, cancelled := Callable()) -> HarborPuzzle:
	if n not in HarborPuzzle.SIZES:
		push_warning("Harbor: unsupported board size %d" % n)
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	for attempt in 128:
		if cancelled.is_valid() and cancelled.call():
			return null
		var puzzle := _place_fleet(n, rng, cancelled)
		if puzzle and puzzle.solve_unique(cancelled) and puzzle.matching_grids >= MIN_GRIDS[n]:
			return puzzle
	if cancelled.is_valid() and cancelled.call():
		return null
	push_warning("Harbor: exhausted fleet placements; using the verified example")
	return example(n, cancelled)


static func _place_fleet(n: int, rng: RandomNumberGenerator, cancelled: Callable) -> HarborPuzzle:
	var puzzle := HarborPuzzle.new(n, [], {}, [])
	puzzle.targets.resize(n * 2)
	var blocked := PackedByteArray()
	var skip_water := PackedByteArray()
	blocked.resize(n * n)
	skip_water.resize(n * n)
	var ends: Array[Vector2i] = []
	for length in puzzle.fleet:
		if cancelled.is_valid() and cancelled.call():
			return null
		var placements: Array[Vector2i] = []
		for step: int in [1, n]:
			for start in n * n:
				var end := start + step * (length - 1)
				if end >= n * n or (step == 1 and end / n != start / n):
					continue
				var fits := true
				for k in length:
					if blocked[start + step * k]:
						fits = false
						break
				if fits:
					placements.append(Vector2i(start, step))
			if length == 1:
				break
		if placements.is_empty():
			return null
		var pick := placements[rng.randi_range(0, placements.size() - 1)]
		if length > 1:
			if rng.randi() & 1:
				pick = Vector2i(pick.x + (length - 1) * pick.y, -pick.y)
			ends.append(pick)
		for k in length:
			var i := pick.x + pick.y * k
			var row := i / n
			var col := i % n
			puzzle.targets[row] += 1
			puzzle.targets[n + col] += 1
			skip_water[i] = 1
			_block_neighbors(blocked, n, i)
	var bow_count: int = HarborPuzzle.BOW_COUNTS[n]
	for k in bow_count:
		var bow: Vector2i = ends.pop_at(rng.randi_range(0, ends.size() - 1))
		puzzle.bows[bow.x] = bow.y
		if n >= 9:
			# Don't spend water clues on squares ruled out by the printed bows.
			_block_neighbors(skip_water, n, bow.x)
	var sea: Array[int] = []
	for i in n * n:
		if n >= 9 and (not puzzle.targets[i / n] or not puzzle.targets[n + i % n]):
			continue
		if not skip_water[i]:
			sea.append(i)
	if sea.size() < bow_count + 1:
		return null
	for k in bow_count + 1:
		puzzle.water.append(sea.pop_at(rng.randi_range(0, sea.size() - 1)))
	return puzzle


static func _block_neighbors(blocked: PackedByteArray, n: int, i: int) -> void:
	var row := i / n
	var col := i % n
	for y in range(maxi(0, row - 1), mini(n, row + 2)):
		for x in range(maxi(0, col - 1), mini(n, col + 2)):
			blocked[y * n + x] = 1


static func example(n: int, cancelled := Callable()) -> HarborPuzzle:
	var puzzle: HarborPuzzle
	if n == 5:
		puzzle = HarborPuzzle.new(5, [3, 0, 2, 1, 1, 2, 1, 2, 1, 1], {1: 1}, [4, 12])
	elif n == 7:
		puzzle = HarborPuzzle.new(7, [3, 2, 4, 1, 2, 2, 1, 5, 1, 1, 3, 1, 1, 3],
				{16: 1, 20: -7}, [4, 23, 43])
	elif n == 9:
		puzzle = HarborPuzzle.new(9, [2, 3, 2, 2, 1, 2, 2, 4, 2, 1, 3, 2, 3, 3, 2, 0, 1, 5],
				{79: 1, 19: -9, 47: 1}, [34, 28, 58, 63])
	elif n == 10:
		puzzle = HarborPuzzle.new(10, [3, 4, 1, 2, 3, 3, 3, 1, 6, 1, 3, 1, 6, 1, 3, 1, 5, 1, 4, 2],
				{62: -1, 7: 1, 82: 1, 2: 10}, [20, 68, 90, 94, 36])
	if not puzzle or not puzzle.solve_unique(cancelled) or puzzle.matching_grids < MIN_GRIDS[n]:
		if cancelled.is_valid() and cancelled.call():
			return null
		push_error("Harbor: invalid example")
		return null
	return puzzle
