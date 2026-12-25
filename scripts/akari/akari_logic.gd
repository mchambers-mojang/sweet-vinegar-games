class_name AkariLogic
extends RefCounted

enum { EMPTY, BULB, MARK }

var puzzle: AkariPuzzle
var cells := PackedByteArray()
var history := UndoStack.new()
var hints_used := 0
var last_hint_reason := ""

## Per tile: bulbs lighting it, or bulbs touching a numbered wall.
var counts := PackedByteArray()
var conflicts := PackedByteArray()
var open_count := 0
var lit_count := 0
var clue_count := 0
var matched_count := 0
var bulb_conflict := false
var clue_conflict := false
var is_completed := false


func _init(layout: AkariPuzzle, initial_cells := PackedByteArray()) -> void:
	puzzle = layout
	cells = initial_cells
	cells.resize(puzzle.tiles.size())
	counts.resize(cells.size())
	conflicts.resize(cells.size())
	open_count = puzzle.tiles.count(AkariPuzzle.OPEN)
	clue_count = cells.size() - open_count - puzzle.tiles.count(AkariPuzzle.WALL)
	_refresh()


func _refresh() -> void:
	lit_count = 0
	matched_count = 0
	bulb_conflict = false
	clue_conflict = false
	counts.fill(0)
	conflicts.fill(0)
	for i in cells.size():
		for source in puzzle.sources[i]:
			if cells[source] == BULB:
				counts[i] += 1
		if puzzle.tiles[i] == AkariPuzzle.OPEN:
			if counts[i] > 0:
				lit_count += 1
			if cells[i] == BULB and counts[i] > 1:
				conflicts[i] = 1
				bulb_conflict = true

	for i in cells.size():
		var clue := puzzle.tiles[i]
		if clue < 0:
			continue
		if counts[i] == clue:
			matched_count += 1
			continue
		var available := 0
		for neighbor in puzzle.sources[i]:
			if cells[neighbor] == EMPTY and counts[neighbor] == 0:
				available += 1
		if counts[i] > clue or counts[i] + available < clue:
			conflicts[i] = 1
			clue_conflict = true
	is_completed = lit_count == open_count and matched_count == clue_count and not bulb_conflict


func toggle(index: int, mark := false) -> int:
	if is_completed or not can_edit(index):
		return -1
	var value := MARK if mark else BULB
	return _change(index, EMPTY if cells[index] == value else value)


func can_edit(index: int) -> bool:
	return index >= 0 and index < cells.size() and puzzle.tiles[index] == AkariPuzzle.OPEN


func _change(index: int, value: int) -> int:
	history.push({"index": index, "before": cells[index], "after": value})
	return apply_cell(index, value)


## Replay also applies the recorded end value directly, without adding history.
func apply_cell(index: int, value: int) -> int:
	if not can_edit(index) or value < EMPTY or value > MARK:
		return -1
	cells[index] = value
	_refresh()
	return index


func undo() -> int:
	if is_completed or not history.can_undo():
		return -1
	var move := history.undo()
	return apply_cell(move.index, move.before)


func redo() -> int:
	if is_completed or not history.can_redo():
		return -1
	var move := history.redo()
	return apply_cell(move.index, move.after)


func use_hint() -> int:
	if is_completed:
		return -1
	var steps := puzzle.solve_steps()
	if steps.is_empty():
		return -1
	var solution := PackedInt32Array()
	for step in steps:
		solution.append(int(step["cell"]))
	var n := puzzle.size
	for i in cells.size():
		if cells[i] == BULB and not solution.has(i):
			hints_used += 1
			last_hint_reason = "Removed a conflicting bulb at R%d C%d that cannot be in the solution." % [
				i / n + 1, i % n + 1,
			]
			return _change(i, EMPTY)
	for step in steps:
		var cell := int(step["cell"])
		if cells[cell] != BULB:
			hints_used += 1
			last_hint_reason = _format_hint_reason(step)
			return _change(cell, BULB)
	return -1


func _format_hint_reason(step: Dictionary) -> String:
	var n := puzzle.size
	var cell := int(step["cell"])
	var source := int(step["source"])
	var clue := int(step["clue"])
	var cr := cell / n + 1
	var cc := cell % n + 1
	var sr := source / n + 1
	var sc := source % n + 1
	if clue >= 0:
		return "Wall %d at R%d C%d needs bulbs on all remaining open sides." % [clue, sr, sc]
	if clue == AkariPuzzle.OPEN:
		if source == cell:
			return "Only R%d C%d can light itself." % [cr, cc]
		return "Only R%d C%d can light the unlit square at R%d C%d." % [cr, cc, sr, sc]
	return "Placed a required bulb at R%d C%d." % [cr, cc]


func board_state() -> Dictionary:
	return {"size": puzzle.size, "tiles": Array(puzzle.tiles), "cells": Array(cells)}


func serialize() -> Dictionary:
	var data := board_state()
	data["hints_used"] = hints_used
	data["undo"] = history.get_undo_entries().duplicate(true)
	data["redo"] = history.get_redo_entries().duplicate(true)
	return data


## Board data is shared by ConfigFile saves and JSON Replays (float numbers).
static func from_board_state(data: Dictionary) -> AkariLogic:
	var size: Variant = data.get("size")
	if not _is_integer(size) or not int(size) in AkariPuzzle.SIZES:
		return null
	var count := int(size) * int(size)
	var tiles: Variant = data.get("tiles")
	var values: Variant = data.get("cells")
	if not tiles is Array or not values is Array or tiles.size() != count or values.size() != count:
		return null
	for i in count:
		if not _is_integer(tiles[i]) or tiles[i] < AkariPuzzle.WALL or tiles[i] > 4:
			return null
		if not _is_integer(values[i]) or values[i] < EMPTY or values[i] > MARK:
			return null
		if tiles[i] != AkariPuzzle.OPEN and values[i] != EMPTY:
			return null
	return AkariLogic.new(AkariPuzzle.new(int(size), PackedInt32Array(tiles)), PackedByteArray(values))


static func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floorf(value))


static func from_save(data: Dictionary) -> AkariLogic:
	var logic := from_board_state(data)
	if logic == null or logic.is_completed or not data.get("hints_used") is int or data.hints_used < 0:
		return null
	for key in ["undo", "redo"]:
		if not data.get(key) is Array:
			return null
		for entry in data[key]:
			if not entry is Dictionary or not entry.get("index") is int or not logic.can_edit(entry.index):
				return null
			for field in ["before", "after"]:
				if not entry.get(field) is int or entry[field] < EMPTY or entry[field] > MARK:
					return null
	logic.hints_used = data.hints_used
	logic.history.get_undo_entries().assign(data.undo)
	logic.history.get_redo_entries().assign(data.redo)
	return logic
