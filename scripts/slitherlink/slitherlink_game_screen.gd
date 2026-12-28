extends DeductionGameScreen


func _init() -> void:
	super()
	config = preload("res://assets/menu/slitherlink_menu.tres")
	progress_unit = "clues"


func _on_game_screen_ready() -> void:
	super._on_game_screen_ready()
	(board as SlitherlinkBoard).stroke_requested.connect(_on_stroke)


func _on_stroke(dots: Array[int]) -> void:
	_act("loop_stroke", {"dots": dots})


func _generate(tier: int, puzzle_seed: int, cancel_check: Callable = Callable()) -> DeductionPuzzle:
	return SlitherlinkGenerator.generate(tier, puzzle_seed, cancel_check, _generator_version == 1)


func _get_prefetch_generator() -> Callable:
	return SlitherlinkGenerator.generate
