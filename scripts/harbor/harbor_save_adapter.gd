class_name HarborSaveAdapter
extends GameSaveAdapter


func _get_game_id() -> String:
	return "harbor"


func _can_resume_from(data: Dictionary) -> bool:
	if data.is_empty() or data.get("is_completed", false):
		return false
	var elapsed: Variant = data.get("elapsed_time")
	if not (elapsed is int or elapsed is float) or not is_finite(elapsed) or elapsed < 0 \
			or not data.get("random_seed") is int or data.random_seed < 0 \
			or not data.get("replay_id", "") is String or data.get("tool", 1) not in [HarborLogic.SHIP, HarborLogic.WATER] \
			or not data.get("size") is int or HarborLogic.from_state(data) == null:
		push_warning("Harbor: invalid or finished saved game")
		return false
	return true
