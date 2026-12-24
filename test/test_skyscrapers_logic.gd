extends GutTest

const STARTER := {
	"clues": [1, 2, 0, 2, 4, 1, 0, 2, 3, 1, 0, 2, 0, 4, 2, 2],
	"givens": [0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0],
}


func test_locked_towers_and_visibility_follow_edits_and_undo() -> void:
	var game := SkyscrapersLogic.from_puzzle(STARTER, 0)
	assert_eq(game.solution, [4, 3, 2, 1, 1, 2, 3, 4, 3, 1, 4, 2, 2, 4, 1, 3])
	assert_eq(game.progress(), Vector2i(2, 16))
	assert_eq(game.hint(), Vector2i(0, 4))
	assert_false(game.move(1, 0))
	assert_false(game.move(11, 3))
	assert_false(game.move(-1, 1))
	assert_false(game.move(16, 1))
	assert_false(game.move(0, 5))
	assert_false(game.move(0, -1))
	assert_true(game.move(0, 3))
	assert_false(game.move(0, 3))
	assert_true(game.is_repeated(0))
	assert_true(game.is_repeated(1))
	assert_eq(game.hint(), Vector2i(0, 4))
	game.move(0, 4)
	assert_false(game.is_repeated(1))
	assert_eq(game.sight(0), SkyscrapersLogic.Sight.MET, "The tallest hides every unknown behind it")
	assert_eq(game.sight(4), SkyscrapersLogic.Sight.OPEN, "The opposite row starts with a gap")
	game.move(0, 2)
	game.move(4, 4)
	assert_eq(game.sight(0), SkyscrapersLogic.Sight.CONFLICT)
	game.undo()
	assert_eq(game.sight(0), SkyscrapersLogic.Sight.OPEN)
	game.undo()
	assert_eq(game.sight(0), SkyscrapersLogic.Sight.MET)
	assert_eq(game.progress(), Vector2i(3, 16))
	assert_eq(game.puzzle_data(), STARTER)


func test_import_checks_uniqueness_even_when_line_elimination_stalls() -> void:
	var data := STARTER.duplicate(true)
	data.clues.fill(0)
	assert_null(SkyscrapersLogic.from_puzzle(data, 0), "Two givens alone allow many solutions")
	data.clues[0] = 3
	data.clues[7] = 3
	var unique := SkyscrapersLogic.from_puzzle(data, 0)
	assert_eq(unique.solution, [2, 3, 1, 4, 1, 4, 2, 3, 3, 1, 4, 2, 4, 2, 3, 1])
	data.clues[0] = 1
	data.clues[8] = 1
	assert_null(SkyscrapersLogic.from_puzzle(data, 0), "Both ends of a column cannot be tallest")


func test_import_rejects_malformed_clues_and_givens() -> void:
	assert_null(SkyscrapersLogic.from_puzzle({}, 0))
	assert_null(SkyscrapersLogic.from_puzzle(STARTER, 1))
	for invalid in [-1, 5, 1.5, "1", null]:
		var data := STARTER.duplicate(true)
		data.clues[0] = invalid
		assert_null(SkyscrapersLogic.from_puzzle(data, 0))
		data = STARTER.duplicate(true)
		data.givens[1] = invalid
		assert_null(SkyscrapersLogic.from_puzzle(data, 0))


func test_seeded_puzzles_are_varied_deducible_and_rebuild_from_json() -> void:
	var expected_progress := [Vector2i(2, 16), Vector2i(0, 25), Vector2i(0, 36)]
	for tier in SkyscrapersLogic.SIZES.size():
		var layouts := []
		for puzzle_seed in [1, 42, 982451653]:
			var game := SkyscrapersGenerator.generate(tier, puzzle_seed)
			assert_not_null(game)
			assert_eq(game.n, SkyscrapersLogic.SIZES[tier])
			var data := game.puzzle_data()
			assert_eq(game.progress(), expected_progress[tier])
			assert_eq(SkyscrapersGenerator.generate(tier, puzzle_seed).puzzle_data(), data)
			assert_false(layouts.has(data))
			layouts.append(data)
			assert_eq(SkyscrapersLogic.Solver.new(game).solve(game.initial), game.solution)
			var loaded := SkyscrapersLogic.from_puzzle(JSON.parse_string(JSON.stringify(data)), tier)
			assert_not_null(loaded)
			assert_eq(loaded.solution, game.solution)
			for i in game.values.size():
				if not game.initial[i]:
					game.move(i, loaded.solution[i])
			assert_true(game.is_completed)
			for i in game.clues.size():
				if game.clues[i]:
					assert_eq(game.sight(i), SkyscrapersLogic.Sight.MET)
	assert_null(SkyscrapersGenerator.generate(SkyscrapersLogic.SIZES.size(), 1))
	assert_null(SkyscrapersLogic.from_puzzle(STARTER, SkyscrapersLogic.SIZES.size()))


func test_hard_6x6_accepts_height_six_in_moves_actions_history_and_board_input() -> void:
	var game := SkyscrapersGenerator.generate(2, 42)
	assert_not_null(game)
	assert_eq(game.n, 6)
	var six_cell := game.solution.find(6)
	assert_gte(six_cell, 0)
	assert_false(game.apply_action("puzzle_edit", {"index": six_cell, "value": 7}))
	assert_true(game.apply_action("puzzle_edit", {"index": six_cell, "value": 6}))
	assert_eq(game.values[six_cell], 6)
	var saved := game.serialize()
	var restored := SkyscrapersLogic.from_puzzle(saved.puzzle, 2)
	assert_not_null(restored)
	assert_true(restored.restore_history(saved))
	assert_eq(restored.values[six_cell], 6)
	var board := SkyscrapersBoard.new()
	board.size = Vector2(480, 480)
	add_child_autofree(board)
	board.setup(restored)
	var edits: Array[Vector2i] = []
	board.move_requested.connect(func(i: int, h: int) -> void: edits.append(Vector2i(i, h)))
	var other_cell := (six_cell + 1) % 36
	board._selected = other_cell
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_6
	board._gui_input(key)
	assert_eq(edits, [Vector2i(other_cell, 6)])
	assert_lt(6, SkyscrapersBoard.PALETTE.size(), "Height 6 must have a distinct palette entry")


func test_board_requests_moves_without_mutation_and_preview_ignores_input() -> void:
	var game := SkyscrapersLogic.from_puzzle(STARTER, 0)
	var board := SkyscrapersBoard.new()
	board.size = Vector2(480, 480)
	add_child_autofree(board)
	board.setup(game)
	var edits: Array[Vector2i] = []
	board.move_requested.connect(func(i: int, h: int) -> void: edits.append(Vector2i(i, h)))
	var tap := InputEventScreenTouch.new()
	tap.pressed = true
	tap.position = Vector2(278, 82)
	board._gui_input(tap)
	tap.position = Vector2(154, 448)
	board._gui_input(tap)
	assert_eq(edits, [Vector2i(2, 2)])
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_4
	board._gui_input(key)
	assert_eq(edits, [Vector2i(2, 2), Vector2i(2, 4)])
	assert_eq(game.values, game.initial)
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.setup(game)
	board._gui_input(tap)
	board._gui_input(key)
	assert_eq(edits.size(), 2)
