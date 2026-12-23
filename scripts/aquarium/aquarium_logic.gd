class_name AquariumLogic
extends RefCounted

const SIZE_NAMES := {5: "Quick 5×5", 7: "Classic 7×7", 9: "Hard 9×9", 11: "Expert 11×11"}
const TANK_COUNTS := {5: 6, 7: 9, 9: 15, 11: 20}

var size := 0
var tanks: Array[int] = []
var row_targets: Array[int] = []
var column_targets: Array[int] = []
# First wet row in each tank. One row below its bottom means empty.
var levels: Array[int] = []
var row_counts: Array[int] = []
var column_counts: Array[int] = []
var history := UndoStack.new()
var is_completed := false


func setup(data: Dictionary) -> void:
	size = int(data["size"])
	tanks.assign(data["tanks"])
	row_targets.assign(data["row_targets"])
	column_targets.assign(data["column_targets"])
	levels.assign(data["levels"])
	var undo: Array[Dictionary] = []
	var redo: Array[Dictionary] = []
	undo.assign(data.get("undo_stack", []))
	redo.assign(data.get("redo_stack", []))
	history.load_entries(undo, redo)
	recount()


func board_state() -> Dictionary:
	return {
		"size": size,
		"tanks": tanks.duplicate(),
		"row_targets": row_targets.duplicate(),
		"column_targets": column_targets.duplicate(),
		"levels": levels.duplicate(),
	}


func serialize() -> Dictionary:
	var state := board_state()
	state["undo_stack"] = history.get_undo_entries().duplicate(true)
	state["redo_stack"] = history.get_redo_entries().duplicate(true)
	return state


## Replays go through JSON, which reads integers back as floats.
static func is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floorf(value))


static func has_valid_board(data: Dictionary) -> bool:
	if not is_integer(data.get("size")) or not TANK_COUNTS.has(int(data["size"])):
		return false
	var n := int(data["size"])
	var count: int = TANK_COUNTS[n]
	var lengths := {"tanks": n * n, "row_targets": n, "column_targets": n, "levels": count}
	for key in lengths:
		if not data.get(key) is Array or data[key].size() != lengths[key]:
			return false
		var maximum := count - 1 if key == "tanks" else n
		for value in data[key]:
			if not is_integer(value) or value < 0 or value > maximum:
				return false
	var regions: Array[int] = []
	regions.assign(data["tanks"])
	for tank in count:
		var first := regions.find(tank)
		var level := int(data["levels"][tank])
		if first < 0 or level < first / n or level > regions.rfind(tank) / n + 1:
			return false
		var pending := [first]
		var visited := {first: true}
		while not pending.is_empty():
			for neighbor in neighbors(pending.pop_back(), n):
				if regions[neighbor] == tank and not visited.has(neighbor):
					visited[neighbor] = true
					pending.append(neighbor)
		if visited.size() != regions.count(tank):
			return false
	return true


func is_valid_level(tank: int, level: int) -> bool:
	return tank >= 0 and tank < levels.size() \
		and level >= tanks.find(tank) / size and level <= tanks.rfind(tank) / size + 1


func is_wet(index: int) -> bool:
	return index / size >= levels[tanks[index]]


func tap(index: int) -> int:
	if is_completed or index < 0 or index >= tanks.size():
		return -1
	var tank := tanks[index]
	var level := index / size + (1 if is_wet(index) else 0)
	history.push({"tank": tank, "before": levels[tank], "after": level})
	set_level(tank, level)
	return tank


func undo() -> int:
	if is_completed or not history.can_undo():
		return -1
	var move := history.undo()
	set_level(move["tank"], move["before"])
	return move["tank"]


func redo() -> int:
	if is_completed or not history.can_redo():
		return -1
	var move := history.redo()
	set_level(move["tank"], move["after"])
	return move["tank"]


func set_level(tank: int, level: int) -> void:
	levels[tank] = level
	recount()


func recount() -> int:
	var wet := 0
	row_counts.resize(size)
	column_counts.resize(size)
	row_counts.fill(0)
	column_counts.fill(0)
	for index in tanks.size():
		if is_wet(index):
			wet += 1
			row_counts[index / size] += 1
			column_counts[index % size] += 1
	is_completed = row_counts == row_targets and column_counts == column_targets
	return wet


static func neighbors(index: int, n: int) -> Array[int]:
	var result: Array[int] = []
	if index % n > 0:
		result.append(index - 1)
	if index % n < n - 1:
		result.append(index + 1)
	if index >= n:
		result.append(index - n)
	if index + n < n * n:
		result.append(index + n)
	return result
