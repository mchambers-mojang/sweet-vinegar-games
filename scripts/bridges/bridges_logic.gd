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


func hint_with_reason() -> Dictionary:
	if solved():
		return _make_hint(-1, 0, "")
	# 1. Remove incorrect or blocking bridges before adding new ones.
	for i in values.size():
		if values[i] > 0 and solution[i] == 0 and can_set(i, 0):
			for other: int in crossings[i]:
				if solution[other] > 0:
					return _make_hint(i, 0, "This bridge blocks a crossing route. Remove it.")
	for i in values.size():
		if values[i] > 0 and solution[i] == 0 and can_set(i, 0):
			return _make_hint(i, 0, "This route shouldn't have a bridge. Remove it.")
	for i in values.size():
		if values[i] > solution[i] and can_set(i, solution[i]):
			return _make_hint(i, solution[i], "Too many bridges on this route. Reduce it to 1.")

	# 2. Direct island-capacity deductions.
	var pigeonhole_fallback := {}
	for u in points.size():
		var rem := needs[u] - count_at(u)
		if rem <= 0:
			continue
		var open_routes: Array[int] = []
		var caps: Array[int] = []
		var total_cap := 0
		for r: int in incident[u]:
			var pair := routes[r]
			var v := pair.y if pair.x == u else pair.x
			var cap := 0 if (values[r] == 0 and blocked(r)) else mini(2 - values[r], needs[v] - count_at(v))
			if cap > 0:
				open_routes.append(r)
				caps.append(cap)
				total_cap += cap
		if open_routes.size() == 1:
			var r := open_routes[0]
			if values[r] < solution[r] and can_set(r, solution[r]):
				var desc := "two bridges" if solution[r] == 2 else "a bridge"
				return _make_hint(r, solution[r],
						"Island %d has only one open neighbor left, so it needs %s here." % [needs[u], desc])
		if total_cap == rem and open_routes.size() > 1:
			for r in open_routes:
				if values[r] < solution[r] and can_set(r, solution[r]):
					var desc := "a double bridge" if solution[r] == 2 else "a bridge"
					return _make_hint(r, solution[r],
							"Island %d needs %d more across %d open slots, forcing %s here." % [
									needs[u], rem, total_cap, desc])
		if total_cap - rem == 1 and open_routes.size() > 1:
			for idx in open_routes.size():
				var r := open_routes[idx]
				if caps[idx] == 2 and values[r] == 0 and solution[r] > 0 and can_set(r, solution[r]):
					if solution[r] == 1:
						return _make_hint(r, 1,
								"Island %d needs %d more across %d open slots, forcing at least 1 bridge here." % [
										needs[u], rem, total_cap])
					if pigeonhole_fallback.is_empty():
						pigeonhole_fallback = {
							"index": r,
							"value": solution[r],
							"reason": "Island %d leaves only 1 spare slot, so this route must be bridged (2 total)." % needs[u],
						}

	if not pigeonhole_fallback.is_empty():
		return _make_hint(pigeonhole_fallback.index, pigeonhole_fallback.value, pigeonhole_fallback.reason)

	# 3. Avoid disconnected sub-networks (isolated pairs or cut-bridges).
	if points.size() > 2:
		for u in points.size():
			var rem := needs[u] - count_at(u)
			if rem <= 0 or count_at(u) != 0 or needs[u] > 2:
				continue
			var isolating_route := -1
			var other_routes: Array[int] = []
			for r: int in incident[u]:
				var pair := routes[r]
				var v := pair.y if pair.x == u else pair.x
				var cap := 0 if (values[r] == 0 and blocked(r)) else mini(2 - values[r], needs[v] - count_at(v))
				if cap <= 0:
					continue
				if needs[v] == needs[u] and count_at(v) == 0 and isolating_route < 0:
					isolating_route = r
				else:
					other_routes.append(r)
			if isolating_route >= 0 and not other_routes.is_empty():
				for r in other_routes:
					if values[r] < solution[r] and can_set(r, solution[r]):
						return _make_hint(r, solution[r],
								"Bridging only matching %d-islands would isolate a sub-network, so connect here." % needs[u])

	for r in routes.size():
		if values[r] == 0 and solution[r] > 0 and can_set(r, solution[r]) and _is_cut_route(r):
			return _make_hint(r, solution[r],
					"Without a bridge here, the islands would split into separate networks.")

	# 4. General multi-step fallback.
	for i in values.size():
		if values[i] != solution[i] and can_set(i, solution[i]):
			if solution[i] == 2:
				return _make_hint(i, 2, "Nearby island counts and crossings force 2 bridges on this route.")
			if solution[i] == 1:
				return _make_hint(i, 1, "Nearby island counts and crossings force 1 bridge on this route.")
			return _make_hint(i, 0, "This route must stay empty so the other islands can connect.")
	return _make_hint(-1, 0, "")


func _is_cut_route(excluded: int) -> bool:
	var seen := PackedByteArray()
	seen.resize(points.size())
	var queue: Array[int] = [0]
	seen[0] = 1
	var visited := 1
	while not queue.is_empty():
		var u: int = queue.pop_back()
		for r: int in incident[u]:
			if r == excluded:
				continue
			var pair := routes[r]
			var v := pair.y if pair.x == u else pair.x
			if seen[v]:
				continue
			if values[r] == 0 and (blocked(r) or count_at(u) >= needs[u] or count_at(v) >= needs[v]):
				continue
			seen[v] = 1
			visited += 1
			queue.append(v)
	return visited < points.size()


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
