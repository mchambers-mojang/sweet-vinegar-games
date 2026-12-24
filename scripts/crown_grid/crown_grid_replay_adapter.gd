class_name CrownGridReplayAdapter extends GameReplayAdapter

## Replay adapter for Crown Grid.
## Reconstructs board state from recorded crown placements, exclusions, and hints.

func get_initial_state(replay: Dictionary) -> Dictionary:
	return super.get_initial_state(replay)


func setup_playback(_initial_state: Dictionary) -> Control:
	var board := CrownGridBoard.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return board


func reset_to_state(initial_state: Dictionary, visual: Control) -> void:
	var board := visual as CrownGridBoard
	var size := int(initial_state.get("size", 6))
	var regions_raw = initial_state.get("regions", [])
	var regions := PackedInt32Array()
	if regions_raw is Array:
		for v in regions_raw:
			regions.append(int(v))
	elif regions_raw is PackedInt32Array:
		regions = regions_raw as PackedInt32Array
	board.setup(size, regions, int(initial_state.get("rule_set", CrownGridLogic.RULE_CLASSIC)),
			bool(initial_state.get("auto_mark", false)))
	if initial_state.has("cells") and initial_state.cells.size() == size * size:
		board.set_cells(PackedByteArray(initial_state.cells))


func show_saved_board(data: Dictionary, visual: Control) -> void:
	reset_to_state(data, visual)


func apply_frame(frame: Dictionary, visual: Control, _suppress_effects: bool = false) -> void:
	var board := visual as CrownGridBoard
	var input_event: Dictionary = frame.get("input_event", {})
	var event_type := str(input_event.get("type", ""))
	var payload: Dictionary = input_event.get("payload", {})

	var size := board.grid_size

	match event_type:
		"cell_state_changed", "hint_applied":
			var col := int(payload.get("col", -1))
			var row := int(payload.get("row", -1))
			var new_state := int(payload.get("new_state", CrownGridLogic.CELL_EMPTY))
			if col >= 0 and row >= 0 and col < size and row < size:
				board.cell_states[row * size + col] = new_state
			# Exclusion-hint: has "cols"/"rows" arrays instead of a single cell
			if payload.has("cols") and payload.has("rows"):
				var cols: Array = payload.get("cols", [])
				var rows: Array = payload.get("rows", [])
				for i in range(mini(cols.size(), rows.size())):
					var c := int(cols[i])
					var r := int(rows[i])
					if c >= 0 and r >= 0 and c < size and r < size:
						if board.cell_states[r * size + c] == CrownGridLogic.CELL_EMPTY:
							board.cell_states[r * size + c] = CrownGridLogic.CELL_EXCLUDED

		"exclusions_painted":
			var target := int(payload.get("new_state", CrownGridLogic.CELL_EXCLUDED))
			if target not in [CrownGridLogic.CELL_EMPTY, CrownGridLogic.CELL_EXCLUDED]:
				push_warning("Crown Grid: invalid exclusion replay state")
				return
			var cols: Array = payload.get("cols", [])
			var rows: Array = payload.get("rows", [])
			for i in range(mini(cols.size(), rows.size())):
				var c := int(cols[i])
				var r := int(rows[i])
				if c >= 0 and r >= 0 and c < size and r < size:
					if board.cell_states[r * size + c] != CrownGridLogic.CELL_CROWN:
						board.cell_states[r * size + c] = target

		"board_state_snapshot":
			board.auto_mark = bool(payload.get("auto_mark", board.auto_mark))
			var cells_raw: Array = payload.get("cells", [])
			var total := size * size
			for i in range(mini(cells_raw.size(), total)):
				board.cell_states[i] = int(cells_raw[i])

	board.refresh_counts()


func should_include_frame(frame: Dictionary) -> bool:
	var input_event: Dictionary = frame.get("input_event", {})
	var event_type := str(input_event.get("type", ""))
	return event_type in get_visual_event_types()


func get_visual_event_types() -> Array[String]:
	return ["cell_state_changed", "exclusions_painted", "hint_applied", "board_state_snapshot"]
