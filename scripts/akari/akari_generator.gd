class_name AkariGenerator
extends RefCounted

enum Pattern { HALF_TURN, QUARTER_TURN, MIRROR, SCATTER }


## Only accept puzzles with a complete, guess-free proof, including after
## removing redundant numbers. A fixed attempt cap keeps generation bounded.
static func generate(grid_size: int, puzzle_seed: int, cancelled := Callable(), legacy := false) -> AkariPuzzle:
	assert(grid_size in AkariPuzzle.SIZES)
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	if grid_size > 9:
		return _large(grid_size, rng, cancelled, legacy)

	var best: AkariPuzzle
	var pacing := SolvePacing.new(8)
	for attempt in (40 if legacy else 96):
		if cancelled.is_valid() and cancelled.call():
			return null
		var puzzle := _candidate(grid_size, rng, cancelled)
		if puzzle == null:
			continue
		if legacy:
			return puzzle
		if pacing.improves(_reasoning_profile(puzzle).penalty):
			best = puzzle
		if pacing.finished():
			break
	if cancelled.is_valid() and cancelled.call():
		return null
	if best != null:
		return best
	# Vetted first-attempt seeds; this path still verifies the proof.
	rng.seed = {5: 0, 7: 10, 9: 5}[grid_size]
	return _candidate(grid_size, rng, cancelled)


static func _large(n: int, rng: RandomNumberGenerator, cancelled: Callable, legacy: bool) -> AkariPuzzle:
	# Choose a style once so easier-to-generate shapes don't dominate the rotation.
	var pattern := rng.randi_range(0, Pattern.size() - 1)
	var prefer_beams := rng.randi_range(0, 1) == 1
	var best: AkariPuzzle
	var best_score := -1
	var best_penalty := 0
	var proved := 0
	for attempt in 128:
		if cancelled.is_valid() and cancelled.call():
			return null
		var puzzle := _candidate(n, rng, cancelled, pattern)
		if puzzle == null:
			continue
		var profile := _reasoning_profile(puzzle, prefer_beams)
		var score: int = profile.variety
		var penalty: int = 0 if legacy else profile.penalty
		if best == null or penalty < best_penalty or (penalty == best_penalty and score > best_score):
			best = puzzle
			best_score = score
			best_penalty = penalty
		proved += 1
		if proved == 3:
			break
	if cancelled.is_valid() and cancelled.call():
		return null
	if best != null:
		return best

	# A bounded, seed-specific rescue: progressively split sight lines. At
	# odd widths the even indices form one checkerboard color, so blocking
	# all of them would leave only forced singletons.
	var order := _shuffled(n * n, rng)
	var tiles := _walls(n, order, Pattern.SCATTER, n * n / 4)
	for i: int in order:
		if cancelled.is_valid() and cancelled.call():
			return null
		if i % 2 != 0 or tiles[i] != AkariPuzzle.OPEN:
			continue
		tiles[i] = AkariPuzzle.WALL
		var puzzle := _prove(n, tiles.duplicate(), order, cancelled, true)
		if puzzle != null:
			return puzzle
	return null


## Count a distant sole light source or a wall forced by earlier exclusions.
## Keep the original per-bulb variety score as a tiebreaker on large boards.
static func _reasoning_profile(puzzle: AkariPuzzle, prefer_beams := false) -> Dictionary:
	var steps := puzzle.solve_steps()
	var decisions := PackedInt32Array()
	var beams := 0
	var walls := 0
	for i in steps.size():
		var step := steps[i]
		if step.clue == AkariPuzzle.OPEN:
			var offset := absi(step.cell - step.source)
			if offset <= 1 or offset == puzzle.size:
				continue
			beams += 1
		elif step.clue < puzzle.sources[step.source].size():
			walls += 1
		else:
			continue
		# The solver places all bulbs forced by one wall together.
		if i == 0 or steps[i - 1].source != step.source:
			decisions.append(i)
	return {
		"variety": mini(beams, walls) + (beams if prefer_beams else walls),
		"penalty": SolvePacing.penalty(steps.size(), decisions, puzzle.size / 2, puzzle.size / 2),
	}


static func _shuffled(count: int, rng: RandomNumberGenerator) -> Array:
	var order := range(count)
	for i in range(count - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: int = order[i]
		order[i] = order[j]
		order[j] = tmp
	return order


static func _candidate(n: int, rng: RandomNumberGenerator, cancelled: Callable,
		pattern: int = Pattern.HALF_TURN) -> AkariPuzzle:
	var count := n * n
	var order := _shuffled(count, rng)
	var walls := roundi(count * 0.14) * 2 if n <= 9 else rng.randi_range(count / 4, count / 3)
	return _prove(n, _walls(n, order, pattern, walls), order, cancelled)


static func _walls(n: int, order: Array, pattern: int, remaining: int) -> PackedInt32Array:
	var count := n * n
	var tiles := PackedInt32Array()
	tiles.resize(count)
	tiles.fill(AkariPuzzle.OPEN)
	for i: int in order:
		if i == count / 2 or tiles[i] == AkariPuzzle.WALL:
			continue
		tiles[i] = AkariPuzzle.WALL
		remaining -= 1
		if pattern == Pattern.MIRROR:
			var mirror := i + n - 1 - 2 * (i % n)
			if mirror != i:
				tiles[mirror] = AkariPuzzle.WALL
				remaining -= 1
		elif pattern == Pattern.HALF_TURN or pattern == Pattern.QUARTER_TURN:
			tiles[count - 1 - i] = AkariPuzzle.WALL
			remaining -= 1
			if pattern == Pattern.QUARTER_TURN:
				var rotated := (i % n) * n + n - 1 - i / n
				tiles[rotated] = AkariPuzzle.WALL
				tiles[count - 1 - rotated] = AkariPuzzle.WALL
				remaining -= 2
		if remaining <= 0:
			break
	return tiles


static func _prove(grid_size: int, tiles: PackedInt32Array, order: Array,
		cancelled: Callable, allow_isolated := false) -> AkariPuzzle:
	# Greedily placing a bulb on each still-dark tile guarantees coverage
	# without collisions. Derive the wall numbers from that valid solution.
	var puzzle := AkariPuzzle.new(grid_size, tiles)
	var count := tiles.size()
	var lit := PackedByteArray()
	lit.resize(count)
	var bulbs := PackedByteArray()
	bulbs.resize(count)
	for i: int in order:
		if tiles[i] != AkariPuzzle.OPEN or lit[i]:
			continue
		if not allow_isolated and puzzle.sources[i].size() == 1:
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
		if cancelled.is_valid() and cancelled.call():
			return null
		var clue := tiles[i]
		tiles[i] = AkariPuzzle.WALL
		if puzzle.solve().is_empty():
			tiles[i] = clue
		else:
			clue_count -= 1
	return puzzle
