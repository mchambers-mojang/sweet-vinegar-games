@abstract
class_name DeductionReplayAdapter
extends GameReplayAdapter

var saves: DeductionSaveAdapter


@abstract func _make_board() -> DeductionBoard


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := _make_board()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.focus_mode = Control.FOCUS_NONE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	var model := saves.decode(initial_state)
	if not model:
		push_warning("%s: invalid replay puzzle" % saves._get_game_id())
		return
	(visual as DeductionBoard).setup(model)


func can_practice(visual: Control) -> bool:
	var puzzle := (visual as DeductionBoard).puzzle
	return puzzle != null and not puzzle.is_completed


func practice_state(visual: Control) -> Dictionary:
	var state := (visual as DeductionBoard).puzzle.serialize()
	state["hints_used"] = 0
	return state


func get_visual_event_types() -> Array[String]:
	return DeductionPuzzle.EVENTS


func should_include_frame(frame: Dictionary) -> bool:
	var event: Variant = frame.get("input_event")
	if not event is Dictionary or event.get("type") not in DeductionPuzzle.EVENTS \
			or not event.get("payload") is Dictionary:
		return false
	if event.type in ["puzzle_edit", "hint_applied"]:
		return DeductionPuzzle.in_range(event.payload.get("index"), 0, 0x7fffffff) \
				and DeductionPuzzle.in_range(event.payload.get("value"), DeductionPuzzle.MIN_VALUE, DeductionPuzzle.MAX_VALUE)
	return true


func apply_frame(frame: Dictionary, visual: Control, suppress_effects := false) -> void:
	var board := visual as DeductionBoard
	if not board.puzzle or not should_include_frame(frame):
		return
	var event: Dictionary = frame.input_event
	if not board.puzzle.apply_action(event.type, event.payload):
		push_warning("%s: invalid replay move" % saves._get_game_id())
		return
	var hinted: bool = event.type == "hint_applied" and not suppress_effects
	board.refresh(int(event.payload.index) if hinted else -1)
