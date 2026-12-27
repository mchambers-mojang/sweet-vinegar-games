class_name HarborGenerator
extends RefCounted


static func generate(n: int, puzzle_seed: int, cancelled := Callable()) -> HarborPuzzle:
	if n not in HarborPuzzle.SIZES:
		push_warning("Harbor: unsupported board size %d" % n)
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	for attempt in 128:
		if cancelled.is_valid() and cancelled.call():
			return null
		var puzzle := _place_fleet(n, rng)
		if puzzle and puzzle.solve_unique():
			return puzzle
	push_warning("Harbor: exhausted fleet placements; using the verified example")
	return example(n)


static func _place_fleet(n: int, rng: RandomNumberGenerator) -> HarborPuzzle:
	var puzzle := HarborPuzzle.new(n, [], {}, [])
	puzzle.targets.resize(n * 2)
	var blocked := 0
	var occupied := 0
	var ends: Array[Vector2i] = []
	for length in puzzle.fleet:
		var placements: Array[Vector2i] = []
		for step: int in [1, n]:
			for start in n * n:
				var end := start + step * (length - 1)
				if end >= n * n or (step == 1 and end / n != start / n):
					continue
				var fits := true
				for k in length:
					if blocked & (1 << (start + step * k)):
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
			occupied |= 1 << i
			for y in range(maxi(0, row - 1), mini(n, row + 2)):
				for x in range(maxi(0, col - 1), mini(n, col + 2)):
					blocked |= 1 << (y * n + x)
	var bow_count := 1 if n == 5 else 2
	for k in bow_count:
		var bow: Vector2i = ends.pop_at(rng.randi_range(0, ends.size() - 1))
		puzzle.bows[bow.x] = bow.y
	var sea: Array[int] = []
	for i in n * n:
		if (occupied & (1 << i)) == 0:
			sea.append(i)
	for k in bow_count + 1:
		puzzle.water.append(sea.pop_at(rng.randi_range(0, sea.size() - 1)))
	return puzzle


static func example(n: int) -> HarborPuzzle:
	var puzzle: HarborPuzzle
	if n == 5:
		puzzle = HarborPuzzle.new(5, [3, 0, 2, 1, 1, 2, 1, 2, 1, 1], {1: 1}, [4, 12])
	elif n == 7:
		puzzle = HarborPuzzle.new(7, [3, 2, 4, 1, 2, 2, 1, 5, 1, 1, 3, 1, 1, 3],
				{16: 1, 20: -7}, [4, 23, 43])
	if not puzzle or not puzzle.solve_unique():
		push_error("Harbor: invalid example")
		return null
	return puzzle
