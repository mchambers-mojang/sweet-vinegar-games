class_name SlitherlinkReplayAdapter
extends DeductionReplayAdapter


func _init() -> void:
	saves = SlitherlinkSaveAdapter.new()


func _make_board() -> DeductionBoard:
	return SlitherlinkBoard.new()


func get_visual_event_types() -> Array[String]:
	var events := super.get_visual_event_types().duplicate()
	events.append("loop_stroke")
	return events


func should_include_frame(frame: Dictionary) -> bool:
	var event: Variant = frame.get("input_event")
	if event is Dictionary and event.get("type") == "loop_stroke":
		return event.get("payload") is Dictionary \
				and SlitherlinkLogic.valid_stroke_dots(event.payload.get("dots"), SlitherlinkLogic.SIZES.back())
	return super.should_include_frame(frame)
