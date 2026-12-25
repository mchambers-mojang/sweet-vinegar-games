extends DeductionGameScreen


func _init() -> void:
	super()
	config = preload("res://assets/menu/slitherlink_menu.tres")
	progress_unit = "clues"


func _generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> DeductionPuzzle:
	return SlitherlinkGenerator.generate(tier, puzzle_seed, cancel_check)


func _get_prefetch_generator() -> Callable:
	return SlitherlinkGenerator.generate
