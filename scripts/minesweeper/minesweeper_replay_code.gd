extends RefCounted

## Share format only. Store the actual board and ordered changes, not a
## generator or solver recipe that might produce a different replay later.
const PREFIX := "SVM1_"
const EVENTS := ["reveal_applied", "chord_applied", "flag_toggled", "hint_applied", "undo_applied", "redo_applied"]
const ACTIONS := ["reveal", "chord", "mine", "flag", "unflag", "auto_flag", "hint_reveal", "undo", "redo"]
const MAX_BYTES := 1024 * 1024
const MAX_FRAMES := 10000


static func encode(replay: Dictionary) -> String:
	if not replay.get("header") is Dictionary or not replay.get("footer") is Dictionary \
			or not replay.get("frames") is Array or not replay.get("id") is String:
		return ""
	var header: Dictionary = replay.header
	var footer: Dictionary = replay.footer
	if not header.get("initial_state") is Dictionary or not header.has("seed") \
			or not footer.has_all(["duration", "outcome", "final_score", "final_state"]) \
			or replay.frames.size() > MAX_FRAMES:
		return ""
	var state: Dictionary = header.initial_state
	if not MinesweeperLogic.from_board_state(state):
		return ""
	var meta := [replay.id, header.get("version", ""), header.seed, header.get("timestamp", 0),
			header.get("settings_snapshot", {}), state.size, state.start_index,
			footer.final_score, footer.duration, footer.outcome, footer.final_state]
	var bytes := JSON.stringify(meta).to_utf8_buffer()
	bytes.append(0)
	for i in state.cells.size():
		bytes.append(int(state.mines[i]) * 4 + int(state.cells[i]))
	var previous := 0
	for i in replay.frames.size():
		var frame: Variant = replay.frames[i]
		if not frame is Dictionary or not frame.get("input_event") is Dictionary \
				or not frame.input_event.get("payload") is Dictionary or frame.get("seq") != i \
				or not _valid_index(frame.get("tick"), 1 << 53):
			return ""
		var event: Dictionary = frame.input_event
		var payload: Dictionary = event.payload
		var kind := EVENTS.find(event.get("type"))
		var action := ACTIONS.find(payload.get("action"))
		var changes: Variant = payload.get("changes")
		var delta := int(frame.tick) - previous
		if kind < 0 or action < 0 or not _valid_index(payload.get("index"), state.cells.size()) or not changes is Array \
				or delta < 0 or delta > 0xffffffff or changes.is_empty() or changes.size() > state.cells.size():
			return ""
		var index := int(payload.index)
		# A move has a 7-byte header: elapsed milliseconds since the last
		# move, event/action nibbles, origin cell and change count.
		bytes.resize(bytes.size() + 4)
		bytes.encode_u32(bytes.size() - 4, delta)
		bytes.append((kind << 4) | action)
		bytes.append(index)
		bytes.append(changes.size())
		for change in changes:
			if not change is Array or change.size() != 3 or not _valid_index(change[0], state.cells.size()) \
					or not _valid_index(change[1], 3) or not _valid_index(change[2], 3):
				return ""
			# Most moves change just their origin. Relative offsets also repeat
			# across flood reveals, so gzip can reuse the same sequences.
			bytes.append(posmod(int(change[0]) - index, state.cells.size()))
			bytes.append(int(change[1]) * 3 + int(change[2]))
		previous = int(frame.tick)
	if bytes.size() > MAX_BYTES:
		return ""
	return PREFIX + Marshalls.raw_to_base64(bytes.compress(FileAccess.COMPRESSION_GZIP))


static func _valid_index(value: Variant, limit: int) -> bool:
	return (value is int or value is float) and value >= 0 and value < limit and value == int(value)


static func decode(code: String) -> Dictionary:
	if code.length() > MAX_BYTES * 2:
		return {}
	var packed := Marshalls.base64_to_raw(code.substr(PREFIX.length()))
	if packed.is_empty():
		return {}
	var bytes := packed.decompress_dynamic(MAX_BYTES, FileAccess.COMPRESSION_GZIP)
	var offset := bytes.find(0)
	if offset < 1:
		return {}
	var json := JSON.new()
	if json.parse(bytes.slice(0, offset).get_string_from_utf8()) != OK:
		return {}
	var meta: Variant = json.data
	if not meta is Array or meta.size() != 11 or not meta[0] is String or not meta[1] is String \
			or not (meta[2] is float or meta[2] is String) or not meta[3] is float \
			or not meta[4] is Dictionary or not _valid_index(meta[5], 256) or int(meta[5]) not in MinesweeperPuzzle.SIZES \
			or not meta[7] is float or not meta[8] is float or meta[8] < 0 or not is_finite(meta[8]) \
			or not meta[9] is String or not meta[10] is Dictionary:
		return {}
	offset += 1
	var total := int(meta[5]) * int(meta[5])
	if offset + total > bytes.size():
		return {}
	var state := {"size": meta[5], "start_index": meta[6], "mines": [], "cells": []}
	for i in total:
		state.mines.append(bytes[offset] >> 2)
		state.cells.append(bytes[offset] & 3)
		offset += 1
	if not MinesweeperLogic.from_board_state(state):
		return {}
	var frames := []
	var tick := 0
	while offset < bytes.size():
		if offset + 7 > bytes.size() or frames.size() >= MAX_FRAMES:
			return {}
		tick += bytes.decode_u32(offset)
		var kind := bytes[offset + 4] >> 4
		var action := bytes[offset + 4] & 15
		var index := bytes[offset + 5]
		var count := bytes[offset + 6]
		offset += 7
		if kind >= EVENTS.size() or action >= ACTIONS.size() or index >= total \
				or count == 0 or count > total or offset + 2 * count > bytes.size():
			return {}
		var changes := []
		for i in count:
			var relative := bytes[offset]
			var pair := bytes[offset + 1]
			if relative >= total or pair > 8:
				return {}
			changes.append([(index + relative) % total, pair / 3, pair % 3])
			offset += 2
		var payload := {"index": index, "action": ACTIONS[action], "changes": changes}
		frames.append({"tick": tick, "seq": frames.size(), "input_event": {"type": EVENTS[kind], "payload": payload}})
	var header := {"game_mode": "minesweeper", "version": meta[1], "seed": meta[2],
			"timestamp": meta[3], "settings_snapshot": meta[4], "initial_state": state}
	var footer := {"final_score": meta[7], "duration": meta[8], "outcome": meta[9], "final_state": meta[10]}
	return {"id": meta[0], "header": header, "frames": frames, "footer": footer}
