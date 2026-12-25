class_name AquariumSaveAdapter
extends GameSaveAdapter


func _get_game_id() -> String:
	return "aquarium"


func _can_resume_from(data: Dictionary) -> bool:
	if data.is_empty() or data.get("is_completed", false):
		return false
	var elapsed: Variant = data.get("elapsed_time", 0.0)
	if not (elapsed is float or elapsed is int) or not is_finite(elapsed) or elapsed < 0 \
			or not data.get("random_seed") is int or not data.get("replay_id", "") is String \
			or (data.has("hints_used") and (not AquariumLogic.is_integer(data["hints_used"]) or int(data["hints_used"]) < 0)) \
			or not AquariumLogic.has_valid_board(data):
		push_warning("Aquarium: invalid saved board or session")
		return false
	var logic := AquariumLogic.new()
	if not _valid_history(data, "undo_stack") or not _valid_history(data, "redo_stack"):
		push_warning("Aquarium: invalid saved move history")
		return false
	logic.setup(data)
	if logic.is_completed:
		return false
	if AquariumSolver.solve(logic).size() != 1:
		push_warning("Aquarium: saved puzzle does not have a unique solution")
		return false
	return true


func _valid_history(data: Dictionary, key: String) -> bool:
	var stack: Variant = data.get(key, [])
	if not stack is Array:
		return false
	var n: int = data["size"]
	var tanks: Array = data["tanks"]
	var levels: Array = data["levels"].duplicate()
	var undo := key == "undo_stack"
	for i in range(stack.size() - 1, -1, -1):
		var move: Variant = stack[i]
		if not move is Dictionary or not move.get("tank") is int \
				or not move.get("before") is int or not move.get("after") is int:
			return false
		var tank: int = move["tank"]
		var current: int = move["after"] if undo else move["before"]
		var next: int = move["before"] if undo else move["after"]
		if tank < 0 or tank >= levels.size() or current != levels[tank] \
				or next < tanks.find(tank) / n or next > tanks.rfind(tank) / n + 1:
			return false
		levels[tank] = next
	return true
