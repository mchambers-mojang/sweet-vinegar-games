extends Control

## Reusable GPU-rendered visual verification runner for Sweet Vinegar Games.
##
## Runs with the real Godot renderer (so WorldEnvironment ACES tonemapping and
## additive HDR neon glow are genuinely active), captures viewport screenshots,
## computes perceptual contrast / legibility metrics on the rendered PNGs, and
## exits automatically with code 0 (pass) or 1 (assertion failure).
##
## Usage:
##   godot --path . --windowed --resolution 390x844 --audio-driver Dummy \
##     res://tools/visual_verify/capture_runner.tscn -- \
##     --scenario=number_path --preset=showcase --themes=neon,dark,light,custom \
##     --out=visual_verify_out --mono --crops --assert

const VisualMetrics := preload("res://tools/visual_verify/visual_metrics.gd")
const NUMBER_PATH_SCENE := preload("res://scenes/number_path_game.tscn")
const ISLANDS_SCENE := preload("res://scenes/islands_game.tscn")
const TENTS_SCENE := preload("res://scenes/tents_game.tscn")
const SETTINGS_PATH := "user://settings.cfg"

var _settings_existed: bool = false
var _settings_backup: PackedByteArray = PackedByteArray()
var _custom_palettes_backup: Array = []
var _active_custom_backup: int = -1
var _mode_backup: String = "neon"


func _ready() -> void:
	_backup_user_state()
	call_deferred("_run")


func _backup_user_state() -> void:
	_mode_backup = AppTheme.palette.get_mode()
	_custom_palettes_backup = AppTheme.palette.custom_palettes.duplicate(true)
	_active_custom_backup = AppTheme.palette.active_custom_palette_index
	if FileAccess.file_exists(SETTINGS_PATH):
		_settings_existed = true
		_settings_backup = FileAccess.get_file_as_bytes(SETTINGS_PATH)


func _restore_user_state() -> void:
	AppTheme.palette.custom_palettes = _custom_palettes_backup.duplicate(true)
	AppTheme.palette.active_custom_palette_index = _active_custom_backup
	AppTheme.palette.set_mode(_mode_backup)
	if _settings_existed:
		var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
		if f:
			f.store_buffer(_settings_backup)
			f.close()
	elif FileAccess.file_exists(SETTINGS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))


func _parse_args() -> Dictionary:
	var opts := {
		"scenario": "number_path",
		"scene": "",
		"preset": "showcase",
		"themes": "neon",
		"out": "visual_verify_out",
		"prefix": "",
		"mono": false,
		"crops": false,
		"assert": false,
		"min_contrast": 4.5,
		"number_style": "",
		"number_size": "",
		"settle_frames": 4,
	}
	for arg in OS.get_cmdline_user_args():
		if arg == "--mono":
			opts["mono"] = true
		elif arg == "--crops":
			opts["crops"] = true
		elif arg == "--assert":
			opts["assert"] = true
		elif arg.begins_with("--") and arg.contains("="):
			var eq := arg.find("=")
			var key := arg.substr(2, eq - 2).replace("-", "_")
			var val := arg.substr(eq + 1)
			if key == "min_contrast":
				opts[key] = float(val)
			elif key == "settle_frames":
				opts[key] = maxi(2, int(val))
			else:
				opts[key] = val
	return opts


func _resolve_out_dir(out_arg: String) -> String:
	if out_arg.is_absolute_path():
		return out_arg
	var root := ProjectSettings.globalize_path("res://").rstrip("/\\")
	return root.path_join(out_arg)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("VisualVerify: capture_runner requires GPU rendering (do not pass --headless).")
		_restore_user_state()
		get_tree().quit(2)
		return

	var opts := _parse_args()
	var out_dir := _resolve_out_dir(str(opts["out"]))
	var mk_err := DirAccess.make_dir_recursive_absolute(out_dir)
	if mk_err != OK:
		push_error("VisualVerify: failed to create output directory: %s (err=%d)" % [out_dir, mk_err])
		_restore_user_state()
		get_tree().quit(2)
		return

	# Disable drag visual noise and timers during deterministic capture
	PlatformSettings.show_timer = true

	# Let SceneTransition's 2-frame _initial_fade_in fire, then immediately cancel
	# the fade overlay so the very first screenshot is captured at 100% brightness.
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	SceneTransition.cancel_transition()

	var themes_raw: PackedStringArray = str(opts["themes"]).split(",", false)
	var themes: Array[String] = []
	for t in themes_raw:
		var trimmed := t.strip_edges().to_lower()
		if not trimmed.is_empty():
			themes.append(trimmed)
	if themes.is_empty():
		themes.append("neon")

	var all_reports: Array = []
	var all_passed := true

	for theme_name in themes:
		var result := await _capture_one(opts, out_dir, theme_name)
		all_reports.append(result)
		if not bool(result.get("passed", true)):
			all_passed = false

	var summary := {
		"scenario": opts["scenario"],
		"preset": opts["preset"],
		"number_style": opts["number_style"],
		"min_contrast_threshold": opts["min_contrast"],
		"all_passed": all_passed,
		"captures": all_reports,
	}
	var summary_path := out_dir.path_join("%ssummary.json" % str(opts["prefix"]))
	_write_json(summary_path, summary)
	print("VISUAL_VERIFY_SUMMARY: %s (all_passed=%s)" % [summary_path, str(all_passed)])

	_restore_user_state()
	if bool(opts["assert"]) and not all_passed:
		get_tree().quit(1)
	else:
		get_tree().quit(0)


func _apply_theme_for_capture(theme_name: String) -> void:
	if theme_name == "custom":
		# Deterministic vivid custom neon palette (amber/magenta on deep indigo)
		var idx := AppTheme.palette.add_custom_palette(
			"VerifySynth",
			Color(0.05, 0.02, 0.10),
			Color(2.0, 1.4, 0.0),
			Color(2.0, 0.2, 1.6),
			Color(2.2, 0.15, 0.15)
		)
		AppTheme.palette.active_custom_palette_index = idx
		AppTheme.set_theme_mode("custom")
	elif theme_name == "custom_light":
		var idx := AppTheme.palette.add_custom_palette(
			"VerifyPaper",
			Color("f6f3ea"),
			Color("123b66"),
			Color("0c6e54"),
			Color("b81434")
		)
		AppTheme.palette.active_custom_palette_index = idx
		AppTheme.set_theme_mode("custom")
	else:
		AppTheme.set_theme_mode(theme_name)


func _capture_one(opts: Dictionary, out_dir: String, theme_name: String) -> Dictionary:
	_apply_theme_for_capture(theme_name)
	SceneTransition.cancel_transition()

	var container := Control.new()
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(container)

	var meta: Dictionary = {}
	var rois: Array = []

	var scene_override := str(opts["scene"])
	if not scene_override.is_empty():
		var packed := load(scene_override) as PackedScene
		if packed:
			var inst := packed.instantiate()
			container.add_child(inst)
			meta["scene"] = scene_override
	elif str(opts["scenario"]) == "number_path":
		var setup := _setup_number_path_scenario(container, opts)
		meta = setup["meta"]
		rois = setup["rois"]
	elif str(opts["scenario"]) == "islands":
		var setup := _setup_islands_scenario(container, opts)
		meta = setup["meta"]
		rois = setup["rois"]
	elif str(opts["scenario"]) == "tents":
		var setup := _setup_tents_scenario(container, opts)
		meta = setup["meta"]
		rois = setup["rois"]
	else:
		push_error("VisualVerify: unknown scenario '%s'" % str(opts["scenario"]))

	# Wait for layout, redraws, and WorldEnvironment glow buffers to settle
	var frames := int(opts["settle_frames"])
	for _i in range(frames):
		await RenderingServer.frame_post_draw

	# Refresh ROI coordinates after layout has settled
	if str(opts["scenario"]) == "number_path" and meta.has("_board_ref"):
		var board_node: NumberPathBoard = meta["_board_ref"]
		meta.erase("_board_ref")
		rois = _collect_number_path_rois(board_node)
		var gpos := board_node.get_global_transform_with_canvas().origin
		var origin := board_node._get_grid_origin()
		var cs := board_node._get_cell_size()
		meta["board_rect"] = {
			"x": gpos.x + origin.x,
			"y": gpos.y + origin.y,
			"w": cs * board_node.grid_width,
			"h": cs * board_node.grid_height,
			"cell_size": cs,
		}
	elif str(opts["scenario"]) == "islands" and meta.has("_board_ref"):
		var board_node: IslandsBoard = meta["_board_ref"]
		meta.erase("_board_ref")
		rois = _collect_islands_rois(board_node)
		var grid := board_node.grid_rect()
		var gpos := board_node.get_global_transform_with_canvas().origin
		meta["board_rect"] = {
			"x": gpos.x + grid.position.x,
			"y": gpos.y + grid.position.y,
			"w": grid.size.x,
			"h": grid.size.y,
			"cell_size": grid.size.x / board_node.logic.puzzle.size,
		}
	elif str(opts["scenario"]) == "tents" and meta.has("_board_ref"):
		var board_node: TentsBoard = meta["_board_ref"]
		meta.erase("_board_ref")
		rois = _collect_tents_rois(board_node)
		var grid := board_node.grid_rect()
		var gpos := board_node.get_global_transform_with_canvas().origin
		meta["board_rect"] = {
			"x": gpos.x + grid.position.x,
			"y": gpos.y + grid.position.y,
			"w": grid.size.x,
			"h": grid.size.y,
			"cell_size": grid.size.x / board_node.logic.puzzle.size,
		}

	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)

	var style_suffix := ""
	if not str(opts["number_style"]).is_empty():
		style_suffix += "_%s" % str(opts["number_style"])
	if not str(opts["number_size"]).is_empty():
		style_suffix += "_%s" % str(opts["number_size"])
	var base_name := "%s%s_%s_%s%s" % [
		str(opts["prefix"]),
		str(opts["scenario"]),
		str(opts["preset"]),
		theme_name,
		style_suffix,
	]

	var png_path := out_dir.path_join(base_name + ".png")
	img.save_png(png_path)

	var mono_path := ""
	if bool(opts["mono"]):
		var mono_img := VisualMetrics.to_monochrome(img)
		mono_path = out_dir.path_join(base_name + ".mono.png")
		mono_img.save_png(mono_path)

	var crops_path := ""
	if bool(opts["crops"]) and not rois.is_empty():
		var strip := VisualMetrics.build_crops_strip(img, rois, 4)
		crops_path = out_dir.path_join(base_name + ".crops.png")
		strip.save_png(crops_path)

	# Analyze all ROIs
	var thresholds := {"min_contrast": float(opts["min_contrast"])}
	if str(opts["scenario"]) in ["islands", "tents"]:
		# Rectangular grid tiles and gutter pills do not sit inside a Number Path cell backdrop.
		thresholds["min_badge_cell_contrast"] = 0.0
	var roi_reports: Array = []
	var min_contrast := 999.0
	var max_washout := 0.0
	var failed_rois: Array[String] = []

	for roi in rois:
		var metrics := VisualMetrics.analyze_badge_legibility(
			img,
			Vector2(float(roi["cx"]), float(roi["cy"])),
			float(roi["radius"]),
			thresholds
		)
		var entry := {
			"label": roi["label"],
			"number": roi.get("number", 0),
			"visited": roi.get("visited", false),
			"is_head": roi.get("is_head", false),
			"cx": roi["cx"],
			"cy": roi["cy"],
			"radius": roi["radius"],
			"metrics": metrics,
		}
		roi_reports.append(entry)
		var c := float(metrics.get("fg_bg_contrast", 0.0))
		if c < min_contrast:
			min_contrast = c
		var wash := float(metrics.get("clipped_white_ratio", 0.0))
		if wash > max_washout:
			max_washout = wash
		if not bool(metrics.get("passed", false)):
			failed_rois.append("%s(%s)" % [str(roi["label"]), ",".join(metrics.get("failure_reasons", []))])

	if rois.is_empty():
		min_contrast = 0.0

	var passed := failed_rois.is_empty()
	meta["theme"] = theme_name
	meta["is_neon"] = AppTheme.is_neon
	meta["is_dark"] = AppTheme.is_dark
	meta["viewport_width"] = img.get_width()
	meta["viewport_height"] = img.get_height()
	meta["png_path"] = png_path
	meta["rois"] = rois

	var meta_path := out_dir.path_join(base_name + ".meta.json")
	_write_json(meta_path, meta)

	var report := {
		"name": base_name,
		"theme": theme_name,
		"is_neon": AppTheme.is_neon,
		"png_path": png_path,
		"mono_path": mono_path,
		"crops_path": crops_path,
		"meta_path": meta_path,
		"passed": passed,
		"roi_count": rois.size(),
		"failed_roi_count": failed_rois.size(),
		"min_fg_bg_contrast": snappedf(min_contrast, 0.001),
		"max_clipped_white_ratio": snappedf(max_washout, 0.001),
		"failed_rois": failed_rois,
		"rois": roi_reports,
	}
	var report_path := out_dir.path_join(base_name + ".report.json")
	_write_json(report_path, report)

	print("CAPTURE %-34s | pass=%-5s | min_contrast=%5.2f | max_wash=%.2f | failed=%d/%d | %s" % [
		base_name,
		str(passed),
		min_contrast,
		max_washout,
		failed_rois.size(),
		rois.size(),
		png_path,
	])

	container.queue_free()
	await get_tree().process_frame
	return report


func _setup_number_path_scenario(container: Control, opts: Dictionary) -> Dictionary:
	var screen := NUMBER_PATH_SCENE.instantiate()
	# Prevent auto-resume from pulling any local user save
	screen._suppress_auto_resume = true
	container.add_child(screen)

	var preset := str(opts["preset"]).to_lower()
	var board: NumberPathBoard = screen.board
	var number_style := str(opts["number_style"])
	if not number_style.is_empty() and board.has_method("set_checkpoint_style"):
		board.set_checkpoint_style(number_style)
	var number_size := str(opts["number_size"])
	if not number_size.is_empty() and board.has_method("set_number_size"):
		board.set_number_size(number_size)

	var width := 7
	var height := 7
	var checkpoints: Array[Dictionary] = []
	var barriers: Array[Dictionary] = []
	var path: Array[Vector2i] = []
	var tier_text := "Hard (7×7)"

	if preset in ["easy", "medium", "hard", "expert"]:
		var tier_map := {
			"easy": NumberPathLogic.TIER_EASY,
			"medium": NumberPathLogic.TIER_MEDIUM,
			"hard": NumberPathLogic.TIER_HARD,
			"expert": NumberPathLogic.TIER_EXPERT,
		}
		var tier: int = tier_map[preset]
		var gen := NumberPathGenerator.generate(tier, 100)
		if not gen.is_empty():
			width = int(gen.get("width", 5))
			height = int(gen.get("height", 5))
			for cp in gen.get("checkpoints", []):
				checkpoints.append(cp)
			for b in gen.get("barriers", []):
				barriers.append(b)
			var sol: Array = gen.get("solution_path", [])
			# Show realistic mid-game progress covering ~40% of the solution path
			var take := maxi(1, int(sol.size() * 0.4))
			for i in range(mini(take, sol.size())):
				var p = sol[i]
				if p is Vector2i:
					path.append(p)
				elif p is Dictionary:
					path.append(Vector2i(int(p.get("x", 0)), int(p.get("y", 0))))
			tier_text = screen.TIER_NAMES.get(tier, preset.capitalize())
	else:
		# Curated showcase 7x7 board exercising every visual state simultaneously:
		# - Single-digit (1..9) and double-digit (10, 11, 12) checkpoints
		# - Visited checkpoints with path passing straight through (1, 2)
		# - Path head resting directly ON a visited checkpoint (3)
		# - Unvisited checkpoints across the board (4..12)
		# - Barriers (vertical + horizontal)
		width = 7
		height = 7
		checkpoints = [
			{"x": 0, "y": 0, "n": 1},
			{"x": 2, "y": 0, "n": 2},
			{"x": 2, "y": 2, "n": 3},
			{"x": 4, "y": 1, "n": 4},
			{"x": 6, "y": 0, "n": 5},
			{"x": 5, "y": 3, "n": 6},
			{"x": 0, "y": 3, "n": 7},
			{"x": 1, "y": 5, "n": 8},
			{"x": 3, "y": 5, "n": 9},
			{"x": 4, "y": 4, "n": 10},
			{"x": 6, "y": 5, "n": 11},
			{"x": 6, "y": 6, "n": 12},
		]
		barriers = [
			{"r": 0, "c": 3, "dir": NumberPathLogic.DIR_RIGHT},
			{"r": 1, "c": 2, "dir": NumberPathLogic.DIR_RIGHT},
			{"r": 2, "c": 4, "dir": NumberPathLogic.DIR_DOWN},
			{"r": 3, "c": 1, "dir": NumberPathLogic.DIR_DOWN},
			{"r": 4, "c": 2, "dir": NumberPathLogic.DIR_RIGHT},
			{"r": 5, "c": 4, "dir": NumberPathLogic.DIR_RIGHT},
		]
		path = [
			Vector2i(0, 0),
			Vector2i(1, 0),
			Vector2i(2, 0),
			Vector2i(2, 1),
			Vector2i(2, 2),
		]
		tier_text = "Hard (7×7)"

	screen.timer_label.text = "1:24"
	board.setup(width, height, checkpoints, barriers)
	board.set_path(path)
	screen.show_progress(tier_text, path.size())
	board.queue_redraw()

	return {
		"meta": {
			"scenario": "number_path",
			"preset": preset,
			"grid_width": width,
			"grid_height": height,
			"checkpoint_count": checkpoints.size(),
			"path_length": path.size(),
			"_board_ref": board,
		},
		"rois": [],
	}


func _collect_number_path_rois(board: NumberPathBoard) -> Array:
	var rois: Array = []
	var xform := board.get_global_transform_with_canvas()
	var cs := board._get_cell_size()
	var radius: float = board.get_checkpoint_radius() if board.has_method("get_checkpoint_radius") else cs * board.CHECKPOINT_RADIUS_RATIO
	var head := Vector2i(-1, -1)
	if not board._path.is_empty():
		head = board._path[board._path.size() - 1]

	for cp in board.checkpoints:
		var cx := int(cp.get("x", 0))
		var cy := int(cp.get("y", 0))
		var cn := int(cp.get("n", 0))
		var local_center := board.get_cell_center(cx, cy)
		var screen_center := xform * local_center
		var visited := false
		for cell in board._path:
			if cell.x == cx and cell.y == cy:
				visited = true
				break
		var is_head := (head.x == cx and head.y == cy)
		var state := "head" if is_head else ("visited" if visited else "unvisited")
		rois.append({
			"label": "cp_%d_%s" % [cn, state],
			"number": cn,
			"grid_x": cx,
			"grid_y": cy,
			"visited": visited,
			"is_head": is_head,
			"cx": snappedf(screen_center.x, 0.01),
			"cy": snappedf(screen_center.y, 0.01),
			"radius": snappedf(radius, 0.01),
		})
	return rois


func _setup_islands_scenario(container: Control, opts: Dictionary) -> Dictionary:
	var screen := ISLANDS_SCENE.instantiate()
	screen._suppress_auto_resume = true
	container.add_child(screen)
	var puzzle := IslandsGenerator.generate(7, 42)
	var logic := IslandsLogic.new(puzzle)
	var sol := puzzle.solve()
	# Populate realistic mid-game state: ~45% of solution sea, some land dots, and one 2x2 pool conflict.
	var painted := 0
	for i in sol.size():
		if sol[i] == 1 and painted < 11:
			logic.set_cell_direct(i, IslandsLogic.SEA)
			painted += 1
		elif sol[i] == 0 and logic.can_edit(i) and (i % 5 == 0):
			logic.set_cell_direct(i, IslandsLogic.LAND)
	# Force one visible 2x2 Sea pool on any editable 2x2 block for conflict legibility check.
	var n := puzzle.size
	var pool_done := false
	for r in n - 1:
		for c in n - 1:
			var ids := [r * n + c, r * n + c + 1, (r + 1) * n + c, (r + 1) * n + c + 1]
			var all_edit := true
			for idx: int in ids:
				if not logic.can_edit(idx):
					all_edit = false
					break
			if all_edit:
				for idx: int in ids:
					logic.set_cell_direct(idx, IslandsLogic.SEA)
				pool_done = true
				break
		if pool_done:
			break
	screen.logic = logic
	screen.elapsed_time = 84.0
	screen._setup_game({})
	screen.timer_label.text = "01:24"
	return {
		"meta": {"scenario": "islands", "preset": str(opts["preset"]), "size": n, "_board_ref": screen.board},
		"rois": [],
	}


func _collect_islands_rois(board: IslandsBoard) -> Array:
	var rois: Array = []
	var xform := board.get_global_transform_with_canvas()
	var n := board.logic.puzzle.size
	for clue_idx in board.logic.puzzle.clue_indices:
		var rect := board.cell_rect(clue_idx % n, clue_idx / n)
		var center := xform * rect.get_center()
		rois.append({
			"label": "clue_%d_at_%d" % [board.logic.puzzle.clues[clue_idx], clue_idx],
			"number": board.logic.puzzle.clues[clue_idx],
			"cx": snappedf(center.x, 0.01),
			"cy": snappedf(center.y, 0.01),
			"radius": snappedf(rect.size.x * 0.40, 0.01),
		})
	return rois


func _setup_tents_scenario(container: Control, opts: Dictionary) -> Dictionary:
	var screen := TENTS_SCENE.instantiate()
	screen._suppress_auto_resume = true
	container.add_child(screen)
	var puzzle := TentsGenerator.generate(7, 42)
	var logic := TentsLogic.new(puzzle)
	var sol := puzzle.solve()
	var tents_placed := 0
	for i in sol.size():
		if sol[i] == 1 and tents_placed < 5:
			logic.apply_stroke([{"index": i, "to": TentsLogic.TENT}])
			tents_placed += 1
		elif sol[i] == 0 and logic.can_edit(i) and (i % 4 == 0):
			logic.apply_stroke([{"index": i, "to": TentsLogic.GRASS}])
	# Add one touching-tent conflict for error-cue verification.
	for i in sol.size():
		if logic.cells[i] == TentsLogic.TENT:
			for nb in puzzle.king_neighbors[i]:
				if logic.can_edit(nb) and logic.cells[nb] != TentsLogic.TENT:
					logic.apply_stroke([{"index": nb, "to": TentsLogic.TENT}])
					break
			break
	screen.logic = logic
	screen.elapsed_time = 72.0
	screen._setup_game({})
	screen.timer_label.text = "01:12"
	return {
		"meta": {"scenario": "tents", "preset": str(opts["preset"]), "size": puzzle.size, "_board_ref": screen.board},
		"rois": [],
	}


func _collect_tents_rois(board: TentsBoard) -> Array:
	var rois: Array = []
	var xform := board.get_global_transform_with_canvas()
	var grid := board.grid_rect()
	var n := board.logic.puzzle.size
	var side := grid.size.x / n
	for r in n:
		var center := xform * Vector2(grid.position.x - side * 0.46, grid.position.y + (r + 0.5) * side)
		rois.append({
			"label": "row_%d_clue_%d" % [r, board.logic.puzzle.row_clues[r]],
			"number": board.logic.puzzle.row_clues[r],
			"cx": snappedf(center.x, 0.01),
			"cy": snappedf(center.y, 0.01),
			"radius": snappedf(side * 0.34, 0.01),
		})
	for c in n:
		var center := xform * Vector2(grid.position.x + (c + 0.5) * side, grid.position.y - side * 0.46)
		rois.append({
			"label": "col_%d_clue_%d" % [c, board.logic.puzzle.col_clues[c]],
			"number": board.logic.puzzle.col_clues[c],
			"cx": snappedf(center.x, 0.01),
			"cy": snappedf(center.y, 0.01),
			"radius": snappedf(side * 0.34, 0.01),
		})
	return rois


func _write_json(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()
