class_name NonogramsReplayAdapter
extends GameReplayAdapter


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := NonogramsBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	var board := visual as NonogramsBoard
	if board == null:
		return
	var logic := NonogramsLogic.from_board_state(initial_state)
	if logic == null:
		push_warning("Nonograms: invalid replay board state")
		return
	board.setup(logic)


func show_saved_board(data: Dictionary, visual: Control) -> void:
	var board := visual as NonogramsBoard
	if board == null:
		return
	var logic := NonogramsLogic.from_board_state(data)
	if logic == null:
		return
	board.setup(logic)


func get_visual_event_types() -> Array[String]:
	return ["stroke_applied", "hint_applied", "undo_applied", "redo_applied"]


func apply_frame(frame: Dictionary, visual: Control, suppress_effects: bool = false) -> void:
	var board := visual as NonogramsBoard
	if board == null or board.logic == null:
		return
	var event: Dictionary = frame.get("input_event", {})
	var event_type := str(event.get("type", ""))
	if not event_type in get_visual_event_types():
		return
	var payload: Dictionary = event.get("payload", {})
	var edits: Variant = payload.get("edits", [])
	if not edits is Array or edits.is_empty():
		return
	var touched := board.logic.apply_replay_edits(edits)
	if touched.is_empty():
		return
	if not suppress_effects and event_type == "hint_applied":
		board.show_hint(touched[-1])
	else:
		board.clear_hint()
		board.refresh(-1 if suppress_effects else touched[-1])
	if board.logic.is_completed:
		board.start_picture_reveal(not suppress_effects)
