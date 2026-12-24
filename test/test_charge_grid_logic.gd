extends GutTest

const EASY: Array[int] = [-11, 5, 1, 0, 2, 4, 2, 5, 0, 1, 5, -14]


func test_each_tier_generates_varied_repeatable_boards_with_playable_routes() -> void:
	for tier in 3:
		var layouts := {}
		for sample in 24:
			var model := ChargeGridGenerator.generate(tier, sample)
			assert_eq(model.initial, ChargeGridGenerator.generate(tier, sample).initial)
			var holes := 0
			for cell in model.values.size():
				if model.values[cell] == 0:
					holes |= 1 << cell
			layouts[holes] = true
			var route := model.route
			assert_eq(route.size(), [8, 12, 15][tier])
			for step in route:
				assert_true(model.move(step.x, step.y))
			assert_true(model.is_completed)
			assert_eq(model.values.count(0), model.width * model.height)
			assert_false(model.dead_end)
			assert_false(model.undo())
		assert_gt(layouts.size(), 1)


func test_merge_is_directional_and_cannot_reuse_a_source_or_jump_a_gap() -> void:
	var model := ChargeGridLogic.new(0, EASY)
	assert_false(model.move(0, 1))
	assert_false(model.move(2, 3))
	assert_false(model.move(2, 5))
	assert_false(model.move(1, 9))
	assert_false(model.beside(7, 8))
	assert_false(model.move(1, -1))
	assert_false(model.move(1, 12))
	assert_false(model.history.can_undo())
	assert_true(model.move(5, 4))
	assert_eq(model.values[4], 6)
	assert_eq(model.values[5], 0)
	assert_false(model.move(6, 5))
	assert_true(model.move(4, 0))
	assert_eq(model.values[0], -5)
	assert_true(model.move(1, 0))
	assert_eq(model.values[0], 0)
	assert_false(model.is_completed)
	for step in model.route:
		assert_true(model.move(step.x, step.y))
	assert_true(model.is_completed)


func test_overflow_and_full_battery_do_not_consume_the_source() -> void:
	var model := ChargeGridLogic.new(0, [-2, 5, 1, 0, 2, 4, 2, 5, 0, 1, 5, -23])
	assert_false(model.move(1, 0))
	assert_true(model.move(4, 0))
	assert_false(model.move(1, 0))
	assert_eq(model.values[1], 5)
	assert_eq(model.history.undo_size(), 1)
	assert_false(model.dead_end)


func test_every_legal_opening_of_the_prototype_is_classified_by_connectivity_and_sum() -> void:
	# Even a small number that fits can cut off the only route.
	var stranded := [Vector2i(1, 2), Vector2i(2, 1), Vector2i(5, 6), Vector2i(5, 9),
			Vector2i(6, 2), Vector2i(6, 5), Vector2i(6, 7), Vector2i(6, 10),
			Vector2i(9, 5), Vector2i(10, 6), Vector2i(10, 9), Vector2i(10, 11)]
	var openings := 0
	for source in EASY.size():
		for target in EASY.size():
			var model := ChargeGridLogic.new(0, EASY)
			if not model.move(source, target):
				continue
			openings += 1
			var stuck := Vector2i(source, target) in stranded
			assert_eq(model.dead_end, stuck, "%d to %d" % [source, target])
			if stuck:
				assert_true(model.route.is_empty())
				assert_true(model.undo())
				assert_false(model.dead_end)
			else:
				for step in model.route:
					assert_true(model.move(step.x, step.y))
				assert_true(model.is_completed)
	assert_eq(openings, 22)


func test_reset_and_redo_restore_exactly_across_json_and_branching_discards_redo() -> void:
	var model := ChargeGridLogic.new(0, EASY)
	assert_true(model.move(1, 2))
	assert_true(model.dead_end)
	var blocked := model.values.duplicate()
	assert_true(model.reset())
	assert_eq(model.values, EASY)
	assert_true(model.undo())
	model = ChargeGridLogic.from_state(JSON.parse_string(JSON.stringify(model.serialize())))
	assert_eq(model.values, blocked)
	assert_true(model.dead_end)
	assert_true(model.redo())
	assert_eq(model.values, EASY)
	assert_true(model.undo())
	assert_true(model.undo())
	assert_true(model.move(1, 0))
	assert_false(model.redo())


func test_bad_starts_illegal_undo_or_redo_and_finished_saves_are_rejected() -> void:
	var model := ChargeGridLogic.new(0, EASY)
	var data := model.serialize()
	data.initial[0] = -12
	assert_null(ChargeGridLogic.from_state(data))
	data = model.serialize()
	data.initial[0] = -1
	data.initial[-1] = -24
	assert_null(ChargeGridLogic.from_state(data))
	data = model.serialize()
	data.actions = [[1, 5], [6, 1]]
	data.cursor = 1
	assert_null(ChargeGridLogic.from_state(data))
	data.cursor = 2
	assert_null(ChargeGridLogic.from_state(data))
	data.actions = [[1.5, 0]]
	data.cursor = 1
	assert_null(ChargeGridLogic.from_state(data))
	data = model.serialize()
	data.height = 4
	assert_null(ChargeGridLogic.from_state(data))
	for step in model.route:
		model.move(step.x, step.y)
	assert_true(model.is_completed)
	assert_null(ChargeGridLogic.from_state(model.serialize()))
