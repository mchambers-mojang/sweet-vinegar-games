class_name KropkiConstraint
extends SudokuConstraint

const WHITE := 1
const BLACK := 2

## Positive clues only: no relation is implied by an unmarked edge.
var _edges: Dictionary = {}


func _init(dots: Array) -> void:
	for dot: Array in dots:
		var a := int(dot[0])
		var b := int(dot[1])
		_edges.get_or_add(a, {})[b] = int(dot[2])
		_edges.get_or_add(b, {})[a] = int(dot[2])


func get_id() -> String:
	return "kropki"


func get_affected_indices(index: int) -> Array[int]:
	var peers: Array[int] = []
	if _edges.has(index):
		peers.assign(_edges[index].keys())
	return peers


static func matches(a: int, b: int, kind: int) -> bool:
	if kind == WHITE:
		return absi(a - b) == 1
	return a == 2 * b or b == 2 * a


func conflicts_with(index: int, value: int, peer: int, peer_value: int) -> bool:
	return not matches(value, peer_value, _edges[index][peer])


func is_valid(grid: Array[int], index: int, value: int) -> bool:
	if not _edges.has(index):
		return true
	var edges: Dictionary = _edges[index]
	for peer in edges:
		var other := grid[peer]
		if other != 0:
			if not matches(value, other, edges[peer]):
				return false
		elif edges[peer] == BLACK and value > 4 and value % 2 != 0:
			return false
	return true
