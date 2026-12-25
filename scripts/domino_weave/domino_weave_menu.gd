extends GameMenu

const GameScreenScript := preload("res://scripts/domino_weave/domino_weave_game_screen.gd")


func _init() -> void:
	config = preload("res://assets/menu/domino_weave_menu.tres")


func _get_prefetch_spec() -> Dictionary:
	var count := _get_current_option_value()
	if not DominoWeaveLogic.in_range(count, DominoWeaveLogic.MIN_TILES, DominoWeaveLogic.MAX_TILES):
		count = DominoWeaveLogic.MIN_TILES
	var puzzle_seed := PuzzlePrefetchCache.create_seed()
	return {
		"key": PuzzlePrefetchCache.make_key(_get_game_id(), count),
		"seed": puzzle_seed,
		"work": GameScreenScript._build.bind(count, puzzle_seed),
	}
