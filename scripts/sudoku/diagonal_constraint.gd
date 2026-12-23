class_name DiagonalConstraint
extends SudokuConstraint

const UNITS := [[0, 10, 20, 30, 40, 50, 60, 70, 80], [8, 16, 24, 32, 40, 48, 56, 64, 72]]

var _peers: Array[Array] = []


func _init() -> void:
	for index in 81:
		var peers: Array[int] = []
		for diagonal in UNITS:
			if index in diagonal:
				for other in diagonal:
					if other != index:
						peers.append(other)
		_peers.append(peers)


func get_id() -> String:
	return "x"


func get_affected_indices(index: int) -> Array[int]:
	return _peers[index]


func is_valid(grid: Array[int], index: int, value: int) -> bool:
	for other in _peers[index]:
		if grid[other] == value:
			return false
	return true
