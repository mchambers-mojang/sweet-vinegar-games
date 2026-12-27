extends GutTest

## 3c Undo Button Audit + Sudoku UI smart-assist tests.
## Verifies every puzzle game registered in GameRegistry.ENTRIES exposes a
## visible, wired %UndoButton, and validates end-to-end Undo behavior on
## Blockudoku and Sudoku (including Fill Notes and live auto_prune_notes).

const Doubles := preload("res://test/test_game_screen.gd")

const TEST_PUZZLE: Array[int] = [
	5, 3, 0, 0, 7, 0, 0, 0, 0,
	6, 0, 0, 1, 9, 5, 0, 0, 0,
	0, 9, 8, 0, 0, 0, 0, 6, 0,
	8, 0, 0, 0, 6, 0, 0, 0, 3,
	4, 0, 0, 8, 0, 3, 0, 0, 1,
	7, 0, 0, 0, 2, 0, 0, 0, 6,
	0, 6, 0, 0, 0, 0, 2, 8, 0,
	0, 0, 0, 4, 1, 9, 0, 0, 5,
	0, 0, 0, 0, 8, 0, 0, 7, 9,
]
const TEST_SOLUTION: Array[int] = [
	5, 3, 4, 6, 7, 8, 9, 1, 2,
	6, 7, 2, 1, 9, 5, 3, 4, 8,
	1, 9, 8, 3, 4, 2, 5, 6, 7,
	8, 5, 9, 7, 6, 1, 4, 2, 3,
	4, 2, 6, 8, 5, 3, 7, 9, 1,
	7, 1, 3, 9, 2, 4, 8, 5, 6,
	9, 6, 1, 5, 3, 7, 2, 8, 4,
	2, 8, 7, 4, 1, 9, 6, 3, 5,
	3, 4, 5, 2, 8, 6, 1, 7, 9,
]

var _orig_auto_prune: bool
var _orig_error_mode: String
var _orig_input_mode: String


func before_each() -> void:
	PuzzlePrefetchCache.clear()
	_orig_auto_prune = bool(GameRulesRegistry.get_rule("sudoku", "auto_prune_notes", false))
	_orig_error_mode = str(GameRulesRegistry.get_rule("sudoku", "error_mode", "strict"))
	_orig_input_mode = str(GameRulesRegistry.get_rule("sudoku", "input_mode", "cell_first"))


func after_each() -> void:
	PuzzlePrefetchCache.clear()
	GameRulesRegistry.set_rule("sudoku", "auto_prune_notes", _orig_auto_prune)
	GameRulesRegistry.set_rule("sudoku", "error_mode", _orig_error_mode)
	GameRulesRegistry.set_rule("sudoku", "input_mode", _orig_input_mode)


func test_every_puzzle_game_in_registry_has_visible_wired_undo_button() -> void:
	var audited_count := 0
	for entry: GameEntry in GameRegistry.ENTRIES:
		if entry == null or entry.id == "carom":
			continue
		assert_not_null(entry.menu_config, "Puzzle entry '%s' must have a MenuConfig" % entry.id)
		var scene_path := entry.menu_config.game_scene_path
		assert_false(scene_path.is_empty(), "Puzzle entry '%s' must declare game_scene_path" % entry.id)

		var screen := (load(scene_path) as PackedScene).instantiate() as GameScreen
		assert_not_null(screen, "Failed to instantiate game scene for '%s'" % entry.id)
		screen._suppress_auto_resume = true
		screen._recorder = Doubles.MockRecorder.new()
		screen._saves = Doubles.MockSaves.new()
		screen._analytics = Doubles.MockAnalytics.new()
		screen._haptic = Doubles.MockHaptic.new()
		screen._sound = Doubles.MockSound.new()
		screen._stats = Doubles.MockStats.new()
		add_child_autofree(screen)

		var undo_btn := screen.get_node_or_null("%UndoButton") as Button
		assert_not_null(undo_btn, "Puzzle '%s' is missing %%UndoButton" % entry.id)
		if undo_btn != null:
			assert_true(undo_btn.visible, "Puzzle '%s' %%UndoButton must be visible" % entry.id)
			assert_true(undo_btn.is_visible_in_tree(),
					"Puzzle '%s' %%UndoButton must be visible in tree" % entry.id)
			assert_gt(undo_btn.pressed.get_connections().size(), 0,
					"Puzzle '%s' %%UndoButton must have pressed signal wired" % entry.id)
		screen.queue_free()
		audited_count += 1
	assert_eq(audited_count, GameRegistry.default_hub_order().size(),
			"Expected all public puzzle games to be audited")


func test_blockudoku_undo_button_is_visible_functional_and_guards_clear_animation() -> void:
	var screen := preload("res://scenes/blockudoku_game.tscn").instantiate()
	screen._suppress_auto_resume = true
	screen._recorder = Doubles.MockRecorder.new()
	screen._saves = Doubles.MockSaves.new()
	screen._analytics = Doubles.MockAnalytics.new()
	screen._haptic = Doubles.MockHaptic.new()
	screen._sound = Doubles.MockSound.new()
	screen._stats = Doubles.MockStats.new()
	add_child_autofree(screen)
	screen._save_adapter = null
	var piece := [{"x": 0, "y": 0}, {"x": 1, "y": 0}]
	screen._setup_game({"available_blocks": [piece, piece, piece]})

	assert_true(screen.undo_button.is_visible_in_tree())
	assert_true(screen.undo_button.disabled, "Undo starts disabled before any move")

	var before_visual: Dictionary = screen.board.get_state()
	var res: BlockudokuLogic.PlaceResult = screen.logic.try_place(0, Vector2i(0, 0), before_visual, {"rng_state": screen._rng.state})
	assert_true(res.valid)
	screen.board.place_block(screen.logic.available_blocks[1], 0, 0, Color.CYAN)
	screen.logic.commit_move(screen.board.get_state(), {"rng_state": screen._rng.state})
	screen._update_undo_redo_buttons()
	assert_false(screen.undo_button.disabled, "Undo enables after a committed move")
	assert_eq(screen.logic.score, 2)

	# Clicking Undo while a clear animation is active is ignored safely.
	screen.board.is_clear_animating = true
	screen.undo_button.pressed.emit()
	assert_eq(screen.logic.score, 2, "Undo must not race with active clear animation")
	screen.board.is_clear_animating = false

	# Clicking Undo after animation finishes reverts board, tray, and score cleanly.
	screen.undo_button.pressed.emit()
	assert_eq(screen.logic.score, 0)
	assert_eq(screen.board.get_filled_count(), 0)
	assert_true(screen.undo_button.disabled)


func test_sudoku_fill_notes_button_and_live_auto_prune_notes_with_undo() -> void:
	GameRulesRegistry.set_rule("sudoku", "error_mode", "free")
	GameRulesRegistry.set_rule("sudoku", "input_mode", "cell_first")
	GameRulesRegistry.set_rule("sudoku", "auto_prune_notes", false)

	var screen := preload("res://scenes/sudoku_game.tscn").instantiate()
	screen._suppress_auto_resume = true
	screen._recorder = Doubles.MockRecorder.new()
	screen._saves = Doubles.MockSaves.new()
	screen._analytics = Doubles.MockAnalytics.new()
	screen._haptic = Doubles.MockHaptic.new()
	screen._sound = Doubles.MockSound.new()
	screen._stats = Doubles.MockStats.new()
	add_child_autofree(screen)
	screen._save_adapter = null
	screen.logic = SudokuLogic.new(false, false)
	screen.logic._setup_from_arrays(0, TEST_PUZZLE, TEST_SOLUTION)
	screen.board.configure_for_spec(screen.logic.spec)
	screen._load_board_from_logic()
	screen._sync_notes_button_ui()
	screen._update_button_states()

	# Fill Notes button is hidden until Notes mode is toggled ON.
	assert_false(screen.fill_notes_button.visible)
	assert_true(screen.fill_notes_button.disabled)

	screen.notes_button.pressed.emit()
	assert_true(screen.notes_mode)
	assert_true(screen.fill_notes_button.visible)
	assert_false(screen.fill_notes_button.disabled)

	# One tap fills legal candidates across empty cells and updates board display.
	screen.fill_notes_button.pressed.emit()
	assert_eq(screen.logic.pencil_marks[2], [1, 2, 4])
	assert_eq(screen.board.cells[2].pencil_marks, [1, 2, 4])
	assert_false(screen.undo_button.disabled)

	# Undo reverts Fill Notes atomically across both logic and board cells!
	screen.undo_button.pressed.emit()
	assert_eq(screen.logic.pencil_marks[2], [])
	assert_eq(screen.board.cells[2].pencil_marks, [])

	# Redo restores filled notes cleanly!
	screen.redo_button.pressed.emit()
	assert_eq(screen.logic.pencil_marks[2], [1, 2, 4])
	assert_eq(screen.board.cells[2].pencil_marks, [1, 2, 4])

	# Turn Notes mode off -> Fill Notes hides again.
	screen.notes_button.pressed.emit()
	assert_false(screen.fill_notes_button.visible)

	# With auto_prune_notes=false (default), placing 4 at cell 2 does NOT prune 4 from row peer cell 5.
	assert_true(4 in screen.logic.pencil_marks[5])
	screen.interaction.set_selected_index(2)
	screen._on_number_pressed(4)
	assert_true(4 in screen.logic.pencil_marks[5], "Default auto_prune_notes=false must preserve peer notes")
	screen.undo_button.pressed.emit()

	# Live toggle auto_prune_notes=true -> placing 4 at cell 2 prunes peer cell 5 and Undo restores it!
	GameRulesRegistry.set_rule("sudoku", "auto_prune_notes", true)
	assert_true(screen.logic.auto_remove_pencil_marks)
	screen.interaction.set_selected_index(2)
	screen._on_number_pressed(4)
	assert_false(4 in screen.logic.pencil_marks[5], "auto_prune_notes=true must prune peer notes")
	assert_false(4 in screen.board.cells[5].pencil_marks)
	screen.undo_button.pressed.emit()
	assert_true(4 in screen.logic.pencil_marks[5], "Undo must restore pruned peer notes")
	assert_true(4 in screen.board.cells[5].pencil_marks)
