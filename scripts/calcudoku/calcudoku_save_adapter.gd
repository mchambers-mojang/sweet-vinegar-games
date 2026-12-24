class_name CalcudokuSaveAdapter
extends GameSaveAdapter


func _get_game_id() -> String:
	return "calcudoku"


func _can_resume_from(data: Dictionary) -> bool:
	if data.get("is_completed", false) or not (data.get("random_seed") is int):
		return false
	var elapsed: Variant = data.get("elapsed_time")
	if not (elapsed is int or elapsed is float) or not is_finite(elapsed) or elapsed < 0:
		return false
	var logic := CalcudokuLogic.from_save(data)
	if logic == null or logic.is_completed:
		return false
	return not CalcudokuGenerator.solve_puzzle(logic.grid_size, logic.cages).is_empty()
