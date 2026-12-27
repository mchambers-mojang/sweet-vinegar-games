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
