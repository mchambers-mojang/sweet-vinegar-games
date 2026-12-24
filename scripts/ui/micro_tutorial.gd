class_name MicroTutorial
extends Control

## Formal interactive 1-board micro-tutorial mounting real game boards
## (SlitherlinkBoard, ChargeGridBoard, DominoWeaveBoard) with 3 guided moves.

signal step_changed(step_index: int, total_steps: int)
signal completed
signal skipped
signal closed(was_completed: bool)

const SCENE_PATH := "res://scenes/components/micro_tutorial.tscn"
const SUPPORTED_GAMES: Array[String] = ["slitherlink", "charge_grid", "domino_weave"]
const SETTINGS_SECTION := "tutorials"
const LAYER_NAME := "_MicroTutorialLayer"

const DominoClue := DominoWeaveSolver.Clue

var game_id: String = ""
var step_index: int = 0
var is_completed: bool = false
var mark_seen_on_close: bool = true
var settings_store: Object = null
var reduce_motion: bool = false

var active_board: Control = null
var active_logic: RefCounted = null
var steps: Array[Dictionary] = []
var last_nudge: String = ""

var _accent: Color = Color("83e9ee")
var _step_pills: Array[Panel] = []
var _pulse_phase: float = 0.0
var _nudge_pulse: float = 0.0
var _bold := MenuStyle.bold()
var _closing := false
var _last_layout_size := Vector2.ZERO


static func is_supported(p_game_id: String) -> bool:
	return p_game_id in SUPPORTED_GAMES


static func _seen_key(p_game_id: String) -> String:
	return "seen_" + p_game_id


static func _resolve_store(p_store: Object) -> Object:
	if p_store != null:
		return p_store
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("PlatformSettings")
	return null


static func has_seen(p_game_id: String, p_store: Object = null) -> bool:
	var store := _resolve_store(p_store)
	if store == null:
		return false
	return bool(store.get_section_value(SETTINGS_SECTION, _seen_key(p_game_id), false))


static func mark_seen(p_game_id: String, seen := true, p_store: Object = null) -> void:
	var store := _resolve_store(p_store)
	if store == null:
		return
	store.set_section_value(SETTINGS_SECTION, _seen_key(p_game_id), seen)


static func present(
	host: Node,
	p_game_id: String,
	on_finish: Callable = Callable(),
	p_mark_seen_on_close := true,
	p_store: Object = null
) -> MicroTutorial:
	if host == null or not is_instance_valid(host) or not is_supported(p_game_id):
		return null
	var existing_layer := host.get_node_or_null(LAYER_NAME)
	if existing_layer != null:
		for child in existing_layer.get_children():
			if child is MicroTutorial and not child.is_queued_for_deletion():
				return child as MicroTutorial
	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		push_error("MicroTutorial: failed to load scene %s" % SCENE_PATH)
		return null
	var layer := CanvasLayer.new()
	layer.name = LAYER_NAME
	layer.layer = 20
	var tutorial := packed.instantiate() as MicroTutorial
	tutorial.settings_store = p_store
	tutorial.mark_seen_on_close = p_mark_seen_on_close
	layer.add_child(tutorial)
	host.add_child(layer)
	tutorial.setup(p_game_id)
	tutorial.closed.connect(func(_was_completed: bool) -> void:
		if is_instance_valid(layer):
			layer.queue_free()
		if on_finish.is_valid():
			on_finish.call()
	, CONNECT_ONE_SHOT)
	tutorial.tree_exiting.connect(func() -> void:
		if is_instance_valid(layer) and not layer.is_queued_for_deletion():
			layer.queue_free()
	, CONNECT_ONE_SHOT)
	return tutorial


func _ready() -> void:
	%SkipButton.pressed.connect(skip_tutorial)
	%ReplayButton.pressed.connect(replay_tutorial)
	%StartPlayingButton.pressed.connect(finish_tutorial)
	%RotateButton.pressed.connect(_on_rotate_pressed)
	%CueOverlay.draw.connect(_draw_cue_overlay)
	%LayoutRoot.resized.connect(_schedule_layout)
	get_viewport().size_changed.connect(_on_viewport_resized)
	_apply_safe_margins()
	AppTheme.bind_theme_changed(self, _apply_theme)
	_schedule_layout()


func _exit_tree() -> void:
	var vp := get_viewport()
	if vp and vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.disconnect(_on_viewport_resized)


func _process(delta: float) -> void:
	if not visible:
		return
	var redraw_cue := false
	if _animations_enabled() and not is_completed and active_board != null:
		_pulse_phase = fmod(_pulse_phase + delta * 3.6, TAU)
		redraw_cue = true
	if _nudge_pulse > 0.0:
		_nudge_pulse = maxf(0.0, _nudge_pulse - delta * 2.5)
	if redraw_cue:
		%CueOverlay.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _closing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			skip_tutorial()
			return
		if game_id == "domino_weave" and not is_completed \
				and event.keycode == KEY_R and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed:
			var dboard := active_board as DominoWeaveBoard
			if dboard and dboard.can_turn():
				get_viewport().set_input_as_handled()
				dboard.turn()


func setup(p_game_id: String) -> bool:
	if not is_supported(p_game_id):
		push_warning("MicroTutorial: unsupported game_id '%s'" % p_game_id)
		return false
	game_id = p_game_id
	_closing = false
	var entry := GameRegistry.get_entry(game_id)
	var title_name := entry.title if entry else game_id.capitalize()
	%HeaderTitle.text = "%s · Quick Guide" % title_name
	if entry and entry.cover:
		%GameIcon.texture = entry.cover
		%GameIcon.visible = true
	else:
		%GameIcon.visible = false
	_build_tutorial()
	_apply_theme()
	_schedule_layout()
	return true


func replay_tutorial() -> void:
	if game_id.is_empty():
		return
	FeedbackManager.play_select()
	_build_tutorial()
	_apply_theme()
	_schedule_layout()


func skip_tutorial() -> void:
	if _closing:
		return
	_closing = true
	if mark_seen_on_close and not game_id.is_empty():
		mark_seen(game_id, true, settings_store)
	FeedbackManager.play_select()
	skipped.emit()
	closed.emit(false)
	queue_free()


func finish_tutorial() -> void:
	if _closing:
		return
	_closing = true
	if mark_seen_on_close and not game_id.is_empty():
		mark_seen(game_id, true, settings_store)
	FeedbackManager.play_select()
	closed.emit(is_completed)
	queue_free()


func _animations_enabled() -> bool:
	if reduce_motion:
		return false
	var store := _resolve_store(settings_store)
	if store != null and "particle_effects_enabled" in store:
		return bool(store.particle_effects_enabled)
	return PlatformSettings.particle_effects_enabled


func _clear_board() -> void:
	if active_board != null and is_instance_valid(active_board):
		active_board.queue_free()
	active_board = null
	active_logic = null


func _build_tutorial() -> void:
	_clear_board()
	steps.clear()
	step_index = 0
	is_completed = false
	last_nudge = ""
	_pulse_phase = 0.0
	%NudgeCard.visible = false
	%CompleteCard.visible = false
	%CoachCard.visible = true
	%SkipButton.visible = true
	%RotateButton.visible = game_id == "domino_weave"
	%MeterB.visible = false
	%StatusSecondary.visible = false

	match game_id:
		"slitherlink":
			_setup_slitherlink()
		"charge_grid":
			_setup_charge_grid()
		"domino_weave":
			_setup_domino_weave()

	_rebuild_step_pills()
	_update_step_ui()
	_update_status_strip()
	step_changed.emit(step_index, steps.size())


# ---------------------------------------------------------------------------
# Handcrafted 3-move real boards
# ---------------------------------------------------------------------------

static func _find_slitherlink_edge(model: SlitherlinkLogic, dot_a: int, dot_b: int) -> int:
	var lo := mini(dot_a, dot_b)
	var hi := maxi(dot_a, dot_b)
	for i in model.edges.size():
		if model.edges[i].x == lo and model.edges[i].y == hi:
			return i
	return -1


func _setup_slitherlink() -> void:
	var model := SlitherlinkLogic.new(0)  # 4×4 grid (5×5 dots, 40 edges)
	# Selected clues highlight the 3-clue corner, the adjacent 0, and the closing loop.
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
	var cross_pairs: Array[Vector2i] = [
		Vector2i(8, 13), Vector2i(12, 13),
	]
	var step_pairs: Array[Vector2i] = [
		Vector2i(13, 14),  # Move 1: complete the 3 clue in cell (3,1)
		Vector2i(13, 18),  # Move 2: continue from dot 13 (degree 2)
		Vector2i(17, 18),  # Move 3: close the single continuous loop
	]

	var start: Array[int] = []
	start.resize(model.edges.size())
	var answer: Array[int] = []
	answer.resize(model.edges.size())

	for pair in prefilled_pairs:
		var idx := _find_slitherlink_edge(model, pair.x, pair.y)
		start[idx] = SlitherlinkLogic.LINE
		answer[idx] = SlitherlinkLogic.LINE
	for pair in cross_pairs:
		var idx := _find_slitherlink_edge(model, pair.x, pair.y)
		start[idx] = SlitherlinkLogic.CROSS
	var target_edges: Array[int] = []
	for pair in step_pairs:
		var idx := _find_slitherlink_edge(model, pair.x, pair.y)
		answer[idx] = SlitherlinkLogic.LINE
		target_edges.append(idx)

	model.configure(0, start, answer)
	active_logic = model

	var board := SlitherlinkBoard.new()
	board.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	%BoardMount.add_child(board)
	board.setup(model)
	board.highlight = target_edges[0]
	board.move_requested.connect(_on_slitherlink_move_requested)
	board.notice_changed.connect(_on_slitherlink_notice_changed)
	active_board = board

	steps = [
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
	%CompleteBody.text = "You built one continuous loop matching every clue. Tap any edge twice if you want an optional X mark."
	%FooterHint.text = "Tap between two dots to draw a line."


func _setup_charge_grid() -> void:
	# 4×3 circuit: Battery A (-7) at 0, 4 at 1, 3 at 5, 5 at 7, Battery B (-5) at 11.
	var cells: Array[int] = [
		-7, 4, 0, 0,
		0, 3, 0, 5,
		0, 0, 0, -5,
	]
	var model := ChargeGridLogic.new(0, cells)
	active_logic = model

	var board := ChargeGridBoard.new()
	board.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	%BoardMount.add_child(board)
	board.setup(model)
	board.move_requested.connect(_on_charge_grid_move_requested)
	board.selection_changed.connect(_on_charge_grid_selection_changed)
	active_board = board

	%MeterB.visible = true
	%StatusSecondary.visible = true

	steps = [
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
	%CompleteBody.text = "Both batteries are full with no charge wasted. Merge leaves first so a dark square never strands a number."
	%FooterHint.text = "Drag along a wire, or tap a number then its neighbor."


func _setup_domino_weave() -> void:
	# Compact 8-square board on the 5×4 grid:
	#   Row 0: [1, 2] -> sum 7 (Move 1: 3|4 horizontal)
	#   Row 1: [6, 7] -> sum 5 (Move 3: 1|4 horizontal), [8] -> top of '='
	#   Row 2: [11, 12] -> sum 6 (pre-placed 2|4 anchor), [13] -> bottom of '=' (Move 2: 3|3 vertical)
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
	active_logic = model

	var board := DominoWeaveBoard.new()
	board.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	%BoardMount.add_child(board)
	board.setup(model)
	board.placement_requested.connect(_on_domino_placement_requested)
	board.selection_changed.connect(_on_domino_selection_changed)
	active_board = board

	steps = [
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
	%CompleteBody.text = "Every colored region matches its badge! Tiles can cross region borders, and tapping a selected tile turns it."
	%FooterHint.text = "Drag a tile, or tap to select then tap the board."
	_update_rotate_button()


# ---------------------------------------------------------------------------
# Guided move handlers (real board signals)
# ---------------------------------------------------------------------------

func _on_slitherlink_move_requested(index: int, value: int) -> void:
	if is_completed or step_index >= steps.size():
		return
	var step := steps[step_index]
	var model := active_logic as SlitherlinkLogic
	var board := active_board as SlitherlinkBoard
	if index == int(step["edge"]) and value == SlitherlinkLogic.LINE:
		if model.move(index, value):
			var mid := _slitherlink_edge_midpoint(index)
			_advance_step(mid)
			board.refresh(int(steps[step_index]["edge"]) if not is_completed else -1)
	elif index == int(step["edge"]):
		_show_nudge("Tap or left-click the pulsing edge to draw a line (not an X).")
	else:
		_show_nudge(str(step["nudge"]))


func _on_slitherlink_notice_changed() -> void:
	if is_completed:
		return
	var board := active_board as SlitherlinkBoard
	if board and not board.notice.is_empty():
		_show_nudge(board.notice)


func _on_charge_grid_move_requested(source: int, target: int) -> void:
	if is_completed or step_index >= steps.size():
		return
	var step := steps[step_index]
	var model := active_logic as ChargeGridLogic
	var board := active_board as ChargeGridBoard
	if source == int(step["source"]) and target == int(step["target"]):
		if model.move(source, target):
			var center := board.cell_rect(target).get_center()
			board.refresh(target)
			_advance_step(center)
	else:
		board.clear_selection()
		if step_index == 0 and source == 1 and target == 0:
			_show_nudge("Combine 3 onto 4 first — moving 4 early would leave 3 stranded behind a dark square!")
		elif step_index == 0 and source == 1 and target == 5:
			_show_nudge("Move 3 up onto 4 instead so the combined 7 stays next to Battery A.")
		else:
			_show_nudge(str(step["nudge"]))


func _on_charge_grid_selection_changed() -> void:
	if is_completed:
		return
	var board := active_board as ChargeGridBoard
	if board and not board.notice.is_empty():
		_show_nudge(board.notice)
	%CueOverlay.queue_redraw()


func _on_domino_placement_requested(slot: int, pair: Vector2i) -> void:
	if is_completed or step_index >= steps.size():
		return
	var step := steps[step_index]
	var model := active_logic as DominoWeaveLogic
	var board := active_board as DominoWeaveBoard
	var expected_slot := int(step["slot"])
	var expected_pair: Vector2i = step["pair"]
	var matches_pair := pair == expected_pair or pair == Vector2i(expected_pair.y, expected_pair.x)
	if slot == expected_slot and matches_pair:
		if model.move(slot, pair) >= 0:
			var center := board.cell_rect(expected_pair.x).merge(board.cell_rect(expected_pair.y)).get_center()
			board.select_tile(-1)
			_advance_step(center)
	else:
		if slot == 3:
			_show_nudge("Leave the 2|4 anchor in place — focus on the highlighted domino in the tray.")
		elif slot != expected_slot:
			_show_nudge("Use the highlighted domino in the tray for this move.")
		elif bool(step["needs_vertical"]) and absi(pair.x - pair.y) != DominoWeaveBoard.WIDTH:
			_show_nudge("Rotate 3|3 vertical first (tap Rotate or tap the selected tile) to fit the = region.")
		else:
			_show_nudge(str(step["nudge"]))
		if slot == expected_slot and model.placements[slot] == DominoWeaveLogic.IN_TRAY:
			var keep_vertical := board.vertical
			board.select_tile(slot)
			if keep_vertical:
				board.vertical = true
				board.queue_redraw()
		else:
			board.select_tile(-1)
		_update_rotate_button()


func _on_domino_selection_changed() -> void:
	_update_rotate_button()
	if not is_completed and step_index < steps.size():
		var board := active_board as DominoWeaveBoard
		var step := steps[step_index]
		if board and board.blocked_cell >= 0:
			if bool(step["needs_vertical"]) and not board.vertical:
				_show_nudge("No horizontal room there — tap Rotate (or tap 3|3 again) to turn it vertical.")
			else:
				_show_nudge("No room there — try the highlighted squares.")
	%CueOverlay.queue_redraw()


func _on_rotate_pressed() -> void:
	if is_completed:
		return
	var board := active_board as DominoWeaveBoard
	if board == null:
		return
	if board.selected < 0 and step_index < steps.size():
		board.select_tile(int(steps[step_index]["slot"]))
	if board.can_turn():
		board.turn()
	_update_rotate_button()
	%CueOverlay.queue_redraw()


func _update_rotate_button() -> void:
	if game_id != "domino_weave":
		%RotateButton.visible = false
		return
	%RotateButton.visible = not is_completed
	var board := active_board as DominoWeaveBoard
	if board == null or is_completed:
		%RotateButton.disabled = true
		return
	%RotateButton.disabled = false
	var emphasize := step_index < steps.size() and bool(steps[step_index]["needs_vertical"]) \
			and board.selected == int(steps[step_index]["slot"]) and not board.vertical
	_style_rotate_button(emphasize)


# ---------------------------------------------------------------------------
# Step progression, nudges & feedback
# ---------------------------------------------------------------------------

func _advance_step(effect_pos: Vector2) -> void:
	_clear_nudge()
	step_index += 1
	if step_index >= steps.size():
		is_completed = true
		FeedbackManager.play_win()
		FeedbackManager.vibrate_success()
		if _animations_enabled() and active_board != null:
			var ring_color := AppTheme.custom_color("text_secondary", _accent)
			EffectFactory.neon_ring(active_board, effect_pos, ring_color, 110.0, 0.45, 1.0)
			EffectFactory.neon_burst(active_board, effect_pos, ring_color, 14, 0.9)
		_show_completion()
		completed.emit()
	else:
		FeedbackManager.play_place()
		FeedbackManager.vibrate_light()
		if _animations_enabled() and active_board != null:
			var ring_color := AppTheme.custom_color("text_secondary", _accent)
			EffectFactory.neon_ring(active_board, effect_pos, ring_color, 54.0, 0.3, 0.7)
		_update_step_ui()
	_update_status_strip()
	_update_rotate_button()
	%CueOverlay.queue_redraw()
	step_changed.emit(step_index, steps.size())
	_schedule_layout()


func _show_nudge(message: String) -> void:
	if message.is_empty():
		return
	last_nudge = message
	_nudge_pulse = 1.0
	%NudgeLabel.text = "Tip: " + message
	%NudgeCard.visible = true
	FeedbackManager.play_select()
	FeedbackManager.vibrate_light()
	_schedule_layout()


func _clear_nudge() -> void:
	last_nudge = ""
	%NudgeCard.visible = false


func _show_completion() -> void:
	%CoachCard.visible = false
	%NudgeCard.visible = false
	%CompleteCard.visible = true
	%SkipButton.visible = false
	%RotateButton.visible = false
	%FooterHint.text = "Replay anytime from How to Play (?)."
	_update_step_pills()
	%StepCounter.text = "%d / %d ✓" % [steps.size(), steps.size()]
	%StartPlayingButton.grab_focus()


func _update_step_ui() -> void:
	if step_index >= steps.size():
		return
	var step := steps[step_index]
	%CoachStepTag.text = "MOVE %d OF %d" % [step_index + 1, steps.size()]
	%CoachInstruction.text = str(step["instruction"])
	%CoachWhy.text = str(step["why"])
	%StepCounter.text = "%d / %d" % [step_index + 1, steps.size()]
	_update_step_pills()


func _update_status_strip() -> void:
	match game_id:
		"slitherlink":
			var model := active_logic as SlitherlinkLogic
			if model:
				var p := model.progress()
				%StatusPrimary.text = "Clues  %d / %d" % [p.x, p.y]
				%MeterA.max_value = maxf(1.0, float(p.y))
				%MeterA.value = float(p.x)
				%MeterA.visible = true
				%StatusSecondary.visible = false
				%MeterB.visible = false
		"charge_grid":
			var model := active_logic as ChargeGridLogic
			if model:
				var goal_a := -model.initial[0]
				var goal_b := -model.initial[-1]
				var fill_a := goal_a + model.values[0]
				var fill_b := goal_b + model.values[-1]
				%StatusPrimary.text = "A  %d / %d" % [fill_a, goal_a]
				%MeterA.max_value = maxf(1.0, float(goal_a))
				%MeterA.value = float(fill_a)
				%MeterA.visible = true
				%StatusSecondary.text = "B  %d / %d" % [fill_b, goal_b]
				%StatusSecondary.visible = true
				%MeterB.max_value = maxf(1.0, float(goal_b))
				%MeterB.value = float(fill_b)
				%MeterB.visible = true
		"domino_weave":
			var model := active_logic as DominoWeaveLogic
			if model:
				%StatusPrimary.text = "Tiles  %d / %d" % [model.placed_count, model.pieces.size()]
				%MeterA.max_value = maxf(1.0, float(model.pieces.size()))
				%MeterA.value = float(model.placed_count)
				%MeterA.visible = true
				%StatusSecondary.text = "Clues  %d / %d" % [model.matched_count, model.clue_count]
				%StatusSecondary.visible = true
				%MeterB.visible = false


func _rebuild_step_pills() -> void:
	for child in %StepPills.get_children():
		child.queue_free()
	_step_pills.clear()
	for i in steps.size():
		var pill := Panel.new()
		pill.custom_minimum_size = Vector2(26, 7)
		pill.size_flags_vertical = SIZE_SHRINK_CENTER
		pill.mouse_filter = MOUSE_FILTER_IGNORE
		%StepPills.add_child(pill)
		_step_pills.append(pill)
	_update_step_pills()


func _update_step_pills() -> void:
	var bg := MenuStyle.background()
	var ink := _ensure_contrast(MenuStyle.ink(), bg, 4.5)
	var accent := _readable_accent(bg)
	for i in _step_pills.size():
		var pill := _step_pills[i]
		var done := is_completed or i < step_index
		var current := not is_completed and i == step_index
		pill.custom_minimum_size = Vector2(34 if current else 22, 8 if current else 7)
		var fill := accent if done or current else Color(ink, 0.22)
		var border := Color(ink, 0.85) if current else Color.TRANSPARENT
		var box := MenuStyle.panel(fill, 4, border)
		if current:
			box.set_border_width_all(1)
		pill.add_theme_stylebox_override("panel", box)


# ---------------------------------------------------------------------------
# Pulsing target cue overlay (real board coordinates only)
# ---------------------------------------------------------------------------

func _slitherlink_dot_pos(dot: int) -> Vector2:
	var board := active_board as SlitherlinkBoard
	var model := active_logic as SlitherlinkLogic
	if board == null or model == null:
		return Vector2.ZERO
	var grid := board.grid_rect()
	var step := grid.size.x / float(model.size + 1)
	var width := model.size + 1
	return grid.position + Vector2(dot % width + 0.5, dot / width + 0.5) * step


func _slitherlink_edge_midpoint(edge_idx: int) -> Vector2:
	var model := active_logic as SlitherlinkLogic
	if model == null or edge_idx < 0 or edge_idx >= model.edges.size():
		return Vector2.ZERO
	var pair := model.edges[edge_idx]
	return (_slitherlink_dot_pos(pair.x) + _slitherlink_dot_pos(pair.y)) * 0.5


func _draw_cue_overlay() -> void:
	if is_completed or active_board == null or step_index >= steps.size():
		return
	var pulse := 0.5 + 0.5 * sin(_pulse_phase) if _animations_enabled() else 0.78
	var cue_color := _cue_highlight_color()
	var backing := Color(0.03, 0.05, 0.12, 0.86) if AppTheme.is_dark or not AppTheme.palette.is_custom() else Color(1.0, 1.0, 1.0, 0.9)

	match game_id:
		"slitherlink":
			_draw_slitherlink_cue(steps[step_index], pulse, cue_color, backing)
		"charge_grid":
			_draw_charge_grid_cue(steps[step_index], pulse, cue_color, backing)
		"domino_weave":
			_draw_domino_cue(steps[step_index], pulse, cue_color, backing)


func _draw_slitherlink_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := active_board as SlitherlinkBoard
	var model := active_logic as SlitherlinkLogic
	if board == null or model == null:
		return
	var grid := board.grid_rect()
	if grid.size.x < 10.0:
		return
	var cell_step := grid.size.x / float(model.size + 1)
	var pair: Vector2i = step["dots"]
	var a := _slitherlink_dot_pos(pair.x)
	var b := _slitherlink_dot_pos(pair.y)
	var mid := (a + b) * 0.5

	# Soft halo + crisp glowing target edge guide
	%CueOverlay.draw_line(a, b, Color(cue_color, 0.28 + 0.22 * pulse), maxf(cell_step * 0.24, 9.0), true)
	%CueOverlay.draw_line(a, b, backing, maxf(cell_step * 0.13, 5.0), true)
	%CueOverlay.draw_line(a, b, cue_color, maxf(cell_step * 0.085, 3.2), true)

	# Concentric pulsing target rings at the edge midpoint
	var r_inner := maxf(cell_step * 0.16, 7.0)
	var r_outer := r_inner + (4.0 + 7.0 * pulse)
	%CueOverlay.draw_arc(mid, r_inner, 0.0, TAU, 32, backing, 4.2, true)
	%CueOverlay.draw_arc(mid, r_inner, 0.0, TAU, 32, cue_color, 2.6, true)
	%CueOverlay.draw_arc(mid, r_outer, 0.0, TAU, 32, Color(cue_color, 0.75 - 0.45 * pulse), 2.2, true)


func _draw_charge_grid_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := active_board as ChargeGridBoard
	if board == null or board.grid_rect().size.x < 10.0:
		return
	var source := int(step["source"])
	var target := int(step["target"])
	var src_rect := board.cell_rect(source)
	var dst_rect := board.cell_rect(target)
	var side := src_rect.size.x
	var selected_source := board.selected == source

	# Outline source (if not yet picked) and target cell
	if not selected_source:
		_draw_rounded_cue_box(src_rect.grow(-side * 0.05), roundi(side * 0.22), cue_color, backing, 2.6 + 1.0 * pulse)
	_draw_rounded_cue_box(dst_rect.grow(-side * 0.04), roundi(side * 0.22), cue_color, backing, 3.0 + 1.4 * pulse)

	# Directional flow arrow centered cleanly over the connecting wire
	var start := src_rect.get_center()
	var end := dst_rect.get_center()
	var dir := (end - start).normalized()
	var arrow_start := start + dir * side * 0.31
	var arrow_end := end - dir * side * 0.31
	_draw_directional_arrow(arrow_start, arrow_end, cue_color, backing, maxf(3.0, side * 0.052), maxf(8.5, side * 0.145))

	# Traveling spark along the wire when motion is enabled
	if _animations_enabled():
		var t := fmod(_pulse_phase / TAU, 1.0)
		var spark_pos := arrow_start.lerp(arrow_end, t)
		%CueOverlay.draw_circle(spark_pos, maxf(4.0, side * 0.075), backing, true, -1, true)
		%CueOverlay.draw_circle(spark_pos, maxf(2.8, side * 0.05), cue_color, true, -1, true)


func _draw_domino_cue(step: Dictionary, pulse: float, cue_color: Color, backing: Color) -> void:
	var board := active_board as DominoWeaveBoard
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
		# Highlight target domino in the tray + badge-safe target outline on the board
		_draw_rounded_cue_box(dock.grow(-dock.size.y * 0.02), int(dock.size.y * 0.18), cue_color, backing, 2.8 + 1.2 * pulse)
		_draw_domino_target_frame(dst.grow(-1.0), side, Color(cue_color, 0.85), backing, 2.4)
		var start := Vector2(dock.get_center().x, dock.position.y - 2.0)
		if step_index == 0:
			# Curve cleanly along the left void column so the arrow never crosses middle tiles
			var end := Vector2(dst.position.x - 4.0, dst.get_center().y + side * 0.08)
			var ctrl := Vector2(dst.position.x - side * 0.72, lerpf(start.y, end.y, 0.55))
			_draw_curved_arrow(start, ctrl, end, cue_color, backing, 2.8, 9.0)
		else:
			var end := Vector2(dst.get_center().x, dst.end.y + 4.0)
			var dir := (end - start).normalized()
			if start.distance_to(end) > 24.0:
				_draw_directional_arrow(start + dir * 4.0, end - dir * 4.0, cue_color, backing, 2.8, 9.0)
	elif needs_vertical and not board.vertical:
		# Cue the player to rotate the selected domino vertical
		var center := dock.get_center()
		var radius := minf(dock.size.x, dock.size.y) * (0.34 + 0.04 * pulse)
		%CueOverlay.draw_arc(center, radius, -PI * 0.75, PI * 0.55, 28, backing, 5.2, true)
		%CueOverlay.draw_arc(center, radius, -PI * 0.75, PI * 0.55, 28, cue_color, 3.0, true)
		var tip := center + Vector2(cos(PI * 0.55), sin(PI * 0.55)) * radius
		var tangent := Vector2(-sin(PI * 0.55), cos(PI * 0.55))
		var back_dir := -tangent
		var wing := tangent.orthogonal()
		%CueOverlay.draw_polyline([tip + (back_dir + wing * 0.8) * 8.0, tip, tip + (back_dir - wing * 0.8) * 8.0],
				backing, 4.8, true)
		%CueOverlay.draw_polyline([tip + (back_dir + wing * 0.8) * 8.0, tip, tip + (back_dir - wing * 0.8) * 8.0],
				cue_color, 2.8, true)
		_draw_domino_target_frame(dst.grow(-1.0), side, Color(cue_color, 0.65), backing, 2.2)
	else:
		# Selected & oriented: pulse destination pair brightly without covering its clue badge
		_draw_domino_target_frame(dst.grow(-1.0), side, cue_color, backing, 3.2 + 1.4 * pulse)
		_draw_domino_target_frame(dst.grow(3.0 + 3.5 * pulse), side, Color(cue_color, 0.68 - 0.38 * pulse), Color.TRANSPARENT, 2.0)


func _draw_domino_target_frame(rect: Rect2, side: float, color: Color, backing: Color, width: float) -> void:
	# Leave the top-left badge notch clear so region badges (7, =, 5) remain unobstructed.
	var notch_x := minf(rect.size.x * 0.45, side * 0.48)
	var notch_y := minf(rect.size.y * 0.36, side * 0.28)
	var pts := PackedVector2Array([
		Vector2(rect.position.x + notch_x, rect.position.y),
		Vector2(rect.end.x, rect.position.y),
		Vector2(rect.end.x, rect.end.y),
		Vector2(rect.position.x, rect.end.y),
		Vector2(rect.position.x, rect.position.y + notch_y),
	])
	if backing.a > 0.0:
		%CueOverlay.draw_polyline(pts, backing, width + 2.4, true)
	%CueOverlay.draw_polyline(pts, color, width, true)


func _draw_curved_arrow(start: Vector2, ctrl: Vector2, end: Vector2, color: Color, backing: Color, width: float, head_len: float) -> void:
	var pts := PackedVector2Array()
	var segments := 18
	for i in segments + 1:
		var t := float(i) / float(segments)
		var omt := 1.0 - t
		pts.append(omt * omt * start + 2.0 * omt * t * ctrl + t * t * end)
	var dir := (end - pts[segments - 1]).normalized()
	var ortho := dir.orthogonal()
	var wing_a := end - dir * head_len + ortho * head_len * 0.65
	var wing_b := end - dir * head_len - ortho * head_len * 0.65
	%CueOverlay.draw_polyline(pts, backing, width + 2.4, true)
	%CueOverlay.draw_polyline([wing_a, end, wing_b], backing, width + 2.4, true)
	%CueOverlay.draw_polyline(pts, color, width, true)
	%CueOverlay.draw_polyline([wing_a, end, wing_b], color, width, true)


func _draw_rounded_cue_box(rect: Rect2, radius: int, color: Color, backing: Color, width: float) -> void:
	var back_box := MenuStyle.panel(Color.TRANSPARENT, radius + 1, backing)
	back_box.set_border_width_all(maxi(2, roundi(width + 2.2)))
	%CueOverlay.draw_style_box(back_box, rect)
	var fg_box := MenuStyle.panel(Color.TRANSPARENT, radius, color)
	fg_box.set_border_width_all(maxi(2, roundi(width)))
	%CueOverlay.draw_style_box(fg_box, rect)


func _draw_directional_arrow(start: Vector2, end: Vector2, color: Color, backing: Color, width: float, head_len: float) -> void:
	var dir := (end - start).normalized()
	var ortho := dir.orthogonal()
	var wing_a := end - dir * head_len + ortho * head_len * 0.65
	var wing_b := end - dir * head_len - ortho * head_len * 0.65
	%CueOverlay.draw_line(start, end, backing, width + 2.4, true)
	%CueOverlay.draw_polyline([wing_a, end, wing_b], backing, width + 2.4, true)
	%CueOverlay.draw_line(start, end, color, width, true)
	%CueOverlay.draw_polyline([wing_a, end, wing_b], color, width, true)


# ---------------------------------------------------------------------------
# Responsive layout (390×844 portrait & 1280×844 desktop)
# ---------------------------------------------------------------------------

func _on_viewport_resized() -> void:
	_apply_safe_margins()
	_schedule_layout()


func _apply_safe_margins() -> void:
	var insets := SafeAreaManager.get_insets()
	%SafeMargin.add_theme_constant_override("margin_left", maxi(16, int(insets["left"])))
	%SafeMargin.add_theme_constant_override("margin_right", maxi(16, int(insets["right"])))
	%SafeMargin.add_theme_constant_override("margin_top", maxi(14, int(insets["top"])))
	%SafeMargin.add_theme_constant_override("margin_bottom", maxi(14, int(insets["bottom"])))


func _schedule_layout() -> void:
	_layout_children()
	_layout_children.call_deferred()


func _board_aspect_ratio() -> float:
	match game_id:
		"charge_grid":
			return 0.78
		"domino_weave":
			return DominoWeaveBoard.BOARD_RATIO
		_:
			return 1.0


func _layout_children() -> void:
	if not is_node_ready():
		return
	var area: Vector2 = %LayoutRoot.size
	if area.x < 40.0 or area.y < 40.0:
		return
	_last_layout_size = area
	var ratio := _board_aspect_ratio()
	var wide := area.x > area.y and area.x >= 760.0

	if wide:
		var total_w := minf(area.x, 1080.0)
		var col_gap := 32.0
		var side_w := clampf(total_w * 0.39, 340.0, 430.0)
		var max_board_w := total_w - side_w - col_gap
		var max_board_h := maxf(240.0, area.y - 16.0)
		var board_w := minf(max_board_w, max_board_h / ratio)
		var board_h := board_w * ratio
		var block_w := board_w + col_gap + side_w
		var left_x := (area.x - block_w) * 0.5
		var right_x := left_x + board_w + col_gap

		%BoardFrame.position = Vector2(left_x, (area.y - board_h) * 0.5)
		%BoardFrame.size = Vector2(board_w, board_h)

		var gap := 12.0
		var top_h := _measure_height(%TopBar, side_w)
		var status_h := _measure_height(%StatusStrip, side_w)
		var coach_h := _measure_height(%CoachPanel, side_w)
		var footer_h := _measure_height(%FooterBar, side_w)
		var side_total := top_h + status_h + coach_h + footer_h + gap * 3.0
		var y := maxf(0.0, (area.y - side_total) * 0.5)

		_place(%TopBar, right_x, y, side_w, top_h)
		y += top_h + gap
		_place(%StatusStrip, right_x, y, side_w, status_h)
		y += status_h + gap
		_place(%CoachPanel, right_x, y, side_w, coach_h)
		y += coach_h + gap
		_place(%FooterBar, right_x, y, side_w, footer_h)
	else:
		var col_w := minf(area.x, 460.0)
		var col_x := (area.x - col_w) * 0.5
		var gap := 8.0
		var top_h := _measure_height(%TopBar, col_w)
		var coach_h := _measure_height(%CoachPanel, col_w)
		var status_h := _measure_height(%StatusStrip, col_w)
		var footer_h := _measure_height(%FooterBar, col_w)

		var avail_board_h := maxf(180.0, area.y - top_h - coach_h - status_h - footer_h - gap * 4.0)
		var board_w := minf(col_w, avail_board_h / ratio)
		var board_h := board_w * ratio
		var total_h := top_h + coach_h + status_h + board_h + footer_h + gap * 4.0
		var y := maxf(0.0, (area.y - total_h) * 0.5)

		_place(%TopBar, col_x, y, col_w, top_h)
		y += top_h + gap
		_place(%CoachPanel, col_x, y, col_w, coach_h)
		y += coach_h + gap
		_place(%StatusStrip, col_x, y, col_w, status_h)
		y += status_h + gap
		_place(%BoardFrame, (area.x - board_w) * 0.5, y, board_w, board_h)
		y += board_h + gap
		_place(%FooterBar, col_x, y, col_w, footer_h)

	%CueOverlay.queue_redraw()


func _measure_height(ctrl: Control, width: float) -> float:
	ctrl.size.x = width
	return ctrl.get_combined_minimum_size().y


func _place(ctrl: Control, x: float, y: float, w: float, h: float) -> void:
	ctrl.position = Vector2(x, y)
	ctrl.size = Vector2(w, h)


# ---------------------------------------------------------------------------
# Live theming & WCAG >= 4.5:1 contrast across all palettes
# ---------------------------------------------------------------------------

static func _ensure_contrast(fg: Color, bg: Color, min_ratio := 4.5) -> Color:
	var clean_fg := fg.clamp()
	var clean_bg := bg.clamp()
	if ThemePalette.contrast_ratio(clean_fg, clean_bg) >= min_ratio:
		return clean_fg
	var white := Color.WHITE
	var dark := Color("0b1220")
	return white if ThemePalette.contrast_ratio(white, clean_bg) >= ThemePalette.contrast_ratio(dark, clean_bg) else dark


func _readable_accent(surface: Color) -> Color:
	var entry := GameRegistry.get_entry(game_id)
	var base := MenuStyle.game_accent(entry)
	if AppTheme.palette.is_custom():
		base = AppTheme.get_color("text_secondary").clamp()
	return _ensure_contrast(base, surface, 4.5)


func _cue_highlight_color() -> Color:
	var base := AppTheme.custom_color("text_secondary", Color("ffda83"))
	if not AppTheme.is_dark and AppTheme.palette.is_custom():
		base = _ensure_contrast(base, AppTheme.get_color("cell_background").clamp(), 4.5)
	return base


func _apply_theme() -> void:
	if not is_node_ready():
		return
	var entry := GameRegistry.get_entry(game_id)
	_accent = MenuStyle.game_accent(entry)
	var bg := MenuStyle.background().clamp()
	var tint := MenuStyle.content_tint()

	# Tint chrome containers (never the real GlassBoard, which tints itself).
	%TopBar.modulate = tint
	%CoachPanel.modulate = tint
	%StatusStrip.modulate = tint
	%FooterBar.modulate = tint
	%CueOverlay.modulate = tint

	%Backdrop.color = bg
	var ink := _ensure_contrast(MenuStyle.ink(), bg, 4.5)
	var muted := _ensure_contrast(MenuStyle.muted(), bg, 4.5)
	var accent := _readable_accent(bg)

	# Top bar
	%HeaderTitle.add_theme_color_override("font_color", ink)
	%StepCounter.add_theme_color_override("font_color", accent)
	var skip_fill := Color(ink, 0.08)
	var skip_surface := bg.blend(skip_fill)
	var skip_text := _ensure_contrast(ink, skip_surface, 4.5)
	MenuStyle.button(%SkipButton, skip_text, skip_fill, Color(ink, 0.24), 14)

	# Coach card
	var card_fill := Color(ink, 0.07) if AppTheme.is_dark else Color(bg.darkened(0.05), 1.0)
	var card_surface := bg.blend(card_fill)
	var coach_box := MenuStyle.panel(card_fill, 16, Color(accent, 0.48))
	coach_box.set_content_margin_all(12)
	coach_box.content_margin_left = 14
	coach_box.content_margin_right = 14
	%CoachCard.add_theme_stylebox_override("panel", coach_box)
	%CoachStepTag.add_theme_color_override("font_color", _ensure_contrast(accent, card_surface, 4.5))
	%CoachInstruction.add_theme_color_override("font_color", _ensure_contrast(ink, card_surface, 4.5))
	%CoachWhy.add_theme_color_override("font_color", _ensure_contrast(muted, card_surface, 4.5))

	# Nudge card
	var warn := AppTheme.custom_color("text_error", Color("ff848d")).clamp()
	var nudge_fill := Color(warn, 0.14)
	var nudge_surface := bg.blend(nudge_fill)
	var nudge_box := MenuStyle.panel(nudge_fill, 12, Color(warn, 0.55))
	nudge_box.content_margin_left = 12
	nudge_box.content_margin_right = 12
	nudge_box.content_margin_top = 8
	nudge_box.content_margin_bottom = 8
	%NudgeCard.add_theme_stylebox_override("panel", nudge_box)
	%NudgeLabel.add_theme_color_override("font_color", _ensure_contrast(ink, nudge_surface, 4.5))

	# Completion card
	var done_fill := Color(accent, 0.13)
	var done_surface := bg.blend(done_fill)
	var done_box := MenuStyle.panel(done_fill, 18, Color(accent, 0.65))
	done_box.set_content_margin_all(14)
	%CompleteCard.add_theme_stylebox_override("panel", done_box)
	%CompleteTitle.add_theme_color_override("font_color", _ensure_contrast(ink, done_surface, 4.5))
	%CompleteBody.add_theme_color_override("font_color", _ensure_contrast(muted, done_surface, 4.5))

	var primary_fill := _accent.clamp()
	if AppTheme.palette.is_custom():
		primary_fill = AppTheme.get_color("text_primary").clamp()
	var primary_ink := _ensure_contrast(MenuStyle.on_accent(primary_fill), primary_fill, 4.5)
	MenuStyle.button(%StartPlayingButton, primary_ink, primary_fill, Color.TRANSPARENT, 14)
	%StartPlayingButton.self_modulate = Color(0.84, 0.84, 0.84) if MenuStyle.neon() else Color.WHITE
	%StartPlayingButton.add_theme_font_override("font", _bold)

	var replay_fill := Color(ink, 0.08)
	var replay_surface := done_surface.blend(replay_fill)
	var replay_ink := _ensure_contrast(ink, replay_surface, 4.5)
	MenuStyle.button(%ReplayButton, replay_ink, replay_fill, Color(ink, 0.28), 14)

	# Status strip
	var strip_fill := Color(ink, 0.06) if AppTheme.is_dark else Color(bg.darkened(0.04), 1.0)
	var strip_surface := bg.blend(strip_fill)
	var strip_box := MenuStyle.panel(strip_fill, 12, Color(ink, 0.16))
	strip_box.content_margin_left = 12
	strip_box.content_margin_right = 12
	strip_box.content_margin_top = 7
	strip_box.content_margin_bottom = 7
	%StatusStrip.add_theme_stylebox_override("panel", strip_box)

	var track_color := Color(ink, 0.2)
	var meter_a_color := accent
	var meter_b_color := accent
	if game_id == "charge_grid":
		meter_a_color = _ensure_contrast(ChargeGridBoard.battery_color(true), strip_surface, 4.5)
		meter_b_color = _ensure_contrast(ChargeGridBoard.battery_color(false), strip_surface, 4.5)
		%StatusPrimary.add_theme_color_override("font_color", meter_a_color)
		%StatusSecondary.add_theme_color_override("font_color", meter_b_color)
	else:
		%StatusPrimary.add_theme_color_override("font_color", _ensure_contrast(ink, strip_surface, 4.5))
		%StatusSecondary.add_theme_color_override("font_color", _ensure_contrast(accent, strip_surface, 4.5))
	%MeterA.add_theme_stylebox_override("background", MenuStyle.panel(track_color, 3))
	%MeterA.add_theme_stylebox_override("fill", MenuStyle.panel(meter_a_color, 3))
	%MeterB.add_theme_stylebox_override("background", MenuStyle.panel(track_color, 3))
	%MeterB.add_theme_stylebox_override("fill", MenuStyle.panel(meter_b_color, 3))

	# Footer hint & Rotate button
	%FooterHint.add_theme_color_override("font_color", muted)
	_update_rotate_button()
	_update_step_pills()
	%CueOverlay.queue_redraw()


func _style_rotate_button(emphasize: bool) -> void:
	var bg := MenuStyle.background().clamp()
	var ink := _ensure_contrast(MenuStyle.ink(), bg, 4.5)
	var accent := _readable_accent(bg)
	var fill := Color(accent, 0.22) if emphasize else Color(ink, 0.08)
	var border := accent if emphasize else Color(ink, 0.24)
	var surface := bg.blend(fill)
	var label_color := _ensure_contrast(accent if emphasize else ink, surface, 4.5)
	%RotateButton.expand_icon = true
	%RotateButton.alignment = HORIZONTAL_ALIGNMENT_LEFT
	%RotateButton.add_theme_constant_override("icon_max_width", 20)
	%RotateButton.add_theme_constant_override("h_separation", 8)
	MenuStyle.button(%RotateButton, label_color, fill, border, 14)
	if emphasize:
		var box := %RotateButton.get_theme_stylebox("normal") as StyleBoxFlat
		if box:
			box.set_border_width_all(2)
	if not %RotateButton.resized.is_connected(_center_rotate_button):
		%RotateButton.resized.connect(_center_rotate_button)
	_center_rotate_button()


func _center_rotate_button() -> void:
	var btn: Button = %RotateButton
	var font := btn.get_theme_font("font")
	var font_size := btn.get_theme_font_size("font_size")
	var width := font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	width += btn.get_theme_constant("icon_max_width") + btn.get_theme_constant("h_separation")
	var margin := maxf(10.0, floorf((btn.size.x - width) * 0.5))
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var box := btn.get_theme_stylebox(state) as StyleBoxFlat
		if box:
			box.content_margin_left = margin
