class_name ParcelPostLogic
extends RefCounted

const MODES := ["starter", "tricky", "challenge"]
const LETTERS := "ABCD"
const RESTART := -1

var tier: int
var size: int
var total: int
var stops: String # Uppercase boxes, lowercase houses, dots elsewhere.
var roads: Array
var route: Array[int] = []
var neighbors: Array[Array] = []
var path: Array[int] = []
var bag := ""
var delivered := ""
var used := 0
var hints_used := 0
var history := UndoStack.new()
var at: int:
	get: return path[-1]
var is_completed: bool:
	get: return delivered.length() == total


func _init(level: int, locations: String, streets: Array, solution: Array) -> void:
	tier = level
	size = tier + 3
	total = tier + 2
	stops = locations
	roads = streets
	route.assign(solution)
	for i in size * size:
		neighbors.append([])
	for road: Array in roads:
		var a := int(road[0])
		var b := int(road[1])
		neighbors[a].append(b)
		neighbors[b].append(a)
	path.append(route[0])


# Each intersection owns two bits: its east street and its south street.
static func edge(a: int, b: int) -> int:
	return 1 << (2 * mini(a, b) + int(absi(a - b) > 1))


func served(i: int) -> bool:
	var item := stops[i]
	return item.to_upper() in delivered or item in bag


func obstacle(i: int) -> String:
	if i not in neighbors[at]:
		return "Choose a stop connected to the van by one street."
	if used & edge(at, i):
		return "That street is spent both ways. Pick a dotted street or undo."
	if bag.length() == 2 and stops[i] in LETTERS and not served(i):
		return "Bag full. Deliver a parcel before taking another box."
	return ""


func stranded() -> bool:
	for i: int in neighbors[at]:
		if obstacle(i).is_empty():
			return false
	return not is_completed


func drive(i: int) -> bool:
	if is_completed or not obstacle(i).is_empty():
		return false
	history.push({"before": path.duplicate(), "target": i})
	_enter(i)
	return true


func restart() -> bool:
	if is_completed or path.size() == 1:
		return false
	history.push({"before": path.duplicate(), "target": RESTART})
	_reset()
	return true


func undo() -> bool:
	if is_completed or not history.can_undo():
		return false
	var before: Array = history.undo().before
	_reset()
	for j in range(1, before.size()):
		_enter(before[j])
	return true


func redo() -> bool:
	if is_completed or not history.can_redo():
		return false
	var target: int = history.redo().target
	if target == RESTART:
		_reset()
	else:
		_enter(target)
	return true


func _reset() -> void:
	path = [route[0]]
	bag = ""
	delivered = ""
	used = 0


func _enter(i: int) -> void:
	used |= edge(at, i)
	path.append(i)
	var item := stops[i]
	if item == "." or served(i):
		return
	var letter := item.to_upper()
	if item == letter:
		bag += letter
	elif letter in bag:
		bag = bag.replace(letter, "")
		delivered += letter


# A negative result counts streets to undo. Search the player's own branch
# before recommending a retreat; the construction route is not the only win.
func hint() -> int:
	if is_completed:
		return -1
	var probe := ParcelPostLogic.new(tier, stops, roads, route)
	for length in range(path.size(), 1, -1):
		if path.slice(0, length) == route.slice(0, length):
			return route[length] if length == path.size() else length - path.size()
		probe._reset()
		for j in range(1, length):
			probe._enter(path[j])
		var next := probe._next_street()
		if next >= 0:
			return next if length == path.size() else length - path.size()
	return route[1] if path.size() == 1 else 1 - path.size()


func _next_street() -> int:
	var previous_bag := bag
	var previous_delivered := delivered
	for i: int in neighbors[at]:
		if not obstacle(i).is_empty():
			continue
		_enter(i)
		if is_completed or _next_street() >= 0:
			return i
		path.pop_back()
		used ^= edge(at, i)
		bag = previous_bag
		delivered = previous_delivered
	return -1


func serialize() -> Dictionary:
	var actions := []
	for entry in history.get_undo_entries():
		actions.append(entry.target)
	var future := history.get_redo_entries()
	for i in range(future.size() - 1, -1, -1):
		actions.append(future[i].target)
	return {"tier": tier, "stops": stops, "roads": roads.duplicate(true), "route": route.duplicate(),
			"actions": actions, "cursor": history.undo_size(), "hints_used": hints_used}


static func from_state(data: Dictionary) -> ParcelPostLogic:
	if data.get("is_completed", false) or not DeductionPuzzle.in_range(data.get("tier"), 0, 2) \
			or not data.get("actions") is Array or not DeductionPuzzle.in_range(data.get("cursor"), 0, data.actions.size()) \
			or not DeductionPuzzle.in_range(data.get("hints_used"), 0, 0x7fffffff):
		return null
	var level := int(data.tier)
	var n := level + 3
	if not data.get("stops") is String or data.stops.length() != n * n \
			or not data.get("roads") is Array or data.roads.size() > 23 \
			or not data.get("route") is Array or data.route.size() < 2 or data.route.size() > data.roads.size() + 1:
		return null
	var letters := LETTERS.left(level + 2)
	for symbol in letters + letters.to_lower():
		if data.stops.count(symbol) != 1:
			return null
	if data.stops.count(".") != n * n - 2 * letters.length():
		return null
	var mask := 0
	for road in data.roads:
		if not road is Array or road.size() != 2 or not DeductionPuzzle.in_range(road[0], 0, n * n - 1) \
				or not DeductionPuzzle.in_range(road[1], 0, n * n - 1):
			return null
		var a := int(road[0])
		var b := int(road[1])
		if not (b == a + n or (b == a + 1 and a / n == b / n)) or mask & edge(a, b):
			return null
		mask |= edge(a, b)
	for i in data.route:
		if not DeductionPuzzle.in_range(i, 0, n * n - 1):
			return null
	var model := ParcelPostLogic.new(level, data.stops, data.roads, data.route)
	if model.stops[model.at] != ".":
		return null
	for j in range(1, model.route.size()):
		var i := model.route[j]
		if model.is_completed or not model.obstacle(i).is_empty():
			return null
		model._enter(i)
	if not model.is_completed:
		return null
	model._reset()
	for target in data.actions:
		if not DeductionPuzzle.in_range(target, RESTART, n * n - 1):
			return null
		if target == RESTART:
			if not model.restart():
				return null
		elif not model.drive(int(target)) or model.is_completed:
			return null
	while model.history.undo_size() > int(data.cursor):
		model.undo()
	model.hints_used = int(data.hints_used)
	return model
