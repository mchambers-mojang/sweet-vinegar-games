class_name CrosslightsReplayAdapter
extends DeductionReplayAdapter


func _init() -> void:
	saves = CrosslightsSaveAdapter.new()


func _make_board() -> DeductionBoard:
	return CrosslightsBoard.new()


func get_visual_event_types() -> Array[String]:
	return ["puzzle_edit", "undo_applied", "redo_applied", "board_reset"]


func should_include_frame(frame: Dictionary) -> bool:
	if not super.should_include_frame(frame) or frame.input_event.type not in get_visual_event_types():
		return false
	if frame.input_event.type != "puzzle_edit":
		return true
	var payload: Dictionary = frame.input_event.payload
	return DeductionPuzzle.in_range(payload.index, 0, 24) \
			and DeductionPuzzle.in_range(payload.value, CrosslightsLogic.EMPTY, CrosslightsLogic.BACKSLASH)
