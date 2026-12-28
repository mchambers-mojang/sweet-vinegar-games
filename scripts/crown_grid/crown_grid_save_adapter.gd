class_name CrownGridSaveAdapter extends GameSaveAdapter

## Save adapter for Crown Grid.
## Validates tier, size, regions (topology + connectivity), cells, solution
## (range + puzzle compatibility), assistance_mode, and undo/redo entries.

const VALID_ASSISTANCE_MODES := [0, 1]


func _get_game_id() -> String:
	return "crown_grid"


func _migrate(data: Dictionary, _from_version: int) -> Dictionary:
	# v0 → v1: no schema changes required
	return data


func _can_resume_from(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	if bool(data.get("is_completed", false)):
		return false

	var rules: Variant = data.get("rule_set", CrownGridLogic.RULE_CLASSIC)
	if typeof(rules) != TYPE_INT or rules not in [CrownGridLogic.RULE_CLASSIC, CrownGridLogic.RULE_DOUBLE]:
		push_warning("CrownGridSaveAdapter: corrupted save — invalid rule set")
		return false
	var version: Variant = data.get("generator_version", 1)
	if not version is int or version < 1 or version > CrownGridLogic.generator_version_for(rules):
		push_warning("CrownGridSaveAdapter: invalid generator version")
		return false
	var is_double: bool = rules == CrownGridLogic.RULE_DOUBLE
	var tier_sizes := DoubleCrownGenerator.TIER_SIZES if is_double else CrownGridGenerator.TIER_SIZES
	var quota := 2 if is_double else 1

	var size = data.get("size", 0)
	if typeof(size) != TYPE_INT or not tier_sizes.values().has(size):
		push_warning("CrownGridSaveAdapter: corrupted save — invalid size")
		return false
	var sz: int = size as int

	# Validate tier
	var tier = data.get("tier", null)
	if typeof(tier) != TYPE_INT or not tier_sizes.has(tier):
		push_warning("CrownGridSaveAdapter: corrupted save — invalid tier")
		return false

	# Validate tier-to-size mapping
	var expected_size: int = tier_sizes[tier]
	if expected_size != sz:
		push_warning("CrownGridSaveAdapter: corrupted save — tier/size mismatch")
		return false

	# Validate assistance_mode — required field
	var mode = data.get("assistance_mode", null)
	if mode == null or typeof(mode) != TYPE_INT or not VALID_ASSISTANCE_MODES.has(mode as int):
		push_warning("CrownGridSaveAdapter: corrupted save — missing or invalid assistance_mode")
		return false

	# Validate regions
	var regions = data.get("regions", null)
	if regions == null:
		push_warning("CrownGridSaveAdapter: corrupted save — missing regions")
		return false
	var regions_size: int = 0
	if regions is Array:
		regions_size = (regions as Array).size()
	elif regions is PackedInt32Array:
		regions_size = (regions as PackedInt32Array).size()
	if regions_size != sz * sz:
		push_warning("CrownGridSaveAdapter: corrupted save — regions length mismatch")
		return false
	if not _validate_region_topology(sz, regions):
		push_warning("CrownGridSaveAdapter: corrupted save — invalid region topology")
		return false
	if not _validate_region_connectivity(sz, regions):
		push_warning("CrownGridSaveAdapter: corrupted save — disconnected region")
		return false

	# Validate solution
	var solution = data.get("solution", null)
	if solution == null:
		push_warning("CrownGridSaveAdapter: corrupted save — missing solution")
		return false
	var sol_arr: Array = solution as Array if solution is Array else []
	if sol_arr.size() != sz * quota:
		push_warning("CrownGridSaveAdapter: corrupted save — solution length mismatch")
		return false
	for v in sol_arr:
		if typeof(v) != TYPE_INT or v < 0 or v >= sz:
			push_warning("CrownGridSaveAdapter: corrupted save — solution column out of range")
			return false

	# Build a PackedInt32Array for the solver call
	var p_regions := PackedInt32Array()
	if regions is Array:
		for v in (regions as Array):
			p_regions.append(int(v))
	else:
		p_regions = regions as PackedInt32Array

	if not CrownGridSolver.validate_solution(sz, p_regions, sol_arr, quota):
		push_warning("CrownGridSaveAdapter: corrupted save — solution incompatible with regions")
		return false

	# Validate cells — required field
	var cells = data.get("cells", null)
	if cells == null:
		push_warning("CrownGridSaveAdapter: corrupted save — missing cells")
		return false
	var cells_size: int = 0
	if cells is Array:
		cells_size = (cells as Array).size()
	elif cells is PackedByteArray:
		cells_size = (cells as PackedByteArray).size()
	if cells_size != sz * sz:
		push_warning("CrownGridSaveAdapter: corrupted save — cells length mismatch")
		return false
	if not _validate_cell_values(cells):
		push_warning("CrownGridSaveAdapter: corrupted save — cells contain invalid values")
		return false

	# Validate undo_stack entries
	var undo_stack = data.get("undo_stack", null)
	if undo_stack != null:
		if not (undo_stack is Array):
			push_warning("CrownGridSaveAdapter: corrupted save — undo_stack is not an array")
			return false
		for entry in (undo_stack as Array):
			if not _validate_undo_entry(entry, sz):
				push_warning("CrownGridSaveAdapter: corrupted save — invalid undo entry")
				return false

	# Validate redo_stack entries
	var redo_stack = data.get("redo_stack", null)
	if redo_stack != null:
		if not (redo_stack is Array):
			push_warning("CrownGridSaveAdapter: corrupted save — redo_stack is not an array")
			return false
		for entry in (redo_stack as Array):
			if not _validate_undo_entry(entry, sz):
				push_warning("CrownGridSaveAdapter: corrupted save — invalid redo entry")
				return false

	return true


## Validate that all region IDs are in 0..N-1 and each of the N regions appears at least once.
static func _validate_region_topology(sz: int, regions: Variant) -> bool:
	var seen: Dictionary = {}
	var arr: Array = regions as Array if regions is Array else []
	if arr.is_empty() and regions is PackedInt32Array:
		for v in (regions as PackedInt32Array):
			var reg := int(v)
			if reg < 0 or reg >= sz:
				return false
			seen[reg] = true
	else:
		for v in arr:
			var reg := int(v)
			if reg < 0 or reg >= sz:
				return false
			seen[reg] = true
	return seen.size() == sz


## Validate that every region forms a single 4-connected component.
static func _validate_region_connectivity(sz: int, regions: Variant) -> bool:
	# Group flat cell indices by region ID
	var region_cells: Dictionary = {}
	var total := sz * sz
	for i in range(total):
		var reg: int
		if regions is Array:
			reg = int((regions as Array)[i])
		elif regions is PackedInt32Array:
			reg = int((regions as PackedInt32Array)[i])
		else:
			return false
		if not region_cells.has(reg):
			region_cells[reg] = []
		(region_cells[reg] as Array).append(i)

	for reg in region_cells:
		var cell_list: Array = region_cells[reg]
		if cell_list.is_empty():
			continue
		# Build a set for O(1) membership tests
		var cell_set: Dictionary = {}
		for idx in cell_list:
			cell_set[idx] = true
		# BFS from the first cell in this region
		var visited: Dictionary = {}
		var queue: Array = [cell_list[0]]
		visited[cell_list[0]] = true
		while not queue.is_empty():
			var idx: int = queue.pop_front()
			var r := idx / sz
			var c := idx % sz
			for delta in [[0, 1], [0, -1], [1, 0], [-1, 0]]:
				var nr := r + int(delta[0])
				var nc := c + int(delta[1])
				if nr < 0 or nr >= sz or nc < 0 or nc >= sz:
					continue
				var nidx := nr * sz + nc
				if visited.has(nidx) or not cell_set.has(nidx):
					continue
				visited[nidx] = true
				queue.append(nidx)
		if visited.size() != cell_list.size():
			return false

	return true


## Validate that all cell values are 0 (empty), 1 (excluded), or 2 (crown).
static func _validate_cell_values(cells: Variant) -> bool:
	if cells is Array:
		for v in (cells as Array):
			var st := int(v)
			if st < 0 or st > 2:
				return false
	elif cells is PackedByteArray:
		for v in (cells as PackedByteArray):
			if v > 2:
				return false
	return true


## Validate an undo/redo entry for required fields, value ranges, coordinate
## bounds, and consistency between related fields.
## sz must be the board size (6–10) so coordinate ranges can be checked.
static func _validate_undo_entry(entry: Variant, sz: int = -1) -> bool:
	if not (entry is Dictionary):
		return false
	var d := entry as Dictionary
	if not d.has("action"):
		return false
	var action := str(d.get("action", ""))
	match action:
		"tap":
			if not d.has("cell") or not d.has("from") or not d.has("to"):
				return false
			if not _validate_cell_coord(d["cell"], sz):
				return false
			if not _validate_cell_state(d["from"]) or not _validate_cell_state(d["to"]):
				return false
			if not d.has("auto_marked"):
				return false
			if not _validate_auto_marked(d["auto_marked"], sz):
				return false
			if not d.has("old_states"):
				return false
			if not _validate_old_states(d["old_states"], sz):
				return false
			# Exact-set equality: build expected key set from cell + auto_marked,
			# reject duplicate coordinates, then verify old_states matches exactly.
			if not _validate_cell_auto_marked_old_states(d["cell"], d["auto_marked"], d["old_states"]):
				return false
		"paint":
			if d.has("to") and (not _validate_cell_state(d["to"]) or d["to"] == CrownGridLogic.CELL_CROWN):
				return false
			if not d.has("changed") or not (d["changed"] is Array):
				return false
			for item in (d["changed"] as Array):
				if not _validate_cell_coord(item, sz):
					return false
			if not d.has("old_states"):
				return false
			if not _validate_old_states(d["old_states"], sz):
				return false
			# Exact-set equality: changed cells must exactly match old_states keys,
			# no duplicates allowed in changed.
			if not _validate_changed_old_states(d["changed"], d["old_states"]):
				return false
		"hint_crown":
			if not d.has("cell"):
				return false
			if not _validate_cell_coord(d["cell"], sz):
				return false
			if not d.has("auto_marked"):
				return false
			if not _validate_auto_marked(d["auto_marked"], sz):
				return false
			if not d.has("old_states"):
				return false
			if not _validate_old_states(d["old_states"], sz):
				return false
			# Exact-set equality: build expected key set from cell + auto_marked,
			# reject duplicate coordinates, then verify old_states matches exactly.
			if not _validate_cell_auto_marked_old_states(d["cell"], d["auto_marked"], d["old_states"]):
				return false
		"hint_exclude":
			if not d.has("changed") or not (d["changed"] is Array):
				return false
			for item in (d["changed"] as Array):
				if not _validate_cell_coord(item, sz):
					return false
			if not d.has("old_states"):
				return false
			if not _validate_old_states(d["old_states"], sz):
				return false
			# Exact-set equality: changed cells must exactly match old_states keys,
			# no duplicates allowed in changed.
			if not _validate_changed_old_states(d["changed"], d["old_states"]):
				return false
		_:
			return false
	return true


## Return true when a single cell coord [x, y] has a corresponding key in old_states.
## old_states keys are stored as "x,y" strings.
static func _validate_cell_in_old_states(cell: Variant, old_states: Variant) -> bool:
	if not (cell is Array) or (cell as Array).size() != 2:
		return false
	if not (old_states is Dictionary):
		return false
	var k := "%d,%d" % [int((cell as Array)[0]), int((cell as Array)[1])]
	return (old_states as Dictionary).has(k)


## Return true when v is a 2-element Array whose components are integers in
## [0, sz).  If sz <= 0 the range check is skipped (only shape is checked).
static func _validate_cell_coord(v: Variant, sz: int = -1) -> bool:
	if not (v is Array):
		return false
	var arr := v as Array
	if arr.size() != 2:
		return false
	if typeof(arr[0]) != TYPE_INT or typeof(arr[1]) != TYPE_INT:
		return false
	if sz > 0:
		var cx: int = int(arr[0])
		var cy: int = int(arr[1])
		if cx < 0 or cx >= sz or cy < 0 or cy >= sz:
			return false
	return true


## Return true when v is an integer equal to one of the three valid cell states.
static func _validate_cell_state(v: Variant) -> bool:
	if typeof(v) != TYPE_INT:
		return false
	var st := int(v)
	return st >= 0 and st <= 2


## Return true when v is an Array of valid 2-element coordinate arrays.
## Each element must satisfy _validate_cell_coord with the given sz bound.
static func _validate_auto_marked(v: Variant, sz: int = -1) -> bool:
	if not (v is Array):
		return false
	for item in (v as Array):
		if not _validate_cell_coord(item, sz):
			return false
	return true


## Return true when v is a Dictionary whose keys are "x,y" coordinate strings
## with components in [0, sz) and whose values are valid cell states (0–2).
## If sz <= 0, the coordinate range check is skipped.
static func _validate_old_states(v: Variant, sz: int = -1) -> bool:
	if not (v is Dictionary):
		return false
	for key in (v as Dictionary):
		if typeof(key) != TYPE_STRING:
			return false
		var parts := str(key).split(",")
		if parts.size() != 2:
			return false
		if not parts[0].is_valid_int() or not parts[1].is_valid_int():
			return false
		if sz > 0:
			var kx := int(parts[0])
			var ky := int(parts[1])
			if kx < 0 or kx >= sz or ky < 0 or ky >= sz:
				return false
		var val: Variant = (v as Dictionary)[key]
		if not _validate_cell_state(val):
			return false
	return true


## Validate that (cell + auto_marked) form a unique coordinate set that exactly
## matches the keys of old_states.  Returns false if any coordinate in auto_marked
## duplicates an earlier one or duplicates the primary cell, and false if old_states
## has any key not in that set (or is missing any key from the set).
## Precondition: cell has already been validated by _validate_cell_coord and
## auto_marked by _validate_auto_marked, so each element is a 2-element int Array.
static func _validate_cell_auto_marked_old_states(
		cell: Variant,
		auto_marked: Variant,
		old_states: Variant) -> bool:
	if not (old_states is Dictionary):
		return false
	var os_dict := old_states as Dictionary
	var expected_keys: Dictionary = {}
	var ca := cell as Array
	var ck := "%d,%d" % [int(ca[0]), int(ca[1])]
	expected_keys[ck] = true
	for am in (auto_marked as Array):
		var am_arr := am as Array
		var amk := "%d,%d" % [int(am_arr[0]), int(am_arr[1])]
		if expected_keys.has(amk):
			return false  # duplicate coordinate
		expected_keys[amk] = true
	if os_dict.size() != expected_keys.size():
		return false
	for k in expected_keys:
		if not os_dict.has(k):
			return false
	return true


## Validate that changed forms a unique coordinate set that exactly matches the
## keys of old_states.  Returns false if any coordinate in changed is duplicated
## or if old_states has any key not in that set (or is missing any key from the
## set).
## Precondition: each element of changed has already been validated by
## _validate_cell_coord, so each element is a 2-element int Array.
static func _validate_changed_old_states(
		changed: Variant,
		old_states: Variant) -> bool:
	if not (old_states is Dictionary):
		return false
	var os_dict := old_states as Dictionary
	var expected_keys: Dictionary = {}
	for item in (changed as Array):
		var item_arr := item as Array
		var ik := "%d,%d" % [int(item_arr[0]), int(item_arr[1])]
		if expected_keys.has(ik):
			return false  # duplicate coordinate
		expected_keys[ik] = true
	if os_dict.size() != expected_keys.size():
		return false
	for k in expected_keys:
		if not os_dict.has(k):
			return false
	return true
