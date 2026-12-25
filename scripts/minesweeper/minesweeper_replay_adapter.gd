class_name MinesweeperReplayAdapter
extends GameReplayAdapter


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := MinesweeperBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	if visual is MinesweeperBoard:
		visual.setup(MinesweeperLogic.from_board_state(initial_state))


func get_visual_event_types() -> Array[String]:
	return [
		"reveal_applied",
		"chord_applied",
		"flag_toggled",
		"hint_applied",
		"undo_applied",
		"redo_applied",
	]


func apply_frame(frame: Dictionary, visual: Control, suppress_effects := false) -> void:
	var board := visual as MinesweeperBoard
	if board == null or board.logic == null:
		return
	var event: Dictionary = frame.get("input_event", {})
	if not (event.get("type", "") in get_visual_event_types()):
		return
	var payload: Dictionary = event.get("payload", {})
	var changes: Variant = payload.get("changes", [])
	if changes is Array and not changes.is_empty():
		var last := board.logic.apply_replay_changes(changes)
		if last >= 0:
			board.refresh(-1 if suppress_effects else last, not suppress_effects)
