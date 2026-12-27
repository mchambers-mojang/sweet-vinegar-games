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


func test_generated_routes_vary_and_use_both_slots_without_reusing_roads() -> void:
	for tier in 3:
		var maps := {}
		var networks := {}
		for puzzle_seed in range(1, 65):
			var model := ParcelPostGenerator.generate(tier, puzzle_seed)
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
