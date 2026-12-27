extends GutTest

const TUTORIAL_SCENE := preload("res://scenes/components/micro_tutorial.tscn")
const SlitherlinkGuide := preload("res://scripts/ui/guides/slitherlink.gd")
const ROOT := "user://test_micro_tutorial/"

var _settings_path: String
var _save_path: String
var _mode_backup: String
var _custom_palettes_backup: Array
var _active_custom_backup: int
var _particle_backup: bool
var _sound_backup: bool
var _haptic_backup: bool


func before_each() -> void:
	_settings_path = PlatformSettings.save_path
	_save_path = GameSaveManager.save_path
	_mode_backup = AppTheme.palette.get_mode()
	_custom_palettes_backup = AppTheme.palette.custom_palettes.duplicate(true)
	_active_custom_backup = AppTheme.palette.active_custom_palette_index
	_particle_backup = PlatformSettings.particle_effects_enabled
	_sound_backup = PlatformSettings.sound_enabled
	_haptic_backup = PlatformSettings.haptic_enabled

	PlatformSettings.save_path = ROOT + "settings.cfg"
	GameSaveManager.save_path = ROOT + "saves.cfg"
	PlatformSettings.sound_enabled = false
	PlatformSettings.haptic_enabled = false
	PlatformSettings.save_settings()


func after_each() -> void:
	SceneTransition.cancel_transition()
	AppTheme.palette.custom_palettes = _custom_palettes_backup.duplicate(true)
	AppTheme.palette.active_custom_palette_index = _active_custom_backup
	AppTheme.palette.set_mode(_mode_backup)
	PlatformSettings.particle_effects_enabled = _particle_backup
	PlatformSettings.sound_enabled = _sound_backup
	PlatformSettings.haptic_enabled = _haptic_backup
	PlatformSettings.save_path = _settings_path
	GameSaveManager.save_path = _save_path
	PlatformSettings.load_settings()

	var dir := DirAccess.open(ROOT)
	if dir:
		for filename in dir.get_files():
			DirAccess.remove_absolute(ROOT + filename)
		DirAccess.remove_absolute(ROOT)


func _mount_tutorial(game_id: String, vp_size := Vector2i(390, 844)) -> MicroTutorial:
	var viewport := SubViewport.new()
	viewport.size = vp_size
	add_child_autofree(viewport)
	viewport.notify_mouse_entered()
	var tutorial := TUTORIAL_SCENE.instantiate() as MicroTutorial
	tutorial.reduce_motion = true
	viewport.add_child(tutorial)
	assert_true(tutorial.setup(game_id), "Should initialize tutorial for %s" % game_id)
	return tutorial


func test_pipes_split_guide_powers_two_separate_circuits() -> void:
	var tutorial := _mount_tutorial("pipes")
	tutorial._build_tutorial(load("res://scripts/ui/guides/pipes_split.gd"))
	await wait_process_frames(3)
	var board := tutorial.active_board as PipesBoard
	var model := tutorial.active_logic as PipesLogic
	assert_eq(tutorial.steps.size(), 3)
	_click(board, board.cell_rect(0).get_center())
	assert_eq(tutorial.step_index, 0)
	assert_true(tutorial.get_node("%NudgeCard").visible)
	for step in tutorial.steps:
		_click(board, board.cell_rect(step.cell).get_center())
		await wait_process_frames(1)
	assert_true(model.is_completed)
	assert_eq(model.powered_a_count, 7)
	assert_eq(model.powered_b_count, 9)
	assert_true(tutorial.is_completed)


func _click(control: Control, local_pos: Vector2) -> void:
	var pt := control.get_global_transform() * local_pos
	var vp := control.get_viewport()
	vp.push_input(GutInputFactory.mouse_left_button_down(pt), true)
	vp.push_input(GutInputFactory.mouse_left_button_up(pt), true)


func _right_click(control: Control, local_pos: Vector2) -> void:
	var pt := control.get_global_transform() * local_pos
	var vp := control.get_viewport()
	vp.push_input(GutInputFactory.mouse_right_button_down(pt), true)
	vp.push_input(GutInputFactory.mouse_right_button_up(pt), true)


func _drag_mouse(control: Control, from_pos: Vector2, to_pos: Vector2) -> void:
	var vp := control.get_viewport()
	var a := control.get_global_transform() * from_pos
	var b := control.get_global_transform() * to_pos
	vp.push_input(GutInputFactory.mouse_left_button_down(a), true)
	var motion := GutInputFactory.mouse_motion(b)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	vp.push_input(motion, true)
	vp.push_input(GutInputFactory.mouse_left_button_up(b), true)


func _touch_tap(control: Control, local_pos: Vector2) -> void:
	var pt := control.get_global_transform() * local_pos
	var vp := control.get_viewport()
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.pressed = true
	down.position = pt
	vp.push_input(down, true)
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.pressed = false
	up.position = pt
	vp.push_input(up, true)


func _touch_drag(control: Control, from_pos: Vector2, to_pos: Vector2) -> void:
	var vp := control.get_viewport()
	var a := control.get_global_transform() * from_pos
	var b := control.get_global_transform() * to_pos
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.pressed = true
	down.position = a
	vp.push_input(down, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = b
	vp.push_input(drag, true)
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.pressed = false
	up.position = b
	vp.push_input(up, true)


func _slitherlink_edge_mid(tutorial: MicroTutorial, edge_idx: int) -> Vector2:
	return (tutorial._guides as SlitherlinkGuide)._slitherlink_edge_midpoint(edge_idx)


func test_slitherlink_tutorial_steps_nudges_completion_and_replay() -> void:
	var tutorial := _mount_tutorial("slitherlink")
	await wait_process_frames(3)
	var board := tutorial.active_board as SlitherlinkBoard
	var logic := tutorial.active_logic as SlitherlinkLogic
	assert_not_null(board)
	assert_not_null(logic)
	assert_eq(tutorial.steps.size(), 3)
	assert_eq(tutorial.step_index, 0)
	assert_false(logic.solved())

	# Tapping an off-target edge gently nudges without mutating logic state
	var wrong_edge := logic.edge_between(0, 1)
	var before_values := logic.values.duplicate()
	_click(board, _slitherlink_edge_mid(tutorial, wrong_edge))
	await wait_process_frames(1)
	assert_eq(tutorial.step_index, 0, "Off-target tap should not advance step")
	assert_eq(logic.values, before_values, "Off-target tap should not mutate board")
	assert_true(tutorial.get_node("%NudgeCard").visible, "Nudge card should appear on off-target move")
	assert_false(tutorial.last_nudge.is_empty())

	# Right-clicking the target edge nudges rather than placing an X
	var edge0 := int(tutorial.steps[0]["edge"])
	_right_click(board, _slitherlink_edge_mid(tutorial, edge0))
	await wait_process_frames(1)
	assert_eq(tutorial.step_index, 0)
	assert_eq(logic.values[edge0], SlitherlinkLogic.EMPTY)

	# Complete all 3 real moves through SlitherlinkBoard input
	watch_signals(tutorial)
	for i in 3:
		var target_edge := int(tutorial.steps[i]["edge"])
		_click(board, _slitherlink_edge_mid(tutorial, target_edge))
		await wait_process_frames(2)
		assert_eq(logic.values[target_edge], SlitherlinkLogic.LINE)
		assert_eq(tutorial.step_index, i + 1)

	assert_true(logic.solved(), "Slitherlink mini-board should be genuinely solved")
	assert_true(tutorial.is_completed)
	assert_signal_emitted(tutorial, "completed")
	assert_true(tutorial.get_node("%CompleteCard").visible)
	assert_false(tutorial.get_node("%NudgeCard").visible)

	# Replay resets back to move 1 cleanly
	tutorial.get_node("%ReplayButton").pressed.emit()
	await wait_process_frames(2)
	assert_false(tutorial.is_completed)
	assert_eq(tutorial.step_index, 0)
	assert_false((tutorial.active_logic as SlitherlinkLogic).solved())
	assert_true(tutorial.get_node("%CoachCard").visible)
	assert_false(tutorial.get_node("%CompleteCard").visible)


func test_harbor_guide_extends_the_bow_then_fills_the_zero_row() -> void:
	var tutorial := _mount_tutorial("harbor")
	await wait_process_frames(3)
	var board := tutorial.active_board as HarborBoard
	var model := tutorial.active_logic as HarborLogic
	var ship := tutorial.board_dock.get_child(0) as Button
	_click(ship, ship.size * 0.5)
	assert_true(ship.button_pressed)
	assert_eq(tutorial.step_index, 0)
	_right_click(board, board.cell_rect(2).get_center())
	assert_eq(tutorial.step_index, 0)
	assert_true(tutorial.get_node("%NudgeCard").visible)
	assert_false(model.history.can_undo())
	_touch_tap(board, board.cell_rect(2).get_center())
	await wait_process_frames(1)
	_click(board, board.cell_rect(3).get_center())
	await wait_process_frames(1)
	assert_eq(model.counts[0], 3)
	_click(board, board.line_rect(0).get_center())
	assert_eq(tutorial.step_index, 2)
	assert_true(tutorial.get_node("%NudgeCard").visible)
	assert_eq(model.cells[0], HarborLogic.EMPTY)
	_touch_tap(board, board.line_rect(1).get_center())
	await wait_process_frames(1)
	assert_true(tutorial.is_completed)
	assert_eq(model.history.undo_size(), 3)
	for i in range(5, 10):
		assert_eq(model.cells[i], HarborLogic.WATER)
	assert_true(ship.button_pressed)
	tutorial.replay_tutorial()
	assert_false(tutorial.board_dock.get_child(0).button_pressed)


func test_parcel_post_guide_fills_the_bag_then_delivers_only_the_matching_box() -> void:
	var tutorial := _mount_tutorial("parcel_post")
	await wait_process_frames(3)
	var board := tutorial.active_board as ParcelPostBoard
	var model := board.logic
	_click(board, board.cell_rect(3).get_center())
	assert_eq(tutorial.step_index, 0)
	assert_true(tutorial.get_node("%NudgeCard").visible)
	assert_eq(model.at, 6)
	_touch_tap(board, board.cell_rect(7).get_center())
	assert_eq(model.bag, "A")
	_click(board, board.cell_rect(4).get_center())
	assert_eq(model.bag, "AB")
	var bag := tutorial.get_node("%StatusSecondary") as Label
	assert_eq(bag.accessibility_name, "Carrying A and B")
	_click(board, board.cell_rect(1).get_center())
	assert_eq(tutorial.step_index, 2)
	assert_true(tutorial.get_node("%NudgeCard").visible)
	assert_eq(model.bag, "AB")
	_touch_tap(board, board.cell_rect(5).get_center())
	await wait_process_frames(1)
	assert_true(tutorial.is_completed)
	assert_eq(model.bag, "B")
	assert_eq(model.delivered, "A")
	assert_eq(model.history.undo_size(), 3)
	assert_eq(bag.accessibility_name, "Carrying B")
	tutorial.replay_tutorial()
	await wait_process_frames(2)
	assert_eq(bag.accessibility_name, "Bag empty")


func test_crosslights_guide_turns_a_then_b_and_leaves_the_crossing_empty() -> void:
	var tutorial := _mount_tutorial("crosslights")
	await wait_process_frames(3)
	var board := tutorial.active_board as CrosslightsBoard
	var model := tutorial.active_logic as CrosslightsLogic
	_right_click(board, board.cell_rect(7).get_center())
	assert_true(tutorial.get_node("%NudgeCard").visible)
	assert_false(model.history.can_undo())
	_touch_tap(board, board.cell_rect(7).get_center())
	await wait_process_frames(1)
	assert_eq(model.values[7], CrosslightsLogic.SLASH)
	_click(board, board.cell_rect(7).get_center())
	await wait_process_frames(1)
	assert_eq(model.progress(), Vector2i(1, 2))
	_click(board, board.cell_rect(6).get_center())
	assert_eq(tutorial.step_index, 2)
	assert_true(tutorial.get_node("%NudgeCard").visible)
	assert_eq(model.values[6], CrosslightsLogic.EMPTY)
	_touch_tap(board, board.cell_rect(10).get_center())
	await wait_process_frames(1)
	assert_true(tutorial.is_completed)
	assert_true(model.solved())
	assert_eq(model.history.undo_size(), 3)


func test_detours_guide_shares_a_turn_and_steers_around_a_wall() -> void:
	var tutorial := _mount_tutorial("crosslights")
	assert_true(tutorial.setup("crosslights", "crosslights_detours"))
	await wait_process_frames(3)
	var board := tutorial.active_board as CrosslightsBoard
	assert_eq(board.logic.progress(), Vector2i(1, 3))
	_touch_tap(board, board.cell_rect(14).get_center())
	assert_true(tutorial.get_node("%NudgeCard").visible)
	assert_eq(tutorial.step_index, 0)
	_touch_tap(board, board.cell_rect(15).get_center())
	assert_eq(board.logic.progress(), Vector2i(2, 3))
	_click(board, board.cell_rect(10).get_center())
	assert_eq(board.logic.trace(3, board.logic.values), CrosslightsLogic.BLOCKED)
	_click(board, board.cell_rect(13).get_center())
	assert_true(board.logic.solved())
	assert_true(tutorial.is_completed)


func test_charge_grid_tutorial_drag_tap_touch_and_mistake_nudge() -> void:
	var tutorial := _mount_tutorial("charge_grid")
	await wait_process_frames(3)
	var board := tutorial.active_board as ChargeGridBoard
	var logic := tutorial.active_logic as ChargeGridLogic
	assert_not_null(board)
	assert_not_null(logic)
	assert_eq(Vector2i(logic.width, logic.height), Vector2i(4, 3))

	# Classic beginner mistake: moving 4 -> A first would strand 3
	var before := logic.values.duplicate()
	_drag_mouse(board, board.cell_rect(1).get_center(), board.cell_rect(0).get_center())
	await wait_process_frames(1)
	assert_eq(tutorial.step_index, 0)
	assert_eq(logic.values, before)
	assert_string_contains(tutorial.last_nudge, "stranded")

	# Move 1 via mouse drag: 3 (cell 5) -> 4 (cell 1) = 7, leaving cell 5 dark (0)
	_drag_mouse(board, board.cell_rect(5).get_center(), board.cell_rect(1).get_center())
	await wait_process_frames(2)
	assert_eq(tutorial.step_index, 1)
	assert_eq(logic.values[1], 7)
	assert_eq(logic.values[5], 0)
	assert_false(tutorial.get_node("%NudgeCard").visible)

	# Move 2 via tap-source then tap-target: 7 (cell 1) -> Battery A (cell 0)
	_click(board, board.cell_rect(1).get_center())
	await wait_process_frames(1)
	assert_eq(board.selected, 1)
	_click(board, board.cell_rect(0).get_center())
	await wait_process_frames(2)
	assert_eq(tutorial.step_index, 2)
	assert_eq(logic.values[0], 0, "Battery A should be completely filled")
	assert_eq(tutorial.get_node("%MeterA").value, 7.0)

	# Move 3 via touch drag: 5 (cell 7) -> Battery B (cell 11)
	_touch_drag(board, board.cell_rect(7).get_center(), board.cell_rect(11).get_center())
	await wait_process_frames(2)
	assert_true(logic.is_completed)
	assert_true(tutorial.is_completed)
	assert_eq(tutorial.get_node("%MeterB").value, 5.0)
	assert_true(tutorial.get_node("%CompleteCard").visible)


func test_domino_weave_tutorial_touch_tap_rotate_and_drag() -> void:
	var tutorial := _mount_tutorial("domino_weave")
	await wait_process_frames(3)
	var board := tutorial.active_board as DominoWeaveBoard
	var logic := tutorial.active_logic as DominoWeaveLogic
	assert_not_null(board)
	assert_not_null(logic)
	assert_eq(logic.placed_count, 1, "Anchor domino should start placed")
	assert_true(tutorial.get_node("%RotateButton").visible)

	# Trying to place wrong domino (slot 2) into top region nudges without mutating
	_drag_mouse(board, board.tray_rect(2).get_center(),
			board.cell_rect(1).merge(board.cell_rect(2)).get_center())
	await wait_process_frames(1)
	assert_eq(tutorial.step_index, 0)
	assert_eq(logic.placed_count, 1)
	assert_true(tutorial.get_node("%NudgeCard").visible)

	# Move 1 via touch tap-to-place: tap slot 0 in tray, then tap cell 1 in Region 7
	_touch_tap(board, board.tray_rect(0).get_center())
	await wait_process_frames(1)
	assert_eq(board.selected, 0)
	_touch_tap(board, board.cell_rect(1).get_center())
	await wait_process_frames(2)
	assert_eq(tutorial.step_index, 1)
	assert_eq(logic.placed_count, 2)
	assert_eq(logic.placements[0], Vector2i(1, 2))

	# Move 2: trying to drop [3|3] horizontally across (7, 8) nudges to rotate vertical first
	# and keeps slot 1 selected so either Rotate or a single tap on the tile turns it vertical
	_drag_mouse(board, board.tray_rect(1).get_center(),
			board.cell_rect(7).merge(board.cell_rect(8)).get_center())
	await wait_process_frames(1)
	assert_eq(tutorial.step_index, 1)
	assert_eq(board.selected, 1)
	assert_false(board.vertical)
	assert_string_contains(tutorial.last_nudge, "Rotate")

	# Tapping the selected tile turns it vertical, and Rotate cycles it back and forth
	_touch_tap(board, board.tray_rect(1).get_center())
	await wait_process_frames(1)
	assert_true(board.vertical, "Tapping selected domino should turn it vertical")
	tutorial.get_node("%RotateButton").pressed.emit()
	await wait_process_frames(1)
	assert_false(board.vertical, "Rotate button should turn domino back horizontal")
	tutorial.get_node("%RotateButton").pressed.emit()
	await wait_process_frames(1)
	assert_true(board.vertical, "Rotate button should turn selected domino vertical again")
	_touch_tap(board, board.cell_rect(8).get_center())
	await wait_process_frames(2)
	assert_eq(tutorial.step_index, 2)
	assert_eq(logic.placed_count, 3)

	# Move 3 via mouse drag from tray slot 2 onto Region 5 (cells 6, 7)
	_drag_mouse(board, board.tray_rect(2).get_center(),
			board.cell_rect(6).merge(board.cell_rect(7)).get_center())
	await wait_process_frames(2)
	assert_true(logic.is_completed)
	assert_true(tutorial.is_completed)
	assert_true(tutorial.get_node("%CompleteCard").visible)


func test_presented_guide_uses_the_game_canvas_above_its_host_and_keeps_nudges_in_place() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	viewport.notify_mouse_entered()
	var host := PanelContainer.new()
	viewport.add_child(host)
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var behind := Button.new()
	host.add_child(behind)
	watch_signals(behind)
	var tutorial := MicroTutorial.present(host, "pipes", Callable(), false, null, "pipes_split")
	await wait_process_frames(3)
	assert_eq(tutorial.active_board.get_canvas(), host.get_canvas(), "Guide must receive the game's glow pass")
	assert_eq(tutorial.get_global_rect(), viewport.get_visible_rect())
	assert_eq(tutorial.get_node("%HeaderTitle").text, "Split Circuit")
	var board := tutorial.active_board as PipesBoard
	var before := board.get_global_rect()
	_click(board, board.cell_rect(0).get_center())
	await wait_process_frames(3)
	assert_true(tutorial.get_node("%NudgeCard").visible)
	assert_eq(board.get_global_rect(), before, "Giving a tip must not move the player's target")
	assert_signal_not_emitted(behind, "pressed")
	_click(board, board.cell_rect(tutorial.steps[0].cell).get_center())
	await wait_process_frames(2)
	assert_eq(tutorial.step_index, 1)
	assert_true(tutorial.get_node("%CoachWhy").visible)
	assert_eq(board.get_global_rect(), before, "The next instruction must keep the board in place")
	tutorial.skip_tutorial()


func test_persistence_skip_and_start_playing_cta() -> void:
	for gid in MicroTutorial.SUPPORTED_GAMES:
		assert_false(MicroTutorial.has_seen(gid), "%s should default to unseen" % gid)

	# Present on a host and click Skip -> marks seen, calls finish callback, cleans up overlay
	var host := Control.new()
	add_child_autofree(host)
	var called := [false]
	var skip_emitted := [false]
	var tutorial := MicroTutorial.present(host, "slitherlink", func() -> void: called[0] = true)
	assert_not_null(tutorial)
	tutorial.skipped.connect(func() -> void: skip_emitted[0] = true)
	await wait_process_frames(2)
	tutorial.get_node("%SkipButton").pressed.emit()
	await wait_process_frames(2)
	assert_true(skip_emitted[0], "Skip should emit skipped signal")
	assert_true(called[0], "Skip should invoke continuation callback")
	assert_true(MicroTutorial.has_seen("slitherlink"), "Skip should persist seen_slitherlink")
	assert_false(MicroTutorial.has_seen("charge_grid"), "Other games remain unseen")
	assert_false(is_instance_valid(tutorial), "Overlay should free cleanly on skip")
	assert_null(host.get_node_or_null(MicroTutorial.LAYER_NAME), "Guide overlay should free cleanly")

	# Escape key also skips cleanly without trapping the player
	var esc_called := [false]
	var dw := MicroTutorial.present(host, "domino_weave", func() -> void: esc_called[0] = true)
	await wait_process_frames(2)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	dw.get_viewport().push_input(esc, true)
	await wait_process_frames(2)
	assert_true(esc_called[0], "Escape should skip and invoke continuation callback")
	assert_true(MicroTutorial.has_seen("domino_weave"))

	# Present Charge Grid, complete all 3 moves, click Start Playing -> persists seen
	var done_called := [false]
	var cg := MicroTutorial.present(host, "charge_grid", func() -> void: done_called[0] = true)
	await wait_process_frames(2)
	for step in cg.steps:
		cg.active_board.move_requested.emit(int(step["source"]), int(step["target"]))
	await wait_process_frames(2)
	assert_true(cg.is_completed)
	cg.get_node("%StartPlayingButton").pressed.emit()
	await wait_process_frames(2)
	assert_true(done_called[0], "Start Playing CTA should invoke continuation callback")
	assert_true(MicroTutorial.has_seen("charge_grid"))


func test_how_to_play_shows_interactive_guide_only_for_supported_games_and_launches() -> void:
	var host := Control.new()
	add_child_autofree(host)

	var public_games := GameRegistry.default_hub_order()
	var guides := MicroTutorial.SUPPORTED_GAMES.duplicate()
	public_games.sort()
	guides.sort()
	assert_eq(guides, public_games, "Every public puzzle should have a Quick Guide")

	# Unsupported game (Carom): no interactive guide action button
	HowToPlay.show_for(host, "carom", "carom")
	await wait_process_frames(2)
	var carom_dialog := host.find_children("*", "GameDialog", true, false)[0] as GameDialog
	var carom_guide_btn := _find_button_by_text(carom_dialog, "Interactive guide (3 moves)")
	assert_null(carom_guide_btn, "Unsupported games should not show interactive guide button")
	carom_dialog.confirmed.emit()
	await wait_process_frames(2)

	# SudokuHelp (used by SudokuMenu & SudokuGameScreen) also exposes the interactive guide button
	SudokuHelp.show_for(host, SudokuVariants.STANDARD, true)
	await wait_process_frames(2)
	var sudoku_dialog := host.find_children("*", "GameDialog", true, false)[0] as GameDialog
	var sudoku_guide_btn := _find_button_by_text(sudoku_dialog, "Interactive guide (3 moves)")
	assert_not_null(sudoku_guide_btn, "SudokuHelp should offer Interactive guide button")
	sudoku_guide_btn.pressed.emit()
	await wait_process_frames(2)
	var sudoku_tuts := host.find_children("*", "MicroTutorial", true, false)
	assert_eq(sudoku_tuts.size(), 1, "SudokuHelp interactive guide button should launch Sudoku MicroTutorial")
	assert_eq((sudoku_tuts[0] as MicroTutorial).game_id, "sudoku")
	(sudoku_tuts[0] as MicroTutorial).skip_tutorial()
	await wait_process_frames(2)

	# Supported games: button appears and launches real MicroTutorial
	for gid in MicroTutorial.SUPPORTED_GAMES:
		HowToPlay.show_for(host, gid, gid)
		await wait_process_frames(2)
		var dialogs := host.find_children("*", "GameDialog", true, false)
		assert_eq(dialogs.size(), 1, "Dialog should open for %s" % gid)
		var dialog := dialogs[0] as GameDialog
		var guide_btn := _find_button_by_text(dialog, "Interactive guide (3 moves)")
		assert_not_null(guide_btn, "%s How to Play should offer Interactive guide button" % gid)
		guide_btn.pressed.emit()
		await wait_process_frames(2)
		var tutorials := host.find_children("*", "MicroTutorial", true, false)
		assert_eq(tutorials.size(), 1, "Clicking interactive guide should launch MicroTutorial for %s" % gid)
		var tut := tutorials[0] as MicroTutorial
		assert_eq(tut.game_id, gid)
		tut.skip_tutorial()
		await wait_process_frames(2)


func test_first_play_menu_flow_for_slitherlink_and_domino_weave() -> void:
	for pair in [
		{"scene": Scenes.SLITHERLINK_MENU, "id": "slitherlink"},
		{"scene": Scenes.CROSSLIGHTS_MENU, "id": "crosslights"},
		{"scene": Scenes.DOMINO_WEAVE_MENU, "id": "domino_weave"},
		{"scene": Scenes.ISLANDS_MENU, "id": "islands"},
		{"scene": Scenes.MINESWEEPER_MENU, "id": "minesweeper"},
		{"scene": Scenes.PIPES_MENU, "id": "pipes"},
		{"scene": Scenes.TENTS_MENU, "id": "tents"},
		{"scene": Scenes.HARBOR_MENU, "id": "harbor"},
		{"scene": Scenes.PARCEL_POST_MENU, "id": "parcel_post"},
		{"scene": Scenes.CALCUDOKU_MENU, "id": "calcudoku"},
		{"scene": Scenes.NONOGRAMS_MENU, "id": "nonograms"},
		{"scene": Scenes.SUDOKU_MENU, "id": "sudoku"},
		{"scene": Scenes.SHIKAKU_MENU, "id": "shikaku"},
		{"scene": Scenes.ECLIPSE_GRID_MENU, "id": "eclipse_grid"},
		{"scene": Scenes.NUMBER_PATH_MENU, "id": "number_path"},
		{"scene": Scenes.BLOCKUDOKU_MENU, "id": "blockudoku"},
	]:
		var game_id: String = pair["id"]
		MicroTutorial.mark_seen(game_id, false)
		var menu := (load(pair["scene"]) as PackedScene).instantiate() as GameMenu
		add_child_autofree(menu)
		await wait_process_frames(2)

		# First play with no save opens the micro-tutorial instead of navigating directly
		menu._on_new_game_pressed()
		await wait_process_frames(2)
		var tutorials := menu.find_children("*", "MicroTutorial", true, false)
		assert_eq(tutorials.size(), 1, "%s menu should show tutorial on first New Game" % game_id)
		var tut := tutorials[0] as MicroTutorial
		assert_eq(tut.game_id, game_id)

		# Prevent actual SceneTransition scene swap from tearing down the test runner
		tut.closed.disconnect(tut.closed.get_connections()[0]["callable"])
		tut.skip_tutorial()
		await wait_process_frames(2)
		assert_true(MicroTutorial.has_seen(game_id), "Closing tutorial should mark %s seen" % game_id)
		menu.queue_free()
		await wait_process_frames(2)


func test_perimeters_first_play_and_help_use_the_mode_guide_and_seen_key() -> void:
	MicroTutorial.mark_seen("shikaku")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	viewport.notify_mouse_entered()
	var menu := load(Scenes.SHIKAKU_MENU).instantiate() as GameMenu
	viewport.add_child(menu)
	menu.get_node("%ModeButton").get_child(2).pressed.emit()
	menu._on_new_game_pressed()
	await wait_process_frames(3)
	var guides := menu.find_children("*", "MicroTutorial", true, false)
	assert_eq(guides.size(), 1)
	if guides.is_empty():
		return
	var tutorial := guides[0] as MicroTutorial
	tutorial.closed.disconnect(tutorial.closed.get_connections()[0]["callable"])
	assert_eq(tutorial.game_id, "shikaku")
	var board := tutorial.active_board as ShikakuBoard
	assert_eq(board.mode, ShikakuLogic.RULE_SET_PERIMETERS)
	_drag_mouse(board, board.get_cell_center(0, 0), board.get_cell_center(3, 0))
	assert_string_contains(tutorial.last_nudge, "10 outside edges")
	assert_eq(tutorial.step_index, 0)
	_touch_tap(board, board.get_cell_center(0, 0))
	_touch_tap(board, board.get_cell_center(4, 0))
	await wait_process_frames(1)
	_drag_mouse(board, board.get_cell_center(4, 3), board.get_cell_center(2, 1))
	await wait_process_frames(1)
	_click(board, board.get_cell_center(2, 4))
	_click(board, board.get_cell_center(4, 4))
	assert_true(tutorial.is_completed)
	assert_true((tutorial.active_logic as ShikakuLogic).is_completed)
	MicroTutorial.mark_seen("shikaku", false)
	tutorial.finish_tutorial()
	await wait_process_frames(2)
	assert_true(MicroTutorial.has_seen("shikaku_perimeters"))
	assert_false(MicroTutorial.has_seen("shikaku"))
	menu._show_help()
	var dialog := menu.find_children("*", "AcceptDialog", true, false)[0] as AcceptDialog
	dialog.custom_action.emit(&"interactive_guide")
	await wait_process_frames(2)
	tutorial = menu.find_children("*", "MicroTutorial", true, false)[0] as MicroTutorial
	assert_eq((tutorial.active_logic as ShikakuLogic).mode, ShikakuLogic.RULE_SET_PERIMETERS)
	tutorial.skip_tutorial()


func test_all_expanded_guides_complete_in_three_moves_with_nudges() -> void:
	# 1. Islands (real mouse clicks on IslandsBoard)
	var isl := _mount_tutorial("islands")
	await wait_process_frames(3)
	var isl_board := isl.active_board as IslandsBoard
	var isl_logic := isl.active_logic as IslandsLogic
	_click(isl_board, isl_board.cell_rect(3, 0).get_center())
	await wait_process_frames(1)
	assert_eq(isl.step_index, 0, "Islands wrong cell should not advance")
	assert_true(isl.get_node("%NudgeCard").visible, "Islands wrong cell should nudge")
	for step in isl.steps:
		var idx := int(step["cell"])
		_click(isl_board, isl_board.cell_rect(idx % 5, idx / 5).get_center())
		await wait_process_frames(1)
	assert_true(isl_logic.is_completed, "Islands logic must complete after 3 moves")
	assert_true(isl.is_completed, "Islands tutorial must complete")

	# 2. Minesweeper (reveal ✦, Flag toggle + tap mine, reveal final safe corner)
	var ms := _mount_tutorial("minesweeper")
	await wait_process_frames(3)
	var ms_board := ms.active_board as MinesweeperBoard
	var ms_logic := ms.active_logic as MinesweeperLogic
	_click(ms_board, ms_board.cell_rect(0).get_center())
	await wait_process_frames(1)
	assert_eq(ms.step_index, 0, "Minesweeper wrong square should not advance")
	assert_true(ms.get_node("%NudgeCard").visible)
	# Move 1: reveal ✦ at 12
	_click(ms_board, ms_board.cell_rect(12).get_center())
	await wait_process_frames(1)
	assert_eq(ms.step_index, 1)
	# Wrong action on mine (left-click without Flag) nudges instead of exploding
	_click(ms_board, ms_board.cell_rect(2).get_center())
	await wait_process_frames(1)
	assert_eq(ms.step_index, 1)
	assert_false(ms_logic.is_failed, "Tutorial must protect player from mine explosion on wrong click")
	# Move 2: toggle Flag button then tap 2
	ms.get_node("%RotateButton").pressed.emit()
	_click(ms_board, ms_board.cell_rect(2).get_center())
	await wait_process_frames(1)
	assert_eq(ms.step_index, 2)
	# Move 3: reveal safe corner 3
	_click(ms_board, ms_board.cell_rect(3).get_center())
	await wait_process_frames(1)
	assert_true(ms_logic.is_completed, "Minesweeper logic must complete after 3 moves")
	assert_true(ms.is_completed)

	# 3. Pipes
	var pp := _mount_tutorial("pipes")
	await wait_process_frames(3)
	var pp_board := pp.active_board as PipesBoard
	var pp_logic := pp.active_logic as PipesLogic
	_click(pp_board, pp_board.cell_rect(0).get_center())
	await wait_process_frames(1)
	assert_eq(pp.step_index, 0)
	assert_true(pp.get_node("%NudgeCard").visible)
	for step in pp.steps:
		_click(pp_board, pp_board.cell_rect(int(step["cell"])).get_center())
		await wait_process_frames(1)
	assert_true(pp_logic.is_completed, "Pipes logic must complete after 3 moves")
	assert_true(pp.is_completed)

	# 4. Tents & Trees (one tent per click or tap)
	var tn := _mount_tutorial("tents")
	await wait_process_frames(3)
	var tn_board := tn.active_board as TentsBoard
	var tn_logic := tn.active_logic as TentsLogic
	_click(tn_board, tn_board.cell_rect(2, 0).get_center())
	await wait_process_frames(1)
	assert_eq(tn.step_index, 0)
	assert_true(tn.get_node("%NudgeCard").visible)
	_click(tn_board, tn_board.cell_rect(3, 0).get_center())
	await wait_process_frames(1)
	assert_eq(tn_logic.cells[3], TentsLogic.TENT)
	assert_eq(tn.step_index, 1)
	_touch_tap(tn_board, tn_board.cell_rect(3, 2).get_center())
	await wait_process_frames(1)
	assert_eq(tn.step_index, 2)
	_right_click(tn_board, tn_board.cell_rect(2, 4).get_center())
	await wait_process_frames(1)
	assert_true(tn_logic.is_completed, "Tents logic must complete after 3 moves")
	assert_true(tn.is_completed)

	# 5. Calcudoku
	var ck := _mount_tutorial("calcudoku")
	await wait_process_frames(3)
	var ck_board := ck.active_board as CalcudokuBoard
	var ck_logic := ck.active_logic as CalcudokuLogic
	ck_board.digit_entered.emit(0, 3)
	await wait_process_frames(1)
	assert_eq(ck.step_index, 0)
	assert_true(ck.get_node("%NudgeCard").visible)
	for step in ck.steps:
		ck_board.digit_entered.emit(int(step["cell"]), int(step["digit"]))
		await wait_process_frames(1)
	assert_true(ck_logic.is_completed, "Calcudoku logic must complete after 3 moves")
	assert_true(ck.is_completed)

	# 6. Nonograms
	var ng := _mount_tutorial("nonograms")
	await wait_process_frames(3)
	var ng_board := ng.active_board as NonogramsBoard
	var ng_logic := ng.active_logic as NonogramsLogic
	_click(ng_board, ng_board.get_cell_rect(0, 0).get_center())
	await wait_process_frames(1)
	assert_eq(ng.step_index, 0)
	assert_true(ng.get_node("%NudgeCard").visible)
	for step in ng.steps:
		var idx := int(step["cell"])
		_click(ng_board, ng_board.get_cell_rect(idx % 5, idx / 5).get_center())
		await wait_process_frames(1)
	assert_true(ng_logic.is_completed, "Nonograms logic must complete after 3 moves")
	assert_true(ng.is_completed)

	# 7. Aquarium
	var aq := _mount_tutorial("aquarium")
	await wait_process_frames(3)
	var aq_board := aq.active_board as AquariumBoard
	var aq_logic := aq.active_logic as AquariumLogic
	aq_board.cell_tapped.emit(2)
	await wait_process_frames(1)
	assert_eq(aq.step_index, 0)
	assert_true(aq.get_node("%NudgeCard").visible)
	for step in aq.steps:
		aq_board.cell_tapped.emit(int((step["cells"] as Array)[0]))
		await wait_process_frames(1)
	assert_true(aq_logic.is_completed, "Aquarium logic must complete after 3 moves")
	assert_true(aq.is_completed)

	# 8. Akari
	var ak := _mount_tutorial("akari")
	await wait_process_frames(3)
	var ak_board := ak.active_board as AkariBoard
	var ak_logic := ak.active_logic as AkariLogic
	ak_board.cell_tapped.emit(1, false)
	await wait_process_frames(1)
	assert_eq(ak.step_index, 0)
	assert_true(ak.get_node("%NudgeCard").visible)
	for step in ak.steps:
		ak_board.cell_tapped.emit(int(step["cell"]), false)
		await wait_process_frames(1)
	assert_true(ak_logic.is_completed, "Akari logic must complete after 3 moves")
	assert_true(ak.is_completed)

	# 9. Bridges
	var br := _mount_tutorial("bridges")
	await wait_process_frames(3)
	var br_board := br.active_board as BridgesBoard
	var br_logic := br.active_logic as BridgesLogic
	br_board.move_requested.emit(3, 1)
	await wait_process_frames(1)
	assert_eq(br.step_index, 0)
	assert_true(br.get_node("%NudgeCard").visible)
	for step in br.steps:
		br_board.move_requested.emit(int(step["route"]), int(step["value"]))
		await wait_process_frames(1)
	assert_true(br_logic.is_completed, "Bridges logic must complete after 3 moves")
	assert_true(br.is_completed)

	# 10. Crown Grid
	var cg := _mount_tutorial("crown_grid")
	await wait_process_frames(3)
	var cg_board := cg.active_board as CrownGridBoard
	var cg_logic := cg.active_logic as CrownGridLogic
	_click(cg_board, cg_board.get_cell_center(0, 0))
	await wait_process_frames(1)
	assert_eq(cg.step_index, 0)
	assert_true(cg.get_node("%NudgeCard").visible)
	# Classic Crown Grid places Crowns by double-tapping (Empty -> × -> Crown)
	for step in cg.steps:
		var ck_cell: Vector2i = step["cell"]
		_click(cg_board, cg_board.get_cell_center(ck_cell.x, ck_cell.y))
		await wait_process_frames(1)
		_click(cg_board, cg_board.get_cell_center(ck_cell.x, ck_cell.y))
		await wait_process_frames(1)
	assert_true(cg_logic.is_completed, "Crown Grid logic must complete after 3 moves")
	assert_true(cg.is_completed)

	# 11. Skyscrapers
	var sk := _mount_tutorial("skyscrapers")
	await wait_process_frames(3)
	var sk_board := sk.active_board as SkyscrapersBoard
	var sk_logic := sk.active_logic as SkyscrapersLogic
	sk_board.move_requested.emit(0, 2)
	await wait_process_frames(1)
	assert_eq(sk.step_index, 0)
	assert_true(sk.get_node("%NudgeCard").visible)
	for step in sk.steps:
		sk_board.move_requested.emit(int(step["cell"]), int(step["value"]))
		await wait_process_frames(1)
	assert_true(sk_logic.is_completed, "Skyscrapers logic must complete after 3 moves")
	assert_true(sk.is_completed)


func test_remaining_five_guides_complete_in_three_moves_with_nudges() -> void:
	# 15. Sudoku (Mini 6×6: real board + keypad + keyboard entry)
	var sd := _mount_tutorial("sudoku")
	await wait_process_frames(3)
	var sd_board := sd.active_board as SudokuBoard
	var sd_logic := sd.active_logic as SudokuLogic
	assert_not_null(sd_board)
	assert_not_null(sd_logic)
	assert_eq(sd_logic.spec.id, SudokuGridSpec.MINI_6X6.id)
	assert_not_null(sd.board_dock, "Sudoku tutorial should mount a 1-6 digit keypad dock")
	var sd_before := sd_logic.current_grid.duplicate()
	# Wrong digit (5 already in Row 1) nudges without mutating grid
	var btn_5 := _find_button_by_text(sd.board_dock, "5")
	assert_not_null(btn_5)
	btn_5.pressed.emit()
	await wait_process_frames(1)
	assert_eq(sd.step_index, 0, "Sudoku wrong digit should not advance")
	assert_eq(sd_logic.current_grid, sd_before, "Sudoku wrong digit should not mutate board")
	assert_true(sd.get_node("%NudgeCard").visible)
	assert_string_contains(sd.last_nudge, "Row 1")
	# Move 1 via keypad button 3
	_find_button_by_text(sd.board_dock, "3").pressed.emit()
	await wait_process_frames(1)
	assert_eq(sd.step_index, 1)
	assert_eq(sd_logic.current_grid[2], 3)
	# Move 2 via cell click + keyboard digit 3
	_click(sd_board, sd_board.get_cell_rect(24).get_center())
	await wait_process_frames(1)
	var key3 := InputEventKey.new()
	key3.keycode = KEY_3
	key3.pressed = true
	sd.get_viewport().push_input(key3, true)
	await wait_process_frames(1)
	assert_eq(sd.step_index, 2)
	assert_eq(sd_logic.current_grid[24], 3)
	# Move 3 via keypad button 2
	_find_button_by_text(sd.board_dock, "2").pressed.emit()
	await wait_process_frames(2)
	assert_true(sd_logic.is_completed, "Sudoku logic must complete after 3 moves")
	assert_true(sd_logic.is_solved())
	assert_true(sd.is_completed)
	# Replay resets Sudoku cleanly
	sd.get_node("%ReplayButton").pressed.emit()
	await wait_process_frames(2)
	assert_false(sd.is_completed)
	assert_eq(sd.step_index, 0)
	assert_false((sd.active_logic as SudokuLogic).is_completed)

	# 16. Shikaku (5×5 real drag-to-draw rectangles)
	var sh := _mount_tutorial("shikaku")
	await wait_process_frames(3)
	var sh_board := sh.active_board as ShikakuBoard
	var sh_logic := sh.active_logic as ShikakuLogic
	assert_not_null(sh_board)
	assert_not_null(sh_logic)
	assert_eq(sh_logic.placed_rects.size(), 2, "Two anchor rectangles should start placed")
	# Tapping an anchor rectangle nudges without erasing it
	_click(sh_board, sh_board.get_cell_center(1, 0))
	await wait_process_frames(1)
	assert_eq(sh_logic.placed_rects.size(), 2, "Tapping anchor rect must not remove it")
	assert_true(sh.get_node("%NudgeCard").visible)
	# Dragging a wrong-sized rectangle (1×2 instead of 2×2) nudges without mutating
	_drag_mouse(sh_board, sh_board.get_cell_center(3, 0), sh_board.get_cell_center(3, 1))
	await wait_process_frames(1)
	assert_eq(sh.step_index, 0)
	assert_eq(sh_logic.placed_rects.size(), 2)
	assert_string_contains(sh.last_nudge, "needs 4")
	# Complete all 3 forced rectangles via real drags
	for step in sh.steps:
		var r: Rect2i = step["rect"]
		_drag_mouse(sh_board, sh_board.get_cell_center(r.position.x, r.position.y),
				sh_board.get_cell_center(r.end.x - 1, r.end.y - 1))
		await wait_process_frames(1)
	assert_eq(sh_logic.placed_rects.size(), 5)
	assert_true(sh_logic.is_completed, "Shikaku logic must complete after 3 moves")
	assert_true(sh.is_completed)

	# 17. Eclipse Grid (6×6 no-3-in-a-row, =/≠ relations, row/col balance)
	var eg := _mount_tutorial("eclipse_grid")
	await wait_process_frames(3)
	var eg_board := eg.active_board as EclipseGridBoard
	var eg_logic := eg.active_logic as EclipseGridLogic
	assert_not_null(eg_board)
	assert_not_null(eg_logic)
	# Tapping a non-target cell nudges without mutating
	var eg_before := eg_logic.cells.duplicate()
	_click(eg_board, eg_board.get_cell_rect(3, 0).get_center())
	await wait_process_frames(1)
	assert_eq(eg.step_index, 0)
	assert_eq(eg_logic.cells, eg_before)
	assert_true(eg.get_node("%NudgeCard").visible)
	# Move 1: tap (2,0) once -> Sun triggers 3-in-a-row nudge; tap again -> Moon advances
	_click(eg_board, eg_board.get_cell_rect(2, 0).get_center())
	await wait_process_frames(1)
	assert_eq(eg.step_index, 0, "First tap places Sun and explains no-3-in-a-row rule")
	assert_string_contains(eg.last_nudge, "Three suns")
	assert_false(eg_board.error_cells.is_empty(), "3-in-a-row error highlight should show on first tap")
	_click(eg_board, eg_board.get_cell_rect(2, 0).get_center())
	await wait_process_frames(1)
	assert_eq(eg.step_index, 1)
	assert_eq(eg_logic.cells[2], EclipseGridLogic.MINUS)
	assert_true(eg_board.error_cells.is_empty())
	# Move 2: tap (3,2) beside = and ≠ clues -> Sun advances
	_click(eg_board, eg_board.get_cell_rect(3, 2).get_center())
	await wait_process_frames(1)
	assert_eq(eg.step_index, 2)
	assert_eq(eg_logic.cells[15], EclipseGridLogic.PLUS)
	# Move 3: tap (3,0) for row/column balance -> Sun completes board
	_click(eg_board, eg_board.get_cell_rect(3, 0).get_center())
	await wait_process_frames(2)
	assert_true(eg_logic.is_completed, "Eclipse Grid logic must complete after 3 moves")
	assert_true(eg.is_completed)

	# 18. Number Path (5×5 sequential checkpoints, barriers, fill all 25 squares)
	var np := _mount_tutorial("number_path")
	await wait_process_frames(3)
	var np_board := np.active_board as NumberPathBoard
	var np_logic := np.active_logic as NumberPathLogic
	assert_not_null(np_board)
	assert_not_null(np_logic)
	assert_eq(np_logic.current_path.size(), 15)
	# Dragging backward into already-visited square nudges without mutating path
	_drag_mouse(np_board, np_board.get_cell_center(0, 4), np_board.get_cell_center(0, 3))
	await wait_process_frames(1)
	assert_eq(np.step_index, 0)
	assert_eq(np_logic.current_path.size(), 15)
	assert_true(np.get_node("%NudgeCard").visible)
	# Move 1: mouse drag right along Row 4 from 2 (0,4) to 3 (4,4)
	_drag_mouse(np_board, np_board.get_cell_center(0, 4), np_board.get_cell_center(4, 4))
	await wait_process_frames(1)
	assert_eq(np.step_index, 1)
	assert_eq(np_logic.get_head(), Vector2i(4, 4))
	# Move 2: touch drag straight up Col 4 to (4,0)
	_touch_drag(np_board, np_board.get_cell_center(4, 4), np_board.get_cell_center(4, 0))
	await wait_process_frames(1)
	assert_eq(np.step_index, 2)
	assert_eq(np_logic.get_head(), Vector2i(4, 0))
	# Move 3: mouse drag left along Row 0 into 4 (2,0)
	_drag_mouse(np_board, np_board.get_cell_center(4, 0), np_board.get_cell_center(2, 0))
	await wait_process_frames(2)
	assert_eq(np_logic.current_path.size(), 25)
	assert_true(np_logic.is_completed, "Number Path logic must complete after 3 moves")
	assert_true(np.is_completed)

	# 19. Blockudoku (9×9 place piece, line clear, 3×3 box clear + Combo ×2)
	var bk := _mount_tutorial("blockudoku")
	await wait_process_frames(3)
	var bk_board := bk.active_board as BlockudokuBoard
	var bk_logic := bk.active_logic as BlockudokuLogic
	assert_not_null(bk_board)
	assert_not_null(bk_logic)
	assert_not_null(bk.board_dock, "Blockudoku tutorial should mount a 3-piece tray dock")
	var slot0 := bk.board_dock.find_child("TraySlot0", true, false) as Control
	var slot1 := bk.board_dock.find_child("TraySlot1", true, false) as Control
	var slot2 := bk.board_dock.find_child("TraySlot2", true, false) as Control
	assert_not_null(slot0)
	assert_not_null(slot1)
	assert_not_null(slot2)
	# Wrong tray slot (slot 1 on Move 1) nudges without mutating logic
	var slot1_center := slot1.get_global_transform() * (slot1.size * 0.5)
	var target0_center := bk_board.get_global_transform() * bk_board.get_cell_screen_rect(3, 4).merge(
			bk_board.get_cell_screen_rect(4, 4)).get_center()
	_drag_viewport(bk.get_viewport(), slot1_center, target0_center)
	await wait_process_frames(1)
	assert_eq(bk.step_index, 0, "Wrong Blockudoku tray slot should not advance")
	assert_eq(bk_logic.turns, 0)
	assert_true(bk.get_node("%NudgeCard").visible)
	# Overlapping an occupied cell nudges without mutating
	var slot0_center := slot0.get_global_transform() * (slot0.size * 0.5)
	var occupied_center := bk_board.get_global_transform() * bk_board.get_cell_center(0, 4)
	_drag_viewport(bk.get_viewport(), slot0_center, occupied_center)
	await wait_process_frames(1)
	assert_eq(bk.step_index, 0)
	assert_eq(bk_logic.turns, 0)
	assert_string_contains(bk.last_nudge, "overlap")
	# Move 1: drag slot 0 (2×1) to (3,4)..(4,4) (recompute coords after nudge layout)
	slot0_center = slot0.get_global_transform() * (slot0.size * 0.5)
	target0_center = bk_board.get_global_transform() * bk_board.get_cell_screen_rect(3, 4).merge(
			bk_board.get_cell_screen_rect(4, 4)).get_center()
	_drag_viewport(bk.get_viewport(), slot0_center, target0_center)
	await wait_process_frames(2)
	assert_eq(bk.step_index, 1)
	assert_eq(bk_logic.turns, 1)
	assert_eq(bk_logic.score, 2)
	# Move 2: drag slot 1 (3×1) to (5,4)..(7,4) -> clears Row 4!
	slot1_center = slot1.get_global_transform() * (slot1.size * 0.5)
	var target1_center := bk_board.get_global_transform() * bk_board.get_cell_screen_rect(5, 4).merge(
			bk_board.get_cell_screen_rect(7, 4)).get_center()
	_drag_viewport(bk.get_viewport(), slot1_center, target1_center)
	await wait_process_frames(2)
	assert_eq(bk.step_index, 2)
	assert_eq(bk_logic.turns, 2)
	assert_eq(bk_logic.combo_count, 1, "Clearing Row 4 should start a combo")
	assert_eq(bk_logic.score, 32)
	for c in 9:
		assert_eq(bk_logic.board_grid[4 * 9 + c], 0, "Row 4 cell %d should be cleared" % c)
	# Move 3: tap slot 2 to select, then tap cell (0,0) on board -> clears top-left 3×3 box + Combo ×2!
	_click(slot2, slot2.size * 0.5)
	await wait_process_frames(1)
	_click(bk_board, bk_board.get_cell_center(0, 0))
	await wait_process_frames(2)
	assert_eq(bk_logic.turns, 3)
	assert_eq(bk_logic.combo_count, 2, "Back-to-back box clear should reach Combo ×2")
	assert_eq(bk_logic.score, 83, "Score should include +20 Combo ×2 bonus")
	for r in 3:
		for c in 3:
			assert_eq(bk_logic.board_grid[r * 9 + c], 0, "Top-left 3×3 box cell (%d,%d) should be cleared" % [c, r])
	assert_true(bk.is_completed)


func test_responsive_layout_portrait_and_wide_plus_theme_contrast() -> void:
	var dark_custom := AppTheme.palette.add_custom_palette(
		"TestDarkCustom",
		Color(0.06, 0.04, 0.14),
		Color(0.0, 1.8, 1.6),
		Color(2.0, 0.35, 1.5),
		Color(2.0, 0.15, 0.25)
	)
	var light_custom := AppTheme.palette.add_custom_palette(
		"TestLightCustom",
		Color(0.95, 0.94, 0.91),
		Color(0.10, 0.28, 0.55),
		Color(0.58, 0.14, 0.42),
		Color(0.72, 0.12, 0.14)
	)

	for gid in MicroTutorial.SUPPORTED_GAMES:
		var tutorial := _mount_tutorial(gid, Vector2i(390, 844))
		var vp := tutorial.get_viewport() as SubViewport
		for vp_size: Vector2i in [Vector2i(390, 844), Vector2i(1280, 844)]:
			vp.size = vp_size
			await wait_process_frames(3)
			var bounds := Rect2(Vector2.ZERO, Vector2(vp_size))
			for node_path in ["%TopBar", "%CoachPanel", "%StatusStrip", "%BoardFrame", "%FooterBar"]:
				var ctrl := tutorial.get_node(node_path) as Control
				assert_true(bounds.encloses(ctrl.get_global_rect()),
						"%s %s should fit inside %s (got %s)" % [gid, node_path, str(vp_size), str(ctrl.get_global_rect())])
			var board_rect: Rect2 = tutorial.get_node("%BoardFrame").get_global_rect()
			var coach_rect: Rect2 = tutorial.get_node("%CoachPanel").get_global_rect()
			assert_false(board_rect.intersects(coach_rect),
					"%s board and coach panel must not overlap at %s" % [gid, str(vp_size)])
			assert_gt(tutorial.active_board.grid_rect().size.x, 160.0,
					"%s board should remain generous at %s" % [gid, str(vp_size)])
			if tutorial.board_dock != null:
				assert_true(board_rect.encloses(tutorial.board_dock.get_global_rect()),
						"%s dock should fit inside BoardFrame at %s" % [gid, str(vp_size)])
				assert_false(tutorial.active_board.grid_rect().intersects(
						Rect2(tutorial.board_dock.position, tutorial.board_dock.size)),
						"%s dock must not overlap board grid at %s" % [gid, str(vp_size)])

		# Verify live theme switching across Light, Dark, Neon, Dark Custom, Light Custom
		for mode_cfg in [
			{"mode": "light", "idx": -1, "glow": false},
			{"mode": "dark", "idx": -1, "glow": false},
			{"mode": "neon", "idx": -1, "glow": true},
			{"mode": "custom", "idx": dark_custom, "glow": true},
			{"mode": "custom", "idx": light_custom, "glow": false},
		]:
			if int(mode_cfg["idx"]) >= 0:
				AppTheme.palette.active_custom_palette_index = int(mode_cfg["idx"])
			AppTheme.set_theme_mode(str(mode_cfg["mode"]))
			await wait_process_frames(2)

			var expected_tint := Color(0.7, 0.7, 0.7) if bool(mode_cfg["glow"]) else Color.WHITE
			assert_eq(tutorial.get_node("%CoachPanel").modulate, expected_tint,
					"Chrome tint should follow AppTheme.uses_glow() for %s" % str(mode_cfg))
			assert_eq(tutorial.get_node("%BoardFrame").modulate, Color.WHITE,
					"Board container should not double-tint GlassBoard")

			# Check WCAG >= 4.5:1 contrast on Coach instruction & why text against card surface
			var bg: Color = tutorial.get_node("%Backdrop").color
			var coach_box := tutorial.get_node("%CoachCard").get_theme_stylebox("panel") as StyleBoxFlat
			var surface := bg.blend(coach_box.bg_color)
			var inst_color: Color = tutorial.get_node("%CoachInstruction").get_theme_color("font_color")
			var why_color: Color = tutorial.get_node("%CoachWhy").get_theme_color("font_color")
			assert_gte(ThemePalette.contrast_ratio(inst_color, surface), 4.5,
					"Instruction contrast >= 4.5:1 in %s" % str(mode_cfg))
			assert_gte(ThemePalette.contrast_ratio(why_color, surface), 4.5,
					"Why text contrast >= 4.5:1 in %s" % str(mode_cfg))


func test_wrong_moves_keep_board_and_controls_in_viewport_for_all_games() -> void:
	# Regression test: previously showing the hidden NudgeCard caused autowrap_mode=3
	# text to report width-0 (~1,400px tall) height, pushing the entire board
	# off the bottom of the viewport and forcing the player to Skip.
	for vp_size: Vector2i in [Vector2i(390, 844), Vector2i(1280, 720)]:
		var bounds := Rect2(Vector2.ZERO, Vector2(vp_size))
		for gid in MicroTutorial.SUPPORTED_GAMES:
			var tutorial := _mount_tutorial(gid, vp_size)
			await wait_process_frames(3)
			_trigger_wrong_move_for_regression(tutorial, gid)
			await wait_process_frames(3)
			assert_true(tutorial.get_node("%NudgeCard").visible,
					"%s wrong move should display nudge card at %s" % [gid, str(vp_size)])
			assert_false(tutorial.last_nudge.is_empty(),
					"%s wrong move should record nudge message" % gid)
			assert_lt(tutorial.get_node("%CoachPanel").size.y, 320.0,
					"%s CoachPanel must not blow up when NudgeCard appears at %s (got %s)" % [
						gid, str(vp_size), str(tutorial.get_node("%CoachPanel").size)
					])
			for node_path in ["%TopBar", "%CoachPanel", "%StatusStrip", "%BoardFrame", "%FooterBar"]:
				var ctrl := tutorial.get_node(node_path) as Control
				assert_true(bounds.encloses(ctrl.get_global_rect()),
						"%s %s must stay inside %s after wrong move (got %s)" % [
							gid, node_path, str(vp_size), str(ctrl.get_global_rect())
						])
			var board_rect: Rect2 = tutorial.get_node("%BoardFrame").get_global_rect()
			var coach_rect: Rect2 = tutorial.get_node("%CoachPanel").get_global_rect()
			var status_rect: Rect2 = tutorial.get_node("%StatusStrip").get_global_rect()
			var footer_rect: Rect2 = tutorial.get_node("%FooterBar").get_global_rect()
			assert_false(board_rect.intersects(coach_rect),
					"%s board must not overlap CoachPanel after wrong move at %s" % [gid, str(vp_size)])
			assert_false(board_rect.intersects(status_rect),
					"%s board must not overlap StatusStrip after wrong move at %s" % [gid, str(vp_size)])
			assert_false(board_rect.intersects(footer_rect),
					"%s board must not overlap FooterBar after wrong move at %s" % [gid, str(vp_size)])
			assert_gt(board_rect.size.x, 160.0,
					"%s board must remain large and playable after wrong move at %s" % [gid, str(vp_size)])
			assert_gt(board_rect.size.y, 160.0,
					"%s board height must remain playable after wrong move at %s" % [gid, str(vp_size)])
			if tutorial.board_dock != null:
				assert_true(board_rect.encloses(tutorial.board_dock.get_global_rect()),
						"%s dock must stay inside BoardFrame after wrong move at %s" % [gid, str(vp_size)])


func _trigger_wrong_move_for_regression(tut: MicroTutorial, gid: String) -> void:
	match gid:
		"slitherlink": tut.active_board.move_requested.emit(0, SlitherlinkLogic.LINE)
		"charge_grid": tut.active_board.move_requested.emit(1, 0)
		"crosslights": tut.active_board.move_requested.emit(6, 1)
		"domino_weave": tut.active_board.placement_requested.emit(1, Vector2i(1, 2))
		"islands":
			var bad: Array[Dictionary] = [{"index": 2, "from": IslandsLogic.EMPTY, "to": IslandsLogic.SEA}]
			tut.active_board.stroke_finished.emit(bad)
		"minesweeper": tut.active_board.cell_tapped.emit(0, false)
		"pipes": tut.active_board.tile_tapped.emit(0, false)
		"tents": tut.active_board.cell_tapped.emit(2)
		"harbor": tut.active_board.cell_tapped.emit(0, false)
		"parcel_post": tut.active_board.drive_requested.emit(3)
		"calcudoku": tut.active_board.digit_entered.emit(0, 3)
		"nonograms": tut.active_board.stroke_started.emit(0, false)
		"aquarium": tut.active_board.cell_tapped.emit(0)
		"akari": tut.active_board.cell_tapped.emit(1, false)
		"bridges": tut.active_board.move_requested.emit(3, 1)
		"crown_grid": tut.active_board.cell_tapped.emit(Vector2i(0, 0))
		"skyscrapers": tut.active_board.move_requested.emit(0, 2)
		"sudoku": tut._guides._on_sudoku_digit(5)
		"shikaku": tut.active_board.rectangle_placed.emit(Rect2i(3, 0, 1, 1))
		"eclipse_grid": tut.active_board.cell_tapped.emit(10)
		"number_path": tut.active_board.path_cell_entered.emit(Vector2i(0, 3))
		"blockudoku": tut._guides._try_blockudoku_place(0, Vector2i(0, 0))


func _drag_viewport(vp: Viewport, from_pt: Vector2, to_pt: Vector2) -> void:
	vp.push_input(GutInputFactory.mouse_left_button_down(from_pt), true)
	var motion := GutInputFactory.mouse_motion(to_pt)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	vp.push_input(motion, true)
	vp.push_input(GutInputFactory.mouse_left_button_up(to_pt), true)


func _find_button_by_text(root: Node, text: String) -> Button:
	for btn: Button in root.find_children("*", "Button", true, false):
		if btn.text == text:
			return btn
	return null
