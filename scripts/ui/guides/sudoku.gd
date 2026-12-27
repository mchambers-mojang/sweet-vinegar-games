extends MicroTutorialGuides

var _sudoku_buttons: Array[Button] = []


func build() -> void:
	var solution: Array[int] = [
		1, 2, 3, 4, 5, 6,
		4, 5, 6, 1, 2, 3,
		2, 3, 1, 5, 6, 4,
		5, 6, 4, 2, 3, 1,
		3, 1, 2, 6, 4, 5,
		6, 4, 5, 3, 1, 2,
	]
	var puzzle: Array[int] = solution.duplicate()
	puzzle[2] = 0
	puzzle[24] = 0
	puzzle[26] = 0

	var model := SudokuLogic.new(false, true)
	model.init_from_save({
		"grid_spec_id": SudokuGridSpec.MINI_6X6.id,
		"puzzle": puzzle,
		"solution": solution,
		"current_grid": puzzle.duplicate(),
		"difficulty": 0,
	})

	var board := SudokuBoard.new()
	board.spec = SudokuGridSpec.MINI_6X6
	board.show_row_col_box = true

	var keypad := HBoxContainer.new()
	keypad.name = "SudokuKeypad"
	keypad.add_theme_constant_override("separation", 6)
	var bold := MenuStyle.bold()
	for d in range(1, 7):
		var btn := Button.new()
		btn.text = str(d)
		btn.accessibility_name = "Enter %d" % d
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(36, 44)
		btn.add_theme_font_override("font", bold)
		btn.add_theme_font_size_override("font_size", 18)
		btn.pressed.connect(_on_sudoku_digit.bind(d))
		keypad.add_child(btn)
		_sudoku_buttons.append(btn)

	_host.mount_board_with_dock(board, keypad, model, 0.135, 46.0, 62.0, 8.0)
	board.load_puzzle(puzzle)
	board.select_cell(2)
	board.cell_selected.connect(_on_sudoku_cell_selected)

	_host.steps = [
		{
			"cell": 2,
			"digit": 3,
			"instruction": "Enter 3 in the open square on Row 1.",
			"why": "Every row holds 1–6 once each. Row 1 already has 1, 2, 4, 5, and 6 — leaving 3 as the only fit!",
			"nudge": "Select the pulsing square in Row 1 and tap 3 below (or press 3).",
		},
		{
			"cell": 24,
			"digit": 3,
			"instruction": "Place 3 on the left side of the bottom-left box.",
			"why": "That 3×2 box needs 2 and 3 — and the 3 you just placed in Column 3 rules out the right open square!",
			"nudge": "Select the pulsing square on the left of Row 5 and enter 3.",
		},
		{
			"cell": 26,
			"digit": 2,
			"instruction": "Enter 2 in the final square to complete the grid.",
			"why": "2 finishes Row 5, Column 3, and the bottom-left box with zero repeats anywhere!",
			"nudge": "Select the last empty square and enter 2 to solve the Sudoku.",
		},
	]
	_host.set_copy(
		"Every row, column, and box holds each digit once! Full 9×9 Sudoku uses the exact same logic with 1–9.",
		"Tap a square, then tap a digit below (or press 1–6)."
	)
	apply_theme()


func apply_theme() -> void:
	if _sudoku_buttons.is_empty():
		return
	var dock := _host.board_dock
	if dock != null and is_instance_valid(dock):
		dock.modulate = MenuStyle.content_tint()
	var bg := MenuStyle.background().clamp()
	var ink := MicroTutorial._ensure_contrast(MenuStyle.ink(), bg, 4.5)
	var accent := _host._readable_accent(bg)
	var target_digit := 0
	if not _host.is_completed and _host.step_index < _host.steps.size():
		target_digit = int(_host.steps[_host.step_index]["digit"])
	for i in _sudoku_buttons.size():
		var btn := _sudoku_buttons[i]
		if not is_instance_valid(btn):
			continue
		var d := i + 1
		var highlight := d == target_digit and not _host.is_completed
		var fill := Color(accent, 0.20) if highlight else Color(ink, 0.08)
		var border := accent if highlight else Color(ink, 0.26)
		var surface := bg.blend(fill)
		var text_color := MicroTutorial._ensure_contrast(accent if highlight else ink, surface, 4.5)
		MenuStyle.button(btn, text_color, fill, border, 12)
		btn.disabled = _host.is_completed


func _on_sudoku_cell_selected(index: int) -> void:
	if _host.is_completed:
		return
	var board := _host.active_board as SudokuBoard
	if board:
		board.select_cell(index)
	_host.redraw_cue()


func _on_sudoku_digit(digit: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var expected := int(step["digit"])
	var model := _host.active_logic as SudokuLogic
	var board := _host.active_board as SudokuBoard
	if board == null or model == null:
		return
	if board.selected_index != target:
		board.select_cell(target)
		_host.redraw_cue()
		_host.show_nudge("Focus on the pulsing empty square — I selected it for you. Now enter %d!" % expected)
		return
	if digit == expected:
		var res := model.place_number(target, digit)
		if res.placed:
			board.cells[target].set_value(digit, false)
			board._update_highlighting()
			var center := board.get_cell_rect(target).get_center()
			_host.advance_step(center)
			if not _host.is_completed and _host.step_index < _host.steps.size():
				board.select_cell(int(_host.steps[_host.step_index]["cell"]))
			else:
				board.select_cell(-1)
			apply_theme()
	else:
		_host.show_nudge(_sudoku_conflict_nudge(model, target, digit, str(step["nudge"])))


static func _sudoku_conflict_nudge(model: SudokuLogic, cell_index: int, digit: int, fallback: String) -> String:
	var n := model.spec.size
	var row := cell_index / n
	var col := cell_index % n
	for c in n:
		if model.current_grid[row * n + c] == digit:
			return "%d is already in Row %d — each digit can only appear once per row." % [digit, row + 1]
	for r in n:
		if model.current_grid[r * n + col] == digit:
			return "%d is already in Column %d — scan up the column to rule it out!" % [digit, col + 1]
	var box_r := (row / model.spec.region_h) * model.spec.region_h
	var box_c := (col / model.spec.region_w) * model.spec.region_w
	for r in range(box_r, box_r + model.spec.region_h):
		for c in range(box_c, box_c + model.spec.region_w):
			if model.current_grid[r * n + c] == digit:
				return "%d is already in this 3×2 box — try the missing digit instead." % digit
	return fallback


func handle_key_input(event: InputEventKey) -> bool:
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return false
	var digit := 0
	if event.keycode >= KEY_1 and event.keycode <= KEY_6:
		digit = event.keycode - KEY_0
	elif event.keycode >= KEY_KP_1 and event.keycode <= KEY_KP_6:
		digit = event.keycode - KEY_KP_0
	if digit >= 1 and digit <= 6:
		_on_sudoku_digit(digit)
		return true
	return false


func board_aspect_ratio() -> float:
	return 1.18


func update_status_strip() -> void:
	var model := _host.active_logic as SudokuLogic
	if model:
		var filled := model.count_filled_cells()
		_host.set_status_meters("Filled  %d / %d" % [filled, model.spec.cell_count], filled, model.spec.cell_count)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as SudokuBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var idx := int(step["cell"])
	var digit := int(step["digit"])
	_draw_cell_target(board.get_cell_rect(idx), pulse, cue_color, backing)
	if digit >= 1 and digit <= _sudoku_buttons.size():
		var btn := _sudoku_buttons[digit - 1]
		if is_instance_valid(btn) and btn.size.x >= 10.0:
			_host.draw_rounded_cue_box(_rect_in_overlay(btn).grow(-1.0), 12, cue_color, backing, 2.6 + 1.2 * pulse)
