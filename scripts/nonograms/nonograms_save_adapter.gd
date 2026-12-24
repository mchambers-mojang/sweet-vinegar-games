class_name NonogramsSaveAdapter
extends GameSaveAdapter


func _get_game_id() -> String:
	return "nonograms"


func _can_resume_from(data: Dictionary) -> bool:
	if data.get("is_completed", false):
		return false
	var raw_seed: Variant = data.get("random_seed")
	if not (raw_seed is int or (raw_seed is float and is_finite(raw_seed) and raw_seed == floorf(raw_seed))):
		return false
	var elapsed: Variant = data.get("elapsed_time")
	if not (elapsed is int or elapsed is float) or not is_finite(elapsed) or elapsed < 0:
		return false
	var logic := NonogramsLogic.from_save(data)
	if logic == null:
		return false
	return NonogramsGenerator.has_unique_solution(logic.size, logic.row_clues, logic.col_clues)
