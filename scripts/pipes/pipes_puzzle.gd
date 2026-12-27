class_name PipesPuzzle
extends RefCounted

const SIZES: Array[int] = [4, 6, 8]
const SIZE_LABELS := {4: "Quick", 6: "Classic", 8: "Challenge"}

const RULE_CLASSIC := 0
const RULE_TORUS := 1
const RULE_SPLIT := 2
const RULES: Array[int] = [RULE_CLASSIC, RULE_TORUS, RULE_SPLIT]
const MODE_NAMES := ["", "Torus", "Split Circuit"]
const HELP_TOPICS := ["pipes", "pipes_torus", "pipes_split"]
const MODE_PREFIXES := ["", "torus_", "split_"]

const POWER_A := 1
const POWER_B := 2
const SHORT := POWER_A | POWER_B

const NORTH := 1
const EAST := 2
const SOUTH := 4
const WEST := 8
const DIRS: Array[int] = [NORTH, EAST, SOUTH, WEST]

var size: int
var source_index: int
var source_b_index: int
var rule_set: int = RULE_CLASSIC
var solution_masks := PackedByteArray()
var initial_masks := PackedByteArray()


func _init(
	p_size: int,
	p_source_index: int,
	p_solution_masks: PackedByteArray,
	p_initial_masks: PackedByteArray,
	p_rule_set: int = RULE_CLASSIC,
	p_source_b_index: int = -1
) -> void:
	size = p_size
	source_index = p_source_index
	source_b_index = p_source_b_index
	rule_set = p_rule_set
	solution_masks = p_solution_masks.duplicate()
	initial_masks = p_initial_masks.duplicate()


func is_torus() -> bool:
	return rule_set == RULE_TORUS


func is_split() -> bool:
	return rule_set == RULE_SPLIT


static func stat_suffix(rules: int, n: int) -> String:
	return MODE_PREFIXES[rules] + "s%d" % n


static func leaderboard_mode(rules: int, n: int) -> String:
	return MODE_PREFIXES[rules] + str(n)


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


static func is_valid_mask(mask: int, rules := RULE_CLASSIC) -> bool:
	return mask >= 1 and (mask <= 14 or (rules == RULE_SPLIT and mask == 15))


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
	if rule_set not in RULES:
		return false
	var total := size * size
	if source_index < 0 or source_index >= total:
		return false
	if is_split():
		if source_b_index < 0 or source_b_index >= total or source_b_index == source_index:
			return false
	elif source_b_index != -1:
		return false
	if solution_masks.size() != total or initial_masks.size() != total:
		return false
	for i in total:
		if not is_valid_mask(solution_masks[i], rule_set) or not is_valid_mask(initial_masks[i], rule_set):
			return false
		if not is_same_shape(solution_masks[i], initial_masks[i]):
			return false
	return _is_solution(size, source_index, solution_masks, is_torus(), source_b_index)


static func is_spanning_tree(n: int, src: int, masks: PackedByteArray, wrap: bool = false) -> bool:
	return _is_solution(n, src, masks, wrap, -1)


static func _is_solution(n: int, src: int, masks: PackedByteArray, wrap: bool, src_b: int) -> bool:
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
	if src_b < 0 and mutual_edges != total - 1:
		return false
	var power := trace_power(n, masks, src, wrap, src_b)
	return not power.has(0) and not power.has(SHORT)


static func trace_power(n: int, masks: PackedByteArray, src: int, wrap: bool, src_b: int) -> PackedByteArray:
	var power := PackedByteArray()
	power.resize(n * n)
	_flood(n, masks, power, src, POWER_A, wrap)
	if src_b >= 0:
		_flood(n, masks, power, src_b, POWER_B, wrap)
	return power


static func _flood(
	n: int, masks: PackedByteArray, power: PackedByteArray, src: int, bit: int, wrap: bool
) -> void:
	var queue: Array[int] = [src]
	power[src] |= bit
	var head := 0
	while head < queue.size():
		var u := queue[head]
		head += 1
		for d in DIRS:
			if (masks[u] & d) == 0:
				continue
			var nb := neighbor_index(u, d, n, wrap)
			if nb >= 0 and (power[nb] & bit) == 0 and (masks[nb] & opposite(d)) != 0:
				power[nb] |= bit
				queue.append(nb)
