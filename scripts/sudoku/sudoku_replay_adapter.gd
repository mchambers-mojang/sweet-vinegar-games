class_name SudokuReplayAdapter extends GameReplayAdapter

## Replay adapter for Sudoku.
## Steps through number placements and hint reveals on the puzzle grid.
## Supports both standard 9×9 and mini 6×6 grid specs.
## Legacy replays without a grid_spec_id in initial_state default to standard_9×9.

func get_initial_state(replay: Dictionary) -> Dictionary:
	var state := super.get_initial_state(replay)
	var rules := int(state.get("rule_set", 0))
	var is_killer := bool(state.get("is_killer", false)) or rules == SudokuVariants.KILLER
	if not is_killer:
		return state
	var spec := _get_spec(state)
	if _valid_killer_cages(state.get("killer_cages"), spec):
		state["is_killer"] = true
		return state
	var recovered := _recover_killer_cages(replay, state, spec)
	if not recovered.is_empty():
		state["is_killer"] = true
		state["killer_cages"] = recovered
	return state


func setup_playback(_initial_state: Dictionary) -> Control:
	var spec := _get_spec(_initial_state)
	var board := SudokuBoard.new()
	board.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	if spec != null and spec.id != "standard_9x9":
		board.spec = spec
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	var board := visual as SudokuBoard
	var spec := _get_spec(initial_state)
	if spec != null and board.spec.id != spec.id:
		board.configure_for_spec(spec)
	board.set_variant_clues(0, {})
	board.set_cages([])
	var puzzle := _to_int_array(initial_state.get("puzzle", []))
	if spec != null and puzzle.size() == spec.cell_count:
		board.load_puzzle(puzzle)
		var rules := int(initial_state.get("rule_set", 0))
		var is_killer := bool(initial_state.get("is_killer", false)) or rules == SudokuVariants.KILLER
		if is_killer:
			if not _valid_killer_cages(initial_state.get("killer_cages"), spec):
				push_warning("SudokuReplayAdapter: invalid killer cages")
				return
			board.set_cages(initial_state.killer_cages)
		elif rules >= SudokuVariants.X:
			if spec.size != 9 or not SudokuVariants.valid_clues(rules, initial_state.get("variant_clues")):
				push_warning("SudokuReplayAdapter: invalid variant clues")
				return
			board.set_variant_clues(rules, initial_state.variant_clues)


func show_saved_board(data: Dictionary, visual: Control) -> void:
	reset_to_state(data, visual)
	var board := visual as SudokuBoard
	var current: Array[int] = []
	var puzzle: Array[int] = []
	current.assign(data.current_grid)
	puzzle.assign(data.puzzle)
	board.load_state(current, puzzle, data.get("pencil_marks", {}), data.get("cell_colors", {}))


func should_include_frame(frame: Dictionary) -> bool:
	var input_event: Dictionary = frame.get("input_event", {})
	var event_type := str(input_event.get("type", ""))
	var payload: Dictionary = input_event.get("payload", {})
	# Notes-mode inputs have no visual effect; reject at collection time so the
	# frame counter and progress slider stay accurate.
	if event_type == "number_input" and bool(payload.get("notes_mode", false)):
		return false
	return true


func apply_frame(frame: Dictionary, visual: Control, suppress_effects: bool = false) -> void:
	var board := visual as SudokuBoard
	var input_event: Dictionary = frame.get("input_event", {})
	var event_type := str(input_event.get("type", ""))
	var payload: Dictionary = input_event.get("payload", {})

	var index := int(payload.get("index", -1))
	var number := 0

	if event_type == "hint_pressed":
		number = int(payload.get("value", 0))
	else:
		number = int(payload.get("number", 0))

	if index < 0 or index >= board.spec.cell_count or number <= 0 or number > board.spec.sym_max:
		return
	var cell := board.cells[index]
	if cell.is_given:
		return
	cell.set_value(number)
	if not suppress_effects:
		board.select_cell(index)


func get_visual_event_types() -> Array[String]:
	return ["number_input", "hint_pressed"]


# ---------------------------------------------------------------------------
# Private helpers
# ---------------------------------------------------------------------------

## Extract the SudokuGridSpec from the initial_state dictionary.
## Legacy replays without grid_spec_id default to standard_9×9.
## Returns null if the spec id is unrecognised (replay should be skipped).
func _get_spec(initial_state: Dictionary) -> SudokuGridSpec:
	var spec_id: String = str(initial_state.get("grid_spec_id", "standard_9x9"))
	var spec := SudokuGridSpec.from_id(spec_id)
	if spec == null:
		push_warning("SudokuReplayAdapter: unknown grid_spec_id '%s'" % spec_id)
		return SudokuGridSpec.STANDARD_9X9
	return spec


func _to_int_array(raw: Variant) -> Array[int]:
	var result: Array[int] = []
	if not raw is Array:
		return result
	for v in raw:
		result.append(int(v))
	return result


func _valid_killer_cages(cages_raw: Variant, spec: SudokuGridSpec) -> bool:
	if spec == null or spec.size != 9 or not cages_raw is Array:
		return false
	var cages: Array = cages_raw
	if cages.is_empty():
		return false
	var seen := {}
	for cage_raw in cages:
		if not cage_raw is Dictionary:
			return false
		var cage: Dictionary = cage_raw
		var cells_raw: Variant = cage.get("cells")
		var sum_raw: Variant = cage.get("sum")
		if not cells_raw is Array or (cells_raw as Array).is_empty():
			return false
		if not ((sum_raw is int or sum_raw is float) and sum_raw == int(sum_raw) and int(sum_raw) > 0):
			return false
		for cell_raw in cells_raw:
			if not ((cell_raw is int or cell_raw is float) and cell_raw == int(cell_raw)):
				return false
			var idx := int(cell_raw)
			if idx < 0 or idx >= spec.cell_count or seen.has(idx):
				return false
			seen[idx] = true
	return true


func _recover_killer_cages(replay: Dictionary, state: Dictionary, spec: SudokuGridSpec) -> Array:
	if spec == null or spec.size != 9:
		return []
	var puzzle := _to_int_array(state.get("puzzle", []))
	if puzzle.size() != spec.cell_count:
		return []
	var header: Dictionary = replay.get("header", {})
	var seed_raw: Variant = header.get("seed", -1)
	if not ((seed_raw is int or seed_raw is float) and seed_raw == int(seed_raw)):
		return []
	var seed_val := int(seed_raw)
	if seed_val < 0:
		return []

	var candidate_diffs: Array[int] = []
	for key in ["generation_difficulty", "difficulty"]:
		if state.has(key):
			var d := int(state.get(key, -1))
			if d >= 0 and d <= 3 and d not in candidate_diffs:
				candidate_diffs.append(d)

	for diff in candidate_diffs:
		var generated: Dictionary = KillerSudokuGenerator.new().generate(diff, seed_val)
		if generated.is_empty():
			continue
		if _to_int_array(generated.get("puzzle", [])) != puzzle:
			continue
		var cages_raw: Variant = generated.get("cages", [])
		if not _valid_killer_cages(cages_raw, spec):
			continue
		var cages: Array = []
		for cage in cages_raw:
			var d: Dictionary = cage as Dictionary
			cages.append({
				"cells": (d["cells"] as Array).duplicate(),
				"sum": int(d["sum"]),
			})
		return cages
	return []
