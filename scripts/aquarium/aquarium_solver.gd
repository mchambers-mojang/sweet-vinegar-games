class_name AquariumSolver
extends RefCounted

## Search top to bottom. At the first cell of a still-dry tank in a row,
## either start the water here or defer it. All other cells are forced.
var _size: int
var _tanks: Array[int]
var _rows: Array[int]
var _columns: Array[int]
var _levels: Array[int] = []
var _solutions: Array[Array] = []


## Stop at two: enough to distinguish impossible, unique and ambiguous.
static func solve(board: AquariumLogic) -> Array[Array]:
	var solver := AquariumSolver.new()
	solver._size = board.size
	solver._tanks = board.tanks
	solver._rows = board.row_targets.duplicate()
	solver._columns = board.column_targets.duplicate()
	for tank in board.levels.size():
		solver._levels.append(board.tanks.rfind(tank) / board.size + 1)
	solver._search(0)
	return solver._solutions


func _search(index: int) -> void:
	if index == _tanks.size():
		_solutions.append(_levels.duplicate())
		return
	var row := index / _size
	var col := index % _size
	var tank := _tanks[index]
	var level := _levels[tank]
	if row < level:
		_try_cell(index, row, col, 0)
		if _solutions.size() >= 2 or _tanks.find(tank, row * _size) != index:
			return
		_levels[tank] = row
	_try_cell(index, row, col, 1)
	_levels[tank] = level


func _try_cell(index: int, row: int, col: int, wet: int) -> void:
	var row_left := _rows[row] - wet
	var col_left := _columns[col] - wet
	if row_left < 0 or row_left >= _size - col or col_left < 0 or col_left >= _size - row:
		return
	_rows[row] = row_left
	_columns[col] = col_left
	_search(index + 1)
	_rows[row] += wet
	_columns[col] += wet
