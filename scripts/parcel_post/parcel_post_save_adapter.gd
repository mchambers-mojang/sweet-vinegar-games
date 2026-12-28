class_name ParcelPostSaveAdapter
extends GameSaveAdapter


func _get_game_id() -> String:
	return "parcel_post"


func _can_resume_from(data: Dictionary) -> bool:
	if data.is_empty() or data.get("is_completed", false):
		return false
	var elapsed: Variant = data.get("elapsed_time")
	var version: Variant = data.get("generator_version", 1)
	if not (elapsed is int or elapsed is float) or not is_finite(elapsed) or elapsed < 0 \
			or not data.get("random_seed") is int or data.random_seed < 0 \
			or not data.get("replay_id", "") is String or not data.get("tier") is int \
			or not version is int or version not in [1, ParcelPostGenerator.GENERATOR_VERSION] \
			or (version == 2 and data.tier < ParcelPostGenerator.CHALLENGE) \
			or (version == 1 and data.tier > ParcelPostGenerator.CHALLENGE) \
			or not ParcelPostLogic.from_state(data):
		push_warning("Parcel Post: invalid or finished saved route")
		return false
	return true
