extends DeductionGameScreen


func _init() -> void:
	super()
	config = preload("res://assets/menu/skyscrapers_menu.tres")
	progress_unit = "towers"


func _generate(tier: int, puzzle_seed: int) -> DeductionPuzzle:
	return SkyscrapersGenerator.generate(tier, puzzle_seed)
