class_name DominoWeaveReplayAdapter
extends GameReplayAdapter


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := DominoWeaveBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	var logic := DominoWeaveLogic.from_board_state(initial_state)
	if not logic:
		push_warning("Domino Weave: invalid replay board")
		return
	(visual as DominoWeaveBoard).setup(logic)


func get_visual_event_types() -> Array[String]:
	return ["tile_moved", "undo_applied", "redo_applied", "hint_applied"]


func should_include_frame(frame: Dictionary) -> bool:
	var event: Variant = frame.get("input_event")
	if not event is Dictionary or event.get("type") not in get_visual_event_types():
		return false
	var payload: Variant = event.get("payload")
	return payload is Dictionary and DominoWeaveLogic.in_range(payload.get("slot"), 0, DominoWeaveLogic.MAX_TILES - 1) \
			and DominoWeaveLogic.in_range(payload.get("first"), -1, DominoWeaveSolver.AREA - 1) \
			and DominoWeaveLogic.in_range(payload.get("second"), -1, DominoWeaveSolver.AREA - 1)


func apply_frame(frame: Dictionary, visual: Control, _suppress_effects := false) -> void:
	var board := visual as DominoWeaveBoard
	if not board.logic or not should_include_frame(frame):
		return
	var payload: Dictionary = frame.input_event.payload
	if not board.logic.apply_placement(int(payload.slot), Vector2i(payload.first, payload.second)):
		push_warning("Domino Weave: invalid replay placement")
		return
	board.queue_redraw()
