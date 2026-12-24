class_name DeductionPuzzle
extends RefCounted

## A move changes one indexed route, edge or cell. The puzzle owns the rules;
## undo, replay and hints use the same edit operation as the player.
const MODES: Array[String] = ["starter", "challenge", "hard", "expert"]
const EVENTS: Array[String] = ["puzzle_edit", "hint_applied", "undo_applied", "redo_applied", "board_reset"]
const MIN_VALUE := -1
const MAX_VALUE := 6

var tier: int
var initial: Array[int]
var values: Array[int]
var solution: Array[int]
var history := UndoStack.new()
var hints_used := 0
var is_completed: bool:
	get:
		return solved()


func configure(level: int, start: Array[int], answer: Array[int]) -> void:
	tier = level
	initial = start.duplicate()
	values = start.duplicate()
	solution = answer.duplicate()


func can_set(index: int, value: int) -> bool:
	return index >= 0 and index < values.size() and values[index] != value


func min_value() -> int:
	return MIN_VALUE


func max_value() -> int:
	return MAX_VALUE


func solved() -> bool:
	return values == solution


func progress() -> Vector2i:
	return Vector2i(values.size() - values.count(0), values.size())


func status_text() -> String:
	return ""


func puzzle_data() -> Dictionary:
	return {}


func hint() -> Vector2i:
	# Remove conflicting placements before adding anything they could block.
	for i in values.size():
		if values[i] != 0 and values[i] != solution[i] and can_set(i, solution[i]):
			return Vector2i(i, solution[i])
	for i in values.size():
		if values[i] != solution[i] and can_set(i, solution[i]):
			return Vector2i(i, solution[i])
	return Vector2i(-1, 0)


func move(index: int, value: int) -> bool:
	if is_completed or not can_set(index, value):
		return false
	history.push({"index": index, "before": values[index], "value": value})
	values[index] = value
	return true


func reset() -> bool:
	if is_completed or values == initial:
		return false
	history.push({"index": -1, "before": values})
	values = initial.duplicate()
	return true


func undo() -> bool:
	if is_completed or not history.can_undo():
		return false
	var entry := history.undo()
	if entry.index == -1:
		values = entry.before
	else:
		values[entry.index] = entry.before
	return true


func redo() -> bool:
	if is_completed or not history.can_redo():
		return false
	var entry := history.redo()
	if entry.index == -1:
		values = initial.duplicate()
	else:
		values[entry.index] = entry.value
	return true


func apply_action(event: String, payload: Dictionary) -> bool:
	match event:
		"undo_applied":
			return undo()
		"redo_applied":
			return redo()
		"board_reset":
			return reset()
		"puzzle_edit", "hint_applied":
			if not in_range(payload.get("index"), 0, values.size() - 1) \
					or not in_range(payload.get("value"), min_value(), max_value()):
				return false
			if not move(int(payload.index), int(payload.value)):
				return false
			if event == "hint_applied":
				hints_used += 1
			return true
	return false


func serialize() -> Dictionary:
	# A replay started after resuming must still be able to undo earlier edits.
	var actions := []
	var entries := history.get_undo_entries().duplicate()
	var future := history.get_redo_entries().duplicate()
	future.reverse()
	entries.append_array(future)
	for entry in entries:
		actions.append([] if entry.index == -1 else [entry.index, entry.value])
	return {"tier": tier, "puzzle": puzzle_data(), "actions": actions,
			"cursor": history.undo_size(), "hints_used": hints_used}


func restore_history(data: Dictionary) -> bool:
	if not data.get("actions") is Array or not in_range(data.get("cursor"), 0, data.actions.size()) \
			or not in_range(data.get("hints_used"), 0, 0x7fffffff):
		return false
	for action in data.actions:
		if not action is Array:
			return false
		if action.is_empty():
			if not reset():
				return false
		elif action.size() != 2 or not in_range(action[0], 0, values.size() - 1) \
				or not in_range(action[1], min_value(), max_value()) or not move(int(action[0]), int(action[1])) or is_completed:
			return false
	while history.undo_size() > data.cursor:
		undo()
	hints_used = int(data.hints_used)
	return true


static func mode_name(modes: PackedStringArray, level: int) -> String:
	if level >= 0 and level < modes.size():
		return modes[level].capitalize()
	return ""


static func in_range(value: Variant, low: int, high: int) -> bool:
	# JSON recordings decode whole numbers as floats.
	return (value is int or (value is float and is_finite(value) and value == floorf(value))) \
			and value >= low and value <= high
