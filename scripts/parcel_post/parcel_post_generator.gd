class_name ParcelPostGenerator
extends RefCounted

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


static func generate(tier: int, puzzle_seed: int) -> ParcelPostLogic:
	if tier < 0 or tier >= EXAMPLES.size() or puzzle_seed < 0:
		return null
	if puzzle_seed == 0:
		var example: Dictionary = EXAMPLES[tier]
		return ParcelPostLogic.new(tier, example.stops, example.roads, example.route)
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	var n := tier + 3
	var start := (n - 1) * (rng.randi_range(0, 1) + n * rng.randi_range(0, 1))
	var route: Array[int] = [start]
	if not _extend(rng, n, route, 0, [7, 12, 18][tier], tier):
		return null

	# Only put packages on single-visit stops. Alternate drops and pickups
	# after the bag fills, choosing which of the two parcels leaves each time.
	var available: Array[int] = []
	for i in route:
		if i != start and route.count(i) == 1:
			available.append(i)
	var stops := ".".repeat(n * n)
	var letters := ParcelPostLogic.LETTERS.left(tier + 2)
	var bag := ""
	var count := 2 * letters.length()
	for j in count:
		var lo := j * available.size() / count
		var hi := (j + 1) * available.size() / count - 1
		var i := available[-1] if j == count - 1 else available[rng.randi_range(lo, hi)]
		if bag.length() < 2 and not letters.is_empty():
			var pickup := letters[rng.randi_range(0, letters.length() - 1)]
			letters = letters.replace(pickup, "")
			bag += pickup
			stops[i] = pickup
		else:
			var drop := bag[rng.randi_range(0, bag.length() - 1)]
			bag = bag.replace(drop, "")
			stops[i] = drop.to_lower()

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
			if start in [i, other]:
				roads.append([i, other])
			else:
				forks.append([i, other])
	while not forks.is_empty() and roads.size() < [9, 15, 23][tier]:
		roads.append(forks.pop_at(rng.randi_range(0, forks.size() - 1)))
	roads.sort()
	return ParcelPostLogic.new(tier, stops, roads, route)


# Grow a street-simple trail from a corner. Each higher tier requires one
# more four-way junction visited twice; leave a fresh stop for the last drop.
static func _extend(rng: RandomNumberGenerator, n: int, route: Array[int], used: int,
		left: int, returns: int) -> bool:
	if left == 0:
		return returns == 0
	var a := route[-1]
	var choices := []
	for b: int in [a - n, a + n, a - 1, a + 1]:
		if b < 0 or b >= n * n or (absi(b - a) == 1 and a / n != b / n) or used & ParcelPostLogic.edge(a, b):
			continue
		if b in route and (returns == 0 or left == 1 or b / n in [0, n - 1] or b % n in [0, n - 1]):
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
