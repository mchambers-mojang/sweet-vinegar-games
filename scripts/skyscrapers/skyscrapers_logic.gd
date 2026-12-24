class_name SkyscrapersLogic
extends DeductionPuzzle

enum Sight { OPEN, MET, CONFLICT }

var n: int
# Top, right, bottom, left. Each side is indexed left-to-right or top-to-bottom.
var clues: Array[int] = []
var lines: Array[Array] = []


func _init(width: int) -> void:
	n = width
	clues.resize(4 * n)
	for i in n:
		lines.append(range(i, n * n, n))
	for i in n:
		lines.append(range((i + 1) * n - 1, i * n - 1, -1))
	for i in 2 * n:
		var opposite := lines[i].duplicate()
		opposite.reverse()
		lines.append(opposite)


func puzzle_data() -> Dictionary:
	return {"clues": clues.duplicate(), "givens": initial.duplicate()}


static func from_puzzle(data: Dictionary, level: int) -> SkyscrapersLogic:
	if level not in [0, 1] or data.size() != 2 or not data.get("clues") is Array or not data.get("givens") is Array:
		return null
	var width := level + 4
	if data.clues.size() != 4 * width or data.givens.size() != width * width:
		return null
	var game := SkyscrapersLogic.new(width)
	for i in game.clues.size():
		if not in_range(data.clues[i], 0, width):
			return null
		game.clues[i] = int(data.clues[i])
	var start: Array[int] = []
	for height in data.givens:
		if not in_range(height, 0, width):
			return null
		start.append(int(height))
	if start.size() - start.count(0) != (2 if level == 0 else 0):
		return null
	var answer := Solver.new(game).solve(start, true)
	if answer.is_empty():
		return null
	game.configure(level, start, answer)
	return game


func can_set(index: int, value: int) -> bool:
	return value >= 0 and value <= n and super.can_set(index, value) and initial[index] == 0


func is_repeated(index: int) -> bool:
	var height := values[index]
	if height == 0:
		return false
	for line: int in [index % n, n + index / n]:
		for cell: int in lines[line]:
			if cell != index and values[cell] == height:
				return true
	return false


func sight(index: int) -> Sight:
	var clue := clues[index]
	if clue == 0:
		return Sight.OPEN
	var tallest := 0
	var seen := 0
	for cell: int in lines[index]:
		var height := values[cell]
		if height == 0:
			return Sight.OPEN
		if height > tallest:
			tallest = height
			seen += 1
			if seen > clue:
				return Sight.CONFLICT
			if height == n:
				break
	return Sight.MET if seen == clue else Sight.CONFLICT


func status_text() -> String:
	if solved():
		return "All towers in place!"
	if values == initial:
		return "Use 1–%d once per row and column. Arrows count visible towers." % n
	for i in values.size():
		if is_repeated(i):
			return "Marked towers repeat a height in a row or column."
	for i in clues.size():
		if sight(i) == Sight.CONFLICT:
			return "A circled clue sees the wrong number of towers."
	return "Select a square, then tap or type 1 to %d." % n


func hint() -> Vector2i:
	var step := super.hint()
	if step.x < 0 or values[step.x] != 0:
		return step
	# Start with a direct deduction when there are no mistakes to correct.
	for i in clues.size():
		var first: int = lines[i][0]
		if clues[i] == 1 and not values[first]:
			return Vector2i(first, n)
	return step


## Each line is a permutation, filtered by its two clues. Pack one bit per
## possible height per position (25 bits at most) so intersecting a line with
## all its crossing constraints takes one mask comparison per permutation.
class Solver:
	var rows: Array[Array] = []
	var _game: SkyscrapersLogic
	var _n: int
	var _options: Array[Array] = []

	func _init(game: SkyscrapersLogic) -> void:
		_game = game
		_n = game.n
		for i in (_n + 1) * (_n + 1):
			_options.append([])
		_index_rows([])

	func _index_rows(row: Array[int]) -> void:
		if row.size() < _n:
			for height in range(1, _n + 1):
				if height not in row:
					row.append(height)
					_index_rows(row)
					row.pop_back()
			return
		rows.append(row.duplicate())
		var pattern := 0
		var front := 0
		var back := 0
		var high_front := 0
		var high_back := 0
		for i in _n:
			pattern |= 1 << (i * _n + row[i] - 1)
			if row[i] > high_front:
				high_front = row[i]
				front += 1
			if row[-1 - i] > high_back:
				high_back = row[-1 - i]
				back += 1
		for a: int in [0, front]:
			for b: int in [0, back]:
				_options[a * (_n + 1) + b].append(pattern)

	func solve(start: Array[int], allow_search := false) -> Array[int]:
		var cells: Array[int] = []
		for height in start:
			cells.append((1 << _n) - 1 if height == 0 else 1 << (height - 1))
		var choices: Array[Array] = []
		for i in 2 * _n:
			var pair := _game.clues[i] * (_n + 1) + _game.clues[i + 2 * _n]
			choices.append(_options[pair])
		var answers: Array[Array] = []
		_search(cells, choices, allow_search, answers)
		if answers.size() == 1:
			return answers[0]
		return []

	func _search(cells: Array[int], choices: Array[Array], allow_search: bool, answers: Array[Array]) -> void:
		var changed := true
		while changed:
			changed = false
			for i in choices.size():
				var line := _game.lines[i]
				var allowed := 0
				for j in _n:
					allowed |= cells[line[j]] << (j * _n)
				var matching := 0
				for pattern: int in choices[i]:
					if (pattern & allowed) == pattern:
						matching |= pattern
				if matching == 0:
					return
				if matching != allowed:
					changed = true
					for j in _n:
						cells[line[j]] = (matching >> (j * _n)) & ((1 << _n) - 1)

		var answer: Array[int] = []
		for i in cells.size():
			var mask := cells[i]
			if mask & (mask - 1):
				# Generation requires a deduction-only proof. For imported clues,
				# also accept a unique solution requiring search; stop at two.
				if not allow_search:
					return
				for h in _n:
					if mask & (1 << h):
						var branch := cells.duplicate()
						branch[i] = 1 << h
						_search(branch, choices, true, answers)
						if answers.size() > 1:
							return
				return
			for h in _n:
				if mask == (1 << h):
					answer.append(h + 1)
					break
		answers.append(answer)
