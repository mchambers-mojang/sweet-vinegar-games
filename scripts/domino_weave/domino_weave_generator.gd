class_name DominoWeaveGenerator
extends RefCounted

## Plant interlocking pieces, merging clues only while the puzzle still has
## a complete forced-move trace. No scene tree or global RNG.
const Solver := preload("res://scripts/domino_weave/domino_weave_solver.gd")
const Clue := Solver.Clue
const ATTEMPTS := 64

var _rng := RandomNumberGenerator.new()
var _tray: Array[Vector2i] = []
var _answer: Array[Vector2i] = []
var _edges: Array[Vector2i] = []
var _board: int
var _pips := PackedInt32Array()
var _partner := PackedInt32Array()
var _solver: Solver
var _cancel: Callable
var _clues: Array[Clue] = []
var _steps: Array[Dictionary] = []


func generate(count: int, puzzle_seed: int, cancel := Callable(), legacy := false) -> DominoWeaveLogic:
	assert(count >= DominoWeaveLogic.MIN_TILES and count <= DominoWeaveLogic.MAX_TILES)
	_rng.seed = puzzle_seed
	_cancel = cancel
	var best: DominoWeaveLogic
	var pacing := SolvePacing.new(3)
	for attempt in ATTEMPTS:
		if _stopped():
			break
		if not _plant(count):
			continue
		_solver = Solver.new(_board, _tray, _cancel)
		# Merging clues cannot rescue a board that stalls with every face revealed.
		_clues = []
		for cell in Solver.AREA:
			if _pips[cell] >= 0:
				_clues.append(Clue.new([cell], "sum", _pips[cell]))
		if not _deducible():
			continue
		_partition()
		if _stopped() or _linked_squares() < count or not _relax() or not _challenging():
			continue
		if _solver.count_solutions(_clues) != 1 or _solver.solutions[0] != _answer or _stopped():
			continue
		if legacy:
			return DominoWeaveLogic.new(_board, _tray, _clues, _steps)
		var decisions := SolvePacing.ranked_positions(_steps, Solver.RANK_SQUARE)
		if pacing.improves(SolvePacing.penalty(count, decisions, ceili(count / 2.0), 3)):
			best = DominoWeaveLogic.new(_board, _tray, _clues, _steps)
		if pacing.finished():
			break
	return null if _stopped() else best


func _deducible() -> bool:
	var trace := _solver.deduce(_clues)
	if trace.size() != _tray.size():
		return false
	_steps = trace
	return true


## At least a third of placements must need more than a single-square
## deduction. Larger trays also require more short chains of reasoning.
func _challenging() -> bool:
	var direct := 0
	var chains := 0
	for step in _steps:
		if step.rank == Solver.RANK_SQUARE:
			direct += 1
		elif step.rank == Solver.RANK_CHAIN:
			chains += 1
	var min_chains := 1 + (_tray.size() - DominoWeaveLogic.MIN_TILES) / 2
	return direct * 3 <= _tray.size() * 2 and chains >= min_chains


func _stopped() -> bool:
	return _cancel.is_valid() and _cancel.call()


func _shuffle(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp: Variant = items[i]
		items[i] = items[j]
		items[j] = tmp


func _plant(count: int) -> bool:
	_edges.clear()
	var area := Solver.WIDTH * Solver.rows(count)
	for a in area:
		for b: int in [a + 1, a + Solver.WIDTH]:
			if b < area and Solver.neighbors(1 << a) & (1 << b):
				_edges.append(Vector2i(a, b))
	_board = 0
	_answer = []
	for i in count:
		var choices: Array[Vector2i] = []
		var tips: Array[Vector2i] = []
		var adjacent := Solver.neighbors(_board)
		for edge in _edges:
			var mask := (1 << edge.x) | (1 << edge.y)
			if not (mask & _board) and (not _board or mask & adjacent):
				choices.append(edge)
				# Favor extensions over loops with interchangeable pairings.
				if (mask & adjacent) != mask:
					tips.append(edge)
		if not tips.is_empty():
			choices = tips
		if choices.is_empty():
			return false
		var chosen := choices[_rng.randi_range(0, choices.size() - 1)]
		_answer.append(chosen)
		_board |= (1 << chosen.x) | (1 << chosen.y)

	var stock: Array[Vector2i] = []
	for low in 7:
		for high in range(low, 7):
			stock.append(Vector2i(low, high))
	_shuffle(stock)
	_shuffle(_answer)
	_tray = stock.slice(0, count)
	_pips.resize(Solver.AREA)
	_pips.fill(-1)
	_partner.resize(Solver.AREA)
	for slot in count:
		var edge := _answer[slot]
		if _tray[slot].x != _tray[slot].y and _rng.randi_range(0, 1):
			edge = Vector2i(edge.y, edge.x)
			_answer[slot] = edge
		_pips[edge.x] = _tray[slot].x
		_pips[edge.y] = _tray[slot].y
		_partner[edge.x] = edge.y
		_partner[edge.y] = edge.x
	return true


## A non-double enclosed by a single region can always be flipped. Weave
## regions across tile seams instead, joining up to three different tiles.
func _partition() -> void:
	var regions: Array[Clue] = []
	regions.resize(Solver.AREA)
	for clue in _clues:
		regions[clue.cells[0]] = clue
	_shuffle(_edges)
	for edge in _edges:
		if _stopped():
			return
		var a := regions[edge.x]
		var b := regions[edge.y]
		if not a or not b or a == b or a.cells.size() + b.cells.size() > 3:
			continue
		if a.cells.size() > 1:
			var tmp := a
			a = b
			b = tmp
		var cell := a.cells[0]
		if _partner[cell] in b.cells:
			continue
		_clues.erase(a)
		b.cells.append(cell)
		b.target += a.target
		if _deducible():
			regions[cell] = b
		else:
			b.cells.pop_back()
			b.target -= a.target
			_clues.append(a)


func _relax() -> bool:
	_shuffle(_clues)
	# Loosen singletons first so we can reject giveaway-heavy boards early.
	_clues.sort_custom(func(a: Clue, b: Clue) -> bool: return a.cells.size() < b.cells.size())
	var givens := 0
	var has_free := false
	for i in _clues.size():
		if _stopped():
			return false
		var sum_clue := _clues[i]
		var cells := sum_clue.cells
		var total := sum_clue.target
		var maximum := cells.size() * 6
		var options: Array[Clue] = []
		# Even at the extremes, leave at least two possible totals.
		if total < maximum - 1:
			options.append(Clue.new(cells, "less", maxi(2, total + 1)))
		if 1 < total:
			options.append(Clue.new(cells, "more", mini(maximum - 2, total - 1)))
		if not has_free and (cells.size() == 1 or _linked_squares() - cells.size() >= _tray.size()):
			options.append(Clue.new(cells, "free"))
		_shuffle(options)
		if cells.size() > 1:
			var values := {}
			for cell in cells:
				values[_pips[cell]] = true
			if values.size() == 1:
				options.push_front(Clue.new(cells, "same"))
			elif values.size() == cells.size():
				options.push_front(Clue.new(cells, "distinct"))
		for option in options:
			_clues[i] = option
			if _deducible():
				has_free = has_free or option.kind == "free"
				break
			_clues[i] = sum_clue
			if _stopped():
				break
		# A zero or maximum sum gives away every face in the region.
		if _clues[i] == sum_clue and (cells.size() == 1 or total == 0 or total == maximum):
			givens += cells.size()
			if givens > _tray.size() / 3:
				return false
	return true


func _linked_squares() -> int:
	var linked := 0
	for clue in _clues:
		if clue.kind != "free" and clue.cells.size() > 1:
			linked += clue.cells.size()
	return linked
