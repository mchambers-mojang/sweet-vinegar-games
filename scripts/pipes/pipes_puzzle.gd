class_name PipesPuzzle
extends RefCounted

const SIZES: Array[int] = [4, 6, 8]
const SIZE_LABELS := {4: "Quick", 6: "Classic", 8: "Challenge"}

const RULE_CLASSIC := 0
const RULE_TORUS := 1

const NORTH := 1
const EAST := 2
const SOUTH := 4
const WEST := 8
const DIRS: Array[int] = [NORTH, EAST, SOUTH, WEST]

var size: int
var source_index: int
var rule_set: int = RULE_CLASSIC
var solution_masks := PackedByteArray()
var initial_masks := PackedByteArray()


func _init(
	p_size: int,
	p_source_index: int,
	p_solution_masks: PackedByteArray,
	p_initial_masks: PackedByteArray,
	p_rule_set: int = RULE_CLASSIC
) -> void:
	size = p_size
	source_index = p_source_index
	rule_set = p_rule_set
	solution_masks = p_solution_masks.duplicate()
	initial_masks = p_initial_masks.duplicate()


func is_torus() -> bool:
	return rule_set == RULE_TORUS


func cell_count() -> int:
	return size * size


static func rotate_mask(mask: int, steps: int = 1) -> int:
	var m := mask & 15
	var s := ((steps % 4) + 4) % 4
	for _i in s:
		m = ((m << 1) & 15) | ((m >> 3) & 1)
	return m


static func opposite(dir: int) -> int:
	return ((dir << 2) | (dir >> 2)) & 15


static func bit_count(mask: int) -> int:
	var m := mask & 15
	var c := 0
	while m > 0:
		c += m & 1
		m >>= 1
	return c


static func is_straight(mask: int) -> bool:
	var m := mask & 15
	return m == (NORTH | SOUTH) or m == (EAST | WEST)


static func is_valid_mask(mask: int) -> bool:
	return mask >= 1 and mask <= 14


static func is_same_shape(mask_a: int, mask_b: int) -> bool:
	var a := mask_a & 15
	var b := mask_b & 15
	for s in 4:
		if rotate_mask(a, s) == b:
			return true
	return false


static func steps_between(from_mask: int, to_mask: int) -> int:
	for s in 4:
		if rotate_mask(from_mask, s) == (to_mask & 15):
			return s
	return 0


static func neighbor_index(index: int, dir: int, n: int, wrap: bool = false) -> int:
	var x := index % n
	var y := index / n
	if wrap:
		match dir:
			NORTH: return ((y - 1 + n) % n) * n + x
			EAST: return y * n + ((x + 1) % n)
			SOUTH: return ((y + 1) % n) * n + x
			WEST: return y * n + ((x - 1 + n) % n)
		return -1
	match dir:
		NORTH: return index - n if y > 0 else -1
		EAST: return index + 1 if x + 1 < n else -1
		SOUTH: return index + n if y + 1 < n else -1
		WEST: return index - 1 if x > 0 else -1
	return -1


static func is_border_edge(index: int, dir: int, n: int) -> bool:
	return neighbor_index(index, dir, n, false) < 0


func is_valid() -> bool:
	if not (size in SIZES):
		return false
	if not (rule_set in [RULE_CLASSIC, RULE_TORUS]):
		return false
	var total := size * size
	if source_index < 0 or source_index >= total:
		return false
	if solution_masks.size() != total or initial_masks.size() != total:
		return false
	for i in total:
		if not is_valid_mask(solution_masks[i]) or not is_valid_mask(initial_masks[i]):
			return false
		if not is_same_shape(solution_masks[i], initial_masks[i]):
			return false
	return is_spanning_tree(size, source_index, solution_masks, is_torus())


static func is_spanning_tree(n: int, src: int, masks: PackedByteArray, wrap: bool = false) -> bool:
	var total := n * n
	if masks.size() != total or src < 0 or src >= total:
		return false
	var mutual_edges := 0
	for i in total:
		var m := masks[i]
		for d in DIRS:
			if (m & d) == 0:
				continue
			var nb := neighbor_index(i, d, n, wrap)
			if nb < 0 or nb == i or (masks[nb] & opposite(d)) == 0:
				return false
			if nb > i:
				mutual_edges += 1
	if mutual_edges != total - 1:
		return false
	var visited := PackedByteArray()
	visited.resize(total)
	visited.fill(0)
	var queue: Array[int] = [src]
	visited[src] = 1
	var head := 0
	while head < queue.size():
		var u := queue[head]
		head += 1
		for d in DIRS:
			if (masks[u] & d) == 0:
				continue
			var nb := neighbor_index(u, d, n, wrap)
			if nb >= 0 and visited[nb] == 0 and (masks[nb] & opposite(d)) != 0:
				visited[nb] = 1
				queue.append(nb)
	return queue.size() == total
