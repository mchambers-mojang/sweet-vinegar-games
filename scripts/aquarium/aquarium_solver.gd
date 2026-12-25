class_name AquariumSolver
extends RefCounted

## Search top to bottom. Each decision dries one tank row or fills it and
## everything below it. Charge all forced cells against the clues immediately.
var _size: int
var _tanks: Array[int]
var _cells: Array[Array] = []
var _levels: Array[int] = []
var _solutions: Array[Array] = []
var _cancel_check: Callable = Callable()
var _cancelled: bool = false
var _steps: int = 0


## Stop at two: enough to distinguish impossible, unique and ambiguous.
static func solve(board: AquariumLogic, cancel_check: Callable = Callable()) -> Array[Array]:
	var solver := AquariumSolver.new()
	solver._size = board.size
	solver._tanks = board.tanks
	solver._cancel_check = cancel_check
	var wet := board.row_targets + board.column_targets
	var dry: Array[int] = []
	for target in wet:
		dry.append(board.size - target)
	for tank in board.levels.size():
		solver._levels.append(board.tanks.rfind(tank) / board.size + 1)
		solver._cells.append([])
	for cell in board.tanks.size():
		solver._cells[board.tanks[cell]].append(cell)
	solver._search(0, wet, dry)
	if solver._cancelled:
		return []
	return solver._solutions


func _search(index: int, wet: Array[int], dry: Array[int]) -> void:
	if _cancelled:
		return
	if _cancel_check.is_valid():
		_steps += 1
		if (_steps & 63) == 0 and _cancel_check.call():
			_cancelled = true
			return
	while index < _tanks.size():
		var id := _tanks[index]
		var r := index / _size
		if r < _levels[id] and _tanks.find(id, r * _size) == index:
			break
		index += 1
	if index == _tanks.size():
		_solutions.append(_levels.duplicate())
		return
	var row := index / _size
	var tank := _tanks[index]
	var dry_left := dry.duplicate()
	if _reserve(index, (row + 1) * _size, dry_left):
		_search(index + 1, wet, dry_left)
	if _solutions.size() >= 2:
		return
	var wet_left := wet.duplicate()
	if _reserve(index, _tanks.size(), wet_left):
		var empty := _levels[tank]
		_levels[tank] = row
		_search(index + 1, wet_left, dry)
		_levels[tank] = empty


func _reserve(start: int, end: int, remaining: Array[int]) -> bool:
	for cell: int in _cells[_tanks[start]]:
		if cell < start:
			continue
		if cell >= end:
			break
		var row := cell / _size
		var col := _size + cell % _size
		remaining[row] -= 1
		remaining[col] -= 1
		if remaining[row] < 0 or remaining[col] < 0:
			return false
	return true
