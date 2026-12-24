class_name DominoWeaveLogic
extends RefCounted

const Solver := preload("res://scripts/domino_weave/domino_weave_solver.gd")
const Clue := Solver.Clue
const MIN_TILES := 8
const MAX_TILES := 12
const MIN_SAVED_TILES := 6
const IN_TRAY := Vector2i(-1, -1)

var board: int
var pieces: Array[Vector2i]
var clues: Array[Clue]
var steps: Array[Dictionary]
var placements: Array[Vector2i] = []
var owner := PackedInt32Array()
var pips := PackedInt32Array()
var region := PackedInt32Array()
var states := PackedInt32Array()
var placed_count := 0
var clue_count := 0
var matched_count := 0
var has_conflict := false
var is_completed := false
var history := UndoStack.new()
var hints_used := 0
var hint_text := ""
var hint_cell := -1


func _init(mask: int, tray: Array[Vector2i], regions: Array[Clue], proof: Array[Dictionary]) -> void:
	board = mask
	pieces = tray
	clues = regions
	steps = proof
	placements.resize(pieces.size())
	placements.fill(IN_TRAY)
	var area := Solver.WIDTH * Solver.rows(pieces.size())
	owner.resize(area)
	pips.resize(area)
	region.resize(area)
	region.fill(-1)
	states.resize(clues.size())
	for i in clues.size():
		if clues[i].kind != "free":
			clue_count += 1
		for cell in clues[i].cells:
			region[cell] = i
	_refresh()


func _refresh() -> void:
	placed_count = 0
	owner.fill(-1)
	pips.fill(-1)
	for slot in pieces.size():
		var pair := placements[slot]
		if pair == IN_TRAY:
			continue
		placed_count += 1
		owner[pair.x] = slot
		owner[pair.y] = slot
		pips[pair.x] = pieces[slot].x
		pips[pair.y] = pieces[slot].y
	matched_count = 0
	has_conflict = false
	for i in clues.size():
		states[i] = clues[i].status(pips)
		if states[i] == Clue.CONFLICT:
			has_conflict = true
		elif states[i] == Clue.MATCHED and clues[i].kind != "free":
			matched_count += 1
	is_completed = placed_count == pieces.size() and matched_count == clue_count


func available(cell: int, slot: int) -> bool:
	return cell >= 0 and cell < region.size() and region[cell] >= 0 \
			and (owner[cell] == -1 or owner[cell] == slot)


func fits(slot: int, pair: Vector2i) -> bool:
	return slot >= 0 and slot < pieces.size() and available(pair.x, slot) and available(pair.y, slot) \
			and (Solver.neighbors(1 << pair.x) & (1 << pair.y)) != 0


func _canonical(slot: int, pair: Vector2i) -> Vector2i:
	if pieces[slot].x == pieces[slot].y and pair.x > pair.y:
		return Vector2i(pair.y, pair.x)
	return pair


## A relocation, including a flip in place, is one edit. Allow clue conflicts
## while experimenting, but never overlap tiles or occupy a missing square.
func move(slot: int, pair: Vector2i) -> int:
	if is_completed or slot < 0 or slot >= pieces.size():
		return -1
	pair = _canonical(slot, pair)
	var before := placements[slot]
	if before == pair or not apply_placement(slot, pair):
		return -1
	history.push({"slot": slot, "before": before, "after": pair})
	return slot


func apply_placement(slot: int, pair: Vector2i) -> bool:
	if slot < 0 or slot >= pieces.size() or (pair != IN_TRAY and not fits(slot, pair)):
		return false
	placements[slot] = _canonical(slot, pair)
	_refresh()
	return true


func undo() -> int:
	if is_completed or not history.can_undo():
		return -1
	var entry := history.undo()
	apply_placement(entry.slot, entry.before)
	return entry.slot


func redo() -> int:
	if is_completed or not history.can_redo():
		return -1
	var entry := history.redo()
	apply_placement(entry.slot, entry.after)
	return entry.slot


func use_hint() -> int:
	if is_completed:
		return -1
	hint_cell = -1
	# Only extend the proof once every placed tile agrees with it.
	for step in steps:
		if placements[step.slot] != IN_TRAY and placements[step.slot] != step.cells:
			hints_used += 1
			hint_text = "Returned a misplaced tile to the tray."
			return move(step.slot, IN_TRAY)
	for step in steps:
		if placements[step.slot] == IN_TRAY:
			hints_used += 1
			if step.required < Solver.AREA:
				hint_cell = step.required
			match step.rank:
				Solver.RANK_SQUARE: hint_text = "Only this tile fits the highlighted square."
				Solver.RANK_TILE: hint_text = "This tile has just one possible position."
				Solver.RANK_ISLAND: hint_text = "Other fits would strand an odd number of squares."
				Solver.RANK_CHAIN: hint_text = "Other fits force a dead end within a few moves."
			return move(step.slot, step.cells)
	return -1


func board_state() -> Dictionary:
	var tray := []
	var pairs := []
	var regions := []
	for tile in pieces:
		tray.append([tile.x, tile.y])
	for pair in placements:
		pairs.append([pair.x, pair.y])
	for clue in clues:
		regions.append({"cells": clue.cells.duplicate(), "kind": clue.kind, "target": clue.target})
	return {"size": pieces.size(), "pieces": tray, "placements": pairs, "clues": regions}


func serialize() -> Dictionary:
	var data := board_state()
	data["hints_used"] = hints_used
	data["undo"] = history.get_undo_entries().duplicate(true)
	data["redo"] = history.get_redo_entries().duplicate(true)
	return data


## Replays pass through JSON, which decodes integers as floats.
static func in_range(value: Variant, low: int, high: int) -> bool:
	return (value is int or (value is float and is_finite(value) and value == floorf(value))) \
			and value >= low and value <= high


static func _valid_pair(value: Variant, low: int, high: int) -> bool:
	return value is Array and value.size() == 2 and in_range(value[0], low, high) \
			and in_range(value[1], low, high)


static func from_board_state(data: Dictionary) -> DominoWeaveLogic:
	if not in_range(data.get("size"), MIN_SAVED_TILES, MAX_TILES):
		return null
	var n := int(data["size"])
	var area := Solver.WIDTH * Solver.rows(n)
	for key in ["pieces", "placements"]:
		if not data.get(key) is Array or data[key].size() != n:
			return null
	var tray: Array[Vector2i] = []
	for tile in data.pieces:
		if not _valid_pair(tile, 0, 6) or tile[0] > tile[1]:
			return null
		var piece := Vector2i(tile[0], tile[1])
		if piece in tray:
			return null
		tray.append(piece)
	if not data.get("clues") is Array or data.clues.size() > 2 * n:
		return null
	var regions: Array[Clue] = []
	var mask := 0
	var count := 0
	for raw in data.clues:
		if not raw is Dictionary or not raw.get("cells") is Array or raw.cells.is_empty() \
				or raw.cells.size() > 3 or raw.get("kind") not in Clue.KINDS \
				or not in_range(raw.get("target"), 0, 6 * raw.cells.size()):
			return null
		var cells: Array[int] = []
		var group := 0
		for cell in raw.cells:
			if not in_range(cell, 0, area - 1) or mask & (1 << int(cell)):
				return null
			group |= 1 << int(cell)
			mask |= 1 << int(cell)
			cells.append(int(cell))
		if Solver.component(group) != group:
			return null
		count += cells.size()
		regions.append(Clue.new(cells, raw.kind, int(raw.target)))
	if count != n * 2 or Solver.component(mask) != mask:
		return null
	# Rebuild the forced-move proof from the clues, never a stored answer.
	var proof := Solver.new(mask, tray).deduce(regions)
	if proof.size() != n:
		return null
	var logic := DominoWeaveLogic.new(mask, tray, regions, proof)
	for slot in n:
		var pair: Variant = data.placements[slot]
		if not _valid_pair(pair, -1, area - 1) \
				or not logic.apply_placement(slot, Vector2i(pair[0], pair[1])):
			return null
	return logic


static func from_save(data: Dictionary) -> DominoWeaveLogic:
	var logic := from_board_state(data)
	if logic == null or logic.is_completed or not data.get("hints_used") is int or data.hints_used < 0:
		return null
	for key in ["undo", "redo"]:
		if not data.get(key) is Array or not logic._valid_history(data[key], key == "undo"):
			return null
	logic.history.get_undo_entries().assign(data.undo)
	logic.history.get_redo_entries().assign(data.redo)
	logic.hints_used = data.hints_used
	return logic


func _valid_history(stack: Array, backwards: bool) -> bool:
	var current := placements.duplicate()
	for i in range(stack.size() - 1, -1, -1):
		var entry: Variant = stack[i]
		if not entry is Dictionary or not entry.get("slot") is int or entry.slot < 0 \
				or entry.slot >= pieces.size() or not entry.get("before") is Vector2i \
				or not entry.get("after") is Vector2i or entry.before == entry.after:
			return false
		var source: Vector2i = entry.after if backwards else entry.before
		var target: Vector2i = entry.before if backwards else entry.after
		if placements[entry.slot] != source or not apply_placement(entry.slot, target) \
				or placements[entry.slot] != target or is_completed:
			return false
	placements = current
	_refresh()
	return true
