class_name BridgesLogic
extends DeductionPuzzle

const SIZES := [5, 7, 9, 11]

var side: int
var points: Array[Vector2i] = []
var needs: Array[int] = []
var routes: Array[Vector2i] = []
var incident: Array[Array] = []
var crossings: Array[Array] = []


func _init(level: int, clues: Array[int]) -> void:
	tier = level
	side = SIZES[level]
	for cell in clues.size():
		if clues[cell] > 0:
			points.append(Vector2i(cell % side, cell / side))
			needs.append(clues[cell])
			incident.append([])
	# Replay indices are row-major by island, right before down. Routes
	# stop at the first island, so a shared water square is always a crossing.
	var water := {}
	for i in points.size():
		for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
			var pos := points[i] + step
			while pos.x < side and pos.y < side and not points.has(pos):
				pos += step
			var other := points.find(pos)
			if other < 0:
				continue
			var index := routes.size()
			routes.append(Vector2i(i, other))
			incident[i].append(index)
			incident[other].append(index)
			crossings.append([])
			pos -= step
			while pos != points[i]:
				if water.has(pos):
					var crossed: int = water[pos]
					crossings[index].append(crossed)
					crossings[crossed].append(index)
				water[pos] = index
				pos -= step


func puzzle_data() -> Dictionary:
	var clues: Array[int] = []
	clues.resize(side * side)
	for i in points.size():
		clues[points[i].y * side + points[i].x] = needs[i]
	return {"clues": clues}


static func from_puzzle(data: Dictionary, level: int) -> BridgesLogic:
	if level < 0 or level >= SIZES.size() or data.size() != 1 or not data.get("clues") is Array:
		return null
	var n: int = SIZES[level]
	if data.clues.size() != n * n:
		return null
	var clues: Array[int] = []
	for cell in n * n:
		if not in_range(data.clues[cell], 0, 8):
			return null
		var clue := int(data.clues[cell])
		# Leave at least one water square for each bridge.
		if clue > 0 and ((cell % n > 0 and clues[cell - 1] > 0) or (cell >= n and clues[cell - n] > 0)):
			return null
		clues.append(clue)
	var model := BridgesLogic.new(level, clues)
	return model if model.solve_unique() else null


func count_at(island: int) -> int:
	var count := 0
	for route: int in incident[island]:
		count += values[route]
	return count


func blocked(index: int) -> bool:
	for other: int in crossings[index]:
		if values[other] > 0:
			return true
	return false


func min_value() -> int:
	return 0


func max_value() -> int:
	return 2


func can_set(index: int, value: int) -> bool:
	if not super.can_set(index, value) or value < 0 or value > 2:
		return false
	var delta := value - values[index]
	if delta < 0:
		return true
	var pair := routes[index]
	return not blocked(index) and count_at(pair.x) + delta <= needs[pair.x] \
			and count_at(pair.y) + delta <= needs[pair.y]


func progress() -> Vector2i:
	var full := 0
	for i in needs.size():
		if count_at(i) == needs[i]:
			full += 1
	return Vector2i(full, needs.size())


func status_text() -> String:
	if solved():
		return "All islands connected!"
	if progress().x == needs.size():
		return "All counts match. Join the islands in one network."
	return "Tap a route or drag between islands."


## Search from the clues alone. Starter generation allows just the root
## deductions; a larger budget also checks alternatives for uniqueness.
func solve_unique(budget := 1024) -> bool:
	if points.size() < 2:
		return false
	var empty: Array[int] = []
	empty.resize(routes.size())
	var maximum := empty.duplicate()
	maximum.fill(2)
	var pending: Array[Array] = [[empty.duplicate(), maximum]]
	var answer: Array[int] = []
	while not pending.is_empty():
		if budget <= 0:
			return false
		budget -= 1
		var state: Array = pending.pop_back()
		var low: Array[int] = state[0]
		var high: Array[int] = state[1]
		if not _deduce(low, high):
			continue
		if low == high:
			if not answer.is_empty():
				return false
			answer = low
			continue
		var branch := -1
		var best_score := -1
		for i in routes.size():
			if low[i] != high[i]:
				var score := (4 if high[i] - low[i] == 1 else 0) + mini(crossings[i].size(), 3)
				if score > best_score:
					best_score = score
					branch = i
		for count in range(low[branch], high[branch] + 1):
			var next_low := low.duplicate()
			var next_high := high.duplicate()
			next_low[branch] = count
			next_high[branch] = count
			pending.append([next_low, next_high])
	if answer.is_empty():
		return false
	configure(tier, empty, answer)
	return true


func _deduce(low: Array[int], high: Array[int]) -> bool:
	while true:
		if not _narrow(low, high):
			return false
		var cut_status := _force_cut_routes(low, high)
		if cut_status < 0:
			return false
		if cut_status == 0:
			return true
	return true


func _narrow(low: Array[int], high: Array[int]) -> bool:
	var changed := true
	while changed:
		changed = false
		if points.size() > 2:
			for i in routes.size():
				if low[i] == 0 and high[i] > 0:
					var pair := routes[i]
					if needs[pair.x] == high[i] and needs[pair.y] == high[i]:
						high[i] -= 1
						changed = true
		for island in needs.size():
			var remaining := needs[island]
			var spare := -needs[island]
			for i: int in incident[island]:
				remaining -= low[i]
				spare += high[i]
			if remaining < 0 or spare < 0:
				return false
			# Each route can lose at most the island's spare capacity,
			# or gain at most the island's remaining required bridges.
			for i: int in incident[island]:
				var minimum := maxi(low[i], high[i] - spare)
				var maximum := mini(high[i], low[i] + remaining)
				if low[i] != minimum or high[i] != maximum:
					low[i] = minimum
					high[i] = maximum
					changed = true
				if minimum > 0:
					for other: int in crossings[i]:
						if low[other] > 0:
							return false
						if high[other] > 0:
							high[other] = 0
							changed = true
	return true


# Single-pass iterative Tarjan bridge check on the capacity graph (high > 0).
# Returns -1 if disconnected, 1 if any cut route was forced to >= 1, 0 otherwise.
func _force_cut_routes(low: Array[int], high: Array[int]) -> int:
	var n := points.size()
	var disc := PackedInt32Array()
	disc.resize(n)
	var lowlink := PackedInt32Array()
	lowlink.resize(n)
	var parent_edge := PackedInt32Array()
	parent_edge.resize(n)
	parent_edge.fill(-1)
	var iter := PackedInt32Array()
	iter.resize(n)
	var stack: Array[int] = [0]
	var timer := 1
	disc[0] = 1
	lowlink[0] = 1
	var forced := false
	while not stack.is_empty():
		var u: int = stack[-1]
		var edges: Array = incident[u]
		if iter[u] < edges.size():
			var e: int = edges[iter[u]]
			iter[u] += 1
			if high[e] == 0 or e == parent_edge[u]:
				continue
			var pair := routes[e]
			var v := pair.y if u == pair.x else pair.x
			if disc[v] == 0:
				timer += 1
				disc[v] = timer
				lowlink[v] = timer
				parent_edge[v] = e
				stack.append(v)
			elif disc[v] < lowlink[u]:
				lowlink[u] = disc[v]
		else:
			stack.pop_back()
			var pe := parent_edge[u]
			if pe >= 0:
				var pair := routes[pe]
				var p := pair.y if u == pair.x else pair.x
				if lowlink[u] < lowlink[p]:
					lowlink[p] = lowlink[u]
				if lowlink[u] > disc[p] and low[pe] == 0:
					low[pe] = 1
					forced = true
					for other: int in crossings[pe]:
						if low[other] > 0:
							return -1
						high[other] = 0
	if timer < n:
		return -1
	return 1 if forced else 0
