class_name CalcudokuReplayAdapter
extends GameReplayAdapter


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := CalcudokuBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	if visual is CalcudokuBoard:
		visual.setup(CalcudokuLogic.from_board_state(initial_state))


func get_visual_event_types() -> Array[String]:
	return ["cell_changed", "note_changed", "hint_applied", "undo_applied", "redo_applied"]


func apply_frame(frame: Dictionary, visual: Control, suppress_effects := false) -> void:
	var board := visual as CalcudokuBoard
	if board == null or board.logic == null:
		return
	var event: Dictionary = frame.get("input_event", {})
	if not (event.get("type", "") in get_visual_event_types()):
		return
	var payload: Dictionary = event.get("payload", {})
	var changes: Variant = payload.get("changes", [])
	if changes is Array and not changes.is_empty():
		var last_idx := board.logic.apply_changes(changes)
		var focus := int(payload.get("focus", last_idx))
		board.refresh(-1 if suppress_effects else focus)
