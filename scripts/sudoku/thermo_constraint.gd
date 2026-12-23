class_name ThermoConstraint
extends SudokuConstraint

## Each path runs from bulb to tip. Paths never share a cell.
var _paths: Dictionary = {}


func _init(paths: Array) -> void:
	for path: Array in paths:
		var indices: Array[int] = []
		indices.assign(path)
		for index in indices:
			_paths[index] = indices


func get_id() -> String:
	return "thermo"


func get_affected_indices(index: int) -> Array[int]:
	var peers: Array[int] = []
	peers.assign(_paths.get(index, []))
	peers.erase(index)
	return peers


func conflicts_with(index: int, value: int, peer: int, peer_value: int) -> bool:
	var path: Array = _paths[index]
	return _too_close(path.find(index), value, path.find(peer), peer_value)


static func _too_close(pos: int, value: int, other_pos: int, other: int) -> bool:
	if pos < other_pos:
		return other - value < other_pos - pos
	return value - other < pos - other_pos


func is_valid(grid: Array[int], index: int, value: int) -> bool:
	if not _paths.has(index):
		return true
	var path: Array = _paths[index]
	var pos := path.find(index)
	# Leave space for every intervening digit, including still-empty cells.
	if value <= pos or value > 10 - (path.size() - pos):
		return false
	for i in path.size():
		var other := grid[int(path[i])]
		if other == 0 or i == pos:
			continue
		if _too_close(pos, value, i, other):
			return false
	return true
