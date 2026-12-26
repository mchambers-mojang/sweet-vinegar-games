class_name IslandsPuzzle
extends RefCounted

const SIZES: Array[int] = [5, 7, 9]
const SIZE_LABELS := {
	5: "Quick",
	7: "Classic",
	9: "Challenge",
}

var size: int = 5
var fallback_seed := -1
var clues: PackedInt32Array = PackedInt32Array()
var clue_indices: PackedInt32Array = PackedInt32Array()
var neighbors: Array[PackedInt32Array] = []
var total_land: int = 0
var target_sea: int = 0
var _cached_solution: PackedByteArray = PackedByteArray()
var _solution_checked: bool = false


func _init(p_size: int, p_clues: PackedInt32Array, p_solution: PackedByteArray = PackedByteArray()) -> void:
	size = p_size
	clues = p_clues.duplicate()
	var count := size * size
	neighbors.clear()
	neighbors.resize(count)
	for i in count:
		var r := i / size
		var c := i % size
		var list := PackedInt32Array()
		if r > 0:
			list.append(i - size)
		if r + 1 < size:
			list.append(i + size)
		if c > 0:
			list.append(i - 1)
		if c + 1 < size:
			list.append(i + 1)
		neighbors[i] = list
	clue_indices = PackedInt32Array()
	total_land = 0
	if clues.size() == count:
		for i in count:
			if clues[i] > 0:
				clue_indices.append(i)
				total_land += clues[i]
	target_sea = count - total_land
	if p_solution.size() == count:
		_cached_solution = p_solution.duplicate()
		_solution_checked = true


func is_valid() -> bool:
	if not (size in SIZES):
		return false
	var count := size * size
	if clues.size() != count or clue_indices.is_empty():
		return false
	for i in count:
		if clues[i] < 0 or clues[i] > count:
			return false
	return total_land > 0 and target_sea > 0


## Returns the unique solution (1 = SEA, 0 = LAND), or an empty array when
## unsolvable or ambiguous.
func solve() -> PackedByteArray:
	if _solution_checked:
		return _cached_solution
	_solution_checked = true
	if not is_valid():
		_cached_solution = PackedByteArray()
		return _cached_solution
	var res := IslandsSolver.solve_up_to_two(self)
	if res.solutions.size() == 1 and not res.capped:
		_cached_solution = res.solutions[0]
	else:
		_cached_solution = PackedByteArray()
	return _cached_solution


## Map every land cell in a verified solution (0 = LAND, 1 = SEA) to the index
## of its owning clue cell, and sea cells to -1.
func clue_owners(solution: PackedByteArray) -> PackedInt32Array:
	var count := size * size
	var owners := PackedInt32Array()
	owners.resize(count)
	owners.fill(-1)
	if solution.size() != count:
		return owners
	var queue := PackedInt32Array()
	for clue_idx in clue_indices:
		if solution[clue_idx] != 0:
			continue
		owners[clue_idx] = clue_idx
		queue.clear()
		queue.append(clue_idx)
		var head := 0
		while head < queue.size():
			var curr := queue[head]
			head += 1
			for nb in neighbors[curr]:
				if solution[nb] == 0 and owners[nb] == -1:
					owners[nb] = clue_idx
					queue.append(nb)
	return owners
