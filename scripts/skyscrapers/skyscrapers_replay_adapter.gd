class_name SkyscrapersReplayAdapter
extends DeductionReplayAdapter

const EVENTS: Array[String] = [
	"puzzle_edit", "hint_applied", "note_edit", "undo_applied", "redo_applied", "board_reset",
]


func _init() -> void:
	saves = SkyscrapersSaveAdapter.new()


func _make_board() -> DeductionBoard:
	return SkyscrapersBoard.new()


func get_visual_event_types() -> Array[String]:
	return EVENTS


func should_include_frame(frame: Dictionary) -> bool:
	var event: Variant = frame.get("input_event")
	if event is Dictionary and event.get("type") == "note_edit" and event.get("payload") is Dictionary:
		return DeductionPuzzle.in_range(event.payload.get("index"), 0, 0x7fffffff) \
				and DeductionPuzzle.in_range(event.payload.get("mask"), 0, (1 << 6) - 1)
	return super.should_include_frame(frame)
