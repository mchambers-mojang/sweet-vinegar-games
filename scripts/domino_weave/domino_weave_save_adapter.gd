class_name DominoWeaveSaveAdapter
extends GameSaveAdapter


func _get_game_id() -> String:
	return "domino_weave"


func _can_resume_from(data: Dictionary) -> bool:
	if data.is_empty() or data.get("is_completed", false):
		return false
	var elapsed: Variant = data.get("elapsed_time")
	if not (elapsed is int or elapsed is float) or not is_finite(elapsed) or elapsed < 0 \
			or not data.get("random_seed") is int or not data.get("replay_id", "") is String \
			or DominoWeaveLogic.from_save(data) == null:
		push_warning("Domino Weave: invalid or finished saved game")
		return false
	return true
