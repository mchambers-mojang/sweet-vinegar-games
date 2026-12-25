class_name DoubleCrownSolver
extends RefCounted

## Enumerate the legal non-touching pairs in one row, column or region at a time.
## Generation and player hints use the same deductions, never a solution lookup.

const EMPTY := CrownGridSolver.CELL_EMPTY
const EXCLUDED := CrownGridSolver.CELL_EXCLUDED
const CROWN := CrownGridSolver.CELL_CROWN

var _size: int
var _regions: PackedInt32Array
var _groups: Array[PackedInt32Array] = []
var _near: Array[PackedInt32Array] = []


func _init(size: int, regions: PackedInt32Array) -> void:
	_size = size
	_regions = regions
	_groups.resize(3 * size)
	_near.resize(size * size)
	for i in regions.size():
		var row := i / size
		var col := i % size
		_groups[row].append(i)
		_groups[size + col].append(i)
		_groups[2 * size + regions[i]].append(i)
		for y in range(maxi(0, row - 1), mini(size, row + 2)):
			for x in range(maxi(0, col - 1), mini(size, col + 2)):
				if y != row or x != col:
					_near[i].append(y * size + x)


## A complete trace from a blank board proves uniqueness: each step is forced
## in every solution. Reject a stalled trace, even if search could solve it.
func solve(cancel_check: Callable = Callable()) -> Array[int]:
	var cells := PackedByteArray()
	cells.resize(_size * _size)
	while cells.count(CROWN) < 2 * _size:
		if cancel_check.is_valid() and cancel_check.call():
			return []
		var step := find_next_step(cells)
		if step == null:
			return []
		for cell in step.affected_cells:
			cells[cell.y * _size + cell.x] = step.result
	var solution: Array[int] = []
	for i in cells.size():
		if cells[i] == CROWN:
			solution.append(i % _size)
	return solution if CrownGridSolver.validate_solution(_size, _regions, solution, 2) else []


func find_next_step(cells: PackedByteArray) -> CrownGridSolver.SolveStep:
	var counts := CrownGridSolver.group_counts(_size, _regions, cells)
	var blocked := CrownGridSolver.blocked_cells(_size, _regions, cells, counts, 2)
	# Start with regions: small ones often force the opening pair.
	for k in range(_groups.size() - 1, -1, -1):
		if counts[k] >= 2:
			continue
		var step := _pair_step(k, cells, blocked, counts[k])
		if step != null:
			return step
	return null


func _pair_step(k: int, cells: PackedByteArray, blocked: PackedByteArray,
		placed: int) -> CrownGridSolver.SolveStep:
	var group := _groups[k]
	var candidates := PackedInt32Array()
	for i in group:
		if cells[i] != EXCLUDED and not blocked[i]:
			candidates.append(i)

	var occurrences := PackedInt32Array()
	occurrences.resize(cells.size())
	var pairs := 0
	var always_touched := PackedInt32Array()
	for a in candidates:
		for b in candidates:
			if a >= b or _near[a].has(b):
				continue
			if placed == 1 and cells[a] != CROWN and cells[b] != CROWN:
				continue
			occurrences[a] += 1
			occurrences[b] += 1
			# Intersect the touching squares across all possible pairs.
			if pairs == 0:
				for i in _near[a] + _near[b]:
					if not blocked[i] and cells[i] == EMPTY and not group.has(i) and not always_touched.has(i):
						always_touched.append(i)
			else:
				for j in range(always_touched.size() - 1, -1, -1):
					var i := always_touched[j]
					if not _near[a].has(i) and not _near[b].has(i):
						always_touched.remove_at(j)
			pairs += 1
	if pairs == 0:
		return null

	var name := ["row", "column", "region"][k / _size] as String
	var label := "%s %d" % [name, k % _size + 1]
	var excluded: Array[Vector2i] = []
	for i in candidates:
		if cells[i] != EMPTY:
			continue
		var cell := Vector2i(i % _size, i / _size)
		if occurrences[i] == pairs:
			return CrownGridSolver.SolveStep.new("Every valid pair in %s needs this crown." % label, [cell], CROWN)
		if occurrences[i] == 0:
			excluded.append(cell)
	if not excluded.is_empty():
		return CrownGridSolver.SolveStep.new("No legal pair in %s uses the marked squares." % label, excluded)
	if not always_touched.is_empty():
		for i in always_touched:
			excluded.append(Vector2i(i % _size, i / _size))
		return CrownGridSolver.SolveStep.new("A crown here would touch every pair in %s." % label, excluded)
	return null
