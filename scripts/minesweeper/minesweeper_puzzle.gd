class_name MinesweeperPuzzle
extends RefCounted

const SIZES: Array[int] = [6, 9, 12]
const MINE_COUNTS := {6: 7, 9: 15, 12: 28}
const SIZE_LABELS := {6: "Quick", 9: "Classic", 12: "Challenge"}

var size: int
var fallback_seed := -1
var mine_count: int
var start_index: int
var mines := PackedByteArray()
var counts := PackedByteArray()
var neighbors: Array[PackedInt32Array] = []


func _init(p_size: int, p_mines: PackedByteArray, p_start_index: int) -> void:
	size = p_size
	mines = p_mines.duplicate()
	start_index = p_start_index
	var total := size * size
	counts.resize(total)
	counts.fill(0)
	neighbors.resize(total)
	mine_count = 0
	for i in total:
		if i < mines.size() and mines[i] != 0:
			mines[i] = 1
			mine_count += 1
		var x := i % size
		var y := i / size
		var adj := PackedInt32Array()
		for dy in range(-1, 2):
			var ny := y + dy
			if ny < 0 or ny >= size:
				continue
			for dx in range(-1, 2):
				if dx == 0 and dy == 0:
					continue
				var nx := x + dx
				if nx >= 0 and nx < size:
					adj.append(ny * size + nx)
		neighbors[i] = adj
	for i in total:
		var c := 0
		for nb in neighbors[i]:
			if nb < mines.size() and mines[nb] != 0:
				c += 1
		counts[i] = c


func cell_count() -> int:
	return size * size


func safe_count() -> int:
	return size * size - mine_count


func is_valid() -> bool:
	if not (size in SIZES):
		return false
	var total := size * size
	if mines.size() != total:
		return false
	if mine_count <= 0 or mine_count >= total:
		return false
	if start_index < 0 or start_index >= total:
		return false
	if mines[start_index] != 0:
		return false
	return true
