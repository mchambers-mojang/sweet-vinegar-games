class_name ChargeGridReplayAdapter
extends GameReplayAdapter


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := ChargeGridBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	var model := ChargeGridLogic.from_state(initial_state)
	if not model:
		push_warning("Charge Grid: invalid replay board")
		return
	(visual as ChargeGridBoard).setup(model)


func get_visual_event_types() -> Array[String]:
	return ["charge_moved", "hint_applied", "undo_applied", "redo_applied", "board_reset"]


func should_include_frame(frame: Dictionary) -> bool:
	var event: Variant = frame.get("input_event")
	if not event is Dictionary or event.get("type") not in get_visual_event_types() \
			or not event.get("payload") is Dictionary:
		return false
	if event.type in ["charge_moved", "hint_applied"]:
		var max_cell := ChargeGridLogic.SIZES[-1].x * ChargeGridLogic.SIZES[-1].y - 1
		return ChargeGridLogic.in_range(event.payload.get("source"), 1, max_cell - 1) \
				and ChargeGridLogic.in_range(event.payload.get("target"), 0, max_cell)
	return true


func apply_frame(frame: Dictionary, visual: Control, suppress_effects := false) -> void:
	var board := visual as ChargeGridBoard
	if not board.logic or not should_include_frame(frame):
		return
	var event: Dictionary = frame.input_event
	var applied := false
	var arrived := -1
	match event.type:
		"charge_moved", "hint_applied":
			arrived = int(event.payload.target)
			applied = board.logic.move(int(event.payload.source), arrived)
		"undo_applied":
			applied = board.logic.undo()
		"redo_applied":
			applied = board.logic.redo()
		"board_reset":
			applied = board.logic.reset()
	if not applied:
		push_warning("Charge Grid: invalid replay action")
		return
	board.refresh(-1 if suppress_effects else arrived)
