class_name AquariumGenerator
extends RefCounted


static func generate(size: int, puzzle_seed: int) -> Dictionary:
	if not AquariumLogic.TANK_COUNTS.has(size):
		push_error("Aquarium: unsupported size %d" % size)
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	var tank_count: int = AquariumLogic.TANK_COUNTS[size]
	for _attempt in 100:
		var tanks := _partition(size, tank_count, rng)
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
		for _trial in 12:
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
			board.row_targets = board.row_counts.duplicate()
			board.column_targets = board.column_counts.duplicate()
			if AquariumSolver.solve(board).size() == 1:
				board.levels = empty
				return board.board_state()
	push_error("Aquarium: could not generate a unique %dx%d puzzle (seed %d)" % [size, size, puzzle_seed])
	return {}


## Seed each tank with a bend. Leave its missing corner to a different tank
## so even the last growth step cannot turn it into a rectangle.
static func _partition(n: int, count: int, rng: RandomNumberGenerator) -> Array[int]:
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
			if tanks[cells[0]] == -1 and tanks[cells[1]] == -1 and tanks[cells[2]] == -1:
				notches.append(notch)
				for cell in cells:
					tanks[cell] = tank
				placed = true
				break
		if not placed:
			return []
	while tanks.has(-1):
		var edges: Array[Vector2i] = []
		for cell in tanks.size():
			if tanks[cell] != -1:
				continue
			for neighbor in AquariumLogic.neighbors(cell, n):
				var tank := tanks[neighbor]
				if tank != -1 and notches[tank] != cell:
					edges.append(Vector2i(cell, tank))
		if edges.is_empty():
			return []
		var edge := edges[rng.randi_range(0, edges.size() - 1)]
		tanks[edge.x] = edge.y
	return tanks
