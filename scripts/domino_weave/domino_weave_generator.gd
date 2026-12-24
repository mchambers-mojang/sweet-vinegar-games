class_name DominoWeaveGenerator
extends RefCounted

## Plant interlocking pieces and regions, then use competing solutions to
## decide where information is missing. No scene tree or global RNG.
const Solver := preload("res://scripts/domino_weave/domino_weave_solver.gd")
const Clue := Solver.Clue
const ATTEMPTS := 32

var _rng := RandomNumberGenerator.new()
var _tray: Array[Vector2i] = []
var _answer: Array[Vector2i] = []
var _edges: Array[Vector2i] = []
var _board: int
var _pips := PackedInt32Array()
var _owner := PackedInt32Array()
var _solver: Solver
var _cancel: Callable
var _clues: Array[Clue] = []
var _steps: Array[Dictionary] = []
var _repairs: int


func generate(count: int, puzzle_seed: int, cancel := Callable()) -> DominoWeaveLogic:
	assert(DominoWeaveLogic.SIZE_NAMES.has(count))
	_rng.seed = puzzle_seed
	_cancel = cancel
	for attempt in ATTEMPTS:
		if _stopped():
			break
		if not _plant(count):
			continue
		_solver = Solver.new(_board, _tray, _cancel)
		# Reject alternative pairings even with every face revealed.
		_clues = []
		for cell in Solver.AREA:
			if _pips[cell] >= 0:
				_clues.append(Clue.new([cell], "sum", _pips[cell]))
		if _solver.count_solutions(_clues) != 1:
			continue
		_partition()
		if not _refine():
			continue
		_relax()
		if _too_many_givens() or _solver.count_solutions(_clues) != 1:
			continue
		if not _stopped() and _solver.solutions[0] == _answer:
			return DominoWeaveLogic.new(_board, _tray, _clues, _steps)
	return null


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
	for a in Solver.AREA:
		for b: int in [a + 1, a + Solver.WIDTH]:
			if b < Solver.AREA and Solver.neighbors(1 << a) & (1 << b):
				_edges.append(Vector2i(a, b))
	_board = 0
	_answer = []
	for i in count:
		var choices: Array[Vector2i] = []
		var adjacent := Solver.neighbors(_board)
		for edge in _edges:
			var mask := (1 << edge.x) | (1 << edge.y)
			if not (mask & _board) and (not _board or mask & adjacent):
				choices.append(edge)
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
	_owner.resize(Solver.AREA)
	_owner.fill(-1)
	for slot in count:
		var edge := _answer[slot]
		if _tray[slot].x != _tray[slot].y and _rng.randi_range(0, 1):
			edge = Vector2i(edge.y, edge.x)
			_answer[slot] = edge
		_pips[edge.x] = _tray[slot].x
		_pips[edge.y] = _tray[slot].y
		_owner[edge.x] = slot
		_owner[edge.y] = slot
	return true


## A non-double enclosed by a single region can always be flipped. Weave
## regions across tile seams instead, growing unmatched squares into pairs.
func _partition() -> void:
	_clues = []
	_shuffle(_edges)
	var left := _board
	for edge in _edges:
		var mask := (1 << edge.x) | (1 << edge.y)
		if (left & mask) == mask and _owner[edge.x] != _owner[edge.y]:
			_clues.append(Clue.new([edge.x, edge.y], "sum", _pips[edge.x] + _pips[edge.y]))
			left ^= mask
	for cell in Solver.AREA:
		if not (left & (1 << cell)):
			continue
		var adjacent := Solver.neighbors(1 << cell)
		var joined := false
		for clue in _clues:
			if clue.cells.size() != 2:
				continue
			var a := clue.cells[0]
			var b := clue.cells[1]
			if _owner[cell] == _owner[a] or _owner[cell] == _owner[b]:
				continue
			if adjacent & ((1 << a) | (1 << b)):
				clue.cells.append(cell)
				clue.target += _pips[cell]
				joined = true
				break
		if not joined:
			_clues.append(Clue.new([cell], "sum", _pips[cell]))


func _refine() -> bool:
	_repairs = 0
	while not _stopped():
		# Splitting and relaxing clues can only reduce the number of linked squares.
		if _linked_squares() < _tray.size():
			return false
		var count := _solver.count_solutions(_clues)
		if count < 1:
			return false
		var candidates := 0
		if count == 2:
			var other: Array = _solver.solutions[1] if _solver.solutions[0] == _answer else _solver.solutions[0]
			for slot in _tray.size():
				var pair: Vector2i = other[slot]
				if _pips[pair.x] != _tray[slot].x:
					candidates |= 1 << pair.x
				if _pips[pair.y] != _tray[slot].y:
					candidates |= 1 << pair.y
		else:
			_steps = _solver.deduce(_clues)
			if _steps.size() == _tray.size():
				return true
			candidates = _board
			for step in _steps:
				candidates &= ~((1 << step.cells.x) | (1 << step.cells.y))
		if _repairs >= _tray.size() / 2 or not _split(candidates):
			return false
		_repairs += 1
	return false


## Split off a differing endpoint. Two exact subtotals imply the old sum,
## so a repair cannot bring back an alternative previously ruled out.
func _split(candidates: int) -> bool:
	for size in [3, 2]:
		for clue in _clues:
			if clue.cells.size() != size:
				continue
			for cell in clue.cells:
				if not (candidates & (1 << cell)):
					continue
				var rest := clue.cells.duplicate()
				rest.erase(cell)
				if size == 3 and not (Solver.neighbors(1 << rest[0]) & (1 << rest[1])):
					continue
				clue.cells = rest
				clue.target -= _pips[cell]
				_clues.append(Clue.new([cell], "sum", _pips[cell]))
				return true
	return false


func _relax() -> void:
	_shuffle(_clues)
	var has_free := false
	for i in _clues.size():
		if _stopped():
			return
		var sum_clue := _clues[i]
		var cells := sum_clue.cells
		var total := sum_clue.target
		var options: Array[Clue] = []
		if 0 < total and total < cells.size() * 6 - 1:
			options.append(Clue.new(cells, "less", total + 1))
		if 1 < total and total < cells.size() * 6:
			options.append(Clue.new(cells, "more", total - 1))
		if not has_free and (cells.size() == 1 or _linked_squares() - cells.size() >= _tray.size()):
			options.append(Clue.new(cells, "free"))
		if cells.size() > 1:
			var values := {}
			for cell in cells:
				values[_pips[cell]] = true
			if values.size() == 1:
				options.append(Clue.new(cells, "same"))
			elif values.size() == cells.size():
				options.append(Clue.new(cells, "distinct"))
		if options.is_empty():
			continue
		_shuffle(options)
		_clues[i] = options[0]
		var trace := _solver.deduce(_clues)
		if trace.size() == _tray.size():
			_steps = trace
			has_free = has_free or _clues[i].kind == "free"
		else:
			_clues[i] = sum_clue


func _linked_squares() -> int:
	var linked := 0
	for clue in _clues:
		if clue.kind != "free" and clue.cells.size() > 1:
			linked += clue.cells.size()
	return linked


## At most a quarter of the board can be revealed by single-square totals.
func _too_many_givens() -> bool:
	var givens := 0
	for clue in _clues:
		if clue.kind == "sum" and clue.cells.size() == 1:
			givens += 1
	return givens > _tray.size() / 2
