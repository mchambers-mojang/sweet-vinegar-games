class_name HarborReplayAdapter
extends GameReplayAdapter

var _size := HarborPuzzle.SIZES[-1]


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := HarborBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	var model := HarborLogic.from_state(initial_state)
	_size = model.puzzle.size if model else 0
	if not model:
		push_warning("Harbor: invalid replay chart")
	(visual as HarborBoard).setup(model)


func get_visual_event_types() -> Array[String]:
	return ["harbor_mark", "harbor_fill", "undo_applied", "redo_applied"]


func should_include_frame(frame: Dictionary) -> bool:
	var event: Variant = frame.get("input_event")
	if not event is Dictionary or not event.get("payload") is Dictionary:
		return false
	match event.get("type"):
		"harbor_mark":
			return DeductionPuzzle.in_range(event.payload.get("index"), 0, _size * _size - 1) \
					and DeductionPuzzle.in_range(event.payload.get("tool"), HarborLogic.SHIP, HarborLogic.WATER)
		"harbor_fill":
			return DeductionPuzzle.in_range(event.payload.get("line"), 0, _size * 2 - 1)
		"undo_applied", "redo_applied":
			return true
	return false


func apply_frame(frame: Dictionary, visual: Control, _suppress_effects := false) -> void:
	var board := visual as HarborBoard
	if not board.logic or not should_include_frame(frame):
		return
	var event: Dictionary = frame.input_event
	var applied := false
	match event.type:
		"harbor_mark":
			applied = board.logic.mark(int(event.payload.index), int(event.payload.tool))
		"harbor_fill":
			applied = board.logic.fill_line(int(event.payload.line))
		"undo_applied":
			applied = board.logic.undo()
		"redo_applied":
			applied = board.logic.redo()
	if not applied:
		push_warning("Harbor: invalid replay action")
	board.queue_redraw()
