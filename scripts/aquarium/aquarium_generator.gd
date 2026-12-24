class_name AquariumGenerator
extends RefCounted


static func generate(size: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> Dictionary:
	if not AquariumLogic.TANK_COUNTS.has(size):
		push_error("Aquarium: unsupported size %d" % size)
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	var tank_count: int = AquariumLogic.TANK_COUNTS[size]
	var advanced := size >= 9
	var adjacent: Array[Array] = []
	for cell in size * size:
		adjacent.append(AquariumLogic.neighbors(cell, size))
	for _attempt in 100:
		if cancel_check.is_valid() and cancel_check.call():
			return {}
		var tanks := _partition(size, tank_count, rng, adjacent)
		if tanks.is_empty():
			continue
		var empty: Array[int] = []
		var tops: Array[int] = []
		for tank in tank_count:
			tops.append(tanks.find(tank) / size)
			empty.append(tanks.rfind(tank) / size + 1)

		var board := AquariumLogic.new()
		board.size = size
		board.tanks = tanks
		# Try more waterlines on the same layout before rebuilding a large grid.
		for _trial in (64 if advanced else 12):
			if cancel_check.is_valid() and cancel_check.call():
				return {}
			var partial := 0
			board.levels.clear()
			for tank in tank_count:
				var level := rng.randi_range(tops[tank], empty[tank])
				board.levels.append(level)
				if level > tops[tank] and level < empty[tank]:
					partial += 1
			if partial < tank_count / 2:
				continue
			var wet := board.recount()
			if wet < size * size / 3 or wet > size * size * 2 / 3:
				continue
			if advanced and (0 in board.row_counts or size in board.row_counts
					or 0 in board.column_counts or size in board.column_counts):
				continue
			board.row_targets = board.row_counts.duplicate()
			board.column_targets = board.column_counts.duplicate()
			var solutions := AquariumSolver.solve(board, cancel_check)
			if cancel_check.is_valid() and cancel_check.call():
				return {}
			if solutions.size() == 1:
				board.levels = empty
				return board.board_state()
	push_error("Aquarium: could not generate a unique %dx%d puzzle (seed %d)" % [size, size, puzzle_seed])
	return {}


## Seed each tank with a bend. Leave its missing corner to a different tank
## so even the last growth step cannot turn it into a rectangle.
static func _partition(n: int, count: int, rng: RandomNumberGenerator, adjacent: Array[Array]) -> Array[int]:
	var tanks: Array[int] = []
	var notches: Array[int] = []
	tanks.resize(n * n)
	tanks.fill(-1)
	for tank in count:
		var placed := false
		for _attempt in 64:
			var start := rng.randi_range(0, n - 2) * n + rng.randi_range(0, n - 2)
			var cells: Array[int] = [start, start + 1, start + n, start + n + 1]
			var notch: int = cells.pop_at(rng.randi_range(0, 3))
			# A missing board corner would have no neighbor outside this bend.
			# Keep the original seed sequence for Quick and Classic.
			if n >= 9 and adjacent[notch].size() == 2:
				continue
			if tanks[cells[0]] == -1 and tanks[cells[1]] == -1 and tanks[cells[2]] == -1:
				notches.append(notch)
				for cell in cells:
					tanks[cell] = tank
				placed = true
				break
		if not placed:
			return []
	var unclaimed: Array[int] = []
	for cell in tanks.size():
		if tanks[cell] == -1:
			unclaimed.append(cell)
	while not unclaimed.is_empty():
		var edges: Array[Vector2i] = []
		for cell in unclaimed:
			for neighbor: int in adjacent[cell]:
				var tank := tanks[neighbor]
				if tank != -1 and notches[tank] != cell:
					edges.append(Vector2i(cell, tank))
		if edges.is_empty():
			return []
		var edge := edges[rng.randi_range(0, edges.size() - 1)]
		tanks[edge.x] = edge.y
		unclaimed.erase(edge.x)
	return tanks
