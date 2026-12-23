class_name KillerConstraint
extends "res://scripts/sudoku/sudoku_constraint.gd"

const GRID_CELLS := 81

var _cages: Array = []
var _index_to_cage: Dictionary = {}


func _init(cages: Array = []) -> void:
	_set_cages(cages)


func _set_cages(cages: Array) -> void:
	_cages.clear()
	_index_to_cage.clear()
	for cage_data in cages:
		var cells: Array[int] = []
		for cell in cage_data.get("cells", []):
			cells.append(int(cell))
		cells.sort()
		var cage := {
			"cells": cells,
			"sum": int(cage_data.get("sum", 0)),
		}
		_cages.append(cage)
		for index in cells:
			_index_to_cage[index] = _cages.size() - 1


func get_id() -> String:
	return "killer"


func get_cages() -> Array:
	var serialized: Array = []
	for cage in _cages:
		serialized.append({
			"cells": (cage["cells"] as Array[int]).duplicate(),
			"sum": cage["sum"],
		})
	return serialized


func get_affected_indices(index: int) -> Array[int]:
	var cage := get_cage_for_index(index)
	if cage.is_empty():
		return []
	var affected: Array[int] = []
	for other in cage["cells"]:
		if other != index:
			affected.append(other)
	return affected


func get_cage_for_index(index: int) -> Dictionary:
	if not _index_to_cage.has(index):
		return {}
	return _cages[int(_index_to_cage[index])]


func is_valid(grid: Array[int], index: int, value: int) -> bool:
	var cage := get_cage_for_index(index)
	if cage.is_empty():
		return true

	var used_digits := 1 << value
	var sum_so_far := value
	var empty_count := 0

	for other in cage["cells"]:
		if other == index:
			continue
		var digit := int(grid[other])
		if digit == 0:
			empty_count += 1
			continue
		if used_digits & (1 << digit):
			return false
		used_digits |= 1 << digit
		sum_so_far += digit

	return remaining_sum_possible(used_digits, int(cage["sum"]) - sum_so_far, empty_count)


## Bound the sum by the smallest and largest unused digits without building
## an array for each candidate and each branch of cage enumeration.
static func remaining_sum_possible(used_digits: int, remaining_sum: int, empty_count: int) -> bool:
	if empty_count == 0:
		return remaining_sum == 0

	var low := 1
	var high := 9
	var min_sum := 0
	var max_sum := 0
	for _i in empty_count:
		while low <= 9 and used_digits & (1 << low):
			low += 1
		if low > 9:
			return false
		while used_digits & (1 << high):
			high -= 1
		min_sum += low
		max_sum += high
		low += 1
		high -= 1
	return remaining_sum >= min_sum and remaining_sum <= max_sum
