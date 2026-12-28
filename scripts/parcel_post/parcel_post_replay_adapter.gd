class_name ParcelPostReplayAdapter
extends GameReplayAdapter


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := ParcelPostBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	var model := ParcelPostLogic.from_state(initial_state)
	if not model:
		push_warning("Parcel Post: invalid replay map")
	(visual as ParcelPostBoard).setup(model)


func get_visual_event_types() -> Array[String]:
	return ["parcel_drive", "board_reset", "undo_applied", "redo_applied"]


func should_include_frame(frame: Dictionary) -> bool:
	var event: Variant = frame.get("input_event")
	if not event is Dictionary or not event.get("payload") is Dictionary:
		return false
	if event.get("type") == "parcel_drive":
		var n := ParcelPostLogic.MAX_SIZE
		return DeductionPuzzle.in_range(event.payload.get("index"), 0, n * n - 1)
	return event.get("type") in ["board_reset", "undo_applied", "redo_applied"]


func apply_frame(frame: Dictionary, visual: Control, _suppress_effects := false) -> void:
	var board := visual as ParcelPostBoard
	if not board.logic or not should_include_frame(frame):
		return
	var event: Dictionary = frame.input_event
	var applied := false
	match event.type:
		"parcel_drive": applied = board.logic.drive(int(event.payload.index))
		"board_reset": applied = board.logic.restart()
		"undo_applied": applied = board.logic.undo()
		"redo_applied": applied = board.logic.redo()
	if not applied:
		push_warning("Parcel Post: invalid replay action")
	board.refresh()
