class_name MicroTutorialGuides
extends RefCounted

## Declarative handcrafted 3-move real-board micro-tutorial guides.
## Every entry mounts the game's actual board & logic model, guides the player
## through 3 authentic deductions that finish with model.is_completed == true,
## shows rule-explaining nudges on off-step inputs, and draws board-aligned cues.

const SUPPORTED_GAMES: Array[String] = [
	"slitherlink",
	"charge_grid",
	"domino_weave",
	"islands",
	"minesweeper",
	"pipes",
	"tents",
	"calcudoku",
	"nonograms",
	"aquarium",
	"akari",
	"bridges",
	"crown_grid",
	"skyscrapers",
]

const DominoClue := DominoWeaveSolver.Clue
const ROTATE_ICON := preload("res://assets/icons/domino_rotate.svg")
const FLAG_ICON := preload("res://assets/icons/minesweeper_flag.svg")

var _host: MicroTutorial
var _minesweeper_flag_mode: bool = false


func _init(host: MicroTutorial) -> void:
	_host = host


static func is_supported(game_id: String) -> bool:
	return game_id in SUPPORTED_GAMES


static func board_aspect_ratio(game_id: String) -> float:
	match game_id:
		"charge_grid":
			return 0.78
		"domino_weave":
			return DominoWeaveBoard.BOARD_RATIO
		"calcudoku":
			return 1.18
		_:
			return 1.0


static func needs_water_tick(game_id: String) -> bool:
	return game_id == "islands" or game_id == "aquarium"


static func find_slitherlink_edge(model: SlitherlinkLogic, dot_a: int, dot_b: int) -> int:
	var lo := mini(dot_a, dot_b)
	var hi := maxi(dot_a, dot_b)
	for i in model.edges.size():
		if model.edges[i].x == lo and model.edges[i].y == hi:
			return i
	return -1


func build(game_id: String) -> void:
	_minesweeper_flag_mode = false
	match game_id:
		"slitherlink":
			_setup_slitherlink()
		"charge_grid":
			_setup_charge_grid()
		"domino_weave":
			_setup_domino_weave()
		"islands":
			_setup_islands()
		"minesweeper":
			_setup_minesweeper()
		"pipes":
			_setup_pipes()
		"tents":
			_setup_tents()
		"calcudoku":
			_setup_calcudoku()
		"nonograms":
			_setup_nonograms()
		"aquarium":
			_setup_aquarium()
		"akari":
			_setup_akari()
		"bridges":
			_setup_bridges()
		"crown_grid":
			_setup_crown_grid()
		"skyscrapers":
			_setup_skyscrapers()


func handle_action_button(game_id: String) -> void:
	if _host.is_completed:
		return
	if game_id == "domino_weave":
		var board := _host.active_board as DominoWeaveBoard
		if board == null:
			return
		if board.selected < 0 and _host.step_index < _host.steps.size():
			board.select_tile(int(_host.steps[_host.step_index]["slot"]))
		if board.can_turn():
			board.turn()
		update_action_button(game_id)
		_host.redraw_cue()
	elif game_id == "minesweeper":
		_minesweeper_flag_mode = not _minesweeper_flag_mode
		FeedbackManager.play_select()
		update_action_button(game_id)
		_host.redraw_cue()


func update_action_button(game_id: String) -> void:
	var btn := _host.action_button()
	if btn == null:
		return
	if _host.is_completed:
		btn.visible = false
		btn.disabled = true
		return
	if game_id == "domino_weave":
		var board := _host.active_board as DominoWeaveBoard
		btn.visible = true
		btn.text = "Rotate"
		btn.icon = ROTATE_ICON
		btn.accessibility_name = "Rotate domino"
		btn.tooltip_text = "Turn the selected domino 90 degrees (R)"
		btn.disabled = board == null
		var emphasize := board != null and _host.step_index < _host.steps.size() \
				and bool(_host.steps[_host.step_index]["needs_vertical"]) \
				and board.selected == int(_host.steps[_host.step_index]["slot"]) and not board.vertical
		_host.style_action_button(emphasize)
	elif game_id == "minesweeper":
		btn.visible = true
		btn.icon = FLAG_ICON
		btn.text = "Flag: ON" if _minesweeper_flag_mode else "Flag"
		btn.accessibility_name = "Toggle Flag mode"
		btn.tooltip_text = "Switch tap between Reveal and Flag (or right-click)"
		btn.disabled = false
		var needs_flag := _host.step_index < _host.steps.size() \
				and str(_host.steps[_host.step_index].get("action", "")) == "flag"
		_host.style_action_button(_minesweeper_flag_mode or needs_flag)
	else:
		btn.visible = false
		btn.disabled = true


func update_status_strip(game_id: String) -> void:
	match game_id:
		"slitherlink":
			var model := _host.active_logic as SlitherlinkLogic
			if model:
				var p := model.progress()
				_host.set_status_meters("Clues  %d / %d" % [p.x, p.y], p.x, p.y)
		"charge_grid":
			var model := _host.active_logic as ChargeGridLogic
			if model:
				var goal_a := -model.initial[0]
				var goal_b := -model.initial[-1]
				var fill_a := goal_a + model.values[0]
				var fill_b := goal_b + model.values[-1]
				_host.set_dual_meters("A  %d / %d" % [fill_a, goal_a], fill_a, goal_a,
						"B  %d / %d" % [fill_b, goal_b], fill_b, goal_b)
		"domino_weave":
			var model := _host.active_logic as DominoWeaveLogic
			if model:
				_host.set_status_meters(
					"Tiles  %d / %d" % [model.placed_count, model.pieces.size()],
					model.placed_count,
					model.pieces.size(),
					"Clues  %d / %d" % [model.matched_count, model.clue_count]
				)
		"islands":
			var model := _host.active_logic as IslandsLogic
			if model:
				_host.set_status_meters(
					"Sea  %d / %d" % [model.sea_count, model.puzzle.target_sea],
					mini(model.sea_count, model.puzzle.target_sea),
					model.puzzle.target_sea,
					"Islands  %d / %d" % [model.satisfied_count, model.clue_count]
				)
		"minesweeper":
			var model := _host.active_logic as MinesweeperLogic
			if model:
				_host.set_status_meters(
					"Safe  %d / %d" % [model.revealed_count, model.safe_total],
					model.revealed_count,
					model.safe_total,
					"Flags  %d / %d" % [model.flag_count, model.puzzle.mine_count]
				)
		"pipes":
			var model := _host.active_logic as PipesLogic
			if model:
				_host.set_status_meters(
					"Powered  %d / %d" % [model.powered_count, model.puzzle.cell_count()],
					model.powered_count,
					model.puzzle.cell_count()
				)
		"tents":
			var model := _host.active_logic as TentsLogic
			if model:
				_host.set_status_meters(
					"Tents  %d / %d" % [model.tent_count, model.tree_count],
					mini(model.tent_count, model.tree_count),
					model.tree_count
				)
		"calcudoku":
			var model := _host.active_logic as CalcudokuLogic
			if model:
				_host.set_status_meters(
					"Cells  %d / %d" % [model.filled_count, model.total_cells()],
					model.filled_count,
					model.total_cells(),
					"Cages  %d / %d" % [model.satisfied_cages, model.cages.size()]
				)
		"nonograms":
			var model := _host.active_logic as NonogramsLogic
			if model:
				_host.set_status_meters(
					"Filled  %d / %d" % [model.filled_count, model.target_filled_count],
					mini(model.filled_count, model.target_filled_count),
					model.target_filled_count,
					"Lines  %d / %d" % [model.satisfied_lines_count, model.size * 2]
				)
		"aquarium":
			var model := _host.active_logic as AquariumLogic
			if model:
				var matched := _aquarium_matched_lines(model)
				_host.set_status_meters("Lines  %d / %d" % [matched, model.size * 2], matched, model.size * 2)
		"akari":
			var model := _host.active_logic as AkariLogic
			if model:
				_host.set_status_meters(
					"Lit  %d / %d" % [model.lit_count, model.open_count],
					model.lit_count,
					model.open_count,
					"Clues  %d / %d" % [model.matched_count, model.clue_count]
				)
		"bridges":
			var model := _host.active_logic as BridgesLogic
			if model:
				var p := model.progress()
				_host.set_status_meters("Islands  %d / %d" % [p.x, p.y], p.x, p.y)
		"crown_grid":
			var model := _host.active_logic as CrownGridLogic
			if model:
				var crowns := model.cells.count(CrownGridLogic.CELL_CROWN)
				_host.set_status_meters("Crowns  %d / %d" % [crowns, model.size], mini(crowns, model.size), model.size)
		"skyscrapers":
			var model := _host.active_logic as SkyscrapersLogic
			if model:
				var p := model.progress()
				_host.set_status_meters("Towers  %d / %d" % [p.x, p.y], p.x, p.y)


static func _aquarium_matched_lines(model: AquariumLogic) -> int:
	var matched := 0
	for i in model.size:
		if model.row_counts[i] == model.row_targets[i]:
			matched += 1
		if model.column_counts[i] == model.column_targets[i]:
			matched += 1
	return matched


func draw_cue(game_id: String, step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	match game_id:
		"slitherlink":
			_draw_slitherlink_cue(step, pulse, cue_color, backing)
		"charge_grid":
			_draw_charge_grid_cue(step, pulse, cue_color, backing)
		"domino_weave":
			_draw_domino_cue(step, pulse, cue_color, backing)
		"islands":
			var board := _host.active_board as IslandsBoard
			if board and board.logic and board.grid_rect().size.x >= 10.0:
				var idx := int(step["cell"])
				var n := board.logic.puzzle.size
				_draw_cell_target(board.cell_rect(idx % n, idx / n), pulse, cue_color, backing)
		"minesweeper":
			var board := _host.active_board as MinesweeperBoard
			if board and board.grid_rect().size.x >= 10.0:
				_draw_cell_target(board.cell_rect(int(step["cell"])), pulse, cue_color, backing)
		"pipes":
			var board := _host.active_board as PipesBoard
			if board and board.grid_rect().size.x >= 10.0:
				_draw_cell_target(board.cell_rect(int(step["cell"])), pulse, cue_color, backing)
		"tents":
			var board := _host.active_board as TentsBoard
			if board and board.logic and board.grid_rect().size.x >= 10.0:
				var idx := int(step["cell"])
				var n := board.logic.puzzle.size
				_draw_cell_target(board.cell_rect(idx % n, idx / n), pulse, cue_color, backing)
		"calcudoku":
			_draw_calcudoku_cue(step, pulse, cue_color, backing)
		"nonograms":
			var board := _host.active_board as NonogramsBoard
			if board and board.logic and board.grid_rect().size.x >= 10.0:
				var idx := int(step["cell"])
				var n := board.logic.size
				_draw_cell_target(board.get_cell_rect(idx % n, idx / n), pulse, cue_color, backing)
		"aquarium":
			_draw_aquarium_cue(step, pulse, cue_color, backing)
		"akari":
			var board := _host.active_board as AkariBoard
			if board and board.logic and board.grid_rect().size.x >= 10.0:
				var idx := int(step["cell"])
				var n := board.logic.puzzle.size
				var grid := board.grid_rect()
				var side := grid.size.x / float(n)
				var rect := Rect2(grid.position + Vector2((idx % n) * side, (idx / n) * side), Vector2(side, side))
				_draw_cell_target(rect, pulse, cue_color, backing)
		"bridges":
			_draw_bridges_cue(step, pulse, cue_color, backing)
		"crown_grid":
			var board := _host.active_board as CrownGridBoard
			if board and board.grid_rect().size.x >= 10.0:
				var cell: Vector2i = step["cell"]
				_draw_cell_target(board.get_cell_screen_rect(cell.x, cell.y), pulse, cue_color, backing)
		"skyscrapers":
			_draw_skyscrapers_cue(step, pulse, cue_color, backing)


# ===========================================================================
# 1. Slitherlink
# ===========================================================================

func _setup_slitherlink() -> void:
	var model := SlitherlinkLogic.new(0)
	var blank := SlitherlinkLogic.BLANK
	model.clues = [
		blank, 2, 2, blank,
		blank, blank, 0, 3,
		blank, 2, 2, 2,
		blank, blank, blank, blank,
	]
	var prefilled_pairs: Array[Vector2i] = [
		Vector2i(1, 2), Vector2i(2, 3), Vector2i(3, 8), Vector2i(8, 9), Vector2i(9, 14),
		Vector2i(1, 6), Vector2i(6, 11), Vector2i(11, 16), Vector2i(16, 17),
	]
	var cross_pairs: Array[Vector2i] = [Vector2i(8, 13), Vector2i(12, 13)]
	var step_pairs: Array[Vector2i] = [Vector2i(13, 14), Vector2i(13, 18), Vector2i(17, 18)]

	var start: Array[int] = []
	start.resize(model.edges.size())
	var answer: Array[int] = []
	answer.resize(model.edges.size())

	for pair in prefilled_pairs:
		var idx := find_slitherlink_edge(model, pair.x, pair.y)
		start[idx] = SlitherlinkLogic.LINE
		answer[idx] = SlitherlinkLogic.LINE
	for pair in cross_pairs:
		var idx := find_slitherlink_edge(model, pair.x, pair.y)
		start[idx] = SlitherlinkLogic.CROSS
	var target_edges: Array[int] = []
	for pair in step_pairs:
		var idx := find_slitherlink_edge(model, pair.x, pair.y)
		answer[idx] = SlitherlinkLogic.LINE
		target_edges.append(idx)

	model.configure(0, start, answer)
	var board := SlitherlinkBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.highlight = target_edges[0]
	board.move_requested.connect(_on_slitherlink_move)
	board.notice_changed.connect(_on_deduction_notice)

	_host.steps = [
		{
			"edge": target_edges[0],
			"dots": step_pairs[0],
			"instruction": "Tap the bottom edge of the 3.",
			"why": "A 3 needs three lines around its square — the 0 next door rules out the left side.",
			"nudge": "Tap the pulsing edge right beneath the 3 to complete its three lines.",
		},
		{
			"edge": target_edges[1],
			"dots": step_pairs[1],
			"instruction": "Continue the line straight down from that dot.",
			"why": "Every active dot needs exactly 2 lines — a path can't end early or branch.",
			"nudge": "Tap the pulsing vertical edge below the corner dot to keep the path going.",
		},
		{
			"edge": target_edges[2],
			"dots": step_pairs[2],
			"instruction": "Close the final gap to finish one loop.",
			"why": "Joining the last two loose ends satisfies every clue in a single continuous loop.",
			"nudge": "Tap the pulsing bottom edge to connect both loose ends.",
		},
	]
	_host.set_copy(
		"You built one continuous loop matching every clue. Tap any edge twice if you want an optional X mark.",
		"Tap between two dots to draw a line."
	)


func _on_slitherlink_move(index: int, value: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as SlitherlinkLogic
	var board := _host.active_board as SlitherlinkBoard
	if index == int(step["edge"]) and value == SlitherlinkLogic.LINE:
		if model.move(index, value):
			var mid := _slitherlink_edge_midpoint(index)
			_host.advance_step(mid)
			board.refresh(int(_host.steps[_host.step_index]["edge"]) if not _host.is_completed else -1)
	elif index == int(step["edge"]):
		_host.show_nudge("Tap or left-click the pulsing edge to draw a line (not an X).")
	else:
		_host.show_nudge(str(step["nudge"]))


# ===========================================================================
# 2. Charge Grid
# ===========================================================================

func _setup_charge_grid() -> void:
	var cells: Array[int] = [
		-7, 4, 0, 0,
		0, 3, 0, 5,
		0, 0, 0, -5,
	]
	var model := ChargeGridLogic.new(0, cells)
	var board := ChargeGridBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.move_requested.connect(_on_charge_grid_move)
	board.selection_changed.connect(_on_charge_grid_selection)

	_host.steps = [
		{
			"source": 5,
			"target": 1,
			"instruction": "Move 3 up onto 4 to combine them into 7.",
			"why": "Combining adds both numbers together — and the square you leave goes dark.",
			"nudge": "Drag 3 up onto 4, or tap 3 and then tap 4.",
		},
		{
			"source": 1,
			"target": 0,
			"instruction": "Deliver 7 left into Battery A.",
			"why": "Battery A needs exactly 7 — it locks in with a ✓ as soon as it's full.",
			"nudge": "Drag 7 left into Battery A, or tap 7 and then tap A.",
		},
		{
			"source": 7,
			"target": 11,
			"instruction": "Send 5 down into Battery B to solve the circuit.",
			"why": "Filling both batteries with zero charge left over completes the grid.",
			"nudge": "Drag 5 down into Battery B, or tap 5 and then tap B.",
		},
	]
	_host.set_copy(
		"Both batteries are full with no charge wasted. Merge leaves first so a dark square never strands a number.",
		"Drag along a wire, or tap a number then its neighbor."
	)


func _on_charge_grid_move(source: int, target: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as ChargeGridLogic
	var board := _host.active_board as ChargeGridBoard
	if source == int(step["source"]) and target == int(step["target"]):
		if model.move(source, target):
			var center := board.cell_rect(target).get_center()
			board.refresh(target)
			_host.advance_step(center)
	else:
		board.clear_selection()
		if _host.step_index == 0 and source == 1 and target == 0:
			_host.show_nudge("Combine 3 onto 4 first — moving 4 early would leave 3 stranded behind a dark square!")
		elif _host.step_index == 0 and source == 1 and target == 5:
			_host.show_nudge("Move 3 up onto 4 instead so the combined 7 stays next to Battery A.")
		else:
			_host.show_nudge(str(step["nudge"]))


func _on_charge_grid_selection() -> void:
	if _host.is_completed:
		return
	var board := _host.active_board as ChargeGridBoard
	if board and not board.notice.is_empty():
		_host.show_nudge(board.notice)
	_host.redraw_cue()


# ===========================================================================
# 3. Domino Weave
# ===========================================================================

func _setup_domino_weave() -> void:
	var mask := (1 << 1) | (1 << 2) | (1 << 6) | (1 << 7) | (1 << 8) | (1 << 11) | (1 << 12) | (1 << 13)
	var tray: Array[Vector2i] = [
		Vector2i(3, 4),
		Vector2i(3, 3),
		Vector2i(1, 4),
		Vector2i(2, 4),
	]
	var regions: Array[DominoClue] = [
		DominoClue.new([1, 2], "sum", 7),
		DominoClue.new([8, 13], "same", 0),
		DominoClue.new([6, 7], "sum", 5),
		DominoClue.new([11, 12], "sum", 6),
	]
	var proof: Array[Dictionary] = [
		{"rank": DominoWeaveSolver.RANK_SQUARE, "required": 1, "slot": 0, "cells": Vector2i(1, 2)},
		{"rank": DominoWeaveSolver.RANK_SQUARE, "required": 8, "slot": 1, "cells": Vector2i(8, 13)},
		{"rank": DominoWeaveSolver.RANK_SQUARE, "required": 6, "slot": 2, "cells": Vector2i(6, 7)},
		{"rank": DominoWeaveSolver.RANK_SQUARE, "required": 11, "slot": 3, "cells": Vector2i(11, 12)},
	]
	var model := DominoWeaveLogic.new(mask, tray, regions, proof)
	model.apply_placement(3, Vector2i(11, 12))
	var board := DominoWeaveBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.placement_requested.connect(_on_domino_placement)
	board.selection_changed.connect(_on_domino_selection)

	_host.steps = [
		{
			"slot": 0,
			"pair": Vector2i(1, 2),
			"needs_vertical": false,
			"instruction": "Place 3|4 into the 7 region at the top.",
			"why": "A number badge sets the exact dot sum for its colored region (3 + 4 = 7).",
			"nudge": "Drag 3|4 onto the top 7 region, or tap 3|4 then tap either square inside it.",
		},
		{
			"slot": 1,
			"pair": Vector2i(8, 13),
			"needs_vertical": true,
			"instruction": "Rotate 3|3 vertical, then place it in the = region.",
			"why": "An = region needs matching ends. Tap a selected domino again (or tap Rotate) to turn it.",
			"nudge": "Select 3|3, turn it vertical with Rotate (or a second tap), then place it on =.",
		},
		{
			"slot": 2,
			"pair": Vector2i(6, 7),
			"needs_vertical": false,
			"instruction": "Place the last 1|4 domino into the 5 region.",
			"why": "Covering every square while matching every badge solves the board.",
			"nudge": "Drag 1|4 into the 5 region, or tap 1|4 then tap the last open squares.",
		},
	]
	_host.set_copy(
		"Every colored region matches its badge! Tiles can cross region borders, and tapping a selected tile turns it.",
		"Drag a tile, or tap to select then tap the board."
	)


func _on_domino_placement(slot: int, pair: Vector2i) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as DominoWeaveLogic
	var board := _host.active_board as DominoWeaveBoard
	var expected_slot := int(step["slot"])
	var expected_pair: Vector2i = step["pair"]
	var matches_pair := pair == expected_pair or pair == Vector2i(expected_pair.y, expected_pair.x)
	if slot == expected_slot and matches_pair:
		if model.move(slot, pair) >= 0:
			var center := board.cell_rect(expected_pair.x).merge(board.cell_rect(expected_pair.y)).get_center()
			board.select_tile(-1)
			_host.advance_step(center)
	else:
		if slot == 3:
			_host.show_nudge("Leave the 2|4 anchor in place — focus on the highlighted domino in the tray.")
		elif slot != expected_slot:
			_host.show_nudge("Use the highlighted domino in the tray for this move.")
		elif bool(step["needs_vertical"]) and absi(pair.x - pair.y) != DominoWeaveBoard.WIDTH:
			_host.show_nudge("Rotate 3|3 vertical first (tap Rotate or tap the selected tile) to fit the = region.")
		else:
			_host.show_nudge(str(step["nudge"]))
		if slot == expected_slot and model.placements[slot] == DominoWeaveLogic.IN_TRAY:
			var keep_vertical := board.vertical
			board.select_tile(slot)
			if keep_vertical:
				board.vertical = true
				board.queue_redraw()
		else:
			board.select_tile(-1)
		update_action_button("domino_weave")


func _on_domino_selection() -> void:
	update_action_button("domino_weave")
	if not _host.is_completed and _host.step_index < _host.steps.size():
		var board := _host.active_board as DominoWeaveBoard
		var step := _host.steps[_host.step_index]
		if board and board.blocked_cell >= 0:
			if bool(step["needs_vertical"]) and not board.vertical:
				_host.show_nudge("No horizontal room there — tap Rotate (or tap 3|3 again) to turn it vertical.")
			else:
				_host.show_nudge("No room there — try the highlighted squares.")
	_host.redraw_cue()


# ===========================================================================
# 4. Islands (Nurikabe — uses the new Aquarium-grade water shader!)
# ===========================================================================

func _setup_islands() -> void:
	var clues := PackedInt32Array([
		1, 0, 2, 0, 0,
		0, 0, 0, 0, 0,
		3, 0, 0, 0, 1,
		0, 0, 0, 0, 0,
		1, 0, 3, 0, 0,
	])
	var model := IslandsLogic.new(IslandsPuzzle.new(5, clues))
	# Pre-carve 11 of the 14 Sea cells, leaving 3 clear teaching moves: 1, 13, 21.
	var pre_sea: Array[int] = [4, 5, 6, 7, 8, 9, 15, 16, 17, 18, 19]
	var stroke: Array[Dictionary] = []
	for idx in pre_sea:
		stroke.append({"index": idx, "to": IslandsLogic.SEA})
	model.apply_stroke(stroke)

	var board := IslandsBoard.new()
	board.active_tool = IslandsBoard.TOOL_SEA
	_host.mount_board(board, model)
	board.setup(model)
	board.stroke_finished.connect(_on_islands_stroke)
	board.land_toggled.connect(func(_idx: int) -> void:
		if not _host.is_completed and _host.step_index < _host.steps.size():
			_host.show_nudge(str(_host.steps[_host.step_index]["nudge"]))
	)

	_host.steps = [
		{
			"cell": 1,
			"instruction": "Paint Sea between the 1 and the 2 at the top.",
			"why": "Every number shows its island's exact size, and two islands can never touch edge-to-edge.",
			"nudge": "Tap the pulsing square right between 1 and 2 to carve Sea water there.",
		},
		{
			"cell": 13,
			"instruction": "Carve Sea beside the 1 on the right.",
			"why": "This splits the 3-island from the 1-island AND connects the upper and lower ocean channels.",
			"nudge": "Tap the pulsing square to the left of the right-hand 1.",
		},
		{
			"cell": 21,
			"instruction": "Carve the last Sea square between bottom 1 and 3.",
			"why": "Every island matches its count and all Sea forms one connected ocean with no 2×2 pools.",
			"nudge": "Tap the pulsing bottom square between 1 and 3 to finish the archipelago.",
		},
	]
	_host.set_copy(
		"Every island matches its medallion, and all Sea flows in one pool-free ocean! Use Land dots to mark safe island cells.",
		"Tap or drag to carve Sea channels around islands."
	)


func _on_islands_stroke(recorded: Array[Dictionary]) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as IslandsLogic
	var board := _host.active_board as IslandsBoard
	var hit_target := false
	for item in recorded:
		var idx := int(item["index"])
		var to_val := int(item["to"])
		if idx == target and to_val == IslandsLogic.SEA:
			hit_target = true
		else:
			# Revert any non-target cells painted during a drag.
			model.set_cell_direct(idx, int(item["from"]))
	if hit_target:
		model.commit_live_stroke([{"index": target, "from": IslandsLogic.EMPTY, "to": IslandsLogic.SEA}])
		board.refresh(target, _host.animations_enabled())
		var n := model.puzzle.size
		_host.advance_step(board.cell_rect(target % n, target / n).get_center())
	else:
		board.refresh(-1, _host.animations_enabled())
		_host.show_nudge(str(step["nudge"]))


# ===========================================================================
# 5. Minesweeper
# ===========================================================================

func _setup_minesweeper() -> void:
	# 4×4 board with 1 mine at (0,2)=2 and safe opening at (3,0)=12.
	# Opening (3,0) cascades 14 cells, leaving ONLY (0,2)=mine and (0,3)=safe!
	var mines := PackedByteArray()
	mines.resize(16)
	mines[2] = 1
	var puzzle := MinesweeperPuzzle.new(4, mines, 12)
	var model := MinesweeperLogic.new(puzzle)
	var board := MinesweeperBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.cell_tapped.connect(_on_minesweeper_tap)

	_host.steps = [
		{
			"cell": 12,
			"action": "reveal",
			"instruction": "Tap the glowing ✦ square to open safe ground.",
			"why": "Every puzzle begins with a guaranteed safe opening that floods open empty squares.",
			"nudge": "Tap the pulsing ✦ square in the bottom-left corner (make sure Flag mode is off).",
		},
		{
			"cell": 2,
			"action": "flag",
			"instruction": "Flag the hidden mine next to the 1.",
			"why": "The 1 at the top-left touches only one covered square — so it must hide a mine. Right-click or tap Flag.",
			"nudge": "Turn on Flag below (or right-click) and tap the pulsing square next to the 1.",
		},
		{
			"cell": 3,
			"action": "reveal",
			"instruction": "Reveal the final safe corner to clear the field.",
			"why": "Both 1s below already touch your flagged mine — so the last corner is 100% safe! (Chording a satisfied 1 works too.)",
			"nudge": "Turn off Flag mode and tap the pulsing top-right square to win.",
		},
	]
	_host.set_copy(
		"Every safe square cleared by pure deduction — zero guessing needed! Tap any satisfied number to chord its safe neighbors.",
		"Tap to reveal; right-click or toggle Flag to mark mines."
	)


func _on_minesweeper_tap(index: int, flag_action: bool) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var action := str(step["action"])
	var is_flag := flag_action or _minesweeper_flag_mode
	var model := _host.active_logic as MinesweeperLogic
	var board := _host.active_board as MinesweeperBoard

	if action == "reveal":
		# Allow direct reveal on target, or chording a satisfied 1 on move 3!
		var is_chord_win := _host.step_index == 2 and (index == 6 or index == 7) and not is_flag
		if (index == target and not is_flag) or is_chord_win:
			var res := model.reveal(index)
			if not res.is_empty():
				board.refresh(target, _host.animations_enabled())
				_host.advance_step(board.cell_rect(target).get_center())
				return
		if index == target and is_flag:
			_host.show_nudge("Turn off Flag below (or left-click) so you reveal this safe square instead of flagging it.")
		else:
			_host.show_nudge(str(step["nudge"]))
	elif action == "flag":
		if index == target and is_flag:
			var res := model.toggle_flag(index)
			if not res.is_empty():
				_minesweeper_flag_mode = false
				board.refresh(target, _host.animations_enabled())
				_host.advance_step(board.cell_rect(target).get_center())
				return
		if index == target and not is_flag:
			_host.show_nudge("Careful — that's a mine! Tap the Flag button below (or right-click) to flag it safely.")
		else:
			_host.show_nudge(str(step["nudge"]))


# ===========================================================================
# 6. Pipes
# ===========================================================================

func _setup_pipes() -> void:
	# 4×4 max-degree-3 spanning tree with source at (1,1)=5.
	var sol := PackedByteArray([
		2, 14, 10, 8,
		6, 11, 12, 4,
		5, 6, 11, 13,
		1, 1, 2, 9,
	])
	var init_masks := sol.duplicate()
	# Rotate 3 tiles 1 click CCW so 1 CW tap energizes each wing!
	init_masks[6] = PipesPuzzle.rotate_mask(sol[6], 3)
	init_masks[4] = PipesPuzzle.rotate_mask(sol[4], 3)
	init_masks[15] = PipesPuzzle.rotate_mask(sol[15], 3)

	var puzzle := PipesPuzzle.new(4, 5, sol, init_masks)
	var model := PipesLogic.new(puzzle)
	var board := PipesBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.tile_tapped.connect(_on_pipes_tap)

	_host.steps = [
		{
			"cell": 6,
			"instruction": "Tap the elbow right of the power hub to rotate it.",
			"why": "Every tap turns a pipe 90° clockwise — aligning open ends lets power surge through.",
			"nudge": "Tap the pulsing pipe right beside the glowing hub to link it up.",
		},
		{
			"cell": 4,
			"instruction": "Rotate the left pipe to energize the left branch.",
			"why": "Notice the whole column lights up at once as soon as it connects to the hub!",
			"nudge": "Tap the pulsing pipe to the left of the hub to connect the left column.",
		},
		{
			"cell": 15,
			"instruction": "Rotate the bottom-right corner to power the final branch.",
			"why": "Lighting every pipe with zero loose ends and zero closed loops solves the network.",
			"nudge": "Tap the pulsing bottom-right corner once to connect the last two pipes.",
		},
	]
	_host.set_copy(
		"100% energized with zero loops! Right-click (or use Lock mode) on solved tiles so you don't bump them.",
		"Tap any tile to rotate it 90° clockwise."
	)


func _on_pipes_tap(index: int, lock_action: bool) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as PipesLogic
	var board := _host.active_board as PipesBoard
	if index == target and not lock_action:
		var res := model.rotate(index, 1)
		if not res.is_empty():
			board.animate_tile(index, 1, _host.animations_enabled())
			_host.advance_step(board.cell_rect(index).get_center())
	elif index == target and lock_action:
		_host.show_nudge("Left-click or tap this pipe to rotate it first (right-click locks tiles).")
	else:
		_host.show_nudge(str(step["nudge"]))


# ===========================================================================
# 7. Tents & Trees
# ===========================================================================

func _setup_tents() -> void:
	# 5×5 grove: Trees at 1, 4, 12, 21; Tents at 0 (pre-placed), 3, 13, 22.
	var trees := PackedByteArray()
	trees.resize(25)
	for idx in [1, 4, 12, 21]:
		trees[idx] = 1
	var solution := PackedByteArray()
	solution.resize(25)
	for idx in [0, 3, 13, 22]:
		solution[idx] = 1
	var row_clues := PackedInt32Array([2, 0, 1, 0, 1])
	var col_clues := PackedInt32Array([1, 0, 1, 2, 0])

	var puzzle := TentsPuzzle.new(5, trees, row_clues, col_clues, solution)
	var model := TentsLogic.new(puzzle)
	model.apply_stroke([{"index": 0, "to": TentsLogic.TENT}])
	var board := TentsBoard.new()
	board.active_tool = TentsBoard.TOOL_PLAY
	_host.mount_board(board, model)
	board.setup(model)
	board.cell_tapped.connect(_on_tents_tap)
	board.tent_toggled.connect(_on_tents_right_click)
	board.grass_swiped.connect(func(_indices: PackedInt32Array, _state: int) -> void:
		if not _host.is_completed and _host.step_index < _host.steps.size():
			_host.show_nudge(str(_host.steps[_host.step_index]["nudge"]))
	)

	_host.steps = [
		{
			"cell": 3,
			"instruction": "Pitch a Tent beside the top-right Tree.",
			"why": "Row 1 needs 2 tents, and Row 2 needs 0 — so this tree's tent must go to its left. Tap twice (or right-click).",
			"nudge": "Tap the pulsing square left of the top-right Tree twice (or right-click) to pitch a Tent.",
		},
		{
			"cell": 13,
			"instruction": "Pitch a Tent to the right of the center Tree.",
			"why": "Column 4 still needs its second tent, and tents can never touch each other — not even diagonally.",
			"nudge": "Tap the pulsing square right of the middle Tree twice (or right-click) to pitch a Tent.",
		},
		{
			"cell": 22,
			"instruction": "Pitch the final Tent beside the bottom Tree.",
			"why": "Every tree now has its own orthogonal tent, no tents touch, and every row & column badge is green!",
			"nudge": "Tap the pulsing square right of the bottom Tree twice (or right-click) to finish.",
		},
	]
	_host.set_copy(
		"Every tree has a tent and zero tents touch! Use Grass mode to swipe-clear 0 rows and columns fast.",
		"Tap cycles Empty → Grass → Tent; right-click places a Tent directly."
	)


func _on_tents_tap(index: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as TentsLogic
	var board := _host.active_board as TentsBoard
	if index != target:
		_host.show_nudge(str(step["nudge"]))
		return
	model.cycle_cell(index)
	board.refresh(index)
	if model.cells[index] == TentsLogic.TENT:
		var n := model.puzzle.size
		_host.advance_step(board.cell_rect(index % n, index / n).get_center())
	else:
		_host.show_nudge("Grass placed! Tap once more to pitch the Tent (or right-click to jump straight to Tent).")


func _on_tents_right_click(index: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as TentsLogic
	var board := _host.active_board as TentsBoard
	if index != target:
		_host.show_nudge(str(step["nudge"]))
		return
	model.apply_stroke([{"index": index, "to": TentsLogic.TENT}])
	board.refresh(index)
	var n := model.puzzle.size
	_host.advance_step(board.cell_rect(index % n, index / n).get_center())


# ===========================================================================
# 8. Calcudoku
# ===========================================================================

func _setup_calcudoku() -> void:
	var solution := PackedInt32Array([
		1, 2, 3, 4,
		2, 1, 4, 3,
		3, 4, 1, 2,
		4, 3, 2, 1,
	])
	var cages: Array = [
		{"cells": [0], "op": "=", "target": 1},
		{"cells": [1, 2], "op": "+", "target": 5},
		{"cells": [3, 7], "op": "+", "target": 7},
		{"cells": [4, 5], "op": "-", "target": 1},
		{"cells": [6, 10], "op": "/", "target": 4},
		{"cells": [8, 12], "op": "+", "target": 7},
		{"cells": [9, 13], "op": "+", "target": 7},
		{"cells": [11, 15], "op": "*", "target": 2},
		{"cells": [14], "op": "=", "target": 2},
	]
	var model := CalcudokuLogic.new()
	model.setup(4, cages, solution)
	# Pre-fill all cells except 0 (=1), 6 (=4), 11 (=2).
	for i in 16:
		if i != 0 and i != 6 and i != 11:
			model.set_value(i, solution[i], false)
	model.history.clear()

	var board := CalcudokuBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.selected = 0
	board.digit_entered.connect(_on_calcudoku_digit)
	board.selection_changed.connect(func(_idx: int) -> void: _host.redraw_cue())

	_host.steps = [
		{
			"cell": 0,
			"digit": 1,
			"instruction": "Enter 1 in the top-left single-cell cage.",
			"why": "A 1-cell cage with no math sign is a freebie — it simply equals its clue!",
			"nudge": "Select the top-left square and tap 1 on the keypad (or press 1).",
		},
		{
			"cell": 6,
			"digit": 4,
			"instruction": "Enter 4 to complete the 4÷ cage.",
			"why": "The cell below holds 1, and 4 ÷ 1 = 4 — also the only digit missing from Row 2!",
			"nudge": "Select the pulsing empty square inside 4÷ and enter 4.",
		},
		{
			"cell": 11,
			"digit": 2,
			"instruction": "Enter 2 to finish the 2× cage and solve the grid.",
			"why": "2 × 1 = 2, and every row & column now contains 1–4 with no repeats!",
			"nudge": "Select the last empty square in 2× and enter 2.",
		},
	]
	_host.set_copy(
		"Every cage matches its arithmetic clue with 1–4 once per row and column! Use Notes (N) to track candidate digits.",
		"Tap a square, then tap a digit below (or type 1–4)."
	)


func _on_calcudoku_digit(index: int, digit: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var expected := int(step["digit"])
	var model := _host.active_logic as CalcudokuLogic
	var board := _host.active_board as CalcudokuBoard
	if index == target and digit == expected:
		model.set_value(index, digit)
		board.refresh(index)
		var grid := board.grid_rect()
		var side := grid.size.x / 4.0
		var center := grid.position + Vector2((index % 4) + 0.5, (index / 4) + 0.5) * side
		_host.advance_step(center)
		if not _host.is_completed and _host.step_index < _host.steps.size():
			board.selected = int(_host.steps[_host.step_index]["cell"])
			board.queue_redraw()
	elif index != target:
		board.selected = target
		board.queue_redraw()
		_host.show_nudge("Focus on the pulsing empty square — I selected it for you. Now enter %d!" % expected)
	else:
		_host.show_nudge(str(step["nudge"]))


# ===========================================================================
# 9. Nonograms
# ===========================================================================

func _setup_nonograms() -> void:
	# 5×5 symmetric diamond star picture!
	var sol := PackedByteArray([
		0, 0, 1, 0, 0,
		0, 1, 1, 1, 0,
		1, 1, 1, 1, 1,
		0, 1, 1, 1, 0,
		0, 0, 1, 0, 0,
	])
	var clues_5 := [[1], [3], [5], [3], [1]]
	var cells := PackedByteArray()
	cells.resize(25)
	for idx in [6, 7, 8, 10, 11, 12, 13, 16, 17, 18]:
		cells[idx] = NonogramsLogic.FILLED
	var model := NonogramsLogic.new(5, clues_5, clues_5, sol, cells)

	var board := NonogramsBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.stroke_started.connect(_on_nonograms_cell)
	board.stroke_continued.connect(func(idx: int) -> void: _on_nonograms_cell(idx, false))

	_host.steps = [
		{
			"cell": 14,
			"instruction": "Fill the right end of the middle 5 row.",
			"why": "A 5 clue on a 5×5 grid means every single square in that row must be filled!",
			"nudge": "Tap the pulsing square on the right edge of the middle row.",
		},
		{
			"cell": 2,
			"instruction": "Fill the top square of the center 5 column.",
			"why": "Column 3 also has a 5 clue, and filling its top square satisfies the top row's 1 clue too!",
			"nudge": "Tap the pulsing top-center square in the 5 column.",
		},
		{
			"cell": 22,
			"instruction": "Fill the bottom tip to complete the diamond.",
			"why": "Every row and column clue now shows a green ✓ — revealing the finished picture!",
			"nudge": "Tap the pulsing bottom-center square to finish the picture.",
		},
	]
	_host.set_copy(
		"Every row and column clue matches! Drag to paint smooth runs, and right-click (or switch to X) to rule out empty squares.",
		"Tap or drag to fill squares matching the row & column clues."
	)


func _on_nonograms_cell(index: int, right_click: bool) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as NonogramsLogic
	var board := _host.active_board as NonogramsBoard
	if index == target and not right_click:
		if not model.apply_stroke([index], NonogramsLogic.FILLED).is_empty():
			board.cancel_drag()
			board.refresh(index)
			var rect := board.get_cell_rect(index % 5, index / 5)
			_host.advance_step(rect.get_center())
	elif index == target and right_click:
		board.cancel_drag()
		_host.show_nudge("Left-click or tap to fill this square (right-click places an X mark).")
	else:
		board.cancel_drag()
		_host.show_nudge(str(step["nudge"]))


# ===========================================================================
# 10. Aquarium
# ===========================================================================

func _setup_aquarium() -> void:
	var data := {
		"size": 5,
		"tanks": [
			0, 0, 1, 1, 2,
			0, 0, 1, 1, 2,
			3, 3, 3, 2, 2,
			3, 4, 4, 5, 5,
			4, 4, 4, 5, 5,
		],
		"row_targets": [0, 2, 2, 3, 5],
		"column_targets": [3, 2, 1, 3, 3],
		# Tanks 3 & 4 pre-filled; tanks 0, 2, 5 empty -> 3 clean water-fill moves!
		"levels": [2, 2, 3, 3, 4, 5],
	}
	var model := AquariumLogic.new()
	model.setup(data)
	var board := AquariumBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.cell_tapped.connect(_on_aquarium_tap)

	_host.steps = [
		{
			"tank": 0,
			"row": 1,
			"cells": [5, 6],
			"instruction": "Tap the bottom row of the top-left tank.",
			"why": "Water spreads horizontally across the entire tank at the row you tap — matching Row 2's target of 2!",
			"nudge": "Tap either pulsing square in the bottom row of the top-left tank.",
		},
		{
			"tank": 2,
			"row": 2,
			"cells": [13, 14],
			"instruction": "Fill the bottom row of the tall right tank.",
			"why": "Row 3 needs 2 wet squares, and the bottom of this L-shaped tank holds exactly 2.",
			"nudge": "Tap either pulsing square along the bottom of the right-hand L tank.",
		},
		{
			"tank": 5,
			"row": 3,
			"cells": [18, 19],
			"instruction": "Tap the top row of the bottom-right tank.",
			"why": "Gravity fills every row beneath your tap inside a tank — filling both Rows 4 and 5 at once!",
			"nudge": "Tap either pulsing square in the upper row of the bottom-right tank.",
		},
	]
	_host.set_copy(
		"Every row and column target is matched! Remember: water always settles flat across a tank and fills everything below it.",
		"Tap a row inside a tank to set its water level."
	)


func _on_aquarium_tap(index: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as AquariumLogic
	var board := _host.active_board as AquariumBoard
	var tank := model.tanks[index]
	var row := index / model.size
	if tank == int(step["tank"]) and row == int(step["row"]):
		if model.tap(index) >= 0:
			board.update_level(tank, _host.animations_enabled())
			var grid := board.grid_rect()
			var cs := grid.size.x / float(model.size)
			var center := grid.position + Vector2((index % model.size) + 0.5, row + 0.5) * cs
			_host.advance_step(center)
	else:
		_host.show_nudge(str(step["nudge"]))


# ===========================================================================
# 11. Akari (Light Up)
# ===========================================================================

func _setup_akari() -> void:
	const O := AkariPuzzle.OPEN
	const W := AkariPuzzle.WALL
	var layout := PackedInt32Array([
		O, O, 1, O, O,
		W, O, O, O, W,
		O, O, 3, O, O,
		W, O, O, O, W,
		O, O, 1, O, O,
	])
	var initial := PackedByteArray()
	initial.resize(25)
	for idx in [0, 4, 10, 20, 24]:
		initial[idx] = AkariLogic.BULB
	var model := AkariLogic.new(AkariPuzzle.new(5, layout), initial)
	var board := AkariBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.cell_tapped.connect(_on_akari_tap)

	_host.steps = [
		{
			"cell": 7,
			"instruction": "Place a Bulb right below the top 1 wall.",
			"why": "The squares left and right of that 1 are already lit — so its 1 bulb must go below, lighting all of Row 2!",
			"nudge": "Tap the pulsing square directly beneath the top 1 wall.",
		},
		{
			"cell": 17,
			"instruction": "Place a Bulb directly above the bottom 1 wall.",
			"why": "That satisfies the bottom 1 wall and shines light all the way across Row 4.",
			"nudge": "Tap the pulsing square directly above the bottom 1 wall.",
		},
		{
			"cell": 13,
			"instruction": "Place the last Bulb to the right of the center 3.",
			"why": "The left side of the 3 is already lit (bulbs can't see each other!) — placing here lights the last corridor!",
			"nudge": "Tap the pulsing square to the right of the center 3 wall.",
		},
	]
	_host.set_copy(
		"Every square is bathed in light with zero clashing bulbs! Right-click (or use Mark) to cross out spots that can't hold a bulb.",
		"Tap an open square to place a Bulb."
	)


func _on_akari_tap(index: int, mark: bool) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var model := _host.active_logic as AkariLogic
	var board := _host.active_board as AkariBoard
	if index == target and not mark:
		if model.apply_cell(index, AkariLogic.BULB) != 0:
			board.refresh(index)
			var grid := board.grid_rect()
			var side := grid.size.x / 5.0
			var center := grid.position + Vector2((index % 5) + 0.5, (index / 5) + 0.5) * side
			_host.advance_step(center)
	elif index == target and mark:
		_host.show_nudge("Left-click or tap to place a Bulb here (right-click places an X mark).")
	else:
		_host.show_nudge(str(step["nudge"]))


# ===========================================================================
# 12. Bridges (Hashi)
# ===========================================================================

func _setup_bridges() -> void:
	var clues: Array[int] = []
	clues.resize(25)
	clues[0] = 2   # Island 0 (top-left)
	clues[4] = 3   # Island 1 (top-right)
	clues[20] = 1  # Island 2 (bottom-left)
	clues[24] = 2  # Island 3 (bottom-right)
	var model := BridgesLogic.new(0, clues)
	# Routes: 0=(0,1), 1=(0,2), 2=(1,3), 3=(2,3). Pre-build route 1 (0<->2).
	model.configure(0, [0, 1, 0, 0], [1, 1, 2, 0])
	var board := BridgesBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board.move_requested.connect(_on_bridges_move)
	board.notice_changed.connect(_on_deduction_notice)

	_host.steps = [
		{
			"route": 0,
			"value": 1,
			"instruction": "Build a bridge between the top 2 and 3.",
			"why": "Tap the water between two islands (or drag from one island to the other). The 2 is now satisfied!",
			"nudge": "Tap along the pulsing top route (or drag between the top 2 and 3).",
		},
		{
			"route": 2,
			"value": 1,
			"instruction": "Connect the top-right 3 down to the bottom-right 2.",
			"why": "All islands must connect into one single network without crossing other bridges.",
			"nudge": "Tap along the pulsing right-hand route (or drag between 3 and 2).",
		},
		{
			"route": 2,
			"value": 2,
			"instruction": "Add a second bridge on the right route.",
			"why": "Two islands can share up to 2 parallel bridges — matching both the 3 and the 2 to solve the map!",
			"nudge": "Tap the pulsing right-hand bridge once more (or drag between 3 and 2 again) to double it.",
		},
	]
	_host.set_copy(
		"Every island matches its bridge count in one connected network! Tap a double bridge again to clear it.",
		"Tap between two islands, or drag from island to island."
	)


func _on_bridges_move(index: int, value: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var model := _host.active_logic as BridgesLogic
	var board := _host.active_board as BridgesBoard
	if index == int(step["route"]) and value == int(step["value"]):
		if model.move(index, value):
			board.refresh(index)
			var pair := model.routes[index]
			var grid := board.grid_rect()
			var mid := (board._center(pair.x, grid) + board._center(pair.y, grid)) * 0.5
			_host.advance_step(mid)
	else:
		_host.show_nudge(str(step["nudge"]))


# ===========================================================================
# 13. Crown Grid
# ===========================================================================

func _setup_crown_grid() -> void:
	# 4×4 4-queens layout: Crowns at (1,0), (3,1), (0,2), (2,3) -> zero diagonal contact!
	var regions := PackedInt32Array([
		0, 0, 1, 1,
		0, 2, 1, 1,
		2, 2, 3, 1,
		2, 3, 3, 3,
	])
	var solution: Array[int] = [1, 3, 0, 2]
	var model := CrownGridLogic.new()
	model.init_new_game(4, regions, solution, false, CrownGridLogic.ASSISTANCE_FREE, CrownGridLogic.RULE_CLASSIC)
	model.tap_cell(1, 0, true)  # Anchor Crown in Region 0!

	var board := CrownGridBoard.new()
	board.swipe_enabled = false
	_host.mount_board(board, model)
	board.setup(4, regions, CrownGridLogic.RULE_CLASSIC, false)
	board.set_cells(model.cells)
	board.cell_tapped.connect(_on_crown_tap)
	board.crown_requested.connect(_on_crown_direct)

	_host.steps = [
		{
			"cell": Vector2i(3, 1),
			"instruction": "Place a Crown on the right side of Row 2.",
			"why": "Every row, column, and colored region holds 1 Crown — and Crowns can't touch diagonally! Tap twice.",
			"nudge": "Tap the pulsing square at Row 2, Column 4 twice to place a Crown.",
		},
		{
			"cell": Vector2i(0, 2),
			"instruction": "Place a Crown on the left side of Row 3.",
			"why": "That satisfies the teal region and Row 3 while staying clear of both existing Crowns.",
			"nudge": "Tap the pulsing square at Row 3, Column 1 twice to place a Crown.",
		},
		{
			"cell": Vector2i(2, 3),
			"instruction": "Place the last Crown in the bottom pink region.",
			"why": "Every row, column, and color region now has exactly 1 Crown with zero neighbors touching!",
			"nudge": "Tap the pulsing square in the bottom row twice to win.",
		},
	]
	_host.set_copy(
		"One Crown per row, column, and colored region — with zero touching Crowns! Drag across cells to sweep × marks quickly.",
		"Tap once to mark ×, tap a second time to place a Crown."
	)


func _on_crown_tap(cell: Vector2i) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target: Vector2i = step["cell"]
	var model := _host.active_logic as CrownGridLogic
	var board := _host.active_board as CrownGridBoard
	if cell != target:
		_host.show_nudge(str(step["nudge"]))
		return
	var res := model.tap_cell(cell.x, cell.y, false)
	board.set_cells(model.cells)
	if res.new_state == CrownGridLogic.CELL_CROWN:
		_host.advance_step(board.get_cell_center(cell.x, cell.y))
	else:
		_host.show_nudge("× mark placed! Tap once more to place the Crown.")


func _on_crown_direct(cell: Vector2i) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target: Vector2i = step["cell"]
	var model := _host.active_logic as CrownGridLogic
	var board := _host.active_board as CrownGridBoard
	if cell != target:
		_host.show_nudge(str(step["nudge"]))
		return
	var res := model.tap_cell(cell.x, cell.y, true)
	board.set_cells(model.cells)
	if res.new_state == CrownGridLogic.CELL_CROWN:
		_host.advance_step(board.get_cell_center(cell.x, cell.y))


# ===========================================================================
# 14. Skyscrapers
# ===========================================================================

func _setup_skyscrapers() -> void:
	var answer: Array[int] = [
		4, 1, 2, 3,
		1, 2, 3, 4,
		2, 3, 4, 1,
		3, 4, 1, 2,
	]
	var start := answer.duplicate()
	start[0] = 0
	start[6] = 0
	start[14] = 0
	var model := SkyscrapersLogic.new(4)
	# Top, right, bottom, left clues for the 4×4 skyline above.
	model.clues = [
		1, 4, 3, 2,
		2, 1, 2, 2,
		2, 1, 2, 2,
		1, 4, 3, 2,
	]
	model.configure(0, start, answer)
	var board := SkyscrapersBoard.new()
	_host.mount_board(board, model)
	board.setup(model)
	board._selected = 0
	board.queue_redraw()
	board.move_requested.connect(_on_skyscrapers_move)
	board.notice_changed.connect(_on_deduction_notice)

	_host.steps = [
		{
			"cell": 0,
			"value": 4,
			"instruction": "Build a height-4 tower in the top-left corner.",
			"why": "A 1 clue on the edge means only ONE tower is visible from that side — so the tallest tower (4) MUST go right in front!",
			"nudge": "Select the top-left square and tap 4 on the bottom keypad (or press 4).",
		},
		{
			"cell": 6,
			"value": 3,
			"instruction": "Place a height-3 tower in Row 2, Column 3.",
			"why": "Row 2 has a 4 clue on the left — so all four towers must climb in order: 1, 2, 3, 4!",
			"nudge": "Select the pulsing empty square in Row 2 and enter 3.",
		},
		{
			"cell": 14,
			"value": 1,
			"instruction": "Finish the skyline with height 1 at the bottom.",
			"why": "1 is the last missing height in both Row 4 and Column 3 — turning every edge clue green!",
			"nudge": "Select the final empty square in the bottom row and enter 1.",
		},
	]
	_host.set_copy(
		"Every edge clue matches the visible skyline with 1–4 once per row and column! Toggle Notes for candidate heights.",
		"Tap a square, then tap a height below (or type 1–4)."
	)


func _on_skyscrapers_move(index: int, value: int) -> void:
	if _host.is_completed or _host.step_index >= _host.steps.size():
		return
	var step := _host.steps[_host.step_index]
	var target := int(step["cell"])
	var expected := int(step["value"])
	var model := _host.active_logic as SkyscrapersLogic
	var board := _host.active_board as SkyscrapersBoard
	if index == target and value == expected:
		if model.move(index, value):
			board.refresh(index)
			var city := board._city_rect()
			var side := city.size.x / 4.0
			var center := city.position + Vector2((index % 4) + 0.5, (index / 4) + 0.5) * side
			_host.advance_step(center)
			if not _host.is_completed and _host.step_index < _host.steps.size():
				board._selected = int(_host.steps[_host.step_index]["cell"])
				board.queue_redraw()
	elif index != target:
		board._selected = target
		board.queue_redraw()
		_host.show_nudge("Focus on the pulsing empty square — I selected it for you. Now enter %d!" % expected)
	else:
		_host.show_nudge(str(step["nudge"]))


func _on_deduction_notice() -> void:
	if _host.is_completed:
		return
	var board := _host.active_board as DeductionBoard
	if board and not board.notice.is_empty():
		_host.show_nudge(board.notice)


# ===========================================================================
# Shared & Game-Specific Target Cue Overlays
# ===========================================================================

func _draw_cell_target(rect: Rect2, pulse: float, cue_color: Color, backing: Color) -> void:
	var side := minf(rect.size.x, rect.size.y)
	var radius := maxi(4, roundi(side * 0.18))
	_host.draw_rounded_cue_box(rect.grow(-side * 0.04), radius, cue_color, backing, 2.8 + 1.4 * pulse)
	if _host.animations_enabled():
		_host.draw_rounded_cue_box(rect.grow(2.0 + 4.0 * pulse), radius + 2,
				Color(cue_color, 0.72 - 0.42 * pulse), Color.TRANSPARENT, 2.0)


func _draw_keypad_target(keys_rect: Rect2, key_count: int, digit: int, pulse: float, cue_color: Color, backing: Color) -> void:
	if digit < 1 or digit > key_count or keys_rect.size.x < 10.0:
		return
	var slot_w := keys_rect.size.x / float(key_count)
	var slot_rect := Rect2(
		Vector2(keys_rect.position.x + float(digit - 1) * slot_w, keys_rect.position.y),
		Vector2(slot_w, keys_rect.size.y)
	).grow(-2.0)
	_host.draw_rounded_cue_box(slot_rect, 10, cue_color, backing, 2.6 + 1.2 * pulse)


func _draw_calcudoku_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as CalcudokuBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var idx := int(step["cell"])
	var digit := int(step["digit"])
	var grid := board.grid_rect()
	var side := grid.size.x / 4.0
	var rect := Rect2(grid.position + Vector2((idx % 4) * side, (idx / 4) * side), Vector2(side, side))
	# Leave the top-left corner open so cage clues (1, 4÷, 2×) remain completely unobstructed.
	_host.draw_domino_target_frame(rect.grow(-3.0), side, cue_color, backing, 2.8 + 1.2 * pulse)
	_draw_keypad_target(board._keys_rect(), 5, digit, pulse, cue_color, backing)


func _draw_skyscrapers_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as SkyscrapersBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var idx := int(step["cell"])
	var val := int(step["value"])
	var city := board._city_rect()
	var side := city.size.x / 4.0
	var rect := Rect2(city.position + Vector2((idx % 4) * side, (idx / 4) * side), Vector2(side, side))
	_draw_cell_target(rect, pulse, cue_color, backing)
	_draw_keypad_target(board._keys_rect(), 5, val, pulse, cue_color, backing)


func _draw_aquarium_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as AquariumBoard
	var model := _host.active_logic as AquariumLogic
	if board == null or model == null or board.grid_rect().size.x < 10.0:
		return
	var grid := board.grid_rect()
	var cs := grid.size.x / float(model.size)
	var cells: Array = step["cells"]
	if cells.is_empty():
		return
	var first := int(cells[0])
	var merged := Rect2(grid.position + Vector2((first % model.size) * cs, (first / model.size) * cs), Vector2(cs, cs))
	for raw_idx in cells:
		var idx := int(raw_idx)
		merged = merged.merge(Rect2(grid.position + Vector2((idx % model.size) * cs, (idx / model.size) * cs), Vector2(cs, cs)))
	_draw_cell_target(merged, pulse, cue_color, backing)


func _draw_bridges_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as BridgesBoard
	var model := _host.active_logic as BridgesLogic
	if board == null or model == null or board.grid_rect().size.x < 10.0:
		return
	var route := int(step["route"])
	var pair := model.routes[route]
	var grid := board.grid_rect()
	var a := board._center(pair.x, grid)
	var b := board._center(pair.y, grid)
	var dir := (b - a).normalized()
	var gap := grid.size.x / (model.side + 0.8)
	var p1 := a + dir * gap * 0.48
	var p2 := b - dir * gap * 0.48
	var mid := (p1 + p2) * 0.5
	var ov := _host.cue_overlay()
	ov.draw_line(p1, p2, Color(cue_color, 0.25 + 0.2 * pulse), maxf(10.0, gap * 0.22), true)
	ov.draw_line(p1, p2, backing, 5.5, true)
	ov.draw_line(p1, p2, cue_color, 3.2, true)
	var r := maxf(8.0, gap * 0.16)
	ov.draw_arc(mid, r, 0.0, TAU, 28, backing, 4.2, true)
	ov.draw_arc(mid, r, 0.0, TAU, 28, cue_color, 2.5, true)
	ov.draw_arc(mid, r + 4.0 + 6.0 * pulse, 0.0, TAU, 28, Color(cue_color, 0.72 - 0.42 * pulse), 2.0, true)


func _slitherlink_dot_pos(dot: int) -> Vector2:
	var board := _host.active_board as SlitherlinkBoard
	var model := _host.active_logic as SlitherlinkLogic
	if board == null or model == null:
		return Vector2.ZERO
	var grid := board.grid_rect()
	var step := grid.size.x / float(model.size + 1)
	var width := model.size + 1
	return grid.position + Vector2(dot % width + 0.5, dot / width + 0.5) * step


func _slitherlink_edge_midpoint(edge_idx: int) -> Vector2:
	var model := _host.active_logic as SlitherlinkLogic
	if model == null or edge_idx < 0 or edge_idx >= model.edges.size():
		return Vector2.ZERO
	var pair := model.edges[edge_idx]
	return (_slitherlink_dot_pos(pair.x) + _slitherlink_dot_pos(pair.y)) * 0.5


func _draw_slitherlink_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as SlitherlinkBoard
	var model := _host.active_logic as SlitherlinkLogic
	if board == null or model == null or board.grid_rect().size.x < 10.0:
		return
	var cell_step := board.grid_rect().size.x / float(model.size + 1)
	var pair: Vector2i = step["dots"]
	var a := _slitherlink_dot_pos(pair.x)
	var b := _slitherlink_dot_pos(pair.y)
	var mid := (a + b) * 0.5
	var ov := _host.cue_overlay()
	ov.draw_line(a, b, Color(cue_color, 0.28 + 0.22 * pulse), maxf(cell_step * 0.24, 9.0), true)
	ov.draw_line(a, b, backing, maxf(cell_step * 0.13, 5.0), true)
	ov.draw_line(a, b, cue_color, maxf(cell_step * 0.085, 3.2), true)
	var r_inner := maxf(cell_step * 0.16, 7.0)
	var r_outer := r_inner + (4.0 + 7.0 * pulse)
	ov.draw_arc(mid, r_inner, 0.0, TAU, 32, backing, 4.2, true)
	ov.draw_arc(mid, r_inner, 0.0, TAU, 32, cue_color, 2.6, true)
	ov.draw_arc(mid, r_outer, 0.0, TAU, 32, Color(cue_color, 0.75 - 0.45 * pulse), 2.2, true)


func _draw_charge_grid_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as ChargeGridBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var source := int(step["source"])
	var target := int(step["target"])
	var src_rect := board.cell_rect(source)
	var dst_rect := board.cell_rect(target)
	var side := src_rect.size.x
	if board.selected != source:
		_host.draw_rounded_cue_box(src_rect.grow(-side * 0.05), roundi(side * 0.22), cue_color, backing, 2.6 + 1.0 * pulse)
	_host.draw_rounded_cue_box(dst_rect.grow(-side * 0.04), roundi(side * 0.22), cue_color, backing, 3.0 + 1.4 * pulse)
	var start := src_rect.get_center()
	var end := dst_rect.get_center()
	var dir := (end - start).normalized()
	var arrow_start := start + dir * side * 0.31
	var arrow_end := end - dir * side * 0.31
	_host.draw_directional_arrow(arrow_start, arrow_end, cue_color, backing, maxf(3.0, side * 0.052), maxf(8.5, side * 0.145))
	if _host.animations_enabled():
		var t := fmod(_host.pulse_phase() / TAU, 1.0)
		var spark_pos := arrow_start.lerp(arrow_end, t)
		var ov := _host.cue_overlay()
		ov.draw_circle(spark_pos, maxf(4.0, side * 0.075), backing, true, -1, true)
		ov.draw_circle(spark_pos, maxf(2.8, side * 0.05), cue_color, true, -1, true)


func _draw_domino_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := _host.active_board as DominoWeaveBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var slot := int(step["slot"])
	var pair: Vector2i = step["pair"]
	var needs_vertical := bool(step["needs_vertical"])
	var dock := board.tray_rect(slot)
	var dst := board.cell_rect(pair.x).merge(board.cell_rect(pair.y))
	var side := board.cell_rect(0).size.x
	var selected_here := board.selected == slot

	if not selected_here:
		_host.draw_rounded_cue_box(dock.grow(-dock.size.y * 0.02), int(dock.size.y * 0.18), cue_color, backing, 2.8 + 1.2 * pulse)
		_host.draw_domino_target_frame(dst.grow(-1.0), side, Color(cue_color, 0.85), backing, 2.4)
		var start := Vector2(dock.get_center().x, dock.position.y - 2.0)
		if _host.step_index == 0:
			var end := Vector2(dst.position.x - 4.0, dst.get_center().y + side * 0.08)
			var ctrl := Vector2(dst.position.x - side * 0.72, lerpf(start.y, end.y, 0.55))
			_host.draw_curved_arrow(start, ctrl, end, cue_color, backing, 2.8, 9.0)
		else:
			var end := Vector2(dst.get_center().x, dst.end.y + 4.0)
			var dir := (end - start).normalized()
			if start.distance_to(end) > 24.0:
				_host.draw_directional_arrow(start + dir * 4.0, end - dir * 4.0, cue_color, backing, 2.8, 9.0)
	elif needs_vertical and not board.vertical:
		var ov := _host.cue_overlay()
		var center := dock.get_center()
		var radius := minf(dock.size.x, dock.size.y) * (0.34 + 0.04 * pulse)
		ov.draw_arc(center, radius, -PI * 0.75, PI * 0.55, 28, backing, 5.2, true)
		ov.draw_arc(center, radius, -PI * 0.75, PI * 0.55, 28, cue_color, 3.0, true)
		var tip := center + Vector2(cos(PI * 0.55), sin(PI * 0.55)) * radius
		var tangent := Vector2(-sin(PI * 0.55), cos(PI * 0.55))
		var back_dir := -tangent
		var wing := tangent.orthogonal()
		ov.draw_polyline([tip + (back_dir + wing * 0.8) * 8.0, tip, tip + (back_dir - wing * 0.8) * 8.0], backing, 4.8, true)
		ov.draw_polyline([tip + (back_dir + wing * 0.8) * 8.0, tip, tip + (back_dir - wing * 0.8) * 8.0], cue_color, 2.8, true)
		_host.draw_domino_target_frame(dst.grow(-1.0), side, Color(cue_color, 0.65), backing, 2.2)
	else:
		_host.draw_domino_target_frame(dst.grow(-1.0), side, cue_color, backing, 3.2 + 1.4 * pulse)
		_host.draw_domino_target_frame(dst.grow(3.0 + 3.5 * pulse), side, Color(cue_color, 0.68 - 0.38 * pulse), Color.TRANSPARENT, 2.0)
