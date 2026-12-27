class_name AkariPuzzle
extends RefCounted

## Row-major layout. Non-negative tiles are numbered walls.
const OPEN := -1
const WALL := -2
const SIZES := [5, 7, 9, 11, 13]

var size: int
var tiles: PackedInt32Array
## Possible light sources for an open tile (including itself), or the
## edge-adjacent open tiles counted by a wall.
var sources: Array[PackedInt32Array] = []


func _init(grid_size: int, layout: PackedInt32Array) -> void:
	size = grid_size
	tiles = layout
	for i in tiles.size():
		var visible := PackedInt32Array()
		if tiles[i] == OPEN:
			visible.append(i)
		for direction: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			var pos := Vector2i(i % size, i / size) + direction
			while pos.x >= 0 and pos.x < size and pos.y >= 0 and pos.y < size:
				var other := pos.y * size + pos.x
				if tiles[other] != OPEN:
					break
				visible.append(other)
				if tiles[i] != OPEN:
					break
				pos += direction
		sources.append(visible)


## Return bulb positions in deduction order. Every placement is forced, so
## reaching a complete grid proves uniqueness. A stall is NOT a proof: reject
## that puzzle even if a deeper search could eventually solve it.
func solve() -> PackedInt32Array:
	return _solve_impl(null)


## Return ordered deduction steps with {"cell": int, "source": int, "clue": int}.
## Empty when the puzzle cannot be solved by pure forced deductions.
func solve_steps() -> Array[Dictionary]:
	var steps: Array[Dictionary] = []
	if _solve_impl(steps).is_empty():
		return []
	return steps


func _solve_impl(steps: Variant) -> PackedInt32Array:
	# 0 = undecided, -1 = excluded, 1 = forced bulb.
	var state := PackedInt32Array()
	state.resize(tiles.size())
	var bulbs := PackedInt32Array()
	var changed := true
	while changed:
		changed = false
		var complete := true
		for i in tiles.size():
			if tiles[i] == WALL:
				continue
			var needed := 1 if tiles[i] == OPEN else tiles[i]
			var available := 0
			for cell in sources[i]:
				if state[cell] == 0:
					available += 1
				elif state[cell] == 1:
					needed -= 1
			if tiles[i] == OPEN and needed <= 0:
				continue
			if needed < 0 or needed > available:
				return PackedInt32Array()
			if needed > 0:
				complete = false
			if available == 0 or (needed != 0 and needed != available):
				continue
			# A full clue forbids its remaining neighbors. Otherwise every
			# remaining candidate is required (one for an unlit square).
			for cell in sources[i]:
				if state[cell] != 0:
					continue
				changed = true
				if needed == 0:
					state[cell] = -1
					continue
				bulbs.append(cell)
				if steps != null:
					steps.append({"cell": cell, "source": i, "clue": tiles[i]})
				for lit in sources[cell]:
					state[lit] = -1
				state[cell] = 1
		if complete:
			return bulbs
	return PackedInt32Array()
