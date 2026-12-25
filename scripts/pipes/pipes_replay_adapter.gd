class_name PipesReplayAdapter
extends GameReplayAdapter


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := PipesBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	if visual is PipesBoard:
		visual.setup(PipesLogic.from_board_state(initial_state))


func get_visual_event_types() -> Array[String]:
	return [
		"tile_rotated",
		"lock_toggled",
		"hint_applied",
		"undo_applied",
		"redo_applied",
	]


func apply_frame(frame: Dictionary, visual: Control, suppress_effects := false) -> void:
	var board := visual as PipesBoard
	if board == null or board.logic == null:
		return
	var event: Dictionary = frame.get("input_event", {})
	if not (event.get("type", "") in get_visual_event_types()):
		return
	var payload: Dictionary = event.get("payload", {})
	var idx := int(payload.get("index", -1))
	var mask := int(payload.get("mask", 0))
	var lock_val := int(payload.get("locked", 0))
	var steps := int(payload.get("steps", 0))
	var applied := board.logic.apply_replay_move(idx, mask, lock_val)
	if applied >= 0:
		board.animate_tile(applied, 0 if suppress_effects else steps, not suppress_effects)
