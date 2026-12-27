class_name ParcelPostGenerator
extends RefCounted

const GENERATOR_VERSION := 2
const CHALLENGE := 2

const EXAMPLES := [
	{
		"name": "Market square", "stops": "aB.b...A.",
		"roads": [[0, 1], [0, 3], [1, 4], [3, 4], [3, 6], [4, 5], [5, 8], [6, 7], [7, 8]],
		"route": [6, 7, 8, 5, 4, 1, 0, 3],
	},
	{
		"name": "The old quay", "stops": "..a..b.CA.B...c.",
		"roads": [[2, 3], [2, 6], [3, 7], [5, 6], [5, 9], [6, 7], [6, 10], [8, 9],
				[8, 12], [9, 10], [9, 13], [10, 14], [12, 13], [13, 14]],
		"route": [12, 8, 9, 10, 6, 2, 3, 7, 6, 5, 9, 13, 14],
	},
	{
		"name": "Last collection", "stops": "..Db..c..C...a.A.B....d..",
		"roads": [[2, 3], [2, 7], [3, 8], [6, 7], [6, 11], [7, 8], [7, 12], [8, 9],
				[9, 14], [11, 12], [11, 16], [12, 13], [12, 17], [13, 18], [14, 19],
				[15, 16], [15, 20], [16, 17], [16, 21], [17, 22], [18, 19], [20, 21], [21, 22]],
		"route": [20, 15, 16, 17, 12, 13, 18, 19, 14, 9, 8, 3, 2, 7, 6, 11, 16, 21, 22],
	},
]

# All pickup/drop orders that use both slots without needing a third.
const SCHEDULES := ["PPDPDPDD", "PDPPDPDD", "PPDDPPDD", "PPDPDDPD", "PDPDPPDD", "PDPPDDPD", "PPDDPDPD"]


static func generate(tier: int, puzzle_seed: int, legacy := false, cancelled := Callable()) -> ParcelPostLogic:
	if tier < 0 or tier >= EXAMPLES.size() or puzzle_seed < 0:
		return null
	if puzzle_seed == 0:
		var example: Dictionary = EXAMPLES[tier]
		return ParcelPostLogic.new(tier, example.stops, example.roads, example.route)
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	if tier == CHALLENGE and not legacy:
		return _challenge(rng, cancelled)
	var n := tier + 3
	var start := (n - 1) * (rng.randi_range(0, 1) + n * rng.randi_range(0, 1))
	var route: Array[int] = [start]
	if not _extend(rng, n, route, 0, [7, 12, 18][tier], tier):
		return null

	# Original codes use single-visit stops and always refill after a drop.
	var available: Array[int] = []
	for i in route:
		if i != start and route.count(i) == 1:
			available.append(i)
	var stops := _stops(rng, tier, available, ["PPDD", "PPDPDD", "PPDPDPDD"][tier])
	return ParcelPostLogic.new(tier, stops, _roads(rng, tier, route), route)


static func _stops(rng: RandomNumberGenerator, tier: int, available: Array[int], schedule: String) -> String:
	var n := tier + 3
	var stops := ".".repeat(n * n)
	var letters := ParcelPostLogic.LETTERS.left(tier + 2)
	var bag := ""
	var count := schedule.length()
	for j in count:
		var lo := j * available.size() / count
		var hi := (j + 1) * available.size() / count - 1
		var i := available[-1] if j == count - 1 else available[rng.randi_range(lo, hi)]
		if stops[i] != ".":
			return ""
		if schedule[j] == "P":
			var pickup := letters[rng.randi_range(0, letters.length() - 1)]
			letters = letters.replace(pickup, "")
			bag += pickup
			stops[i] = pickup
		else:
			var drop := bag[rng.randi_range(0, bag.length() - 1)]
			bag = bag.replace(drop, "")
			stops[i] = drop.to_lower()
	return stops


static func _roads(rng: RandomNumberGenerator, tier: int, route: Array[int]) -> Array:
	var n := tier + 3
	var limit: int = [9, 15, 23][tier]
	var start := route[0]
	var roads := []
	for j in range(1, route.size()):
		var a := route[j - 1]
		var b := route[j]
		roads.append([mini(a, b), maxi(a, b)])
	var forks := []
	for i in n * n:
		if i not in route:
			continue
		for other in [i + 1, i + n]:
			if other not in route or [i, other] in roads or (other == i + 1 and i / n != other / n):
				continue
			if start in [i, other] and roads.size() < limit:
				roads.append([i, other])
			else:
				forks.append([i, other])
	while not forks.is_empty() and roads.size() < limit:
		roads.append(forks.pop_at(rng.randi_range(0, forks.size() - 1)))
	roads.sort()
	return roads


static func _challenge(rng: RandomNumberGenerator, cancelled: Callable) -> ParcelPostLogic:
	# Bound attempts, not elapsed time: a code must play the same on every device.
	for attempt in 1024:
		if cancelled.is_valid() and cancelled.call():
			return null
		var route: Array[int] = [rng.randi_range(0, 24)]
		if not _extend(rng, 5, route, 0, rng.randi_range(17, 21)) or not _spans_board(route):
			continue
		var schedule: String = SCHEDULES[rng.randi_range(0, SCHEDULES.size() - 1)]
		var stops := _stops(rng, 2, route.slice(1), schedule)
		if stops.is_empty() or stops[route[0]] != ".":
			continue
		var roads := _roads(rng, 2, route)
		while roads.size() >= 21:
			if cancelled.is_valid() and cancelled.call():
				return null
			var model := ParcelPostLogic.new(2, stops, roads, route)
			var required := _trace_candidate(model, schedule)
			if not required:
				break
			model._reset()
			if not _find_alternate(model):
				model._reset()
				return model
			# Cut only a street exclusive to the alternate win. If it merely
			# reordered the same streets, this layout can't be repaired.
			var shortcut := model.used & ~required
			if not shortcut:
				break
			for j in roads.size():
				var road: Array = roads[j]
				if shortcut & ParcelPostLogic.edge(road[0], road[1]):
					roads.remove_at(j)
					break
	push_warning("Parcel Post: no unique route found")
	return null


static func prefetch_spec() -> Dictionary:
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key("parcel_post", CHALLENGE),
		"seed": puzzle_seed,
		"work": func(cancelled: Callable) -> ParcelPostLogic:
			return generate(CHALLENGE, puzzle_seed, false, cancelled),
	}


static func _spans_board(route: Array[int]) -> bool:
	var rows := {}
	var columns := {}
	var seen := {}
	for i in route:
		rows[i / 5] = true
		columns[i % 5] = true
		seen[i] = true
	var revisits := route.size() - seen.size()
	return rows.size() == 5 and columns.size() == 5 and revisits >= 1 and revisits <= 4


# Repeated stops can trigger an automatic pickup or drop earlier than planned.
# Keep the street mask only for routes with real forks and a reason to plan
# ahead: pass a house before collecting its box, or skirt a third pickup.
static func _trace_candidate(model: ParcelPostLogic, schedule: String) -> int:
	if model.neighbors[model.at].size() < 2:
		return 0
	var actual := ""
	var forks := 0
	var needs_timing := false
	for i: int in model.route.slice(1):
		if model.is_completed or not model.obstacle(i).is_empty():
			return 0
		var fork := false
		for b: int in model.neighbors[model.at]:
			if b == i or model.used & ParcelPostLogic.edge(model.at, b):
				continue
			if model.obstacle(b).is_empty():
				fork = true
			else:
				needs_timing = true
		forks += int(fork)
		var size := model.bag.length()
		model._enter(i)
		if model.bag.length() != size:
			actual += "P" if model.bag.length() > size else "D"
		elif model.stops[i] != "." and not model.served(i):
			needs_timing = true
	return model.used if actual == schedule and forks >= 7 and needs_timing else 0


# Every other win must first diverge at one of these forks. The hint search
# leaves the model on a winning trail on success, or at the probe on failure.
static func _find_alternate(model: ParcelPostLogic) -> bool:
	for j in range(1, model.route.size()):
		var a := model.at
		for b: int in model.neighbors[a]:
			if b == model.route[j] or not model.obstacle(b).is_empty():
				continue
			var bag := model.bag
			var delivered := model.delivered
			model._enter(b)
			if model.is_completed or model._next_street() >= 0:
				return true
			model.path.pop_back()
			model.used ^= ParcelPostLogic.edge(a, b)
			model.bag = bag
			model.delivered = delivered
		model._enter(model.route[j])
	return false


# A negative return count lets the trail revisit any junction, even the final
# house. Legacy routes need an exact count and a fresh stop for the last drop.
static func _extend(rng: RandomNumberGenerator, n: int, route: Array[int], used: int,
		left: int, returns := -1) -> bool:
	if left == 0:
		return returns <= 0
	var a := route[-1]
	var choices := []
	for b: int in [a - n, a + n, a - 1, a + 1]:
		if b < 0 or b >= n * n or (absi(b - a) == 1 and a / n != b / n) or used & ParcelPostLogic.edge(a, b):
			continue
		if returns >= 0 and b in route and (returns == 0 or left == 1 or b / n in [0, n - 1] or b % n in [0, n - 1]):
			continue
		choices.append(b)
	while not choices.is_empty():
		var b: int = choices.pop_at(rng.randi_range(0, choices.size() - 1))
		var revisit := int(b in route)
		route.append(b)
		if _extend(rng, n, route, used | ParcelPostLogic.edge(a, b), left - 1, returns - revisit):
			return true
		route.pop_back()
	return false
