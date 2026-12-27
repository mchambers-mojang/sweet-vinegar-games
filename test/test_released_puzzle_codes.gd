extends GutTest

# Only the starting board, not the seed, timer, settings, history or solver rating.
const BOARD_FIELDS := {
	"minesweeper": ["size", "mines", "start_index"],
	"pipes": ["size", "rule_set", "source_index", "masks", "locked"],
	"islands": ["size", "clues"],
	"tents": ["size", "trees", "row_clues", "col_clues"],
	"calcudoku": ["size", "cages"],
	"bridges": ["tier", "puzzle"],
	"slitherlink": ["tier", "puzzle"],
	"skyscrapers": ["tier", "puzzle"],
	"charge_grid": ["tier", "width", "height", "initial"],
	"domino_weave": ["size", "pieces", "clues"],
	"aquarium": ["size", "tanks", "row_targets", "column_targets"],
	"akari": ["size", "tiles"],
	"sudoku": ["grid_spec_id", "rule_set", "puzzle", "killer_cages", "variant_clues"],
	"shikaku": ["width", "height", "mode", "anchors"],
	"crown_grid": ["size", "rule_set", "regions"],
	"eclipse_grid": ["size", "givens", "h_relations", "v_relations"],
	"number_path": ["width", "height", "checkpoints", "barriers", "current_path"],
	"nonograms": ["size", "row_clues", "col_clues"],
}


func before_each() -> void:
	GameRegistry.begin_hub_visit()
	GameRegistry.reveal_for_visit(GameRegistry.get_entry("nonograms"))


func after_each() -> void:
	GameRegistry.begin_hub_visit()


func test_released_puzzle_codes(release = use_parameters(["v1.0.71"])) -> void:
	var path := "res://test/puzzle_codes/%s.json" % release
	var fixtures: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not fixtures is Dictionary or fixtures.is_empty():
		fail_test("Missing or invalid puzzle codes: " + path)
		return
	for text: String in fixtures:
		var board := await _open_board(text)
		assert_eq(JSON.stringify(board, "", true).sha256_text(), fixtures[text], "%s %s" % [release, text])


func _open_board(text: String) -> Dictionary:
	var code := PuzzleCode.parse(text)
	assert_not_null(code, text)
	if not code:
		return {}
	var screen := load(code.entry.menu_config.game_scene_path).instantiate() as GameScreen
	add_child(screen)
	screen.launch_practice(code, Scenes.GAME_PICKER)
	# Wait for the actual generation callback, not a device-dependent time limit.
	var worker := screen.get("_generator" if "_generator" in screen else "_async_gen") as AsyncPuzzleGenerator
	while worker.is_running():
		await get_tree().process_frame
	var initialized := screen._is_initialized()
	assert_true(initialized, text)
	var state := screen._serialize_state() if initialized else {}
	screen.free()
	if not initialized:
		return {}

	# screen.puzzle_code() would just echo the original practice code.
	var saved := PuzzleCode.from_state(code.entry.id, state)
	assert_not_null(saved, text)
	if saved:
		assert_eq(saved.text(), text)
	var board := {}
	for key: String in BOARD_FIELDS[code.entry.id]:
		if state.has(key):
			board[key] = state[key]
	return board
