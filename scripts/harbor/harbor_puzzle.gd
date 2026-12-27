class_name HarborPuzzle
extends RefCounted

const SIZES: Array[int] = [5, 7]
const SIZE_LABELS := {5: "Starter", 7: "Challenge"}
const STARTER: Array[int] = [3, 2, 1, 1]
const CHALLENGE: Array[int] = [4, 3, 2, 2, 1, 1, 1, 1]

var size: int
var fleet: Array[int]
var total := 0
# Rows first, then columns. Each bow points one signed step along its ship.
var targets: Array[int]
var bows: Dictionary[int, int]
var water: Array[int]
var solution := 0


func _init(n: int, counts: Array[int], arrows: Dictionary[int, int], waves: Array[int]) -> void:
	size = n
	fleet = STARTER if n == 5 else CHALLENGE
	for length in fleet:
		total += length
	targets = counts
	bows = arrows
	water = waves


func line_cell(line: int, offset: int) -> int:
	return line * size + offset if line < size else offset * size + line - size


func neighbor(i: int, step: int) -> bool:
	var j := i + step
	return j >= 0 and j < size * size and (i / size == j / size or i % size == j % size)


# Without diagonals, every connected component must be a straight run.
func ship_lengths(mask: int) -> Array[int]:
	var lengths: Array[int] = []
	for i in size * size:
		if (mask & (1 << i)) == 0:
			continue
		var step := 1 if neighbor(i, 1) and mask & (1 << (i + 1)) else size
		var length := 1
		var j := i
		while neighbor(j, step) and mask & (1 << (j + step)):
			j += step
			length += 1
			mask &= ~(1 << j)
		lengths.append(length)
	lengths.sort()
	lengths.reverse()
	return lengths


func solve_unique() -> bool:
	solution = 0
	var required := 0
	var forbidden := 0
	for i in water:
		forbidden |= 1 << i
	for i in bows:
		var step := bows[i]
		if not neighbor(i, step):
			return false
		required |= (1 << i) | (1 << (i + step))
		for other: int in [1, -1, size, -size]:
			if other != step and neighbor(i, other):
				forbidden |= 1 << (i + other)
	var candidates: Array[PackedInt32Array] = []
	var row_mask := (1 << size) - 1
	var remaining := targets.slice(size)
	for row in size:
		var shift := size * row
		var must := (required >> shift) & row_mask
		var avoid := (forbidden >> shift) & row_mask
		var options := PackedInt32Array()
		for mask in 1 << size:
			if (mask & must) != must or (mask & avoid) != 0:
				continue
			var count := 0
			for col in size:
				count += (mask >> col) & 1
			if count == targets[row]:
				options.append(mask)
		if options.is_empty():
			return false
		candidates.append(options)
	var answers: Array[int] = []
	_search(candidates, remaining, 0, 0, 0, answers)
	if answers.size() != 1:
		return false
	solution = answers[0]
	return true


# Each grid is visited once, even when several ships have the same length.
func _search(candidates: Array[PackedInt32Array], remaining: Array[int], row: int,
		previous: int, occupied: int, answers: Array[int]) -> void:
	if row == size:
		if ship_lengths(occupied) == fleet:
			answers.append(occupied)
		return
	var blocked := (previous << 1) | (previous >> 1)
	var needed := 0
	for col in size:
		if remaining[col] == 0:
			blocked |= 1 << col
		elif remaining[col] == size - row:
			needed |= 1 << col
	for mask in candidates[row]:
		if mask & blocked or (mask & needed) != needed:
			continue
		for col in size:
			remaining[col] -= (mask >> col) & 1
		_search(candidates, remaining, row + 1, mask, occupied | (mask << (row * size)), answers)
		if answers.size() >= 2:
			return
		for col in size:
			remaining[col] += (mask >> col) & 1


func serialize() -> Dictionary:
	var arrows := []
	for i in bows:
		arrows.append([i, bows[i]])
	return {"size": size, "targets": targets.duplicate(), "bows": arrows, "water": water.duplicate()}


static func from_state(data: Dictionary) -> HarborPuzzle:
	if not DeductionPuzzle.in_range(data.get("size"), 5, 7) or int(data.size) not in SIZES:
		return null
	var n := int(data.size)
	var bow_count := 1 if n == 5 else 2
	if not data.get("targets") is Array or data.targets.size() != 2 * n \
			or not data.get("bows") is Array or data.bows.size() != bow_count \
			or not data.get("water") is Array or data.water.size() != bow_count + 1:
		return null
	var counts: Array[int] = []
	var arrows: Dictionary[int, int] = {}
	var waves: Array[int] = []
	for count in data.targets:
		if not DeductionPuzzle.in_range(count, 0, n):
			return null
		counts.append(int(count))
	for pair in data.bows:
		if not pair is Array or pair.size() != 2 or not DeductionPuzzle.in_range(pair[0], 0, n * n - 1) \
				or not DeductionPuzzle.in_range(pair[1], -n, n) or absi(int(pair[1])) not in [1, n] \
				or arrows.has(int(pair[0])):
			return null
		arrows[int(pair[0])] = int(pair[1])
	for i in data.water:
		if not DeductionPuzzle.in_range(i, 0, n * n - 1) or int(i) in waves:
			return null
		waves.append(int(i))
	var puzzle := HarborPuzzle.new(n, counts, arrows, waves)
	var sums := Vector2i.ZERO
	for i in n:
		sums += Vector2i(counts[i], counts[i + n])
	if sums != Vector2i.ONE * puzzle.total or not puzzle.solve_unique():
		return null
	return puzzle
