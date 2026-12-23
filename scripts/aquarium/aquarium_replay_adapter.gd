class_name AquariumReplayAdapter
extends GameReplayAdapter


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := AquariumBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	var board := visual as AquariumBoard
	if not AquariumLogic.has_valid_board(initial_state):
		push_warning("Aquarium: invalid replay board")
		return
	var logic := AquariumLogic.new()
	logic.setup(initial_state)
	board.setup(logic)


func get_visual_event_types() -> Array[String]:
	return ["level_changed"]


func should_include_frame(frame: Dictionary) -> bool:
	var event: Dictionary = frame.get("input_event", {})
	var payload: Dictionary = event.get("payload", {})
	return event.get("type") == "level_changed" and AquariumLogic.is_integer(payload.get("tank")) \
		and AquariumLogic.is_integer(payload.get("level"))


func apply_frame(frame: Dictionary, visual: Control, suppress_effects: bool = false) -> void:
	var board := visual as AquariumBoard
	if board.logic == null or not should_include_frame(frame):
		return
	var payload: Dictionary = frame["input_event"]["payload"]
	var tank := int(payload["tank"])
	var level := int(payload["level"])
	if not board.logic.is_valid_level(tank, level):
		push_warning("Aquarium: invalid replay water level")
		return
	board.logic.set_level(tank, level)
	board.update_level(tank, not suppress_effects)
