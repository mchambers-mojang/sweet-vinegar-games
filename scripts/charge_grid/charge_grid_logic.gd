class_name ChargeGridLogic
extends RefCounted

const SIZES: Array[Vector2i] = [Vector2i(4, 3), Vector2i(4, 4), Vector2i(5, 4)]
const HOLES: Array[int] = [2, 2, 3]
const MODES: Array[String] = ["easy", "medium", "hard"]

var tier: int
var width: int
var height: int
# Positive numbers carry charge. The two corners hold negative remaining capacities.
var initial: Array[int]
var values: Array[int]
var history := UndoStack.new()
var hints_used := 0
var route: Array[Vector2i] = []
var is_completed := false
var dead_end := false
var _links: Array[int] = []


func _init(level: int, cells: Array[int]) -> void:
	tier = level
	width = SIZES[tier].x
	height = SIZES[tier].y
	initial = cells.duplicate()
	values = cells.duplicate()
	for cell in cells.size():
		var links := 0
		for other in neighbors(cell, width, cells.size()):
			links |= 1 << other
		_links.append(links)
	_refresh()


static func neighbors(cell: int, columns: int, area: int) -> Array[int]:
	var result: Array[int] = []
	if cell % columns > 0:
		result.append(cell - 1)
	if cell % columns < columns - 1:
		result.append(cell + 1)
	if cell >= columns:
		result.append(cell - columns)
	if cell + columns < area:
		result.append(cell + columns)
	return result


func beside(source: int, target: int) -> bool:
	return source >= 0 and source < values.size() and target >= 0 and target < values.size() \
			and (_links[source] & (1 << target)) != 0


func can_move(source: int, target: int) -> bool:
	return beside(source, target) and values[source] > 0 \
			and (values[target] > 0 or values[source] <= -values[target])


func move(source: int, target: int) -> bool:
	if dead_end or not can_move(source, target):
		return false
	history.push({"before": values.duplicate(), "move": [source, target]})
	_apply([source, target])
	return true


func reset() -> bool:
	if is_completed or values == initial:
		return false
	history.push({"before": values.duplicate(), "move": []})
	_apply([])
	return true


func undo() -> bool:
	if is_completed or not history.can_undo():
		return false
	values = history.undo().before.duplicate()
	_refresh()
	return true


func redo() -> bool:
	if not history.can_redo():
		return false
	_apply(history.redo().move)
	return true


func _apply(action: Array) -> void:
	if action.is_empty():
		values = initial.duplicate()
	else:
		values[action[1]] += values[action[0]]
		values[action[0]] = 0
	_refresh()


func _refresh() -> void:
	var live := 0
	for i in values.size():
		if values[i] > 0:
			live |= 1 << i
	is_completed = live == 0 and values[0] == 0 and values[-1] == 0
	route = _split(-values[0], 0, _links[0] & live, live, live)
	dead_end = not is_completed and route.is_empty()


# Every delivery belongs to a connected tree rooted at A or B. Grow only
# connected sets from A. Conservation fixes B's sum, but it must still connect.
func _split(need: int, group: int, frontier: int, available: int, live: int) -> Array[Vector2i]:
	if need == 0:
		var rest := live ^ group
		var second := _tree(values.size() - 1, rest)
		if rest != 0 and second.is_empty():
			return []
		var first := _tree(0, group)
		first.append_array(second)
		return first
	for i in values.size():
		var bit := 1 << i
		if not (frontier & bit):
			continue
		# Once this branch returns, exclude i from later branches at this depth.
		available &= ~bit
		if values[i] <= need:
			var next := (frontier | _links[i]) & available
			var path := _split(need - values[i], group | bit, next, available, live)
			if not path.is_empty():
				return path
	return []


func _tree(root: int, mask: int) -> Array[Vector2i]:
	var queue: Array[int] = [root]
	var edges: Array[Vector2i] = []
	var index := 0
	while index < queue.size() and mask != 0:
		var parent := queue[index]
		index += 1
		var children := _links[parent] & mask
		mask &= ~children
		for i in values.size():
			if children & (1 << i):
				queue.append(i)
				edges.append(Vector2i(i, parent))
	if mask != 0:
		return []
	edges.reverse() # Drain leaves before removing the squares they depend on.
	return edges


func serialize() -> Dictionary:
	# Store commands, not mutable snapshots or a solution. A new recording
	# started on resume can still undo moves made before the replay began.
	var actions := []
	for entry in history.get_undo_entries():
		actions.append(entry.move.duplicate())
	var redo_entries := history.get_redo_entries()
	for i in range(redo_entries.size() - 1, -1, -1):
		actions.append(redo_entries[i].move.duplicate())
	return {"tier": tier, "width": width, "height": height, "initial": initial.duplicate(),
			"actions": actions, "cursor": history.undo_size(), "hints_used": hints_used}


# JSON replays decode integers as floats.
static func in_range(value: Variant, low: int, high: int) -> bool:
	return (value is int or (value is float and is_finite(value) and value == floorf(value))) \
			and value >= low and value <= high


static func from_state(data: Dictionary) -> ChargeGridLogic:
	if not in_range(data.get("tier"), 0, SIZES.size() - 1):
		return null
	var level := int(data.tier)
	var size: Vector2i = SIZES[level]
	if not in_range(data.get("width"), size.x, size.x) or not in_range(data.get("height"), size.y, size.y) \
			or not data.get("initial") is Array or data.initial.size() != size.x * size.y \
			or not data.get("actions") is Array or not in_range(data.get("cursor"), 0, data.actions.size()) \
			or not in_range(data.get("hints_used"), 0, 0x7fffffff):
		return null
	var cells: Array[int] = []
	var sum := 0
	for i in data.initial.size():
		var value: Variant = data.initial[i]
		if i == 0 or i == data.initial.size() - 1:
			if not in_range(value, -9 * data.initial.size(), -1):
				return null
		elif not in_range(value, 0, 9):
			return null
		cells.append(int(value))
		sum += int(value)
	if sum != 0 or cells.count(0) != HOLES[level]:
		return null
	var model := ChargeGridLogic.new(level, cells)
	if model.dead_end:
		return null
	for action in data.actions:
		if not action is Array:
			return null
		if action.is_empty():
			if not model.reset():
				return null
		elif action.size() != 2 or not in_range(action[0], 0, cells.size() - 1) \
				or not in_range(action[1], 0, cells.size() - 1) \
				or not model.move(int(action[0]), int(action[1])) or model.is_completed:
			return null
	while model.history.undo_size() > data.cursor:
		model.undo()
	model.hints_used = int(data.hints_used)
	return model
