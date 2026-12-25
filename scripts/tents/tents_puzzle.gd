class_name TentsPuzzle
extends RefCounted

const SIZES: Array[int] = [5, 7, 9]
const SIZE_LABELS := {
	5: "Quick",
	7: "Classic",
	9: "Challenge",
}

var size: int = 5
var fallback_seed := -1
var trees: PackedByteArray = PackedByteArray()
var row_clues: PackedInt32Array = PackedInt32Array()
var col_clues: PackedInt32Array = PackedInt32Array()
var tree_indices: PackedInt32Array = PackedInt32Array()
var ortho_neighbors: Array[PackedInt32Array] = []
var king_neighbors: Array[PackedInt32Array] = []
var has_adjacent_tree: PackedByteArray = PackedByteArray()

var _cached_solution: PackedByteArray = PackedByteArray()
var _solution_checked: bool = false


func _init(
		p_size: int,
		p_trees: PackedByteArray,
		p_row_clues: PackedInt32Array,
		p_col_clues: PackedInt32Array,
		p_solution: PackedByteArray = PackedByteArray()) -> void:
	size = p_size
	trees = p_trees.duplicate()
	row_clues = p_row_clues.duplicate()
	col_clues = p_col_clues.duplicate()
	var count := size * size

	ortho_neighbors.clear()
	ortho_neighbors.resize(count)
	king_neighbors.clear()
	king_neighbors.resize(count)
	for i in count:
		var r := i / size
		var c := i % size
		var ortho := PackedInt32Array()
		if r > 0:
			ortho.append(i - size)
		if r + 1 < size:
			ortho.append(i + size)
		if c > 0:
			ortho.append(i - 1)
		if c + 1 < size:
			ortho.append(i + 1)
		ortho_neighbors[i] = ortho

		var king := PackedInt32Array()
		for dr: int in [-1, 0, 1]:
			for dc: int in [-1, 0, 1]:
				if dr == 0 and dc == 0:
					continue
				var rr := r + dr
				var cc := c + dc
				if rr >= 0 and rr < size and cc >= 0 and cc < size:
					king.append(rr * size + cc)
		king_neighbors[i] = king

	tree_indices = PackedInt32Array()
	has_adjacent_tree = PackedByteArray()
	has_adjacent_tree.resize(count)
	has_adjacent_tree.fill(0)
	if trees.size() == count:
		for i in count:
			if trees[i] == 1:
				tree_indices.append(i)
		for i in count:
			if trees[i] != 0:
				continue
			for nb in ortho_neighbors[i]:
				if trees[nb] == 1:
					has_adjacent_tree[i] = 1
					break

	if p_solution.size() == count:
		_cached_solution = p_solution.duplicate()
		_solution_checked = true


func is_valid() -> bool:
	if not (size in SIZES):
		return false
	var count := size * size
	if trees.size() != count or row_clues.size() != size or col_clues.size() != size:
		return false
	if tree_indices.is_empty():
		return false
	for i in count:
		if trees[i] != 0 and trees[i] != 1:
			return false
	var r_sum := 0
	var c_sum := 0
	for k in size:
		if row_clues[k] < 0 or row_clues[k] > size or col_clues[k] < 0 or col_clues[k] > size:
			return false
		r_sum += row_clues[k]
		c_sum += col_clues[k]
	return r_sum == tree_indices.size() and c_sum == tree_indices.size()


## Returns the unique tent mask (1 = TENT, 0 = non-tent), or empty when
## unsolvable or ambiguous.
func solve() -> PackedByteArray:
	if _solution_checked:
		return _cached_solution
	_solution_checked = true
	if not is_valid():
		_cached_solution = PackedByteArray()
		return _cached_solution
	var res := TentsSolver.solve_up_to_two(self)
	if res.solutions.size() == 1 and not res.capped:
		_cached_solution = res.solutions[0]
	else:
		_cached_solution = PackedByteArray()
	return _cached_solution
