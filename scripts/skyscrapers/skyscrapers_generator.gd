class_name SkyscrapersGenerator
extends RefCounted

const ATTEMPTS := 20


static func generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> SkyscrapersLogic:
	if tier < 0 or tier >= SkyscrapersLogic.SIZES.size():
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	var game := SkyscrapersLogic.new(SkyscrapersLogic.SIZES[tier])
	var solver := SkyscrapersLogic.Solver.new(game)
	var min_clues := 12 if tier <= 1 else 14
	for attempt in ATTEMPTS + 1:
		if cancel_check.is_valid() and cancel_check.call():
			return null
		var answer: Array[int] = []
		if attempt == ATTEMPTS:
			# Ascending rotations are forced by the top and left sightlines.
			for i in game.n * game.n:
				answer.append((i / game.n + i % game.n) % game.n + 1)
		else:
			answer = _latin_square(game.n, solver.rows, rng)
		var start: Array[int] = []
		start.resize(answer.size())
		if tier == 0:
			var cells := range(answer.size())
			_shuffle(cells, rng)
			start[cells[0]] = answer[cells[0]]
			start[cells[1]] = answer[cells[1]]
		for i in game.lines.size():
			var highest := 0
			game.clues[i] = 0
			for cell: int in game.lines[i]:
				if answer[cell] > highest:
					highest = answer[cell]
					game.clues[i] += 1
		if solver.solve(start).is_empty():
			continue
		var order := range(game.clues.size())
		_shuffle(order, rng)
		var remaining := order.size()
		for i: int in order:
			if cancel_check.is_valid() and cancel_check.call():
				return null
			if remaining <= min_clues:
				break
			var clue := game.clues[i]
			game.clues[i] = 0
			if solver.solve(start).is_empty():
				game.clues[i] = clue
			else:
				remaining -= 1
		if cancel_check.is_valid() and cancel_check.call():
			return null
		game.configure(tier, start, answer)
		return game
	return null


static func _latin_square(n: int, rows: Array[Array], rng: RandomNumberGenerator) -> Array[int]:
	# Any Latin rectangle extends to a square. Choose among all rows still
	# compatible with the columns, rather than permuting a single template.
	var used: Array[int] = []
	used.resize(n)
	var grid: Array[int] = []
	for i in n:
		var choices: Array[Array] = []
		for row in rows:
			var fits := true
			for x in n:
				if used[x] & (1 << row[x]):
					fits = false
					break
			if fits:
				choices.append(row)
		var next := choices[rng.randi_range(0, choices.size() - 1)]
		for x in n:
			used[x] |= 1 << next[x]
			grid.append(next[x])
	return grid


static func _shuffle(items: Array, rng: RandomNumberGenerator) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var previous: int = items[i]
		items[i] = items[j]
		items[j] = previous
