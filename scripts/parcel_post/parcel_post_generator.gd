class_name ParcelPostGenerator
extends RefCounted

const GENERATOR_VERSION := 2
const CHALLENGE := ParcelPostLogic.CHALLENGE
const HARD := 3
const EXPERT := 4
const ROUTE_LENGTHS := {CHALLENGE: Vector2i(17, 21), HARD: Vector2i(24, 28), EXPERT: Vector2i(32, 37)}
const MIN_ROADS := {CHALLENGE: 21, HARD: 29, EXPERT: 38}
const MIN_FORKS := {CHALLENGE: 7, HARD: 11, EXPERT: 14}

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
	if tier < 0 or tier > ParcelPostLogic.MAX_TIER or puzzle_seed < 0 or (legacy and tier > CHALLENGE):
		return null
	if puzzle_seed == 0 and tier < EXAMPLES.size():
		var example: Dictionary = EXAMPLES[tier]
		return ParcelPostLogic.new(tier, example.stops, example.roads, example.route)
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	if tier >= CHALLENGE and not legacy:
		return _verified_map(rng, tier, cancelled)
	var n := tier + 3
	var start := (n - 1) * (rng.randi_range(0, 1) + n * rng.randi_range(0, 1))
	var route: Array[int] = [start]
	if not _extend(rng, n, route, {}, [7, 12, 18][tier], tier):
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
	var limit: int = ParcelPostLogic.ROAD_LIMITS[tier]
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


static func _schedule(rng: RandomNumberGenerator, tier: int) -> String:
	if tier == CHALLENGE:
		return SCHEDULES[rng.randi_range(0, SCHEDULES.size() - 1)]
	# With one parcel aboard, either fill the bag first or empty it first.
	var schedule := "P"
	for i in tier + 1:
		schedule += "PD" if rng.randi_range(0, 1) else "DP"
	return schedule + "D"


static func _verified_map(rng: RandomNumberGenerator, tier: int, cancelled: Callable) -> ParcelPostLogic:
	var n := tier + 3
	var lengths: Vector2i = ROUTE_LENGTHS[tier]
	# Bound attempts, not elapsed time: a code must play the same on every device.
	for attempt in (1024 if tier == CHALLENGE else 4096):
		if cancelled.is_valid() and cancelled.call():
			return null
		var route: Array[int] = [rng.randi_range(0, n * n - 1)]
		if not _extend(rng, n, route, {}, rng.randi_range(lengths.x, lengths.y)) or not _spans_board(route, n):
			continue
		for trial in (1 if tier == CHALLENGE else 3):
			var schedule := _schedule(rng, tier)
			if "PP" not in schedule:
				continue
			var stops := _stops(rng, tier, route.slice(1), schedule)
			if stops.is_empty() or stops[route[0]] != ".":
				continue
			var model := _verify(tier, stops, _roads(rng, tier, route), route, schedule, cancelled)
			if model:
				return model
			if cancelled.is_valid() and cancelled.call():
				return null
	push_warning("Parcel Post: no unique route found")
	return null


static func _verify(tier: int, stops: String, roads: Array, route: Array[int], schedule: String,
		cancelled: Callable) -> ParcelPostLogic:
	while roads.size() >= MIN_ROADS[tier]:
		if cancelled.is_valid() and cancelled.call():
			return null
		var model := ParcelPostLogic.new(tier, stops, roads, route)
		if not _trace_candidate(model, schedule):
			return null
		var extras := roads.filter(func(road: Array) -> bool: return not model.spent(road[0], road[1]))
		model._reset()
		var alternate := _find_alternate(model, cancelled)
		if alternate == ParcelPostLogic.SEARCH_STOPPED:
			return null
		if alternate == -1:
			model._reset()
			return model
		# Cut only a street exclusive to the alternate win. If it merely
		# reordered the same streets, this layout can't be repaired.
		var before := roads.size()
		for road: Array in extras:
			if model.spent(road[0], road[1]):
				roads.erase(road)
				break
		if roads.size() == before:
			return null
	return null


static func prefetch_spec(tier: int) -> Dictionary:
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key("parcel_post", tier),
		"seed": puzzle_seed,
		"work": func(cancelled: Callable) -> ParcelPostLogic:
			return generate(tier, puzzle_seed, false, cancelled),
	}


static func _spans_board(route: Array[int], n: int) -> bool:
	var rows := {}
	var columns := {}
	var seen := {}
	for i in route:
		rows[i / n] = true
		columns[i % n] = true
		seen[i] = true
	var revisits := route.size() - seen.size()
	return rows.size() == n and columns.size() == n and revisits >= 1 and revisits <= 2 * (n - 3)


# Repeated stops can trigger an automatic pickup or drop earlier than planned.
# Require real forks and a reason to plan ahead: pass a house before
# collecting its box, or skirt a third pickup.
static func _trace_candidate(model: ParcelPostLogic, schedule: String) -> bool:
	if model.neighbors[model.at].size() < 2:
		return false
	var actual := ""
	var forks := PackedInt32Array()
	var needs_timing := false
	for i: int in model.route.slice(1):
		if model.is_completed or not model.obstacle(i).is_empty():
			return false
		var fork := false
		for b: int in model.neighbors[model.at]:
			if b == i or model.spent(model.at, b):
				continue
			if model.obstacle(b).is_empty():
				fork = true
			else:
				needs_timing = true
		if fork:
			forks.append(model.path.size() - 1)
		var size := model.bag.length()
		model._enter(i)
		if model.bag.length() != size:
			actual += "P" if model.bag.length() > size else "D"
		elif model.stops[i] != "." and not model.served(i):
			needs_timing = true
	if actual != schedule or not needs_timing or not model.is_completed:
		return false
	if model.tier == CHALLENGE:
		return forks.size() >= MIN_FORKS[CHALLENGE]
	return SolvePacing.penalty(model.route.size() - 1, forks, MIN_FORKS[model.tier], 7) == 0


# Every other win must first diverge at one of these forks. The hint search
# leaves the model on a winning trail on success, or at the probe on failure.
static func _find_alternate(model: ParcelPostLogic, cancelled: Callable) -> int:
	for j in range(1, model.route.size()):
		var a := model.at
		for b: int in model.neighbors[a]:
			if b == model.route[j] or not model.obstacle(b).is_empty():
				continue
			var bag := model.bag
			var delivered := model.delivered
			model._enter(b)
			if model.is_completed:
				return b
			var next := model._next_street(cancelled)
			if next != -1:
				return next
			model._rewind(bag, delivered)
		model._enter(model.route[j])
	return -1


# A negative return count lets the trail revisit any junction, even the final
# house. Legacy routes need an exact count and a fresh stop for the last drop.
static func _extend(rng: RandomNumberGenerator, n: int, route: Array[int], used: Dictionary,
		left: int, returns := -1) -> bool:
	if left == 0:
		return returns <= 0
	var a := route[-1]
	var choices := []
	var fresh := []
	for b: int in [a - n, a + n, a - 1, a + 1]:
		if b < 0 or b >= n * n or (absi(b - a) == 1 and a / n != b / n):
			continue
		if used.has(Vector2i(mini(a, b), maxi(a, b))):
			continue
		if returns >= 0 and b in route and (returns == 0 or left == 1 or b / n in [0, n - 1] or b % n in [0, n - 1]):
			continue
		choices.append(b)
		if n > 5 and b not in route:
			fresh.append(b)
	# Favor fresh intersections on long routes. Restart a trapped walk
	# instead of backtracking through every possible prefix.
	if not fresh.is_empty():
		choices = fresh
	while not choices.is_empty():
		var b: int = choices.pop_at(rng.randi_range(0, choices.size() - 1))
		var revisit := int(b in route)
		route.append(b)
		var edge := Vector2i(mini(a, b), maxi(a, b))
		used[edge] = true
		if _extend(rng, n, route, used, left - 1, returns - revisit):
			return true
		used.erase(edge)
		route.pop_back()
		if n > 5:
			break
	return false
