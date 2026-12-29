extends DeductionGameScreen


func _init() -> void:
	super()
	config = preload("res://assets/menu/bridges_menu.tres")
	progress_unit = "islands"


func _get_place_cue(_index: int) -> StringName:
	return &"wood"


func _generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> DeductionPuzzle:
	return BridgesGenerator.generate(tier, puzzle_seed, cancel_check)


func _get_prefetch_generator() -> Callable:
	return BridgesGenerator.generate
