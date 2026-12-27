class_name CrosslightsLogic
extends DeductionPuzzle

const SIZES: Array[int] = [4, 5, 5]
const EMPTY := 0
const SLASH := 1
const BACKSLASH := 2
const LETTERS := "ABCD"
const STEPS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]

var side: int
var limit: int
var ports: Array[int] = []
var ends: Array[int] = []


func _init(level: int) -> void:
	side = SIZES[level]
	limit = level + 2
	var blank: Array[int] = []
	blank.resize(side * side)
	configure(level, blank, [])


# Edges are numbered by inward direction (left, top, right, bottom), then lane.
func edge_position(edge: int) -> Vector2i:
	var lane := edge % side
	match edge / side:
		0: return Vector2i(-1, lane)
		1: return Vector2i(lane, -1)
		2: return Vector2i(side, lane)
		_: return Vector2i(lane, side)


# Each mirror is reversible, so a ray from the boundary cannot enter a closed loop.
func trace(port: int, mirrors: Array[int], bends: Array[Vector2i] = []) -> int:
	var direction := port / side
	var pos := edge_position(port) + STEPS[direction]
	while pos.x >= 0 and pos.x < side and pos.y >= 0 and pos.y < side:
		var mirror := mirrors[pos.y * side + pos.x]
		if mirror != EMPTY:
			bends.append(pos)
			direction ^= 3 if mirror == SLASH else 1
		pos += STEPS[direction]
	return (direction ^ 2) * side + (pos.y if direction % 2 == 0 else pos.x)


func mirrors_left() -> int:
	return limit - (values.size() - values.count(EMPTY))


func min_value() -> int:
	return EMPTY


func max_value() -> int:
	return BACKSLASH


func can_set(index: int, value: int) -> bool:
	return super.can_set(index, value) and value >= EMPTY and value <= BACKSLASH \
			and (values[index] != EMPTY or mirrors_left() > 0)


func progress() -> Vector2i:
	var linked := 0
	for i in ports.size():
		if trace(ports[i], values) == ends[i]:
			linked += 1
	return Vector2i(linked, limit)


func solved() -> bool:
	return _matches(values)


func _matches(mirrors: Array[int]) -> bool:
	for i in ports.size():
		if trace(ports[i], mirrors) != ends[i]:
			return false
	return ports.size() == limit


func wrong_receiver() -> String:
	for i in ports.size():
		var hit := ends.find(trace(ports[i], values))
		if hit >= 0 and hit != i:
			return "Beam %s hits ring %s. Turn a mirror along its path." % [LETTERS[i], LETTERS[hit]]
	return ""


func status_role() -> String:
	return "text_error" if can_reset() and not wrong_receiver().is_empty() else ""


func status_text() -> String:
	if not can_reset():
		return "Tap to place a mirror. Tap again to turn it, then once more to clear."
	var wrong := wrong_receiver()
	if not wrong.is_empty():
		return wrong
	if mirrors_left() == 0:
		return "All mirrors are out. Tap one to turn it or clear it."
	return "Beams cross on empty squares. One mirror can turn two beams."


func hint_with_reason() -> Dictionary:
	for i in values.size():
		if values[i] != EMPTY and values[i] != solution[i]:
			return _mirror_hint(i)
	for i in solution.size():
		if values[i] != solution[i]:
			return _mirror_hint(i)
	return _make_hint(-1, EMPTY, "")


func _mirror_hint(i: int) -> Dictionary:
	var where := "row %d, column %d" % [i / side + 1, i % side + 1]
	if solution[i] == EMPTY:
		return _make_hint(i, EMPTY, "Clear the mirror at %s." % where)
	var action := "Place" if values[i] == EMPTY else "Turn"
	var shape := "slash (/)" if solution[i] == SLASH else "backslash (\\)"
	return _make_hint(i, solution[i], "%s the mirror at %s to make a %s." % [action, where, shape])


func puzzle_data() -> Dictionary:
	return {"ports": ports.duplicate(), "ends": ends.duplicate()}


static func from_puzzle(data: Dictionary, level: int) -> CrosslightsLogic:
	if level < 0 or level >= SIZES.size() or not data.get("ports") is Array \
			or not data.get("ends") is Array or data.ports.size() != level + 2 or data.ends.size() != level + 2:
		return null
	var model := CrosslightsLogic.new(level)
	var seen := {}
	for edge in data.ports + data.ends:
		if not in_range(edge, 0, model.side * 4 - 1) or seen.has(int(edge)):
			return null
		seen[int(edge)] = true
	model.ports.assign(data.ports)
	model.ends.assign(data.ends)
	return model if model.solve_unique() else null


# Each mirror joins one row to one column. Require each letter pair to join
# two previously separate groups of lanes: that already costs the whole cap.
# No solution can then afford a mirror outside these groups.
func solve_unique() -> bool:
	var groups := range(side * 2)
	for i in ports.size():
		var a: int = groups[ports[i] % (side * 2)]
		var b: int = groups[ends[i] % (side * 2)]
		if a == b:
			return false
		for lane in groups.size():
			if groups[lane] == b:
				groups[lane] = a
	var candidates: Array[int] = []
	for i in values.size():
		if groups[i / side] == groups[side + i % side]:
			candidates.append(i)
	solution.clear()
	return _search(candidates, 0, limit, initial.duplicate()) == 1


func _search(candidates: Array[int], start: int, left: int, mirrors: Array[int]) -> int:
	if left == 0:
		if not _matches(mirrors):
			return 0
		solution = mirrors.duplicate()
		return 1
	var count := 0
	for j in range(start, candidates.size() - left + 1):
		var index := candidates[j]
		for shape in [SLASH, BACKSLASH]:
			mirrors[index] = shape
			count += _search(candidates, j + 1, left - 1, mirrors)
			if count > 1:
				return count
		mirrors[index] = EMPTY
	return count
