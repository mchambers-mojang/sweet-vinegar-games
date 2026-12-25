class_name IslandsSaveAdapter
extends GameSaveAdapter


func _get_game_id() -> String:
	return "islands"


func _can_resume_from(data: Dictionary) -> bool:
	if data.get("is_completed", false) or not data.get("random_seed") is int:
		return false
	var elapsed: Variant = data.get("elapsed_time")
	if not (elapsed is int or elapsed is float) or not is_finite(elapsed) or elapsed < 0:
		return false
	var logic := IslandsLogic.from_save(data)
	return logic != null and not logic.is_completed and not logic.puzzle.solve().is_empty()
