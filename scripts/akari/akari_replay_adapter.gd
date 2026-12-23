class_name AkariReplayAdapter
extends GameReplayAdapter


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := AkariBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	if visual is AkariBoard:
		visual.setup(AkariLogic.from_board_state(initial_state))


func get_visual_event_types() -> Array[String]:
	return ["cell_changed", "hint_applied", "undo_applied", "redo_applied"]


func apply_frame(frame: Dictionary, visual: Control, suppress_effects := false) -> void:
	var board := visual as AkariBoard
	if board == null or board.logic == null:
		return
	var event: Dictionary = frame.get("input_event", {})
	if not event.get("type", "") in get_visual_event_types():
		return
	var payload: Dictionary = event.get("payload", {})
	var index := board.logic.apply_cell(int(payload.get("index", -1)), int(payload.get("value", -1)))
	if index >= 0:
		board.refresh(-1 if suppress_effects else index)
