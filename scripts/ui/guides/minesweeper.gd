extends MicroTutorialGuides

const FLAG_ICON := preload("res://assets/icons/minesweeper_flag.svg")
var _minesweeper_flag_mode: bool = false


func build() -> void:
	# 4×4 board with 1 mine at (0,2)=2 and safe opening at (3,0)=12.
	# Opening (3,0) cascades 14 cells, leaving ONLY (0,2)=mine and (0,3)=safe!
	var mines := PackedByteArray()
	mines.resize(16)
	mines[2] = 1
	var puzzle := MinesweeperPuzzle.new(4, mines, 12)
	var model := MinesweeperLogic.new(puzzle)
	var board := MinesweeperBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.sync_touch_controls()
	board.cell_tapped.connect(_on_minesweeper_tap)
	board.reveal_held.connect(_on_minesweeper_tap.bind(false))

	_host.steps = [
		{
			"cell": 12,
			"action": "reveal",
			"instruction": "Tap the glowing ✦ square to open safe ground.",
			"why": "Every puzzle begins with a guaranteed safe opening that floods open empty squares.",
			"nudge": "Tap the pulsing ✦ square in the bottom-left corner (make sure Flag mode is off).",
		},
		{
			"cell": 2,
			"action": "flag",
			"instruction": "Flag the hidden mine next to the 1.",
			"why": "The 1 at the top-left touches only one covered square — so it must hide a mine. Right-click or tap Flag.",
			"nudge": "Turn on Flag below (or right-click) and tap the pulsing square next to the 1.",
		},
		{
			"cell": 3,
			"action": "reveal",
			"instruction": "Reveal the final safe corner to clear the field.",
			"why": "Both 1s below already touch your flagged mine — so the last corner is 100% safe! (Chording a satisfied 1 works too.)",
			"nudge": "Turn off Flag mode and tap the pulsing top-right square to win.",
		},
	]
	if board.tap_to_flag:
		_host.steps[0].instruction = "Hold the glowing ✦ square or left-click it."
		_host.steps[0].nudge = "Hold the bottom-left ✦ until it opens."
		_host.steps[1].instruction = "Tap the hidden mine next to the 1 to flag it."
		_host.steps[1].why = "The top-left 1 touches only one covered square. That must be the mine."
		_host.steps[1].nudge = "Tap or right-click the pulsing square next to the 1."
		_host.steps[2].instruction = "Hold the final safe corner or left-click it."
		_host.steps[2].nudge = "Hold the pulsing top-right square to win."
	_host.set_copy(
		"Every safe square cleared by pure deduction — zero guessing needed! Tap any satisfied number to chord its safe neighbors.",
		"Tap to flag or unflag. Hold to reveal." if board.tap_to_flag else "Tap to reveal; right-click or toggle Flag to mark mines."
	)


func _on_minesweeper_tap(index: int, flag_action: bool) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var action := str(step["action"])
	var is_flag := flag_action or _minesweeper_flag_mode
	var model := _host.active_logic as MinesweeperLogic
	var board := _host.active_board as MinesweeperBoard

	if action == "reveal":
		# Allow direct reveal on target, or chording a satisfied 1 on move 3!
		var is_chord_win := _host.step_index == 2 and (index == 6 or index == 7) and not is_flag
		if (index == target and not is_flag) or is_chord_win:
			var res := model.reveal(index)
			if not res.is_empty():
				board.refresh(target, _host.animations_enabled())
				_host.advance_step(board.cell_rect(target).get_center())
				return
		if index == target and is_flag and not board.tap_to_flag:
			_host.show_nudge("Turn off Flag below (or left-click) so you reveal this safe square instead of flagging it.")
		else:
			_host.show_nudge(str(step["nudge"]))
	elif action == "flag":
		if index == target and is_flag:
			var res := model.toggle_flag(index)
			if not res.is_empty():
				_minesweeper_flag_mode = false
				board.refresh(target, _host.animations_enabled())
				_host.advance_step(board.cell_rect(target).get_center())
				return
		if index == target and not is_flag and not board.tap_to_flag:
			_host.show_nudge("Careful — that's a mine! Tap the Flag button below (or right-click) to flag it safely.")
		else:
			_host.show_nudge(str(step["nudge"]))


func handle_action_button() -> void:
	if _host.is_completed:
		return
	_minesweeper_flag_mode = not _minesweeper_flag_mode
	FeedbackManager.play_select()
	update_action_button()
	_host.redraw_cue()


func _configure_action_button(btn: Button) -> void:
	if (_host.active_board as MinesweeperBoard).tap_to_flag:
		btn.visible = false
		btn.disabled = true
		return
	btn.visible = true
	btn.icon = FLAG_ICON
	btn.text = "Flag: ON" if _minesweeper_flag_mode else "Flag"
	btn.accessibility_name = "Toggle Flag mode"
	btn.tooltip_text = "Switch tap between Reveal and Flag (or right-click)"
	btn.disabled = false
	var needs_flag := _host.step_index < _host.steps.size() \
			and str(_host.steps[_host.step_index].get("action", "")) == "flag"
	_host.style_action_button(_minesweeper_flag_mode or needs_flag)


func update_status_strip() -> void:
	var model := _host.active_logic as MinesweeperLogic
	if model:
		_host.set_status_meters(
			"Safe  %d / %d" % [model.revealed_count, model.safe_total],
			model.revealed_count,
			model.safe_total,
			"Flags  %d / %d" % [model.flag_count, model.puzzle.mine_count]
		)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as MinesweeperBoard
	if board and board.grid_rect().size.x >= 10.0:
		_draw_cell_target(board.cell_rect(int(step["cell"])), pulse, cue_color, backing)
