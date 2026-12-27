extends MicroTutorialGuides

const DominoClue := DominoWeaveSolver.Clue
const ROTATE_ICON := preload("res://assets/icons/domino_rotate.svg")


func build() -> void:
	var mask := (1 << 1) | (1 << 2) | (1 << 6) | (1 << 7) | (1 << 8) | (1 << 11) | (1 << 12) | (1 << 13)
	var tray: Array[Vector2i] = [
		Vector2i(3, 4),
		Vector2i(3, 3),
		Vector2i(1, 4),
		Vector2i(2, 4),
	]
	var regions: Array[DominoClue] = [
		DominoClue.new([1, 2], "sum", 7),
		DominoClue.new([8, 13], "same", 0),
		DominoClue.new([6, 7], "sum", 5),
		DominoClue.new([11, 12], "sum", 6),
	]
	var proof: Array[Dictionary] = [
		{"rank": DominoWeaveSolver.RANK_SQUARE, "required": 1, "slot": 0, "cells": Vector2i(1, 2)},
		{"rank": DominoWeaveSolver.RANK_SQUARE, "required": 8, "slot": 1, "cells": Vector2i(8, 13)},
		{"rank": DominoWeaveSolver.RANK_SQUARE, "required": 6, "slot": 2, "cells": Vector2i(6, 7)},
		{"rank": DominoWeaveSolver.RANK_SQUARE, "required": 11, "slot": 3, "cells": Vector2i(11, 12)},
	]
	var model := DominoWeaveLogic.new(mask, tray, regions, proof)
	model.apply_placement(3, Vector2i(11, 12))
	var board := DominoWeaveBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.placement_requested.connect(_on_domino_placement)
	board.selection_changed.connect(_on_domino_selection)

	_host.steps = [
		{
			"slot": 0,
			"pair": Vector2i(1, 2),
			"needs_vertical": false,
			"instruction": "Place 3|4 into the 7 region at the top.",
			"why": "A number badge sets the exact dot sum for its colored region (3 + 4 = 7).",
			"nudge": "Drag 3|4 onto the top 7 region, or tap 3|4 then tap either square inside it.",
		},
		{
			"slot": 1,
			"pair": Vector2i(8, 13),
			"needs_vertical": true,
			"instruction": "Rotate 3|3 vertical, then place it in the = region.",
			"why": "An = region needs matching ends. Tap a selected domino again (or tap Rotate) to turn it.",
			"nudge": "Select 3|3, turn it vertical with Rotate (or a second tap), then place it on =.",
		},
		{
			"slot": 2,
			"pair": Vector2i(6, 7),
			"needs_vertical": false,
			"instruction": "Place the last 1|4 domino into the 5 region.",
			"why": "Covering every square while matching every badge solves the board.",
			"nudge": "Drag 1|4 into the 5 region, or tap 1|4 then tap the last open squares.",
		},
	]
	_host.set_copy(
		"Every colored region matches its badge! Tiles can cross region borders, and tapping a selected tile turns it.",
		"Drag a tile, or tap to select then tap the board."
	)


func _on_domino_placement(slot: int, pair: Vector2i) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as DominoWeaveLogic
	var board := _host.active_board as DominoWeaveBoard
	var expected_slot := int(step["slot"])
	var expected_pair: Vector2i = step["pair"]
	var matches_pair := pair == expected_pair or pair == Vector2i(expected_pair.y, expected_pair.x)
	if slot == expected_slot and matches_pair:
		if model.move(slot, pair) >= 0:
			var center := board.cell_rect(expected_pair.x).merge(board.cell_rect(expected_pair.y)).get_center()
			board.select_tile(-1)
			_host.advance_step(center)
	else:
		if slot == 3:
			_host.show_nudge("Leave the 2|4 anchor in place — focus on the highlighted domino in the tray.")
		elif slot != expected_slot:
			_host.show_nudge("Use the highlighted domino in the tray for this move.")
		elif bool(step["needs_vertical"]) and absi(pair.x - pair.y) != DominoWeaveBoard.WIDTH:
			_host.show_nudge("Rotate 3|3 vertical first (tap Rotate or tap the selected tile) to fit the = region.")
		else:
			_host.show_nudge(str(step["nudge"]))
		if slot == expected_slot and model.placements[slot] == DominoWeaveLogic.IN_TRAY:
			var keep_vertical := board.vertical
			board.select_tile(slot)
			if keep_vertical:
				board.vertical = true
				board.queue_redraw()
		else:
			board.select_tile(-1)
		update_action_button()


func _on_domino_selection() -> void:
	update_action_button()
	if not _host.is_completed and _host.step_index < _host.steps.size():
		var board := _host.active_board as DominoWeaveBoard
		var step := _host.steps[_host.step_index]
		if board and board.blocked_cell >= 0:
			if bool(step["needs_vertical"]) and not board.vertical:
				_host.show_nudge("No horizontal room there — tap Rotate (or tap 3|3 again) to turn it vertical.")
			else:
				_host.show_nudge("No room there — try the highlighted squares.")
	_host.redraw_cue()


func handle_key_input(event: InputEventKey) -> bool:
	if event.keycode == KEY_R and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed:
		var board := _host.active_board as DominoWeaveBoard
		if board and board.can_turn():
			board.turn()
			return true
	return false


func handle_action_button() -> void:
	if _host.is_completed:
		return
	var board := _host.active_board as DominoWeaveBoard
	if board == null:
		return
	if board.selected < 0 and _host.step_index < _host.steps.size():
		board.select_tile(int(_host.steps[_host.step_index]["slot"]))
	if board.can_turn():
		board.turn()
	update_action_button()
	_host.redraw_cue()


func _configure_action_button(btn: Button) -> void:
	var board := _host.active_board as DominoWeaveBoard
	btn.visible = true
	btn.text = "Rotate"
	btn.icon = ROTATE_ICON
	btn.accessibility_name = "Rotate domino"
	btn.tooltip_text = "Turn the selected domino 90 degrees (R)"
	btn.disabled = board == null
	var emphasize := board != null and _host.step_index < _host.steps.size() \
			and bool(_host.steps[_host.step_index]["needs_vertical"]) \
			and board.selected == int(_host.steps[_host.step_index]["slot"]) and not board.vertical
	_host.style_action_button(emphasize)


func board_aspect_ratio() -> float:
	return DominoWeaveBoard.BOARD_RATIO


func update_status_strip() -> void:
	var model := _host.active_logic as DominoWeaveLogic
	if model:
		_host.set_status_meters(
			"Tiles  %d / %d" % [model.placed_count, model.pieces.size()],
			model.placed_count,
			model.pieces.size(),
			"Clues  %d / %d" % [model.matched_count, model.clue_count]
		)


func draw_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as DominoWeaveBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var slot := int(step["slot"])
	var pair: Vector2i = step["pair"]
	var needs_vertical := bool(step["needs_vertical"])
	var dock := board.tray_rect(slot)
	var dst := board.cell_rect(pair.x).merge(board.cell_rect(pair.y))
	var side := board.cell_rect(0).size.x
	var selected_here := board.selected == slot

	if not selected_here:
		_host.draw_rounded_cue_box(dock.grow(-dock.size.y * 0.02), int(dock.size.y * 0.18), cue_color, backing, 2.8 + 1.2 * pulse)
		_host.draw_domino_target_frame(dst.grow(-1.0), side, Color(cue_color, 0.85), backing, 2.4)
		var start := Vector2(dock.get_center().x, dock.position.y - 2.0)
		if _host.step_index == 0:
			var end := Vector2(dst.position.x - 4.0, dst.get_center().y + side * 0.08)
			var ctrl := Vector2(dst.position.x - side * 0.72, lerpf(start.y, end.y, 0.55))
			_host.draw_curved_arrow(start, ctrl, end, cue_color, backing, 2.8, 9.0)
		else:
			var end := Vector2(dst.get_center().x, dst.end.y + 4.0)
			var dir := (end - start).normalized()
			if start.distance_to(end) > 24.0:
				_host.draw_directional_arrow(start + dir * 4.0, end - dir * 4.0, cue_color, backing, 2.8, 9.0)
	elif needs_vertical and not board.vertical:
		var ov := _host.cue_overlay()
		var center := dock.get_center()
		var radius := minf(dock.size.x, dock.size.y) * (0.34 + 0.04 * pulse)
		ov.draw_arc(center, radius, -PI * 0.75, PI * 0.55, 28, backing, 5.2, true)
		ov.draw_arc(center, radius, -PI * 0.75, PI * 0.55, 28, cue_color, 3.0, true)
		var tip := center + Vector2(cos(PI * 0.55), sin(PI * 0.55)) * radius
		var tangent := Vector2(-sin(PI * 0.55), cos(PI * 0.55))
		var back_dir := -tangent
		var wing := tangent.orthogonal()
		ov.draw_polyline([tip + (back_dir + wing * 0.8) * 8.0, tip, tip + (back_dir - wing * 0.8) * 8.0], backing, 4.8, true)
		ov.draw_polyline([tip + (back_dir + wing * 0.8) * 8.0, tip, tip + (back_dir - wing * 0.8) * 8.0], cue_color, 2.8, true)
		_host.draw_domino_target_frame(dst.grow(-1.0), side, Color(cue_color, 0.65), backing, 2.2)
	else:
		_host.draw_domino_target_frame(dst.grow(-1.0), side, cue_color, backing, 3.2 + 1.4 * pulse)
		_host.draw_domino_target_frame(dst.grow(3.0 + 3.5 * pulse), side, Color(cue_color, 0.68 - 0.38 * pulse), Color.TRANSPARENT, 2.0)
