extends GutTest


func test_night_shift_boards_preserve_every_source_ring_and_reflection() -> void:
	var starts := [
		[Vector2i(-1, 1), Vector2i(2, -1)],
		[Vector2i(-1, 1), Vector2i(1, -1), Vector2i(5, 3)],
		[Vector2i(-1, 3), Vector2i(1, -1), Vector2i(5, 1), Vector2i(3, 5)],
	]
	var targets := [
		[Vector2i(3, 4), Vector2i(-1, 2)],
		[Vector2i(3, 5), Vector2i(-1, 3), Vector2i(5, 4)],
		[Vector2i(1, 5), Vector2i(4, -1), Vector2i(0, 5), Vector2i(-1, 0)],
	]
	var answers := [{7: 2, 10: 1}, {8: 2, 16: 1, 21: 2}, {3: 2, 5: 1, 16: 2, 19: 1}]
	for tier in 3:
		var model := CrosslightsGenerator.generate(tier, 0)
		assert_not_null(model)
		assert_eq(model.side, 4 if tier == 0 else 5)
		assert_eq(model.mirrors_left(), answers[tier].size())
		for i in model.limit:
			assert_eq(model.edge_position(model.ports[i]), starts[tier][i])
			assert_eq(model.edge_position(model.ends[i]), targets[tier][i])
		for index in answers[tier]:
			assert_true(model.move(index, answers[tier][index]))
		assert_true(model.solved())
		assert_eq(model.progress(), Vector2i(model.limit, model.limit))
		assert_false(model.undo())


func test_empty_crossings_pass_through_and_a_shared_mirror_turns_both_beams() -> void:
	var model := CrosslightsGenerator.generate(1, 0)
	assert_eq(model.edge_position(model.trace(model.ports[0], model.values)), Vector2i(5, 1))
	assert_eq(model.edge_position(model.trace(model.ports[1], model.values)), Vector2i(1, 5))
	assert_string_contains(model.wrong_receiver(), "C hits ring B")
	model.move(16, 1)
	assert_eq(model.trace(model.ports[1], model.values), model.ends[1])
	assert_eq(model.edge_position(model.trace(model.ports[2], model.values)), Vector2i(1, 5))
	assert_eq(model.progress(), Vector2i(1, 3))
	model.move(21, 2)
	assert_eq(model.progress(), Vector2i(2, 3))


func test_cap_allows_turns_and_hints_repair_wrong_mirrors_before_placing() -> void:
	var model := CrosslightsGenerator.generate(0, 0)
	assert_true(model.move(0, 2))
	assert_true(model.move(7, 1))
	assert_false(model.move(10, 1))
	assert_false(model.move(7, 3))
	assert_eq(model.history.undo_size(), 2)
	assert_eq(model.hint(), Vector2i(0, 0))
	assert_string_contains(model.last_hint_reason, "Clear")
	assert_true(model.move(7, 2))
	assert_true(model.move(0, 0))
	assert_eq(model.hint(), Vector2i(10, 1))
	assert_string_contains(model.last_hint_reason, "row 3, column 3")
	assert_true(model.reset())
	assert_eq(model.mirrors_left(), 2)
	assert_true(model.undo())
	assert_eq(model.progress(), Vector2i(1, 2))
	assert_true(model.redo())
	assert_eq(model.mirrors_left(), 2)


func test_generated_boards_are_reproducible_varied_and_require_more_shared_turns() -> void:
	for tier in 3:
		var layouts := {}
		for puzzle_seed in range(1, 41):
			var model := CrosslightsGenerator.generate(tier, puzzle_seed)
			var clues := model.puzzle_data()
			assert_eq(CrosslightsGenerator.generate(tier, puzzle_seed).puzzle_data(), clues)
			layouts[JSON.stringify(clues)] = true
			assert_eq(model.progress().x, 0)
			var bends: Array[Vector2i] = []
			for i in model.limit:
				assert_eq(model.trace(model.ports[i], model.solution, bends), model.ends[i])
			assert_gte(bends.size(), 2 + tier * 2)
			for i in model.limit:
				var hint := model.hint()
				assert_true(model.move(hint.x, hint.y))
			assert_true(model.solved())
			assert_eq(model.mirrors_left(), 0)
		assert_gte(layouts.size(), 36)
	assert_null(CrosslightsGenerator.generate(2, 12, func() -> bool: return true))


func test_detours_playtest_boards_link_three_beams_with_every_mirror() -> void:
	var answers := [
		{15: 1, 10: 1, 13: 1, 7: 2, 5: 2, 0: 2},
		{2: 1, 17: 2, 15: 1, 0: 1, 22: 2, 16: 2},
		{7: 1, 11: 2, 5: 2, 10: 2, 16: 2, 19: 2},
		{26: 2, 4: 1, 5: 1, 34: 2, 0: 1, 18: 2, 21: 2},
	]
	for puzzle_seed in answers.size():
		var model := CrosslightsGenerator.generate(3, puzzle_seed)
		assert_eq(model.progress(), Vector2i(0, 3))
		assert_eq(model.mirrors_left(), answers[puzzle_seed].size())
		for index in answers[puzzle_seed]:
			assert_true(model.move(index, answers[puzzle_seed][index]))
		assert_true(model.solved())
		assert_eq(model.progress(), Vector2i(3, 3))
		assert_eq(model.values, model.solution)


func test_detours_walls_absorb_light_and_reject_edits_and_ambiguous_layouts() -> void:
	var model := CrosslightsGenerator.generate(3, 0)
	var bends: Array[Vector2i] = []
	assert_eq(model.trace(17, model.values, bends), CrosslightsLogic.BLOCKED)
	assert_eq(bends, [Vector2i(2, 0)])
	assert_false(model.move(2, CrosslightsLogic.SLASH))
	assert_eq(model.mirrors_left(), 6)
	assert_true(model.move(18, CrosslightsLogic.SLASH))
	assert_eq(model.progress(), Vector2i(1, 3), "The one-mirror shortcut lights A alone")
	assert_eq(model.hint(), Vector2i(18, 0), "But that turn leaves no route for C")
	var data := model.puzzle_data()
	for walls in [[1, 2, 4, 14, 14], [1, 2, 4, 14, 25], [1, 2, 4, 14, 23.5], [1, 2, 4, 9, 14]]:
		# Moving the last wall from 23 to 9 opens an alternate route via 18, 20 and 23.
		data.walls = walls
		assert_null(CrosslightsLogic.from_puzzle(data, 3))
	assert_null(CrosslightsGenerator.generate(3, 42, func() -> bool: return true))
	assert_false(model.solve_unique(func() -> bool: return true))


func test_legacy_detours_need_shared_turns_and_reopen_from_their_clues() -> void:
	var layouts := {}
	var families := {}
	var triangles := 0
	for puzzle_seed in range(4, 36):
		var model := CrosslightsGenerator.generate_legacy_detours(puzzle_seed)
		var data := model.puzzle_data()
		if puzzle_seed < 12:
			assert_eq(CrosslightsGenerator.generate_legacy_detours(puzzle_seed).puzzle_data(), data)
		assert_eq(CrosslightsLogic.from_puzzle(data, 3).solution, model.solution)
		layouts[JSON.stringify(data)] = true
		assert_eq(model.progress(), Vector2i(0, 3))
		var turns := {}
		var lengths: Array[int] = []
		var pairs := {}
		for i in model.beam_count:
			var bends: Array[Vector2i] = []
			assert_eq(model.trace(model.ports[i], model.solution, bends), model.ends[i])
			lengths.append(bends.size())
			for bend in bends:
				if turns.has(bend):
					assert_ne(turns[bend], i, "A beam revisiting itself isn't a shared turn")
					pairs[Vector2i(turns[bend], i)] = true
				turns[bend] = i
		lengths.sort()
		assert_gte(lengths[0], 2)
		assert_lte(lengths[2], lengths[0] + lengths[1])
		assert_gte(pairs.size(), 2, "No beam should be independent")
		if pairs.size() == 3:
			triangles += 1
		# Neither rotating the board nor swapping letters changes this signature.
		var family := "%s:%d" % [lengths, pairs.size()]
		families[family] = families.get(family, 0) + 1
		assert_eq(turns.size(), model.limit)
		for i in model.limit:
			var hint := model.hint()
			assert_true(model.move(hint.x, hint.y))
		assert_true(model.solved())
	assert_eq(layouts.size(), 32)
	assert_gte(families.size(), 7)
	assert_lte(families.values().max(), 12)
	assert_between(triangles, 8, 24)


func test_detours_shortcuts_can_light_two_rings_but_must_be_undone() -> void:
	# One apparent shortcut on each of a chain, a triangle and a five-turn detour.
	var shortcuts := {
		72: {13: 1, 29: 2},
		44: {2: 2, 26: 1, 27: 2},
		112: {0: 2, 1: 1, 30: 2, 31: 2, 33: 2},
	}
	for puzzle_seed in shortcuts:
		var model := CrosslightsGenerator.generate_legacy_detours(puzzle_seed)
		for index in shortcuts[puzzle_seed]:
			assert_true(model.move(index, shortcuts[puzzle_seed][index]))
		assert_eq(model.progress(), Vector2i(2, 3))
		var required := {}
		for i in model.beam_count:
			if model.trace(model.ports[i], model.values) != model.ends[i]:
				continue
			var bends: Array[Vector2i] = []
			model.trace(model.ports[i], model.solution, bends)
			for bend in bends:
				required[bend] = true
		assert_gt(required.size(), shortcuts[puzzle_seed].size())
		assert_true(shortcuts[puzzle_seed].has(model.hint().x), "The third link needs an existing mirror changed")


func test_detours_reject_unconvincing_shortcuts_and_cancel_during_search() -> void:
	var search := CrosslightsLogic.DetourSearch.new()
	var model := CrosslightsLogic.from_puzzle(CrosslightsGenerator.DETOURS_FALLBACK, 3)
	assert_true(search.solve(model, Callable()))
	assert_true(search.has_decoys())
	# Each beam has several routes, but none is cheaper than its final route.
	var easy := CrosslightsLogic.from_puzzle({
		"side": 5, "ports": [18, 10, 19], "ends": [5, 16, 12], "walls": [2, 6, 7, 9, 19],
	}, 3)
	assert_true(search.solve(easy, Callable()))
	assert_false(search.has_decoys())
	var checks := [0]
	assert_null(CrosslightsGenerator.generate(3, 44, func() -> bool:
		checks[0] += 1
		return checks[0] >= 4
	))


func test_networks_are_unique_and_vary_the_shape_of_the_solution() -> void:
	_check_networks(3, CrosslightsNetworks.BOARDS.size(), 45)
	_check_networks(4, CrosslightsLargeNetworks.EXPERT.size(), 80)
	_check_networks(5, CrosslightsLargeNetworks.MASTER.size(), 100)


func _check_networks(tier: int, count: int, min_styles: int) -> void:
	var styles := {}
	for i in count:
		var model := CrosslightsGenerator.generate_network(i, Callable(), tier)
		assert_not_null(model, "%dD-%d must have exactly one solution" % [tier, i])
		if not model:
			continue
		assert_eq(model.progress(), Vector2i(0, model.beam_count))
		var turns: Array[int] = []
		var shared: Array[int] = []
		var owners := {}
		var pairs := {}
		for beam in model.beam_count:
			var bends: Array[Vector2i] = []
			assert_eq(model.trace(model.ports[beam], model.solution, bends), model.ends[beam])
			turns.append(bends.size())
			shared.append(0)
			for bend in bends:
				if owners.has(bend):
					pairs[Vector2i(owners[bend], beam)] = true
					shared[owners[bend]] += 1
					shared[beam] += 1
				owners[bend] = beam
		assert_eq(owners.size(), model.limit)
		turns.sort()
		shared.sort()
		assert_gte(turns[0], 2)
		assert_gte(shared[0], 1)
		if tier >= 4:
			assert_eq(model.side, 9 if tier == 4 else 10)
			assert_eq(model.beam_count, 6)
			assert_between(model.limit, 12 if tier == 4 else 14, 13 if tier == 4 else 15)
			assert_gte(pairs.size(), 6)
			var connected := {0: true}
			for step in model.beam_count:
				for pair: Vector2i in pairs:
					if connected.has(pair.x) or connected.has(pair.y):
						connected[pair.x] = true
						connected[pair.y] = true
			assert_eq(connected.size(), model.beam_count, "No independent sub-puzzles")
		var style := "%s:%s" % [turns, shared]
		styles[style] = styles.get(style, 0) + 1
	assert_gte(styles.size(), min_styles, "Count solutions, not directions or letter permutations")
	assert_lte(styles.values().max(), count / 10)


func test_large_network_seeds_symmetries_and_save_validation() -> void:
	for tier in [4, 5]:
		var count := CrosslightsLargeNetworks.EXPERT.size() if tier == 4 else CrosslightsLargeNetworks.MASTER.size()
		var variants := {}
		for puzzle_seed in [0, 1, 2, 3, count, count * 3, count * 7]:
			var model := CrosslightsGenerator.generate(tier, puzzle_seed)
			assert_eq(model.serialize().rule_set, 1)
			var data := model.puzzle_data()
			assert_eq(CrosslightsLogic.from_puzzle(data, tier).solution, model.solution)
			variants[JSON.stringify(data)] = true
			assert_null(CrosslightsLogic.from_puzzle(data, 3))
			assert_null(CrosslightsLogic.from_puzzle(data, 5 if tier == 4 else 4))
		assert_eq(variants.size(), 7)
		var sample := CrosslightsGenerator.generate(tier, 0)
		var saved := sample.serialize()
		saved.rule_set = 0
		assert_null(CrosslightsSaveAdapter.new().decode(saved))
		var clues := sample.puzzle_data()
		clues.walls.erase(67 if tier == 4 else 12)
		assert_null(CrosslightsLogic.from_puzzle(clues, tier), "Removing this wall opens another route")
		clues = sample.puzzle_data()
		clues.limit += 1
		assert_null(CrosslightsLogic.from_puzzle(clues, tier), "A spare mirror makes the layout ambiguous")
		var checks := [0]
		assert_false(sample.solve_unique(func() -> bool:
			checks[0] += 1
			return checks[0] == 2
		))
		assert_true(sample.solution.is_empty())


func test_open_networks_offer_competing_routes_and_shared_turns() -> void:
	for rules in [CrosslightsLogic.CLASSIC, CrosslightsLogic.WITH_WALLS]:
		for tier in range(2 if rules else 3, 6):
			for puzzle_seed in [0, 42, 137]:
				var model := CrosslightsGenerator.generate_open(tier, puzzle_seed, Callable(), rules)
				assert_not_null(model)
				if not model:
					return
				assert_eq(model.beam_count, tier + 2)
				assert_eq(model.walls.is_empty(), rules == CrosslightsLogic.CLASSIC)
				assert_lte(model.walls.size() * 8, model.side * model.side)
				var shared := {}
				var owners := {}
				for beam in model.beam_count:
					var port := model.ports[beam]
					var direction := port / model.side
					var start := model.edge_position(port) + model.STEPS[direction]
					var exits := 0
					for turn in [0, 1, 3]:
						var next: Vector2i = start + model.STEPS[direction ^ turn]
						if Rect2i(0, 0, model.side, model.side).has_point(next) and next.y * model.side + next.x not in model.walls:
							exits += 1
					assert_gte(exits, 2, "Walls must not dictate the first move")
					var search := CrosslightsLogic.DetourSearch.new()
					search.model = model
					search.cells.resize(model.values.size())
					search.remaining = 80000
					assert_gte(search._count([beam], [4]), 2, "Each beam alone has more than one plausible route")
					var bends: Array[Vector2i] = []
					assert_eq(model.trace(port, model.solution, bends), model.ends[beam])
					for bend in bends:
						if owners.has(bend):
							shared[Vector2i(owners[bend], beam)] = true
						owners[bend] = beam
				assert_gte(shared.size(), model.beam_count - 1)
				assert_eq(owners.size(), model.limit)
				assert_eq(CrosslightsLogic.from_puzzle(model.puzzle_data(), tier).solution, model.solution)


func test_open_networks_reject_mismatched_modes_and_cancelled_proofs() -> void:
	var model := CrosslightsGenerator.generate_open(5, 42, Callable(), CrosslightsLogic.WITH_WALLS)
	var saved := model.serialize()
	saved.rule_set = 0
	assert_null(CrosslightsSaveAdapter.new().decode(saved))
	saved = model.serialize()
	saved.erase("generator_version")
	assert_null(CrosslightsSaveAdapter.new().decode(saved))
	var clues := model.puzzle_data()
	clues.rule_set = 0
	assert_null(CrosslightsLogic.from_puzzle(clues, 5))
	assert_false(model.solve_unique(func() -> bool: return true))
	assert_true(model.solution.is_empty())


func test_detours_networks_can_strand_the_last_ring_with_spare_mirrors() -> void:
	var shortcuts := {
		Vector2i(3, 4): {54: 2, 51: 2, 35: 1, 39: 1, 48: 1, 63: 2, 8: 2, 0: 2},
		Vector2i(3, 9): {20: 1, 48: 1, 43: 1, 36: 1, 8: 2, 25: 1},
		Vector2i(3, 10): {21: 1, 24: 2, 0: 2, 40: 1, 41: 1, 10: 1, 17: 2},
		Vector2i(4, 0): {9: 2, 18: 2, 24: 1, 26: 1, 45: 2, 54: 1, 60: 1, 62: 2, 68: 1, 69: 1},
		Vector2i(5, 0): {11: 2, 21: 2, 23: 1, 29: 1, 41: 2, 49: 2, 61: 2, 63: 2, 76: 1, 79: 2},
	}
	for key: Vector2i in shortcuts:
		var model := CrosslightsGenerator.generate(key.x, key.y)
		for index in shortcuts[key]:
			assert_true(model.move(index, shortcuts[key][index]))
		assert_eq(model.progress().x, model.beam_count - 1)
		assert_gte(model.mirrors_left(), 2)
		assert_true(shortcuts[key].has(model.hint().x))
