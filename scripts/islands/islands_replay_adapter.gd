class_name IslandsReplayAdapter
extends GameReplayAdapter


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := IslandsBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	if visual is IslandsBoard:
		visual.setup(IslandsLogic.from_board_state(initial_state))


func get_visual_event_types() -> Array[String]:
	return ["stroke_applied", "hint_applied", "undo_applied", "redo_applied"]


func apply_frame(frame: Dictionary, visual: Control, suppress_effects: bool = false) -> void:
	var board := visual as IslandsBoard
	if board == null or board.logic == null:
		return
	var event: Dictionary = frame.get("input_event", {})
	if not event.get("type", "") in get_visual_event_types():
		return
	var payload: Dictionary = event.get("payload", {})
	var changes: Variant = payload.get("changes", [])
	if not changes is Array:
		return
	var touched := board.logic.apply_replay_changes(changes)
	if not touched.is_empty():
		var hl := -1 if suppress_effects else touched[touched.size() - 1]
		board.refresh(hl, not suppress_effects)
