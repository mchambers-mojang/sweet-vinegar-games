class_name DoubleCrownSolver
extends RefCounted

## Try single-group deductions first, then compare regions with lines and
## pack adjacent lines together. Hints never consult the planted solution.

const EMPTY := CrownGridSolver.CELL_EMPTY
const EXCLUDED := CrownGridSolver.CELL_EXCLUDED
const CROWN := CrownGridSolver.CELL_CROWN

var _size: int
var _regions: PackedInt32Array
var _groups: Array[PackedInt32Array] = []
var _near: Array[PackedInt32Array] = []
var _near_low := PackedInt64Array()
var _near_high := PackedInt64Array()
var _line_pairs := PackedInt32Array()
var locks := 0
var bands := 0


func _init(size: int, regions := PackedInt32Array()) -> void:
	_size = size
	_groups.resize(3 * size)
	_near.resize(size * size)
	_near_low.resize(size * size)
	_near_high.resize(size * size)
	for a in size:
		for b in range(a + 2, size):
			_line_pairs.append((1 << a) | (1 << b))
	for i in size * size:
		var row := i / size
		var col := i % size
		_groups[row].append(i)
		_groups[size + col].append(i)
		for y in range(maxi(0, row - 1), mini(size, row + 2)):
			for x in range(maxi(0, col - 1), mini(size, col + 2)):
				if y != row or x != col:
					var neighbor := y * size + x
					_near[i].append(neighbor)
					if neighbor < 64:
						_near_low[i] |= 1 << neighbor
					else:
						_near_high[i] |= 1 << (neighbor - 64)
	if not regions.is_empty():
		set_regions(regions)


## Boundary adjustments change only the region groups, not line or neighbor geometry.
func set_regions(regions: PackedInt32Array) -> void:
	_regions = regions
	for r in _size:
		_groups[2 * _size + r].clear()
	for i in regions.size():
		_groups[2 * _size + regions[i]].append(i)


## A complete trace from a blank board proves uniqueness: each step is forced
## in every solution. Reject a stalled trace, even if search could solve it.
func solve(cancel_check: Callable = Callable(), advanced := true) -> Array[int]:
	locks = 0
	bands = 0
	var cells := PackedByteArray()
	cells.resize(_size * _size)
	var blocked := PackedByteArray()
	blocked.resize(cells.size())
	var counts := PackedInt32Array()
	counts.resize(_groups.size())
	var crowns := 0
	# Generation only moves forward. Reuse the hint deductions, but update
	# just the three affected groups instead of recounting the entire grid.
	while crowns < 2 * _size:
		if cancel_check.is_valid() and cancel_check.call():
			return []
		var changed := false
		for k in range(_groups.size() - 1, -1, -1):
			if counts[k] >= 2:
				continue
			var step := _pair_step(k, cells, blocked, counts[k])
			if not step:
				continue
			changed = true
			for cell in step.affected_cells:
				var index := cell.y * _size + cell.x
				cells[index] = step.result
				if step.result != CROWN:
					continue
				crowns += 1
				for neighbor in _near[index]:
					blocked[neighbor] = 1
				for group in [cell.y, _size + cell.x, 2 * _size + _regions[index]]:
					counts[group] += 1
					if counts[group] == 2:
						for other in _groups[group]:
							if cells[other] != CROWN:
								blocked[other] = 1
		if not changed:
			if not advanced:
				return []
			var step := _joint_step(cells, blocked, counts)
			if not step:
				return []
			for cell in step.affected_cells:
				cells[cell.y * _size + cell.x] = EXCLUDED
	var solution: Array[int] = []
	for i in cells.size():
		if cells[i] == CROWN:
			solution.append(i % _size)
	return solution if CrownGridSolver.validate_solution(_size, _regions, solution, 2) else []


func find_next_step(cells: PackedByteArray) -> CrownGridSolver.SolveStep:
	var counts := CrownGridSolver.group_counts(_size, _regions, cells)
	var blocked := CrownGridSolver.blocked_cells(_size, _regions, cells, counts, 2)
	# Start with regions: compact shapes can rule out neighboring squares.
	for k in range(_groups.size() - 1, -1, -1):
		if counts[k] >= 2:
			continue
		var step := _pair_step(k, cells, blocked, counts[k])
		if step != null:
			return step
	return _joint_step(cells, blocked, counts)


func _joint_step(cells: PackedByteArray, blocked: PackedByteArray,
		counts: PackedInt32Array) -> CrownGridSolver.SolveStep:
	for axis in [0, _size]:
		var step := _locked_step(axis, cells, blocked, counts)
		if step:
			locks += 1
			return step
	for axis in [0, _size]:
		var step := _band_step(axis, cells, blocked)
		if step:
			bands += 1
			return step
	return null


# If all remaining crowns in a run of lines must come from regions with
# exactly that much space left, none of those regions can play outside it.
# Conversely, regions confined to the run can fill its entire quota.
func _locked_step(axis: int, cells: PackedByteArray, blocked: PackedByteArray,
		counts: PackedInt32Array) -> CrownGridSolver.SolveStep:
	var spans := PackedInt32Array()
	spans.resize(_size)
	for i in cells.size():
		if cells[i] == EMPTY and not blocked[i]:
			spans[_regions[i]] |= 1 << (i / _size if axis == 0 else i % _size)
	for first in _size:
		var mask := 0
		var needed := 0
		for last in range(first, _size):
			mask |= 1 << last
			needed += 2 - counts[axis + last]
			if needed == 0 or counts[axis + last] == 2:
				continue
			var inside := 0
			var available := 0
			for r in _size:
				if not (spans[r] & mask):
					continue
				var remaining := 2 - counts[2 * _size + r]
				available += remaining
				if not (spans[r] & ~mask):
					inside += remaining
			if inside == available or (inside != needed and available != needed):
				continue
			var excluded: Array[Vector2i] = []
			for i in cells.size():
				if cells[i] != EMPTY or blocked[i]:
					continue
				var span := spans[_regions[i]]
				if not (span & mask) or not (span & ~mask):
					continue
				var line := i / _size if axis == 0 else i % _size
				if (first <= line and line <= last) == (inside == needed):
					excluded.append(Vector2i(i % _size, i / _size))
			if not excluded.is_empty():
				var lines := ("Row" if axis == 0 else "Column") + " %d" % (first + 1)
				if first != last:
					lines = ("Rows" if axis == 0 else "Columns") + " %d-%d" % [first + 1, last + 1]
				var reason := "%s: regions confined here fill the remaining crown quota." if inside == needed \
						else "%s: all remaining crowns in these regions must go here."
				return CrownGridSolver.SolveStep.new(reason % lines, excluded, EXCLUDED, CrownGridSolver.RANK_LOCKED)
	return null


# Two neighboring lines need four crowns, with a gap even between crowns
# on different lines. Intersect the two sets of legal pairs, not just their
# individual cells: some cells have a partner but leave no room next door.
func _band_step(axis: int, cells: PackedByteArray, blocked: PackedByteArray) -> CrownGridSolver.SolveStep:
	var previous := PackedInt32Array()
	var previous_mask := 0
	for line in _size:
		var mask := 0
		var placed := 0
		var group := _groups[axis + line]
		for pos in _size:
			var i := group[pos]
			if cells[i] == CROWN:
				placed |= 1 << pos
			if cells[i] != EXCLUDED and not blocked[i]:
				mask |= 1 << pos
		var pairs := PackedInt32Array()
		for pair in _line_pairs:
			if (pair & mask) == pair and (pair & placed) == placed:
				pairs.append(pair)
		if line > 0:
			var left := 0
			var right := 0
			for a in previous:
				var touches := a | (a << 1) | (a >> 1)
				for b in pairs:
					if not (touches & b):
						left |= a
						right |= b
				if left == previous_mask and right == mask:
					break
			if left != 0 and (left != previous_mask or right != mask):
				var excluded: Array[Vector2i] = []
				for offset in 2:
					var ruled_out := previous_mask & ~left if offset == 0 else mask & ~right
					for pos in _size:
						if ruled_out & (1 << pos):
							var i := _groups[axis + line - 1 + offset][pos]
							excluded.append(Vector2i(i % _size, i / _size))
				var lines := "Rows" if axis == 0 else "Columns"
				return CrownGridSolver.SolveStep.new(
						"%s %d and %d need four crowns with a gap between each." % [lines, line, line + 1],
						excluded, EXCLUDED, CrownGridSolver.RANK_COMBINED)
		previous = pairs
		previous_mask = mask
	return null


func _pair_step(k: int, cells: PackedByteArray, blocked: PackedByteArray,
		placed: int) -> CrownGridSolver.SolveStep:
	var group := _groups[k]
	var candidates := PackedInt32Array()
	for i in group:
		if cells[i] != EXCLUDED and not blocked[i]:
			candidates.append(i)

	# In a line, even removing the three cells near an outside square leaves
	# a legal pair among three others. In a region, removing eight leaves
	# five, which cannot fit in a 2x2 block. No pair deduction is possible.
	if candidates.size() >= (6 if k < 2 * _size else 13):
		return null

	# Candidate masks are local to this group. Two 64-bit masks cover
	# the whole board for the intersection of each pair's neighbors.
	var possible := 0
	var required := (1 << candidates.size()) - 1
	var low := -1
	var high := -1
	var first := -1
	var second := -1
	for x in candidates.size():
		var a := candidates[x]
		for y in range(x + 1, candidates.size()):
			var b := candidates[y]
			if _near[a].has(b):
				continue
			if placed == 1 and cells[a] != CROWN and cells[b] != CROWN:
				continue
			if first < 0:
				first = a
				second = b
			var pair := (1 << x) | (1 << y)
			possible |= pair
			required &= pair
			low &= _near_low[a] | _near_low[b]
			high &= _near_high[a] | _near_high[b]
	if possible == 0:
		return null

	var name := ["row", "column", "region"][k / _size] as String
	var label := "%s %d" % [name, k % _size + 1]
	var excluded: Array[Vector2i] = []
	for x in candidates.size():
		var i := candidates[x]
		if cells[i] != EMPTY:
			continue
		var cell := Vector2i(i % _size, i / _size)
		if required & (1 << x):
			return CrownGridSolver.SolveStep.new("Every valid pair in %s needs this crown." % label, [cell], CROWN)
		if not (possible & (1 << x)):
			excluded.append(cell)
	if not excluded.is_empty():
		return CrownGridSolver.SolveStep.new("No legal pair in %s uses the marked squares." % label, excluded)
	if low or high:
		for i in _near[first] + _near[second]:
			var touched := (low & (1 << i)) if i < 64 else (high & (1 << (i - 64)))
			if touched and not blocked[i] and cells[i] == EMPTY and not group.has(i):
				var cell := Vector2i(i % _size, i / _size)
				if not excluded.has(cell):
					excluded.append(cell)
	if not excluded.is_empty():
		return CrownGridSolver.SolveStep.new("A crown here would touch every pair in %s." % label, excluded)
	return null
