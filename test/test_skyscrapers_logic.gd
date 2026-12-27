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


func test_sightline_marks_only_guaranteed_towers_in_viewing_order() -> void:
	const V := SkyscrapersLogic.Visibility.VISIBLE
	const B := SkyscrapersLogic.Visibility.BLOCKED
	const U := SkyscrapersLogic.Visibility.UNKNOWN
	var game := SkyscrapersLogic.new(4)
	game.values = [2, 1, 4, 3, 0, 3, 1, 0, 0, 4, 2, 0, 0, 0, 2, 0]
	game.notes[4] = 1
	assert_eq(game.sightline(12), [V, B, V, B], "From the left")
	assert_eq(game.sightline(4), [V, V, B, B], "From the right")
	assert_eq(game.sightline(1), [V, V, V, U], "From the top")
	assert_eq(game.sightline(9), [U, V, B, B], "From the bottom")
	assert_eq(game.sightline(13), [U, U, B, U], "A gap could hide the 3, but the 3 always hides the 1")
	assert_eq(game.sightline(14), [U, V, B, U], "A gap cannot hide the tallest tower")
	assert_eq(game.sightline(15), [U, U, B, U], "Two gaps cannot both be shorter than 2")
	game.values[4] = 3
	assert_eq(game.sightline(13), [V, B, B, U], "A repeated height cannot be seen over its equal")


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


func test_explainable_hints_cover_mistakes_clues_singles_and_sightlines() -> void:
	var game := SkyscrapersLogic.from_puzzle(STARTER, 0)

	# 1. Clue of 1 forces tallest tower N first.
	var h1 := game.hint_with_reason()
	assert_eq(Vector2i(h1.index, h1.value), Vector2i(0, 4))
	assert_string_contains(h1.reason.to_lower(), "clue of 1")
	assert_eq(game.last_hint_reason, h1.reason)

	# 2. Mistaken duplicate tower is explained and fixed first.
	game.move(0, 3)
	assert_eq(game.status_role(), "text_error")
	var mistake := game.hint_with_reason()
	assert_eq(Vector2i(mistake.index, mistake.value), Vector2i(0, 4))
	assert_string_contains(mistake.reason.to_lower(), "repeat")
	game.move(0, 4)

	# 3. Clue of N (right row 0 clue = 4 at index 4) forces ascending 1..4 from the right.
	for i in game.clues.size():
		if game.clues[i] == 1:
			var first: int = game.lines[i][0]
			if game.values[first] == 0:
				game.move(first, game.solution[first])
	var h_n := game.hint_with_reason()
	assert_string_contains(h_n.reason.to_lower(), "clue of 4")

	# 4. Last empty cell in a row.
	var row_test := SkyscrapersLogic.from_puzzle(STARTER, 0)
	for i in row_test.clues.size():
		if row_test.clues[i] == 1 or row_test.clues[i] == 4:
			for c: int in row_test.lines[i]:
				if row_test.values[c] == 0:
					row_test.move(c, row_test.solution[c])
	for c in range(8, 11):
		if row_test.values[c] == 0:
			row_test.move(c, row_test.solution[c])
	if row_test.values[10] != 0:
		row_test.move(10, 0)
	var last_in_row := row_test.hint_with_reason()
	assert_eq(last_in_row.index, 10)
	assert_string_contains(last_in_row.reason.to_lower(), "only tower left")

	# 5. Sightline elimination on a puzzle with no 1 or N clues.
	var sight_data := {
		"clues": [3, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0],
		"givens": [0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0],
	}
	var sight_game := SkyscrapersLogic.from_puzzle(sight_data, 0)
	assert_not_null(sight_game)
	var s_hint := sight_game.hint_with_reason()
	assert_gte(s_hint.index, 0)
	assert_string_contains(s_hint.reason.to_lower(), "sightline")


func test_pencil_marks_toggle_auto_clear_undo_redo_reset_and_save_resume() -> void:
	var game := SkyscrapersLogic.from_puzzle(STARTER, 0)
	# Given cell (index 1) rejects notes.
	assert_false(game.can_toggle_note(1, 2))
	assert_false(game.toggle_note(1, 2))

	# Toggle notes on empty cells (0, 2 in row 0; 4 in col 0).
	assert_true(game.toggle_note(0, 2))
	assert_true(game.toggle_note(0, 4))
	assert_eq(game.note_heights(0), [2, 4])
	assert_true(game.has_note(0, 2))
	assert_true(game.has_note(0, 4))
	assert_true(game.toggle_note(2, 4))
	assert_true(game.toggle_note(4, 4))
	assert_true(game.toggle_note(4, 1))

	# Toggling off removes one candidate; undo restores it.
	assert_true(game.toggle_note(0, 2))
	assert_eq(game.note_heights(0), [4])
	assert_true(game.undo())
	assert_eq(game.note_heights(0), [2, 4])
	assert_true(game.redo())
	assert_eq(game.note_heights(0), [4])

	# Placing tower 4 in cell 0 clears cell 0's notes AND removes 4 from peers (cell 2 & cell 4).
	assert_true(game.move(0, 4))
	assert_eq(game.notes[0], 0)
	assert_false(game.has_note(2, 4))
	assert_false(game.has_note(4, 4))
	assert_true(game.has_note(4, 1), "Unrelated candidate note on peer must survive")

	# Undoing that placement restores both cell 0's notes and peer notes.
	assert_true(game.undo())
	assert_eq(game.values[0], 0)
	assert_eq(game.note_heights(0), [4])
	assert_true(game.has_note(2, 4))
	assert_true(game.has_note(4, 4))

	# Redoing re-applies the placement and peer pruning.
	assert_true(game.redo())
	assert_eq(game.values[0], 4)
	assert_eq(game.notes[0], 0)
	assert_false(game.has_note(2, 4))
	assert_false(game.has_note(4, 4))
	assert_true(game.has_note(4, 1))

	# Save and resume preserves notes and undo history.
	var saved := JSON.parse_string(JSON.stringify(game.serialize())) as Dictionary
	assert_true(saved.has("notes"))
	var restored := SkyscrapersLogic.from_puzzle(saved.puzzle, 0)
	assert_true(restored.restore_history(saved))
	assert_eq(restored.values, game.values)
	assert_eq(restored.notes, game.notes)
	assert_true(restored.undo())
	assert_eq(restored.note_heights(0), [4])
	assert_true(restored.has_note(2, 4))

	# Reset clears both towers and notes; undoing reset restores both.
	assert_true(restored.reset())
	assert_eq(restored.values, restored.initial)
	assert_eq(restored.notes[0], 0)
	assert_eq(restored.notes[4], 0)
	assert_true(restored.undo())
	assert_eq(restored.note_heights(0), [4])
	assert_true(restored.has_note(4, 1))

	# Legacy save without "notes" field still resumes cleanly.
	var legacy := SkyscrapersLogic.from_puzzle(STARTER, 0)
	legacy.move(0, 4)
	var legacy_data := legacy.serialize()
	legacy_data.erase("notes")
	var legacy_restored := SkyscrapersLogic.from_puzzle(legacy_data.puzzle, 0)
	assert_true(legacy_restored.restore_history(legacy_data))
	assert_eq(legacy_restored.values[0], 4)
	assert_eq(legacy_restored.notes[0], 0)


func test_board_notes_mode_routes_keys_and_preserves_placed_towers() -> void:
	var game := SkyscrapersLogic.from_puzzle(STARTER, 0)
	var board := SkyscrapersBoard.new()
	board.size = Vector2(480, 480)
	add_child_autofree(board)
	board.setup(game)
	var note_edits: Array[Vector2i] = []
	var move_edits: Array[Vector2i] = []
	board.note_requested.connect(func(i: int, mask: int) -> void:
		note_edits.append(Vector2i(i, mask))
		game.set_note_mask(i, mask)
	)
	board.move_requested.connect(func(i: int, h: int) -> void:
		move_edits.append(Vector2i(i, h))
		game.move(i, h)
	)
	board.set_notes_mode(true)
	board._selected = 0
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_3
	board._gui_input(key)
	assert_eq(note_edits, [Vector2i(0, 1 << 2)])
	assert_true(move_edits.is_empty())
	assert_true(game.has_note(0, 3))

	# Backspace clears notes on an empty cell.
	var bs := InputEventKey.new()
	bs.pressed = true
	bs.keycode = KEY_BACKSPACE
	board._gui_input(bs)
	assert_eq(game.notes[0], 0)

	# Notes mode refuses to overwrite a placed tower with a digit.
	game.move(0, 4)
	board._gui_input(key)
	assert_eq(game.values[0], 4)
	assert_string_contains(board.notice.to_lower(), "clear")


func test_generator_honors_cooperative_cancel_check() -> void:
	var checks := {"count": 0}
	var cancelled := SkyscrapersGenerator.generate(2, 42, func() -> bool:
		checks.count += 1
		return true
	)
	assert_null(cancelled)
	assert_gt(checks.count, 0)
