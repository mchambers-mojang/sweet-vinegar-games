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
const NONOGRAMS_SCENE := preload("res://scenes/nonograms_game.tscn")
const MINESWEEPER_SCENE := preload("res://scenes/minesweeper_game.tscn")
const PIPES_SCENE := preload("res://scenes/pipes_game.tscn")
const ISLANDS_SCENE := preload("res://scenes/islands_game.tscn")
const TENTS_SCENE := preload("res://scenes/tents_game.tscn")
const HARBOR_SCENE := preload("res://scenes/harbor_game.tscn")
const PARCEL_POST_SCENE := preload("res://scenes/parcel_post_game.tscn")
const CALCUDOKU_SCENE := preload("res://scenes/calcudoku_game.tscn")
const COLLECTION_STATS_SCENE := preload("res://scenes/collection_stats.tscn")
const SETTINGS_PATH := "user://settings.cfg"

var _settings_existed: bool = false
var _settings_backup: PackedByteArray = PackedByteArray()
var _custom_palettes_backup: Array = []
var _active_custom_backup: int = -1
var _mode_backup: String = "neon"
var _low_processor_mode_backup: bool = false


func _ready() -> void:
	_backup_user_state()
	call_deferred("_run")


func _backup_user_state() -> void:
	_low_processor_mode_backup = OS.low_processor_usage_mode
	_mode_backup = AppTheme.palette.get_mode()
	_custom_palettes_backup = AppTheme.palette.custom_palettes.duplicate(true)
	_active_custom_backup = AppTheme.palette.active_custom_palette_index
	if FileAccess.file_exists(SETTINGS_PATH):
		_settings_existed = true
		_settings_backup = FileAccess.get_file_as_bytes(SETTINGS_PATH)


func _restore_user_state() -> void:
	OS.low_processor_usage_mode = _low_processor_mode_backup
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

	# Ensure every settle frame renders even when project low_processor_mode is enabled.
	OS.low_processor_usage_mode = false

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
		# Deterministic light-background custom palette (navy/purple/crimson on crisp paper)
		var idx := AppTheme.palette.add_custom_palette(
			"VerifyLight",
			Color(0.96, 0.97, 0.99),
			Color(0.07, 0.16, 0.45),
			Color(0.42, 0.10, 0.56),
			Color(0.72, 0.06, 0.18)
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
	elif str(opts["scenario"]) == "crosslights":
		meta = _setup_crosslights_scenario(container, str(opts["preset"]))
	elif str(opts["scenario"]) == "micro_tutorial":
		var setup := _setup_micro_tutorial_scenario(container, opts)
		meta = setup["meta"]
		rois = setup["rois"]
	elif str(opts["scenario"]) == "nonograms":
		var setup := await _setup_nonograms_scenario(container, opts)
		meta = setup["meta"]
		rois = setup["rois"]
	elif str(opts["scenario"]) == "minesweeper":
		var setup := _setup_minesweeper_scenario(container, opts)
		meta = setup["meta"]
		rois = setup["rois"]
	elif str(opts["scenario"]) == "pipes":
		var setup := _setup_pipes_scenario(container, opts)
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
	elif str(opts["scenario"]) == "harbor":
		meta = _setup_harbor_scenario(container, str(opts["preset"]))
	elif str(opts["scenario"]) == "parcel_post":
		meta = await _setup_parcel_post_scenario(container, str(opts["preset"]))
	elif str(opts["scenario"]) == "calcudoku":
		var setup := _setup_calcudoku_scenario(container, opts)
		meta = setup["meta"]
		rois = setup["rois"]
	elif str(opts["scenario"]) == "collection_stats":
		var setup := _setup_collection_stats_scenario(container, opts)
		meta = setup["meta"]
		rois = setup["rois"]
	else:
		push_error("VisualVerify: unknown scenario '%s'" % str(opts["scenario"]))

	# Wait for layout, redraws, and WorldEnvironment glow buffers to settle
	var frames := int(opts["settle_frames"])
	for _i in range(frames):
		await RenderingServer.frame_post_draw

	# Refresh ROI coordinates after layout has settled
	if str(opts["scenario"]) == "crosslights" and meta.has("_board_ref"):
		var board_node: CrosslightsBoard = meta["_board_ref"]
		meta.erase("_board_ref")
		var xform := get_viewport().get_final_transform() * board_node.get_global_transform_with_canvas()
		var grid := xform * board_node.tiles_rect()
		var side := grid.size.x / board_node.logic.side
		meta["board_rect"] = {"x": grid.position.x, "y": grid.position.y, "w": grid.size.x,
				"h": grid.size.y, "cell_size": side}
		for edge in board_node.logic.ports + board_node.logic.ends:
			var center := xform * board_node.edge_center(edge)
			rois.append({"label": "edge_%d" % edge, "cx": center.x, "cy": center.y, "radius": side * 0.26})
	elif str(opts["scenario"]) == "number_path" and meta.has("_board_ref"):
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
	elif str(opts["scenario"]) == "nonograms" and meta.has("_board_ref"):
		var board_node: NonogramsBoard = meta["_board_ref"]
		meta.erase("_board_ref")
		var xform := get_viewport().get_final_transform() * board_node.get_global_transform_with_canvas()
		var grid := xform * board_node.grid_rect()
		if board_node.is_picture_revealed():
			grid = xform * board_node._compute_reveal_grid()
			# The modal covers the board. Measure the visible artwork instead.
			var preview := container.find_child("RevealedArtwork", true, false) as NonogramsBoard.ArtworkPreview
			if preview:
				grid = preview.get_global_transform_with_canvas() * preview.art_rect()
				grid.position += Vector2(preview.get_window().position)
				grid = get_viewport().get_final_transform() * grid
		rois = _collect_nonograms_rois(board_node, grid, xform)
		meta["board_rect"] = {
			"x": grid.position.x,
			"y": grid.position.y,
			"w": grid.size.x,
			"h": grid.size.y,
			"cell_size": grid.size.x / board_node.logic.size,
		}
	elif str(opts["scenario"]) == "minesweeper" and meta.has("_board_ref"):
		var board_node: MinesweeperBoard = meta["_board_ref"]
		meta.erase("_board_ref")
		rois = _collect_minesweeper_rois(board_node)
		var gpos := board_node.get_global_transform_with_canvas().origin
		var grid := board_node.grid_rect()
		meta["board_rect"] = {
			"x": gpos.x + grid.position.x,
			"y": gpos.y + grid.position.y,
			"w": grid.size.x,
			"h": grid.size.y,
			"cell_size": grid.size.x / board_node.logic.puzzle.size,
		}
	elif str(opts["scenario"]) == "pipes" and meta.has("_board_ref"):
		var board_node: PipesBoard = meta["_board_ref"]
		meta.erase("_board_ref")
		rois = _collect_pipes_rois(board_node)
		var gpos := board_node.get_global_transform_with_canvas().origin
		var grid := board_node.grid_rect()
		meta["board_rect"] = {
			"x": gpos.x + grid.position.x,
			"y": gpos.y + grid.position.y,
			"w": grid.size.x,
			"h": grid.size.y,
			"cell_size": grid.size.x / board_node.logic.puzzle.size,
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
	elif str(opts["scenario"]) == "harbor" and meta.has("_board_ref"):
		var board_node: HarborBoard = meta["_board_ref"]
		meta.erase("_board_ref")
		var xform := get_viewport().get_final_transform() * board_node.get_global_transform_with_canvas()
		rois = _collect_harbor_rois(board_node, xform)
		var grid := xform * board_node.grid_rect()
		meta["board_rect"] = {"x": grid.position.x, "y": grid.position.y, "w": grid.size.x,
				"h": grid.size.y, "cell_size": grid.size.x / (board_node.logic.puzzle.size + 1)}
	elif str(opts["scenario"]) == "parcel_post" and meta.has("_board_ref"):
		var board_node: ParcelPostBoard = meta["_board_ref"]
		meta.erase("_board_ref")
		var xform := get_viewport().get_final_transform() * board_node.get_global_transform_with_canvas()
		rois = _collect_parcel_post_rois(board_node, xform)
		var grid := xform * board_node.grid_rect()
		meta["board_rect"] = {"x": grid.position.x, "y": grid.position.y, "w": grid.size.x,
				"h": grid.size.y, "cell_size": grid.size.x / (board_node.logic.size + 0.18)}
	elif str(opts["scenario"]) == "calcudoku" and meta.has("_board_ref"):
		var board_node: CalcudokuBoard = meta["_board_ref"]
		meta.erase("_board_ref")
		rois = _collect_calcudoku_rois(board_node)
		var xform := board_node.get_global_transform_with_canvas()
		var rect := board_node.grid_rect()
		var tl := xform * rect.position
		meta["board_rect"] = {
			"x": tl.x,
			"y": tl.y,
			"w": rect.size.x,
			"h": rect.size.y,
			"cell_size": rect.size.x / float(board_node.logic.grid_size),
		}
	elif str(opts["scenario"]) == "collection_stats" and meta.has("_screen_ref"):
		var stats_screen: CollectionStatsScreen = meta["_screen_ref"]
		meta.erase("_screen_ref")
		rois = _collect_collection_stats_rois(stats_screen)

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
	if str(opts["scenario"]) in ["nonograms", "minesweeper", "pipes", "calcudoku"]:
		thresholds["min_badge_cell_contrast"] = 1.0
	elif str(opts["scenario"]) in ["islands", "tents", "harbor", "collection_stats"]:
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
	board.set_path(path, false)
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


func _setup_crosslights_scenario(container: Control, preset: String) -> Dictionary:
	var screen := (load(Scenes.CROSSLIGHTS_GAME) as PackedScene).instantiate() as DeductionGameScreen
	screen._suppress_auto_resume = true
	container.add_child(screen)
	var tier := 0 if preset == "starter" else (1 if preset == "conflict" else 2)
	var detours := {"detours": 0, "detours_6": 3, "detours_7": 9, "detours_8": 4}
	if detours.has(preset):
		tier = CrosslightsLogic.DETOURS
	var model: CrosslightsLogic
	if preset.begins_with("classic_") or preset in ["detours_challenge", "detours_hard", "detours_expert", "detours_master"]:
		tier = CrosslightsLogic.DIFFICULTIES.find(preset.get_slice("_", 1).capitalize())
		var rules := CrosslightsLogic.CLASSIC if preset.begins_with("classic_") else CrosslightsLogic.WITH_WALLS
		model = CrosslightsGenerator.generate_open(tier, 0, Callable(), rules)
	else:
		if preset in ["expert", "master"]:
			tier = screen.config.tier_modes.find(preset)
		model = CrosslightsGenerator.generate(tier, detours.get(preset, 0))
	for i in (model.limit - 1 if tier >= 2 else 1):
		var move := model.hint()
		model.move(move.x, move.y)
	screen.logic = model
	screen._setup_game({})
	if tier != 1:
		var hint := model.hint_with_reason()
		screen.board.refresh(hint.index, hint.reason)
	screen.timer_label.text = "01:12"
	return {"scenario": "crosslights", "preset": preset, "tier": tier, "size": model.side, "_board_ref": screen.board}


func _setup_micro_tutorial_scenario(container: Control, opts: Dictionary) -> Dictionary:
	var preset := str(opts["preset"]).to_lower()
	var game_id := "slitherlink"
	var show_complete := false
	var advance_steps := 0
	for gid in MicroTutorial.SUPPORTED_GAMES:
		if preset.begins_with(gid):
			game_id = gid
			break
	if preset.ends_with("_complete"):
		show_complete = true
	elif preset.ends_with("_step2"):
		advance_steps = 1

	var topic := preset.trim_suffix("_step2").trim_suffix("_complete")
	var tutorial := MicroTutorial.present(container, game_id, Callable(), false, null, topic)
	tutorial.reduce_motion = true

	var steps_to_run := tutorial.steps.size() if show_complete else advance_steps
	for i in steps_to_run:
		var step: Dictionary = tutorial.steps[i]
		match game_id:
			"slitherlink":
				tutorial.active_board.move_requested.emit(int(step["edge"]), SlitherlinkLogic.LINE)
			"charge_grid":
				tutorial.active_board.move_requested.emit(int(step["source"]), int(step["target"]))
			"crosslights":
				tutorial.active_board.move_requested.emit(int(step.cell), int(step.value))
			"domino_weave":
				tutorial.active_board.placement_requested.emit(int(step["slot"]), step["pair"])
			"islands":
				tutorial.active_board.stroke_finished.emit([{"index": int(step["cell"]), "from": IslandsLogic.EMPTY, "to": IslandsLogic.SEA}])
			"minesweeper":
				tutorial.active_board.cell_tapped.emit(int(step["cell"]), str(step["action"]) == "flag")
			"pipes":
				tutorial.active_board.tile_tapped.emit(int(step["cell"]), false)
			"tents":
				tutorial.active_board.tent_toggled.emit(int(step["cell"]))
			"parcel_post":
				tutorial.active_board.drive_requested.emit(int(step.cell))
			"harbor":
				if step.has("line"):
					tutorial.active_board.line_tapped.emit(int(step.line))
				else:
					tutorial.active_board.cell_tapped.emit(int(step.cell), false)
			"calcudoku":
				tutorial.active_board.digit_entered.emit(int(step["cell"]), int(step["digit"]))
			"nonograms":
				tutorial.active_board.stroke_started.emit(int(step["cell"]), false)
			"aquarium":
				tutorial.active_board.cell_tapped.emit(int((step["cells"] as Array)[0]))
			"akari":
				tutorial.active_board.cell_tapped.emit(int(step["cell"]), false)
			"bridges":
				tutorial.active_board.move_requested.emit(int(step["route"]), int(step["value"]))
			"crown_grid":
				tutorial.active_board.crown_requested.emit(step["cell"])
			"skyscrapers":
				tutorial.active_board.move_requested.emit(int(step["cell"]), int(step["value"]))
			"sudoku":
				tutorial.active_board.select_cell(int(step["cell"]))
				tutorial._guides._on_sudoku_digit(int(step["digit"]))
			"shikaku":
				tutorial.active_board.rectangle_placed.emit(step["rect"])
			"eclipse_grid":
				var target_val := int(step["value"])
				var cell_idx := int(step["cell"])
				var eg_logic := tutorial.active_logic as EclipseGridLogic
				for _t in 3:
					if eg_logic.cells[cell_idx] == target_val:
						break
					tutorial.active_board.cell_tapped.emit(cell_idx)
			"number_path":
				for raw_pt in step["segment"]:
					tutorial.active_board.path_cell_entered.emit(raw_pt)
			"blockudoku":
				tutorial._guides._try_blockudoku_place(int(step["slot"]), step["pos"])

	return {
		"meta": {
			"scenario": "micro_tutorial",
			"preset": preset,
			"game_id": game_id,
			"step_index": tutorial.step_index,
			"is_completed": tutorial.is_completed,
		},
		"rois": [],
	}


func _setup_nonograms_scenario(container: Control, opts: Dictionary) -> Dictionary:
	var screen := NONOGRAMS_SCENE.instantiate()
	screen._suppress_auto_resume = true
	container.add_child(screen)

	var preset := str(opts["preset"]).to_lower()
	var is_reveal := preset in ["reveal", "reveal_dialog", "reveal_quick", "reveal_challenge"]
	var is_stroke := preset in ["stroke", "stroke_full"]
	var choice := "challenge" if is_stroke else preset.trim_prefix("reveal_")
	var n := 10 if choice in ["challenge", "10", "10x10"] else (5 if choice in ["quick", "5", "5x5"] else 7)
	var puzzle := NonogramsGenerator.generate(n, 0) if is_reveal or is_stroke else NonogramsGenerator.fallback_puzzle(n)
	var logic := NonogramsLogic.from_puzzle(puzzle)
	var sol: PackedByteArray = puzzle["solution"]

	if is_reveal:
		for i in n * n:
			logic.cells[i] = NonogramsLogic.FILLED if sol[i] == 1 else NonogramsLogic.MARKED_X
		logic._recompute_status()
		screen.logic = logic
		screen.elapsed_time = 64.2
		screen._setup_game({})
		screen.timer_label.text = "01:04"
		screen.board.start_picture_reveal(false)
		screen._refresh_controls()
		if preset == "reveal_dialog":
			screen._show_win_dialog()
	else:
		for c in n:
			logic.cells[c] = NonogramsLogic.FILLED if sol[c] == 1 else NonogramsLogic.MARKED_X
		for c in n:
			var idx := n + c
			if sol[idx] == 1:
				logic.cells[idx] = NonogramsLogic.FILLED
			elif c < 2:
				logic.cells[idx] = NonogramsLogic.MARKED_X
		var forced_conflict := false
		for c in n:
			var idx := 2 * n + c
			if sol[idx] == 1:
				logic.cells[idx] = NonogramsLogic.FILLED
			elif not forced_conflict:
				logic.cells[idx] = NonogramsLogic.FILLED
				forced_conflict = true
		for c in mini(4, n):
			var idx := 3 * n + c
			logic.cells[idx] = NonogramsLogic.FILLED if sol[idx] == 1 else NonogramsLogic.MARKED_X
		logic._recompute_status()

		screen.logic = logic
		screen._setup_game({})
		screen.timer_label.text = "01:42"
		var hint_cell := (n - 1) * n + (n / 2)
		screen.board.show_hint(hint_cell)
		screen._refresh_controls()

	if is_stroke:
		# Practice prevents the interrupted stroke from creating a save on teardown.
		screen._practice_code = PuzzleCode.parse("NONOGRAMS-10P-0")
		await RenderingServer.frame_post_draw
		var board: NonogramsBoard = screen.board
		var style: String = GameRulesRegistry.get_rule("nonograms", "drag_style")
		GameRulesRegistry.set_rule("nonograms", "drag_style", "straight")
		var start := Vector2i(2, 7) if preset == "stroke" else Vector2i(5, 0)
		var end := Vector2i(7, 7) if preset == "stroke" else Vector2i(5, 9)
		var touch := InputEventScreenTouch.new()
		touch.pressed = true
		touch.position = board.get_cell_rect(start.x, start.y).get_center()
		board._gui_input(touch)
		var drag := InputEventScreenDrag.new()
		drag.position = board.get_cell_rect(end.x, end.y).get_center()
		board._gui_input(drag)
		GameRulesRegistry.set_rule("nonograms", "drag_style", style)

	return {
		"meta": {
			"scenario": "nonograms",
			"preset": preset,
			"grid_size": n,
			"_board_ref": screen.board,
		},
		"rois": [],
	}


func _collect_nonograms_rois(board: NonogramsBoard, grid: Rect2, xform: Transform2D) -> Array:
	var rois: Array = []
	var n := board.logic.size
	var cs := grid.size.x / float(n)
	if board.is_picture_revealed():
		# Keep the boundary in the sample on large screens, not just flat interiors.
		var radius := clampf(cs * 0.55, 8.0, 20.0)
		# Sample boundary transitions between filled pixels and clean blank canvas.
		for r in n:
			for c in n - 1:
				var a := board.logic.cells[r * n + c] == NonogramsLogic.FILLED
				var b := board.logic.cells[r * n + c + 1] == NonogramsLogic.FILLED
				if a != b:
					var pt := grid.position + Vector2((c + 1) * cs, (r + 0.5) * cs)
					rois.append({
						"label": "reveal_edge_r%dc%d" % [r, c],
						"cx": snappedf(pt.x, 0.01),
						"cy": snappedf(pt.y, 0.01),
						"radius": snappedf(radius, 0.01),
					})
					if rois.size() >= 10:
						return rois
		return rois

	var radius := maxf(8.0, cs * 0.44)
	var local_cs := board.get_cell_size()
	if board.stroke_length() > 0:
		var badge := xform * board.stroke_badge_rect()
		rois.append({"label": "stroke_length", "number": board.stroke_length(),
				"cx": badge.get_center().x, "cy": badge.get_center().y, "radius": badge.size.y * 0.5})

	for r in n:
		var rect := board.get_row_clue_rect(r)
		var state := "conflict" if board.logic.row_conflict[r] != 0 else (
			"satisfied" if board.logic.row_satisfied[r] != 0 else "normal"
		)
		var local_pt := Vector2(rect.end.x - minf(rect.size.x * 0.35, local_cs * 0.45), rect.get_center().y)
		var pt := xform * local_pt
		rois.append({
			"label": "row_%d_%s" % [r, state],
			"cx": snappedf(pt.x, 0.01),
			"cy": snappedf(pt.y, 0.01),
			"radius": snappedf(radius, 0.01),
		})

	for c in n:
		var rect := board.get_col_clue_rect(c)
		var state := "conflict" if board.logic.col_conflict[c] != 0 else (
			"satisfied" if board.logic.col_satisfied[c] != 0 else "normal"
		)
		var local_pt := Vector2(rect.get_center().x, rect.end.y - minf(rect.size.y * 0.35, local_cs * 0.45))
		var pt := xform * local_pt
		rois.append({
			"label": "col_%d_%s" % [c, state],
			"cx": snappedf(pt.x, 0.01),
			"cy": snappedf(pt.y, 0.01),
			"radius": snappedf(radius, 0.01),
		})
	return rois


func _setup_minesweeper_scenario(container: Control, opts: Dictionary) -> Dictionary:
	var screen := MINESWEEPER_SCENE.instantiate()
	screen._suppress_auto_resume = true
	container.add_child(screen)

	var puzzle := MinesweeperGenerator.generate(9, 101)
	var model := MinesweeperLogic.new(puzzle)
	model.reveal(puzzle.start_index)
	var last_hint: Dictionary = {}
	for _step in 6:
		var res := model.use_hint()
		if res.has("hint"):
			last_hint = res["hint"]

	screen.logic = model
	screen.elapsed_time = 47.0
	screen._setup_game({})
	if not last_hint.is_empty():
		screen._last_hint_message = str(last_hint.get("message", ""))
		screen.board.set_hint_highlight(int(last_hint.get("index", -1)), last_hint.get("clues", PackedInt32Array()))
		screen._refresh_controls()
	screen.timer_label.text = "00:47"
	screen.board.queue_redraw()

	return {
		"meta": {
			"scenario": "minesweeper",
			"preset": str(opts["preset"]),
			"size": puzzle.size,
			"_board_ref": screen.board,
		},
		"rois": [],
	}


func _collect_minesweeper_rois(board: MinesweeperBoard) -> Array:
	var rois: Array = []
	var xform := board.get_global_transform_with_canvas()
	var n := board.logic.puzzle.size
	var grid := board.grid_rect()
	var side := grid.size.x / n
	var radius := side * 0.42
	for i in board.logic.cells.size():
		var st := board.logic.cells[i]
		var num := board.logic.puzzle.counts[i]
		if st == MinesweeperLogic.REVEALED and num > 0:
			var center := xform * board.cell_rect(i).get_center()
			rois.append({
				"label": "num_%d_r%dc%d" % [num, i / n, i % n],
				"number": num,
				"cx": snappedf(center.x, 0.01),
				"cy": snappedf(center.y, 0.01),
				"radius": snappedf(radius, 0.01),
			})
		elif st == MinesweeperLogic.FLAGGED:
			var center := xform * board.cell_rect(i).get_center()
			rois.append({
				"label": "flag_r%dc%d" % [i / n, i % n],
				"number": 0,
				"cx": snappedf(center.x, 0.01),
				"cy": snappedf(center.y, 0.01),
				"radius": snappedf(radius, 0.01),
			})
		if rois.size() >= 14:
			break
	return rois


func _setup_pipes_scenario(container: Control, opts: Dictionary) -> Dictionary:
	var screen := PIPES_SCENE.instantiate()
	screen._suppress_auto_resume = true
	container.add_child(screen)

	var preset := str(opts["preset"]).to_lower()
	var is_torus := preset == "torus"
	var rule_set := PipesPuzzle.RULE_TORUS if is_torus else PipesPuzzle.RULE_CLASSIC
	if preset in ["split", "split_4", "split_8"]:
		rule_set = PipesPuzzle.RULE_SPLIT
	var n := 4 if preset == "split_4" else (8 if preset == "split_8" else 6)
	var puzzle := PipesGenerator.generate(n, 202, Callable(), rule_set)
	var model := PipesLogic.new(puzzle)
	var last_res: Dictionary = {}
	var steps := 14 if is_torus else 6
	if puzzle.is_split():
		steps = maxi(1, n * n / 2)
	for _step in steps:
		if model.is_completed:
			break
		last_res = model.use_hint()

	screen.logic = model
	screen.elapsed_time = 38.0
	screen._setup_game({})
	if last_res.get("changed", false):
		screen._last_hint_message = str(last_res.get("message", ""))
		screen.board.set_hint_highlight(int(last_res.get("index", -1)))
		screen._refresh_controls()
	screen.timer_label.text = "00:38"
	screen.board.queue_redraw()

	return {
		"meta": {
			"scenario": "pipes",
			"preset": str(opts["preset"]),
			"size": puzzle.size,
			"rule_set": rule_set,
			"_board_ref": screen.board,
		},
		"rois": [],
	}


func _collect_pipes_rois(board: PipesBoard) -> Array:
	var rois: Array = []
	var xform := board.get_global_transform_with_canvas()
	var n := board.logic.puzzle.size
	var grid := board.grid_rect()
	var side := grid.size.x / n
	var radius := side * 0.44
	var src := board.logic.puzzle.source_index
	var src_b := board.logic.puzzle.source_b_index
	for idx: int in [src, src_b]:
		if idx < 0:
			continue
		var src_center := xform * board.cell_rect(idx).get_center()
		rois.append({
			"label": "source_r%dc%d" % [idx / n, idx % n],
			"cx": snappedf(src_center.x, 0.01),
			"cy": snappedf(src_center.y, 0.01),
			"radius": snappedf(side * 0.23 if src_b >= 0 else radius, 0.01),
		})
	if board.logic.puzzle.is_torus():
		for i in board.logic.masks.size():
			var m := board.logic.masks[i]
			for d in PipesPuzzle.DIRS:
				if (m & d) != 0 and PipesPuzzle.is_border_edge(i, d, n):
					var dir_v := PipesBoard._dir_vector(d)
					var portal_local := board.cell_rect(i).get_center() + dir_v * (side * 0.26)
					var center := xform * portal_local
					rois.append({
						"label": "torus_portal_r%dc%d" % [i / n, i % n],
						"cx": snappedf(center.x, 0.01),
						"cy": snappedf(center.y, 0.01),
						"radius": snappedf(side * 0.34, 0.01),
					})
					break
			if rois.size() >= 6:
				break
	for i in board.logic.masks.size():
		if i == src or i == src_b:
			continue
		if board.logic.powered[i] != 0:
			var center := xform * board.cell_rect(i).get_center()
			rois.append({
				"label": "powered_r%dc%d" % [i / n, i % n],
				"cx": snappedf(center.x, 0.01),
				"cy": snappedf(center.y, 0.01),
				"radius": snappedf(radius, 0.01),
			})
		if rois.size() >= 10:
			break
	return rois


func _setup_islands_scenario(container: Control, opts: Dictionary) -> Dictionary:
	var screen := ISLANDS_SCENE.instantiate()
	screen._suppress_auto_resume = true
	container.add_child(screen)
	var puzzle := IslandsGenerator.generate(7, 42)
	var logic := IslandsLogic.new(puzzle)
	var sol := puzzle.solve()
	var painted := 0
	for i in sol.size():
		if sol[i] == 1 and painted < 11:
			logic.set_cell_direct(i, IslandsLogic.SEA)
			painted += 1
		elif sol[i] == 0 and logic.can_edit(i) and (i % 5 == 0):
			logic.set_cell_direct(i, IslandsLogic.LAND)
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


func _setup_parcel_post_scenario(container: Control, preset: String) -> Dictionary:
	var screen := PARCEL_POST_SCENE.instantiate()
	container.add_child(screen)
	var code := PuzzleCode.new()
	code.entry = GameRegistry.get_entry("parcel_post")
	code.option = 0 if preset == "starter" else (1 if preset == "conflict" else 2)
	if preset in ["hard", "expert"]:
		var config := code.entry.menu_config
		code = PuzzleCode.example(code.entry, config.build_launch_params(config.tier_modes.find(preset)))
	screen.launch_practice(code, Scenes.GAME_PICKER)
	screen.set_process(false)
	while screen._generator.is_running():
		await get_tree().process_frame
	for i: int in screen.logic.route.slice(1, [2, 5, 4, 6, 7][code.option]):
		screen._on_drive(i)
	# The badge ROI is at the destination, not partway along the last street.
	screen.board._motion.clear()
	if preset == "conflict":
		screen._on_drive(7)
	else:
		screen._on_hint()
	screen.timer_label.text = "01:12"
	return {"scenario": "parcel_post", "preset": preset, "tier": code.option, "_board_ref": screen.board}


func _collect_parcel_post_rois(board: ParcelPostBoard, xform: Transform2D) -> Array:
	var rois := []
	for i in board.logic.stops.length():
		var item := board.logic.stops[i]
		if item == "." or (board.logic.served(i) and i != board.logic.at):
			continue
		var rect := xform * board.cell_rect(i)
		var van := i == board.logic.at
		var offset := ParcelPostBoard.BADGE_OFFSET if van else ParcelPostBoard.LETTER_OFFSET
		var center := rect.get_center() + rect.size * offset
		rois.append({"label": ("van_" if van else "stop_") + item, "cx": center.x, "cy": center.y,
				"radius": rect.size.x * (0.15 if van else 0.23)})
	return rois


func _setup_harbor_scenario(container: Control, preset: String) -> Dictionary:
	var screen := HARBOR_SCENE.instantiate()
	screen._suppress_auto_resume = true
	container.add_child(screen)
	var n: int = {"starter": 5, "hard": 9, "expert": 10}.get(preset, 7)
	var model := HarborLogic.new(HarborGenerator.generate(n, 42) if n > 7 else HarborGenerator.example(n))
	if n == 5:
		model.mark(2, HarborLogic.SHIP)
		model.mark(3, HarborLogic.SHIP)
		model.fill_line(1)
	elif n == 7:
		for i in [0, 7, 14, 21, 17, 13, 6]:
			model.mark(i, HarborLogic.SHIP)
		model.fill_line(2)
		model.mark(8, HarborLogic.WATER)
		if preset == "conflict":
			model.mark(15, HarborLogic.SHIP)
	else:
		for i in n:
			model.mark(model.hint_cell(), HarborLogic.SHIP)
	screen.logic = model
	screen._setup_game({"fleet_marks": 0b0100 if n == 5 else 0b00100101})
	if preset != "conflict":
		screen.board.hint = model.hint_cell()
		screen._refresh()
	screen.timer_label.text = "01:12"
	return {"scenario": "harbor", "preset": preset, "size": n, "_board_ref": screen.board}


func _collect_harbor_rois(board: HarborBoard, xform: Transform2D) -> Array:
	var rois := []
	for button: Button in board.get_node("%Fleet").get_children():
		var transform := get_viewport().get_final_transform() * button.get_global_transform_with_canvas()
		var rect := transform * Rect2(Vector2.ZERO, button.size)
		var center := rect.get_center()
		rois.append({"label": "ship_%d" % button.get_index(), "cx": center.x, "cy": center.y,
				"radius": rect.size.y * 0.44})
	for line in board.logic.counts.size():
		var rect := xform * board.line_rect(line)
		var center := rect.get_center()
		rois.append({"label": "line_%d" % line, "number": board.logic.puzzle.targets[line],
				"cx": center.x, "cy": center.y, "radius": rect.size.x * 0.36})
	return rois


func _setup_calcudoku_scenario(container: Control, opts: Dictionary) -> Dictionary:
	var screen := CALCUDOKU_SCENE.instantiate()
	screen._suppress_auto_resume = true
	container.add_child(screen)

	var preset := str(opts["preset"]).to_lower()
	var n := 7 if preset == "expert" else 5
	var fb := CalcudokuGenerator._raw_fallback(n)
	var model := CalcudokuLogic.new()
	model.setup(n, fb["cages"], fb["solution"])
	var sol: PackedInt32Array = fb["solution"]

	if n == 5:
		model.set_value(0, sol[0])
		model.set_value(1, sol[1])
		model.set_value(5, sol[5])
		model.set_value(2, sol[2])
		model.set_value(3, sol[3])
		model.set_value(6, 4)
		model.set_value(7, 5)
		model.set_value(10, 3)
		model.set_value(11, 3)
		model.toggle_note(12, 1)
		model.toggle_note(12, 2)
		model.toggle_note(12, 4)
		model.toggle_note(12, 5)
		model.toggle_note(17, 1)
		model.toggle_note(17, 3)
		model.toggle_note(17, 5)
	else:
		for idx in [0, 7, 1, 8, 4, 5, 31]:
			model.set_value(idx, sol[idx])
		model.toggle_note(14, 1)
		model.toggle_note(14, 2)
		model.toggle_note(14, 4)
		model.toggle_note(14, 6)
		model.toggle_note(14, 7)
		model.toggle_note(24, 3)
		model.toggle_note(24, 5)
		model.toggle_note(24, 7)

	screen.logic = model
	screen.elapsed_time = 84.0
	screen._setup_game({})
	screen.timer_label.text = "01:24"
	screen.board.selected = 12 if n == 5 else 14
	screen.board.queue_redraw()

	return {
		"meta": {
			"scenario": "calcudoku",
			"preset": preset,
			"grid_size": n,
			"_board_ref": screen.board,
		},
		"rois": [],
	}


func _collect_calcudoku_rois(board: CalcudokuBoard) -> Array:
	var rois: Array = []
	var xform := board.get_global_transform_with_canvas()
	var rect := board.grid_rect()
	var n := board.logic.grid_size
	var side := rect.size.x / float(n)
	var digit_radius := side * 0.28

	for i in board.logic.total_cells():
		if board.logic.values[i] <= 0:
			continue
		var r := i / n
		var c := i % n
		var ci := board.logic.cell_to_cage[i]
		var is_clue_cell: bool = int(board.logic.cages[ci]["cells"][0]) == i
		var local_c := rect.position + Vector2((c + 0.5) * side, (r + (0.60 if is_clue_cell else 0.52)) * side)
		var screen_c := xform * local_c
		var tag := "dup" if board.logic.cell_duplicate[i] else (
			"err" if board.logic.cage_state[ci] == CalcudokuLogic.CAGE_ERROR else "ok"
		)
		rois.append({
			"label": "cell_%d_v%d_%s" % [i, board.logic.values[i], tag],
			"number": board.logic.values[i],
			"cx": snappedf(screen_c.x, 0.01),
			"cy": snappedf(screen_c.y, 0.01),
			"radius": snappedf(digit_radius, 0.01),
		})

	var keys := board._keys_rect()
	var count := n + 1
	var gap := 5.0
	var key_w := (keys.size.x - gap * float(count - 1)) / float(count)
	var key_r := minf(key_w, keys.size.y) * 0.34
	for slot in [0, n - 1]:
		var local_k := Vector2(keys.position.x + float(slot) * (key_w + gap) + key_w * 0.5, keys.position.y + keys.size.y * 0.5)
		var screen_k := xform * local_k
		rois.append({
			"label": "key_%d" % (slot + 1),
			"number": slot + 1,
			"cx": snappedf(screen_k.x, 0.01),
			"cy": snappedf(screen_k.y, 0.01),
			"radius": snappedf(key_r, 0.01),
		})
	return rois


class _VisualMockStatsStore:
	var counters: Dictionary = {}
	var histories: Dictionary = {}

	func set_counter(game_id: String, key: String, value: int) -> void:
		if not counters.has(game_id):
			counters[game_id] = {}
		counters[game_id][key] = value

	func get_counter(game_id: String, key: String) -> int:
		return int(counters.get(game_id, {}).get(key, 0))

	func get_counters(game_id: String) -> Dictionary:
		return (counters.get(game_id, {}) as Dictionary).duplicate()

	func record(game_id: String, entry: Dictionary) -> void:
		if not histories.has(game_id):
			histories[game_id] = []
		histories[game_id].append(entry)

	func get_history(game_id: String) -> Array:
		return (histories.get(game_id, []) as Array).duplicate()


func _setup_collection_stats_scenario(container: Control, opts: Dictionary) -> Dictionary:
	var preset := str(opts["preset"]).to_lower()
	var store := _VisualMockStatsStore.new()
	if preset != "empty":
		store.set_counter("sudoku", "games_started", 14)
		store.set_counter("sudoku", "games_won", 12)
		store.set_counter("sudoku", "best_streak", 7)
		store.set_counter("sudoku", "best_d0", 48200)
		store.record("sudoku", {"type": "completion", "difficulty": 0, "rule_set": 0, "time": 48.2})
		store.record("sudoku", {"type": "completion", "difficulty": 2, "rule_set": 0, "time": 134.8})
		store.record("sudoku", {"type": "completion", "difficulty": 1, "rule_set": 0, "time": 92.4})

		store.set_counter("minesweeper", "games_started", 11)
		store.set_counter("minesweeper", "games_won", 9)
		store.set_counter("minesweeper", "unassisted_wins", 7)
		store.set_counter("minesweeper", "best_streak", 5)
		store.set_counter("minesweeper", "best_s6", 29500)
		store.record("minesweeper", {"type": "completion", "size": 6, "time": 29.5, "hints_used": 0})
		store.record("minesweeper", {"type": "completion", "size": 9, "time": 64.1, "hints_used": 0})

		store.set_counter("akari", "games_started", 7)
		store.set_counter("akari", "games_won", 6)
		store.set_counter("akari", "unassisted_wins", 5)
		store.set_counter("akari", "best_streak", 4)
		store.set_counter("akari", "best_s7", 41200)
		store.record("akari", {"type": "completion", "size": 7, "time": 53.0, "hints_used": 1})
		store.record("akari", {"type": "completion", "size": 7, "time": 41.2, "hints_used": 0})

		store.set_counter("crown_grid", "games_started", 6)
		store.set_counter("crown_grid", "games_won", 5)
		store.set_counter("crown_grid", "best_streak", 3)
		store.set_counter("crown_grid", "best_t1", 58000)
		store.record("crown_grid", {"type": "completion", "tier": 1, "rule_set": 0, "time": 58.0})

		store.set_counter("blockudoku", "games_played", 5)
		store.set_counter("blockudoku", "games_completed", 5)
		store.set_counter("blockudoku", "high_score", 480)
		store.set_counter("blockudoku", "best_turns", 38)
		store.record("blockudoku", {"type": "game_over", "score": 480, "turns": 38})

	var screen := COLLECTION_STATS_SCENE.instantiate() as CollectionStatsScreen
	screen._stats = store
	container.add_child(screen)
	return {
		"meta": {
			"scenario": "collection_stats",
			"preset": preset,
			"_screen_ref": screen,
		},
		"rois": [],
	}


func _collect_collection_stats_rois(screen: CollectionStatsScreen) -> Array:
	var rois: Array = []
	var vp_rect := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var candidates: Array[Control] = []
	if screen.title_label != null:
		candidates.append(screen.title_label)
	var hero := screen.find_child("HeroSolvedValue", true, false) as Control
	if hero != null:
		candidates.append(hero)
	var hero_started := screen.find_child("HeroStartedValue", true, false) as Control
	if hero_started != null:
		candidates.append(hero_started)
	var metrics := screen.find_child("HeadlineMetrics", true, false)
	if metrics != null:
		for tile in metrics.get_children():
			var labels := tile.find_children("*", "Label", true, false)
			if labels.size() >= 2:
				candidates.append(labels[1] as Control)
	for ctrl in candidates:
		var r := ctrl.get_global_rect()
		if r.size.x < 8.0 or r.size.y < 8.0 or not vp_rect.encloses(r):
			continue
		var lbl := ctrl as Label
		var text_w := r.size.x
		if lbl != null:
			var font := lbl.get_theme_font("font")
			var fsize := lbl.get_theme_font_size("font_size")
			text_w = minf(r.size.x, font.get_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x)
		var cx := r.position.x + maxf(10.0, text_w * 0.5)
		if lbl != null and lbl.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
			cx = r.end.x - maxf(10.0, text_w * 0.5)
		var cy := r.get_center().y
		var radius := clampf(minf(r.size.y * 0.65, maxf(text_w * 0.5, 14.0)), 10.0, 26.0)
		rois.append({
			"label": (lbl.text if lbl != null else ctrl.name).replace(" ", "_"),
			"cx": snappedf(cx, 0.01),
			"cy": snappedf(cy, 0.01),
			"radius": snappedf(radius, 0.01),
		})
	return rois


func _write_json(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()
