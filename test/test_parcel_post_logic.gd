extends GutTest


func test_seed_zero_matches_the_three_playtest_maps() -> void:
	var examples := [
		["aB.b...A.", [6, 7, 8, 5, 4, 1, 0, 3], [[0, 1], [0, 3], [1, 4], [3, 4], [3, 6],
				[4, 5], [5, 8], [6, 7], [7, 8]]],
		["..a..b.CA.B...c.", [12, 8, 9, 10, 6, 2, 3, 7, 6, 5, 9, 13, 14], [[2, 3], [2, 6],
				[3, 7], [5, 6], [5, 9], [6, 7], [6, 10], [8, 9], [8, 12], [9, 10], [9, 13],
				[10, 14], [12, 13], [13, 14]]],
		["..Db..c..C...a.A.B....d..", [20, 15, 16, 17, 12, 13, 18, 19, 14, 9, 8, 3, 2, 7, 6, 11, 16, 21, 22],
				[[2, 3], [2, 7], [3, 8], [6, 7], [6, 11], [7, 8], [7, 12], [8, 9], [9, 14],
				[11, 12], [11, 16], [12, 13], [12, 17], [13, 18], [14, 19], [15, 16], [15, 20],
				[16, 17], [16, 21], [17, 22], [18, 19], [20, 21], [21, 22]]],
	]
	for tier in examples.size():
		var model := ParcelPostGenerator.generate(tier, 0)
		assert_eq(model.stops, examples[tier][0])
		assert_eq(Array(model.route), examples[tier][1])
		assert_eq(model.roads, examples[tier][2])
		for i: int in model.route.slice(1):
			assert_eq(model.hint(), i)
			assert_true(model.drive(i))
		assert_true(model.is_completed)
		assert_eq(model.bag, "")
		assert_false(model.undo())
		assert_false(model.restart())


func test_original_codes_keep_their_stops_streets_and_routes() -> void:
	# Seeds 0 through 64 from the original generator, before Challenge changed.
	var fingerprints := [
		"f321e7e755e0d9d0c29c9e2e60b39bfc2d26dcfd90238be9320600f109d9d7f2",
		"24d9f3d10a47e467b42c285c248cc330b49860dbf1f10b0b146b9472f05891fb",
		"bd91242c78e4bc624b1badbbf54813ce316f48a483f9af579a36a875ad0cc060",
	]
	for tier in 3:
		var boards := ""
		for puzzle_seed in 65:
			var model := ParcelPostGenerator.generate(tier, puzzle_seed, true)
			boards += JSON.stringify([model.stops, model.roads, model.route])
			if tier < 2 or puzzle_seed == 0:
				assert_eq(ParcelPostGenerator.generate(tier, puzzle_seed).serialize(), model.serialize())
		assert_eq(boards.sha256_text(), fingerprints[tier], "Legacy tier %d" % tier)


func test_generated_routes_vary_and_use_both_slots_without_reusing_roads() -> void:
	for tier in 3:
		var maps := {}
		var networks := {}
		var boards := ""
		for puzzle_seed in 65:
			var model := ParcelPostGenerator.generate(tier, puzzle_seed)
			if tier == 2:
				boards += JSON.stringify([model.stops, model.roads, model.route])
			var state := model.serialize()
			assert_eq(state, ParcelPostGenerator.generate(tier, puzzle_seed).serialize())
			assert_not_null(ParcelPostLogic.from_state(JSON.parse_string(JSON.stringify(state))))
			maps[model.stops] = true
			networks[str(model.roads)] = true
			var peak := 0
			for i: int in model.route.slice(1):
				assert_true(model.drive(i))
				peak = maxi(peak, model.bag.length())
			assert_eq(peak, 2)
			assert_true(model.is_completed)
			assert_eq(model.delivered.length(), tier + 2)
		assert_gt(maps.size(), 48)
		assert_gt(networks.size(), 8)
		if tier == 2:
			assert_eq(boards.sha256_text(), "3033e998b33c6365bec110963d9435c5dcdf7b594c9d197e7c119c4c026335a8",
					"Original Challenge C2 maps for seeds 0 through 64")


func test_can_cancel_the_search_before_accepting_a_route(tier = use_parameters([2, 3, 4])) -> void:
	var checks := [0]
	var map := ParcelPostGenerator.generate(tier, 42, false, func() -> bool:
		checks[0] += 1
		return checks[0] >= 2
	)
	assert_null(map)
	assert_eq(checks[0], 2)


func test_larger_maps_require_choices_throughout_a_unique_route(tier = use_parameters([3, 4])) -> void:
	var schedules := {}
	var networks := {}
	var lengths := {}
	for puzzle_seed in [0, 1, 2, 3, 42]:
		var model := ParcelPostGenerator.generate(tier, puzzle_seed)
		assert_not_null(model)
		if not model:
			return
		var state := model.serialize()
		assert_eq(state, ParcelPostGenerator.generate(tier, puzzle_seed).serialize())
		assert_not_null(ParcelPostLogic.from_state(JSON.parse_string(JSON.stringify(state))))
		networks[str(model.roads)] = true
		lengths[model.route.size() - 1] = true
		assert_gte(model.route.size() - 1, 24 if tier == 3 else 32)
		var forks := 0
		var gap := 0
		var peak := 0
		var schedule := ""
		var seen := {}
		for target: int in model.route.slice(1):
			assert_eq(model.hint(), target)
			var fork := false
			for other: int in model.neighbors[model.at]:
				if other == target or not model.drive(other):
					continue
				fork = true
				assert_eq(model.hint(), -1)
				if puzzle_seed == 0 and _can_finish(model):
					fail_test("Alternate winning path: %s" % str(model.path))
					return
				assert_true(model.undo())
			if fork:
				forks += 1
				gap = 0
			gap += 1
			assert_lte(gap, 7)
			var a := model.at
			var before := model.bag.length()
			assert_true(model.drive(target))
			assert_true(model.spent(target, a))
			var street := Vector2i(mini(a, target), maxi(a, target))
			assert_false(seen.has(street))
			seen[street] = true
			peak = maxi(peak, model.bag.length())
			if before != model.bag.length():
				schedule += "P" if model.bag.length() > before else "D"
		assert_eq(peak, 2)
		assert_true(model.is_completed)
		assert_eq(model.delivered.length(), tier + 2)
		assert_gte(forks, 11 if tier == 3 else 14)
		schedules[schedule] = true
	assert_gt(schedules.size(), 1)
	assert_gt(lengths.size(), 1)
	assert_eq(networks.size(), 5)


func test_bottom_row_streets_do_not_alias_top_row_or_vertical_streets() -> void:
	var model := ParcelPostLogic.new(4, ".".repeat(49), [[15, 16], [40, 47], [40, 41], [47, 48]], [47])
	assert_true(model.drive(48))
	assert_false(model.drive(47))
	assert_false(model.spent(15, 16))
	assert_false(model.spent(40, 47))
	assert_true(model.undo())
	assert_true(model.drive(40))
	assert_false(model.spent(40, 41))
	assert_false(model.spent(47, 48))


func test_challenge_forces_different_schedules_and_junction_decisions() -> void:
	var schedules := {}
	var lengths := {}
	var revisits := {}
	var deferred_houses := 0
	var full_bag_forks := 0
	for puzzle_seed in range(1, 33):
		var model := ParcelPostGenerator.generate(2, puzzle_seed)
		var schedule := ""
		var forks := 0
		var seen := {model.at: true}
		for target: int in model.route.slice(1):
			var fork := false
			for other: int in model.neighbors[model.at]:
				if other == target or model.spent(model.at, other):
					continue
				if not model.drive(other):
					full_bag_forks += 1
					continue
				fork = true
				if _can_finish(model):
					fail_test("Seed %d also wins via %s" % [puzzle_seed, model.path])
					return
				assert_true(model.undo())
			forks += int(fork)
			var before := model.bag.length()
			assert_true(model.drive(target))
			seen[target] = true
			if model.bag.length() != before:
				schedule += "P" if model.bag.length() > before else "D"
			elif model.stops[target] != "." and not model.served(target):
				deferred_houses += 1
		assert_true(model.is_completed)
		assert_gte(forks, 7, "Seed %d" % puzzle_seed)
		schedules[schedule] = true
		lengths[model.path.size() - 1] = true
		revisits[model.path.size() - seen.size()] = true
	assert_eq(schedules.size(), 7)
	assert_gte(lengths.size(), 4)
	assert_gte(revisits.size(), 3)
	assert_gt(deferred_houses, 0)
	assert_gt(full_bag_forks, 0)


# Explore every legal deviation using the player's moves, not the hint solver.
func _can_finish(model: ParcelPostLogic) -> bool:
	if model.is_completed:
		return true
	for i: int in model.neighbors[model.at]:
		if model.drive(i):
			if _can_finish(model):
				return true
			model.undo()
	return false


func test_full_bag_blocks_an_uncollected_box_and_undo_restores_both_slots() -> void:
	var model := ParcelPostGenerator.generate(1, 0)
	for i in [8, 9, 10, 6]:
		assert_true(model.drive(i))
	assert_eq(model.bag, "AB")
	assert_false(model.drive(7))
	assert_string_contains(model.obstacle(7), "full")
	assert_true(model.drive(2))
	assert_eq(model.delivered, "A")
	assert_eq(model.bag, "B")
	assert_true(model.undo())
	assert_eq(model.bag, "AB")
	assert_eq(model.delivered, "")
	assert_true(model.redo())
	for i in [3, 7, 6]:
		assert_true(model.drive(i))
	assert_eq(model.bag, "BC")
	assert_false(model.drive(10))
	assert_false(model.drive(2))
	assert_true(model.drive(5))
	assert_eq(model.delivered, "AB")


func test_early_house_can_be_served_on_return_and_dead_end_hint_counts_undo_steps() -> void:
	var model := ParcelPostGenerator.generate(0, 0)
	assert_false(model.drive(8))
	assert_true(model.drive(3))
	assert_eq(model.delivered, "")
	assert_false(model.drive(6))
	for i in [0, 1, 4, 3]:
		assert_true(model.drive(i))
	assert_eq(model.delivered, "B")
	assert_true(model.stranded())
	var before := model.serialize()
	assert_eq(model.hint(), -5)
	assert_eq(model.serialize(), before)
	for j in 5:
		assert_true(model.undo())
	assert_eq(model.hint(), 7)
	assert_true(model.drive(7))
	assert_false(model.redo())


func test_hint_follows_a_viable_alternative_instead_of_undoing_it() -> void:
	var model := ParcelPostLogic.new(0, "ab..B..A.", [[6, 7], [7, 4], [4, 1], [1, 0],
			[4, 3], [3, 0]], [6, 7, 4, 1, 0])
	for i in [7, 4, 3]:
		assert_true(model.drive(i))
	assert_eq(model.hint(), 0)
	assert_true(model.drive(0))
	assert_eq(model.hint(), 1)
	assert_true(model.drive(1))
	assert_true(model.is_completed)


func test_malformed_streets_solution_history_and_finished_boards_are_rejected() -> void:
	var model := ParcelPostGenerator.generate(0, 0)
	for patch: Dictionary in [{"tier": 3}, {"route": [6, 7]}, {"route": [6, 7, 6]}, {"stops": "aB.b...B."},
			{"actions": [7, 6]}, {"actions": [7.5]}, {"actions": [-1]}, {"cursor": 1},
			{"actions": model.route.slice(1)}, {"hints_used": -1}, {"is_completed": true}]:
		assert_null(ParcelPostLogic.from_state(model.serialize().merged(patch, true)))
	for road in [[2, 3], [3, 4], [-1, 0], [4.5, 5], [0, 2]]:
		var data := model.serialize()
		data.roads.append(road)
		assert_null(ParcelPostLogic.from_state(data))
