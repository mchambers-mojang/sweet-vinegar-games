class_name HarborLogic
extends RefCounted

const EMPTY := 0
const SHIP := 1
const WATER := 2

var puzzle: HarborPuzzle
var cells := PackedByteArray()
var history := UndoStack.new()
var hints_used := 0
var counts := PackedInt32Array()
var ship_count := 0
var conflicts := PackedByteArray()
var wrong_lines := PackedByteArray()
var problem := ""
var is_completed := false


func _init(chart: HarborPuzzle) -> void:
	puzzle = chart
	cells.resize(chart.size * chart.size)
	for i in chart.bows:
		cells[i] = SHIP
	for i in chart.water:
		cells[i] = WATER
	counts.resize(2 * chart.size)
	wrong_lines.resize(counts.size())
	conflicts.resize(cells.size())
	_refresh()


func fixed(i: int) -> bool:
	return puzzle.bows.has(i) or i in puzzle.water


func mark(i: int, tool: int) -> bool:
	if is_completed or i < 0 or i >= cells.size() or fixed(i) or tool not in [SHIP, WATER]:
		return false
	history.push({"before": cells.duplicate(), "action": [i, tool]})
	cells[i] = EMPTY if cells[i] == tool else tool
	_refresh()
	return true


func can_fill_line(line: int) -> bool:
	if is_completed or line < 0 or line >= counts.size() or counts[line] != puzzle.targets[line]:
		return false
	for offset in puzzle.size:
		if cells[puzzle.line_cell(line, offset)] == EMPTY:
			return true
	return false


func fill_line(line: int) -> bool:
	if not can_fill_line(line):
		return false
	var before := cells.duplicate()
	for offset in puzzle.size:
		var i := puzzle.line_cell(line, offset)
		if cells[i] == EMPTY:
			cells[i] = WATER
	history.push({"before": before, "action": [line]})
	_refresh()
	return true


func undo() -> bool:
	if is_completed or not history.can_undo():
		return false
	var entry := history.undo()
	entry.after = cells
	cells = entry.before.duplicate()
	_refresh()
	return true


func redo() -> bool:
	if is_completed or not history.can_redo():
		return false
	cells = history.redo().after.duplicate()
	_refresh()
	return true


func hint_cell() -> int:
	for i in cells.size():
		if cells[i] != EMPTY and (cells[i] == SHIP) != puzzle.has_ship(i):
			return i
	for i in puzzle.bows:
		var next := i + puzzle.bows[i]
		if cells[next] == EMPTY:
			return next
	for i in cells.size():
		if cells[i] == EMPTY and puzzle.has_ship(i):
			return i
	return -1


func _refresh() -> void:
	counts.fill(0)
	conflicts.fill(0)
	wrong_lines.fill(0)
	ship_count = 0
	problem = ""
	var n := puzzle.size
	var occupied := PackedInt32Array()
	occupied.resize(n)
	for i in cells.size():
		if cells[i] != SHIP:
			continue
		ship_count += 1
		occupied[i / n] |= 1 << (i % n)
		counts[i / n] += 1
		counts[n + i % n] += 1
		for dx: int in [-1, 1]:
			var j := i + n + dx
			if j < cells.size() and absi(i % n - j % n) == 1 and cells[j] == SHIP:
				conflicts[i] = 1
				conflicts[j] = 1
				problem = "Ships must be straight and cannot touch, even at corners."
	for i in puzzle.bows:
		var step := puzzle.bows[i]
		if cells[i + step] == WATER:
			conflicts[i + step] = 1
			problem = "The arrow points to a ship square, not water."
		for d: int in [1, -1, n, -n]:
			if d != step and puzzle.neighbor(i, d) and cells[i + d] == SHIP:
				conflicts[i + d] = 1
				problem = "A bow is an end. Extend it only along the arrow."
	for line in counts.size():
		var room := 0
		for offset in n:
			if cells[puzzle.line_cell(line, offset)] != WATER:
				room += 1
		var need := puzzle.targets[line]
		if counts[line] > need or room < need:
			wrong_lines[line] = 1
			if problem.is_empty():
				var label := "Row %d" % (line + 1) if line < n else "Column %d" % (line - n + 1)
				problem = "%s needs %d. " % [label, need] + (
						"Remove a ship square." if counts[line] > need else "Clear some water.")
	if problem.is_empty():
		var lengths := puzzle.ship_lengths(occupied)
		if not lengths.is_empty() and lengths[0] > puzzle.fleet[0]:
			problem = "The longest ship is %d squares. Leave a gap." % puzzle.fleet[0]
		elif ship_count == puzzle.total and lengths != puzzle.fleet:
			problem = "Check the fleet lengths. Adjacent squares form one ship."
	is_completed = occupied == puzzle.solution


func serialize() -> Dictionary:
	var data := puzzle.serialize()
	var actions := []
	for entry in history.get_undo_entries():
		actions.append(entry.action.duplicate())
	var future := history.get_redo_entries()
	for i in range(future.size() - 1, -1, -1):
		actions.append(future[i].action.duplicate())
	data.merge({"actions": actions, "cursor": history.undo_size(), "hints_used": hints_used})
	return data


static func from_state(data: Dictionary) -> HarborLogic:
	if data.get("is_completed", false) or not data.get("actions") is Array \
			or not DeductionPuzzle.in_range(data.get("cursor"), 0, data.actions.size()) \
			or not DeductionPuzzle.in_range(data.get("hints_used"), 0, 0x7fffffff):
		return null
	var chart := HarborPuzzle.from_state(data)
	if not chart:
		return null
	var model := HarborLogic.new(chart)
	for action in data.actions:
		if not action is Array or action.size() not in [1, 2] \
				or not DeductionPuzzle.in_range(action[0], 0, model.cells.size() - 1):
			return null
		if action.size() == 1:
			if not model.fill_line(int(action[0])):
				return null
		elif not DeductionPuzzle.in_range(action[1], SHIP, WATER) \
				or not model.mark(int(action[0]), int(action[1])) or model.is_completed:
			return null
	while model.history.undo_size() > int(data.cursor):
		model.undo()
	model.hints_used = int(data.hints_used)
	return model
