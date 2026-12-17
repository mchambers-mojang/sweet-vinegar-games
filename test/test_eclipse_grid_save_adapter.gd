extends GutTest

## Contract tests for EclipseGridSaveAdapter — round-trip persistence,
## get_grid_size(), and full schema validation.

const _TEST_SAVES_PATH := "user://test_eclipse_grid_save_adapter.cfg"

const EMPTY := EclipseGridSolver.EMPTY
const PLUS := EclipseGridSolver.PLUS
const MINUS := EclipseGridSolver.MINUS
const EQ := EclipseGridSolver.EQ
const NEQ := EclipseGridSolver.NEQ

var _save_mgr: Node
var _adapter: EclipseGridSaveAdapter


func after_all() -> void:
	if FileAccess.file_exists(_TEST_SAVES_PATH):
		DirAccess.remove_absolute(_TEST_SAVES_PATH)


func before_each() -> void:
	_save_mgr = load("res://scripts/autoload/game_save_manager.gd").new()
	_save_mgr.save_path = _TEST_SAVES_PATH
	add_child_autofree(_save_mgr)
	_save_mgr.clear_all()
	_adapter = EclipseGridSaveAdapter.new(_save_mgr)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _valid_save(n: int = 4) -> Dictionary:
	var total := n * n
	var solution: Array = []
	var givens: Array = []
	var cells: Array = []
	for i in range(total):
		var sol_val := PLUS if ((i / n + i % n) % 2 == 0) else MINUS
		solution.append(sol_val)
		if i == 0:
			givens.append(sol_val)
			cells.append(sol_val)
		else:
			givens.append(EMPTY)
			cells.append(EMPTY)
	# Set one player move on a non-given cell
	cells[1] = solution[1]
	return {
		"size": n,
		"cells": cells,
		"givens": givens,
		"solution": solution,
		"h_relations": {"0,0": NEQ},
		"v_relations": {"0,0": NEQ},
		"assistance_mode": 1,
		"seed": 42,
		"undo_stack": [{"index": 1, "old_value": EMPTY, "new_value": solution[1]}],
		"redo_stack": [],
		"rejected_cells": {"2": PLUS},
		"elapsed_time": 18.5,
		"hints_used": 1,
		"is_completed": false,
	}


# ---------------------------------------------------------------------------
# Round-trip & get_grid_size()
# ---------------------------------------------------------------------------

func test_round_trip_valid_4x4_save() -> void:
	var state := _valid_save(4)
	assert_false(_adapter.has_save())
	assert_false(_adapter.can_resume())

	_adapter.save(state)
	assert_true(_adapter.has_save())
	assert_true(_adapter.can_resume())

	var restored: Dictionary = _adapter.restore()
	assert_eq(restored["size"], 4)
	assert_eq(restored["seed"], 42)
	assert_eq(restored["assistance_mode"], 1)
	assert_eq(restored["elapsed_time"], 18.5)
	assert_false(restored.has(GameSaveAdapter.VERSION_KEY))

	var resumable: Dictionary = _adapter.restore_if_resumable()
	assert_eq(resumable["size"], 4)
	assert_eq(resumable["cells"], state["cells"])

	_adapter.clear()
	assert_false(_adapter.has_save())
	assert_eq(_adapter.restore(), {})


func test_round_trip_valid_6x6_save() -> void:
	var state := _valid_save(6)
	_adapter.save(state)
	assert_true(_adapter.can_resume())
	var restored: Dictionary = _adapter.restore_if_resumable()
	assert_eq(restored["size"], 6)
	assert_eq((restored["cells"] as Array).size(), 36)


func test_valid_8x8_and_10x10_saves_accepted() -> void:
	for n in [8, 10]:
		assert_true(_adapter._can_resume_from(_valid_save(n)), "Size %d should be accepted" % n)


func test_get_grid_size_default_and_saved() -> void:
	assert_eq(_adapter.get_grid_size(), 4, "Default grid size when no save exists must be 4")
	_adapter.save(_valid_save(6))
	assert_eq(_adapter.get_grid_size(), 6)


# ---------------------------------------------------------------------------
# Completed & empty saves
# ---------------------------------------------------------------------------

func test_completed_save_rejected() -> void:
	var state := _valid_save(4)
	state["is_completed"] = true
	_adapter.save(state)
	assert_false(_adapter.can_resume())
	assert_eq(_adapter.restore_if_resumable(), {})


func test_empty_dict_rejected() -> void:
	assert_false(_adapter._can_resume_from({}))


# ---------------------------------------------------------------------------
# size validation
# ---------------------------------------------------------------------------

func test_invalid_sizes_rejected() -> void:
	for bad_size in [null, "4", 4.0, 0, 2, 5, 7, 12]:
		var d := _valid_save(4)
		if bad_size == null:
			d.erase("size")
		else:
			d["size"] = bad_size
		assert_false(_adapter._can_resume_from(d), "size=%s must be rejected" % str(bad_size))


# ---------------------------------------------------------------------------
# cells / givens / solution validation
# ---------------------------------------------------------------------------

func test_invalid_cells_rejected() -> void:
	var missing := _valid_save(4)
	missing.erase("cells")
	assert_false(_adapter._can_resume_from(missing))

	var non_array := _valid_save(4)
	non_array["cells"] = "not_an_array"
	assert_false(_adapter._can_resume_from(non_array))

	var wrong_len := _valid_save(4)
	(wrong_len["cells"] as Array).pop_back()
	assert_false(_adapter._can_resume_from(wrong_len))

	for bad_glyph in [-1, 3, "1", 1.5]:
		var d := _valid_save(4)
		(d["cells"] as Array)[2] = bad_glyph
		assert_false(_adapter._can_resume_from(d), "cells glyph=%s must be rejected" % str(bad_glyph))


func test_invalid_givens_rejected() -> void:
	var missing := _valid_save(4)
	missing.erase("givens")
	assert_false(_adapter._can_resume_from(missing))

	var non_array := _valid_save(4)
	non_array["givens"] = 123
	assert_false(_adapter._can_resume_from(non_array))

	var wrong_len := _valid_save(4)
	(wrong_len["givens"] as Array).append(EMPTY)
	assert_false(_adapter._can_resume_from(wrong_len))

	var bad_val := _valid_save(4)
	(bad_val["givens"] as Array)[2] = 9
	assert_false(_adapter._can_resume_from(bad_val))


func test_invalid_solution_rejected() -> void:
	var missing := _valid_save(4)
	missing.erase("solution")
	assert_false(_adapter._can_resume_from(missing))

	var non_array := _valid_save(4)
	non_array["solution"] = {}
	assert_false(_adapter._can_resume_from(non_array))

	var wrong_len := _valid_save(4)
	(wrong_len["solution"] as Array).pop_back()
	assert_false(_adapter._can_resume_from(wrong_len))

	var has_empty := _valid_save(4)
	(has_empty["solution"] as Array)[3] = EMPTY
	assert_false(_adapter._can_resume_from(has_empty), "solution must not contain EMPTY")

	var invalid_val := _valid_save(4)
	(invalid_val["solution"] as Array)[3] = 3
	assert_false(_adapter._can_resume_from(invalid_val))

	var non_int := _valid_save(4)
	(non_int["solution"] as Array)[3] = "plus"
	assert_false(_adapter._can_resume_from(non_int))


func test_given_conflict_rejected() -> void:
	var d := _valid_save(4)
	# Index 0 is a given with PLUS; mutating cells[0] to MINUS or EMPTY must fail.
	(d["cells"] as Array)[0] = MINUS
	assert_false(_adapter._can_resume_from(d))

	(d["cells"] as Array)[0] = EMPTY
	assert_false(_adapter._can_resume_from(d))


# ---------------------------------------------------------------------------
# relations validation
# ---------------------------------------------------------------------------

func test_omitted_and_vector2i_relations_accepted() -> void:
	var omitted := _valid_save(4)
	omitted.erase("h_relations")
	omitted.erase("v_relations")
	assert_true(_adapter._can_resume_from(omitted))

	var vec_keys := _valid_save(4)
	vec_keys["h_relations"] = {Vector2i(2, 3): EQ}
	vec_keys["v_relations"] = {Vector2i(3, 2): NEQ}
	assert_true(_adapter._can_resume_from(vec_keys))


func test_invalid_h_relations_rejected() -> void:
	var non_dict := _valid_save(4)
	non_dict["h_relations"] = []
	assert_false(_adapter._can_resume_from(non_dict))

	# Horizontal x max is n - 2 = 2 for 4x4; x = 3 is out of bounds.
	for bad_key in ["3,0", "-1,0", "0,4", "bad", "0,1,2", "a,0", 42]:
		var d := _valid_save(4)
		d["h_relations"] = {bad_key: EQ}
		assert_false(_adapter._can_resume_from(d), "h_relations key=%s must be rejected" % str(bad_key))

	for bad_rel in [0, 3, -1, "eq"]:
		var d := _valid_save(4)
		d["h_relations"] = {"0,0": bad_rel}
		assert_false(_adapter._can_resume_from(d), "h_relations value=%s must be rejected" % str(bad_rel))


func test_invalid_v_relations_rejected() -> void:
	var non_dict := _valid_save(4)
	non_dict["v_relations"] = "bad"
	assert_false(_adapter._can_resume_from(non_dict))

	# Vertical y max is n - 2 = 2 for 4x4; y = 3 is out of bounds.
	for bad_key in ["0,3", "0,-1", "4,0", Vector2i(0, 3)]:
		var d := _valid_save(4)
		d["v_relations"] = {bad_key: NEQ}
		assert_false(_adapter._can_resume_from(d), "v_relations key=%s must be rejected" % str(bad_key))

	var bad_rel := _valid_save(4)
	bad_rel["v_relations"] = {"0,0": 0}
	assert_false(_adapter._can_resume_from(bad_rel))


# ---------------------------------------------------------------------------
# assistance_mode & seed validation
# ---------------------------------------------------------------------------

func test_assistance_mode_validation() -> void:
	for valid_mode in [0, 1, 2]:
		var d := _valid_save(4)
		d["assistance_mode"] = valid_mode
		assert_true(_adapter._can_resume_from(d), "assistance_mode=%d should be accepted" % valid_mode)

	for bad_mode in [null, -1, 3, "1", 1.0]:
		var d := _valid_save(4)
		if bad_mode == null:
			d.erase("assistance_mode")
		else:
			d["assistance_mode"] = bad_mode
		assert_false(_adapter._can_resume_from(d), "assistance_mode=%s must be rejected" % str(bad_mode))


func test_seed_validation() -> void:
	var zero_seed := _valid_save(4)
	zero_seed["seed"] = 0
	assert_true(_adapter._can_resume_from(zero_seed), "seed=0 must be accepted")

	for bad_seed in [null, "42", 42.5]:
		var d := _valid_save(4)
		if bad_seed == null:
			d.erase("seed")
		else:
			d["seed"] = bad_seed
		assert_false(_adapter._can_resume_from(d), "seed=%s must be rejected" % str(bad_seed))


# ---------------------------------------------------------------------------
# undo_stack & redo_stack validation
# ---------------------------------------------------------------------------

func test_undo_and_redo_stack_omitted_accepted() -> void:
	var d := _valid_save(4)
	d.erase("undo_stack")
	d.erase("redo_stack")
	assert_true(_adapter._can_resume_from(d))


func test_invalid_undo_and_redo_stacks_rejected() -> void:
	for stack_key in ["undo_stack", "redo_stack"]:
		var non_array := _valid_save(4)
		non_array[stack_key] = {}
		assert_false(_adapter._can_resume_from(non_array))

		var bad_entry_type := _valid_save(4)
		bad_entry_type[stack_key] = ["not_a_dict"]
		assert_false(_adapter._can_resume_from(bad_entry_type))

		var bad_index_oob := _valid_save(4)
		bad_index_oob[stack_key] = [{"index": 16, "old_value": EMPTY, "new_value": PLUS}]
		assert_false(_adapter._can_resume_from(bad_index_oob))

		var bad_index_neg := _valid_save(4)
		bad_index_neg[stack_key] = [{"index": -1, "old_value": EMPTY, "new_value": PLUS}]
		assert_false(_adapter._can_resume_from(bad_index_neg))

		var bad_old_val := _valid_save(4)
		bad_old_val[stack_key] = [{"index": 1, "old_value": 9, "new_value": PLUS}]
		assert_false(_adapter._can_resume_from(bad_old_val))

		var bad_new_val := _valid_save(4)
		bad_new_val[stack_key] = [{"index": 1, "old_value": EMPTY, "new_value": "plus"}]
		assert_false(_adapter._can_resume_from(bad_new_val))


# ---------------------------------------------------------------------------
# rejected_cells validation
# ---------------------------------------------------------------------------

func test_rejected_cells_omitted_and_valid_accepted() -> void:
	var omitted := _valid_save(4)
	omitted.erase("rejected_cells")
	assert_true(_adapter._can_resume_from(omitted))

	var valid := _valid_save(4)
	valid["rejected_cells"] = {"0": PLUS, "15": MINUS}
	assert_true(_adapter._can_resume_from(valid))


func test_invalid_rejected_cells_rejected() -> void:
	var non_dict := _valid_save(4)
	non_dict["rejected_cells"] = [PLUS]
	assert_false(_adapter._can_resume_from(non_dict))

	for bad_key in [0, "abc", "-1", "16"]:
		var d := _valid_save(4)
		d["rejected_cells"] = {bad_key: PLUS}
		assert_false(_adapter._can_resume_from(d), "rejected_cells key=%s must be rejected" % str(bad_key))

	for bad_val in [EMPTY, 3, -1, "plus"]:
		var d := _valid_save(4)
		d["rejected_cells"] = {"1": bad_val}
		assert_false(_adapter._can_resume_from(d), "rejected_cells value=%s must be rejected" % str(bad_val))
