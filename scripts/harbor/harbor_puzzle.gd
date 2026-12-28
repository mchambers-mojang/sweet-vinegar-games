class_name HarborPuzzle
extends RefCounted

const SIZES: Array[int] = [5, 7, 9, 10]
const SIZE_LABELS := {5: "Starter", 7: "Challenge", 9: "Hard", 10: "Expert"}
const FLEETS := {
	5: [3, 2, 1, 1],
	7: [4, 3, 2, 2, 1, 1, 1, 1],
	9: [4, 3, 3, 2, 2, 2, 1, 1, 1, 1],
	10: [5, 4, 3, 3, 2, 2, 2, 2, 1, 1, 1, 1],
}
const BOW_COUNTS := {5: 1, 7: 2, 9: 3, 10: 4}
const MAX_SEARCH_NODES := 2000

var size: int
var fleet: Array[int]
var total := 0
# Rows first, then columns. Each bow points one signed step along its ship.
var targets: Array[int]
var bows: Dictionary[int, int]
var water: Array[int]
# One mask per row keeps every cell addressable beyond 64 squares.
var solution := PackedInt32Array()
# Grids that fit the line totals, fixed clues and no-touch rule, before checking lengths.
var matching_grids := 0


func _init(n: int, counts: Array[int], arrows: Dictionary[int, int], waves: Array[int]) -> void:
	size = n
	fleet.assign(FLEETS[n])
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


func has_ship(i: int) -> bool:
	return (solution[i / size] & (1 << (i % size))) != 0


# Without diagonals, every ship starts at its leftmost or topmost square.
func ship_lengths(rows: PackedInt32Array) -> Array[int]:
	var lengths: Array[int] = []
	for row in size:
		var starts := rows[row] & ~(rows[row] << 1)
		if row > 0:
			starts &= ~rows[row - 1]
		for col in size:
			var bit := 1 << col
			if not (starts & bit):
				continue
			var length := 1
			while rows[row] & (bit << length):
				length += 1
			if length == 1:
				while row + length < size and rows[row + length] & bit:
					length += 1
			lengths.append(length)
	lengths.sort()
	lengths.reverse()
	return lengths


class Search:
	var required := PackedInt32Array()
	var forbidden := PackedInt32Array()
	var counts := PackedByteArray()
	var order: Array[int] = []
	var remaining: Array[int]
	var rows := PackedInt32Array()
	var answer := PackedInt32Array()
	var nodes := 0
	var cancelled: Callable


func solve_unique(cancelled := Callable()) -> bool:
	solution = PackedInt32Array()
	matching_grids = 0
	var search := Search.new()
	search.cancelled = cancelled
	search.remaining = targets.slice(size)
	search.rows.resize(size)
	if not _prepare_rows(search) or not _search(search, 0) or search.answer.is_empty():
		return false
	solution = search.answer
	return true


func _prepare_rows(search: Search) -> bool:
	var required := search.required
	var forbidden := search.forbidden
	required.resize(size)
	forbidden.resize(size)
	for i in water:
		forbidden[i / size] |= 1 << (i % size)
	for i in bows:
		var step := bows[i]
		if not neighbor(i, step):
			return false
		required[i / size] |= 1 << (i % size)
		required[(i + step) / size] |= 1 << ((i + step) % size)
		for other: int in [1, -1, size, -size]:
			if other != step and neighbor(i, other):
				forbidden[(i + other) / size] |= 1 << ((i + other) % size)
	var counts := search.counts
	counts.resize(1 << size)
	for mask in range(1, counts.size()):
		counts[mask] = counts[mask >> 1] + (mask & 1)
	var filled_columns := 0
	var choices := PackedInt32Array()
	for col in size:
		var known := 0
		for mask in required:
			known += (mask >> col) & 1
		if known == search.remaining[col]:
			filled_columns |= 1 << col
	for row in size:
		if search.cancelled.is_valid() and search.cancelled.call():
			return false
		var must := required[row]
		var avoid := forbidden[row] | (filled_columns & ~must)
		if row > 0:
			avoid |= (required[row - 1] << 1) | (required[row - 1] >> 1)
		if row + 1 < size:
			avoid |= (required[row + 1] << 1) | (required[row + 1] >> 1)
		if must & avoid:
			return false
		forbidden[row] = avoid
		var unknown := counts[(counts.size() - 1) & ~(must | avoid)]
		var need := targets[row] - counts[must]
		if need < 0 or need > unknown:
			return false
		var ways := 1
		for k in need:
			ways = ways * (unknown - k) / (k + 1)
		choices.append(ways)
		search.order.append(row)
	# Fill the most constrained rows first, regardless of the position of the bows.
	search.order.sort_custom(func(a: int, b: int) -> bool:
		var delta := choices[a] - choices[b]
		return a < b if delta == 0 else delta < 0)
	return true


# Each grid is visited once, even for duplicate lengths. A second answer or
# interrupted proof rejects the chart; never accept a partial search as unique.
func _search(search: Search, depth: int) -> bool:
	search.nodes += 1
	if size >= 9 and search.nodes > MAX_SEARCH_NODES:
		return false
	if search.nodes % 32 == 0 and search.cancelled.is_valid() and search.cancelled.call():
		return false
	if depth == size:
		matching_grids += 1
		if ship_lengths(search.rows) == fleet:
			if not search.answer.is_empty():
				return false
			search.answer = search.rows.duplicate()
		return true
	var row := search.order[depth]
	var adjacent := search.rows[row - 1] if row > 0 else 0
	if row + 1 < size:
		adjacent |= search.rows[row + 1]
	var blocked := search.forbidden[row] | (adjacent << 1) | (adjacent >> 1)
	var needed := search.required[row]
	var remaining := search.remaining
	for col in size:
		if remaining[col] == 0:
			blocked |= 1 << col
		elif remaining[col] == size - depth:
			needed |= 1 << col
	if needed & blocked:
		return true
	var counts := search.counts
	var free := (counts.size() - 1) & ~(blocked | needed)
	var left := targets[row] - counts[needed]
	if left < 0 or left > counts[free]:
		return true
	# Visit only subsets of the still available squares.
	var subset := 0 if left == 0 else free
	while true:
		if counts[subset] == left:
			var mask := needed | subset
			search.rows[row] = mask
			for col in size:
				remaining[col] -= (mask >> col) & 1
			if not _search(search, depth + 1):
				return false
			for col in size:
				remaining[col] += (mask >> col) & 1
		if not subset or left == counts[free]:
			break
		subset = (subset - 1) & free
	search.rows[row] = 0
	return true


func serialize() -> Dictionary:
	var arrows := []
	for i in bows:
		arrows.append([i, bows[i]])
	return {"size": size, "targets": targets.duplicate(), "bows": arrows, "water": water.duplicate()}


static func from_state(data: Dictionary) -> HarborPuzzle:
	if not DeductionPuzzle.in_range(data.get("size"), SIZES[0], SIZES[-1]) or int(data.size) not in SIZES:
		return null
	var n := int(data.size)
	var bow_count: int = BOW_COUNTS[n]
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
