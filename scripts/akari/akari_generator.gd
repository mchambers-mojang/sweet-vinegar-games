class_name AkariGenerator
extends RefCounted

## Only accept puzzles with a complete, guess-free proof, including after
## removing redundant numbers. A fixed attempt cap keeps generation bounded.
static func generate(grid_size: int, puzzle_seed: int, cancelled := Callable()) -> AkariPuzzle:
	assert(grid_size in AkariPuzzle.SIZES)
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	for attempt in 40:
		if cancelled.is_valid() and cancelled.call():
			return null
		var puzzle := _candidate(grid_size, rng)
		if puzzle != null:
			return puzzle
	# Vetted first-attempt seeds; this path still verifies the proof.
	rng.seed = {5: 0, 7: 10, 9: 5}[grid_size]
	return _candidate(grid_size, rng)


static func _candidate(grid_size: int, rng: RandomNumberGenerator) -> AkariPuzzle:
	var count := grid_size * grid_size
	var order := range(count)
	for i in range(count - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: int = order[i]
		order[i] = order[j]
		order[j] = tmp

	# Mirror each wall through the center, leaving the center itself open.
	var tiles := PackedInt32Array()
	tiles.resize(count)
	tiles.fill(AkariPuzzle.OPEN)
	var pairs := roundi(count * 0.14)
	for i: int in order:
		if i == count / 2 or tiles[i] == AkariPuzzle.WALL:
			continue
		tiles[i] = AkariPuzzle.WALL
		tiles[count - 1 - i] = AkariPuzzle.WALL
		pairs -= 1
		if pairs == 0:
			break

	# Greedily placing a bulb on each still-dark tile guarantees coverage
	# without collisions. Derive the wall numbers from that valid solution.
	var puzzle := AkariPuzzle.new(grid_size, tiles)
	var lit := PackedByteArray()
	lit.resize(count)
	var bulbs := PackedByteArray()
	bulbs.resize(count)
	for i: int in order:
		if tiles[i] != AkariPuzzle.OPEN or lit[i]:
			continue
		if puzzle.sources[i].size() == 1:
			return null
		bulbs[i] = 1
		for cell in puzzle.sources[i]:
			lit[cell] = 1
	for i in count:
		if tiles[i] != AkariPuzzle.WALL or puzzle.sources[i].is_empty():
			continue
		tiles[i] = 0
		for cell in puzzle.sources[i]:
			tiles[i] += bulbs[cell]
	if puzzle.solve().is_empty():
		return null

	var clue_count := count - tiles.count(AkariPuzzle.OPEN) - tiles.count(AkariPuzzle.WALL)
	for i: int in order:
		if clue_count <= grid_size:
			break
		if tiles[i] < 0:
			continue
		var clue := tiles[i]
		tiles[i] = AkariPuzzle.WALL
		if puzzle.solve().is_empty():
			tiles[i] = clue
		else:
			clue_count -= 1
	return puzzle
