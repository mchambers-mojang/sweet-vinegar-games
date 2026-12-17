extends SceneTree

## Headless screenshot comparison & visual diff CLI tool.
##
## Compares a "before" and "after" rendered screenshot, optionally loads ROI
## metadata and legibility reports, computes pixel diffs + contrast deltas, and
## emits a diff heatmap PNG and side-by-side comparison sheet PNG.
##
## Usage:
##   godot --headless --path . -s res://tools/visual_verify/compare_screenshots.gd -- \
##     --before=path/before.png --after=path/after.png \
##     [--meta=path/after.meta.json] \
##     [--before-report=path/before.report.json] \
##     [--after-report=path/after.report.json] \
##     [--out-diff=path/diff.png] \
##     [--out-sheet=path/compare.png] \
##     [--out-report=path/compare.json]

const VisualMetrics := preload("res://tools/visual_verify/visual_metrics.gd")


func _init() -> void:
	var opts := _parse_args()
	var before_path := str(opts.get("before", ""))
	var after_path := str(opts.get("after", ""))
	if before_path.is_empty() or after_path.is_empty():
		printerr("Usage: compare_screenshots.gd -- --before=<png> --after=<png> [--meta=<json>] [--before-report=<json>] [--after-report=<json>] [--out-diff=<png>] [--out-sheet=<png>] [--out-report=<json>]")
		quit(2)
		return

	var before_img := Image.load_from_file(before_path)
	var after_img := Image.load_from_file(after_path)
	if before_img == null or after_img == null:
		printerr("Failed to load input images: before=%s after=%s" % [before_path, after_path])
		quit(2)
		return
	before_img.convert(Image.FORMAT_RGBA8)
	after_img.convert(Image.FORMAT_RGBA8)

	var rois: Array = []
	var meta_path := str(opts.get("meta", ""))
	if not meta_path.is_empty() and FileAccess.file_exists(meta_path):
		var meta = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
		if meta is Dictionary:
			rois = meta.get("rois", [])

	var diff_stats := VisualMetrics.compare_images(before_img, after_img, rois)
	var diff_img := VisualMetrics.build_diff_image(before_img, after_img)

	var out_diff := str(opts.get("out_diff", ""))
	if not out_diff.is_empty():
		diff_img.save_png(out_diff)

	var out_sheet := str(opts.get("out_sheet", ""))
	if not out_sheet.is_empty():
		var sheet := VisualMetrics.build_comparison_sheet(before_img, after_img, diff_img, rois, 4)
		sheet.save_png(out_sheet)

	var metric_deltas := _compare_reports(
		str(opts.get("before_report", "")),
		str(opts.get("after_report", ""))
	)

	var report := {
		"before": before_path,
		"after": after_path,
		"pixel_diff": diff_stats,
		"legibility_delta": metric_deltas,
		"out_diff": out_diff,
		"out_sheet": out_sheet,
	}

	var out_report := str(opts.get("out_report", ""))
	if not out_report.is_empty():
		var f := FileAccess.open(out_report, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(report, "\t"))
			f.close()

	print("COMPARE before=%s after=%s" % [before_path, after_path])
	print("  changed_pixels=%d (%.2f%%) | mae=%.3f | rmse=%.3f | max_diff=%.3f" % [
		int(diff_stats.get("changed_pixels", 0)),
		float(diff_stats.get("changed_percent", 0.0)),
		float(diff_stats.get("mae", 0.0)),
		float(diff_stats.get("rmse", 0.0)),
		float(diff_stats.get("max_channel_diff", 0.0)),
	])
	if not metric_deltas.is_empty():
		print("  min_contrast: %.2f -> %.2f (%+.2f) | failed_rois: %d -> %d | max_washout: %.2f -> %.2f" % [
			float(metric_deltas["before_min_contrast"]),
			float(metric_deltas["after_min_contrast"]),
			float(metric_deltas["contrast_delta"]),
			int(metric_deltas["before_failed_rois"]),
			int(metric_deltas["after_failed_rois"]),
			float(metric_deltas["before_max_washout"]),
			float(metric_deltas["after_max_washout"]),
		])
	if not out_sheet.is_empty():
		print("  sheet=%s" % out_sheet)
	if not out_diff.is_empty():
		print("  diff=%s" % out_diff)
	quit(0)


func _compare_reports(before_path: String, after_path: String) -> Dictionary:
	if before_path.is_empty() or after_path.is_empty():
		return {}
	if not FileAccess.file_exists(before_path) or not FileAccess.file_exists(after_path):
		return {}
	var b = JSON.parse_string(FileAccess.get_file_as_string(before_path))
	var a = JSON.parse_string(FileAccess.get_file_as_string(after_path))
	if not (b is Dictionary) or not (a is Dictionary):
		return {}
	var b_min := float(b.get("min_fg_bg_contrast", 0.0))
	var a_min := float(a.get("min_fg_bg_contrast", 0.0))
	return {
		"before_passed": bool(b.get("passed", false)),
		"after_passed": bool(a.get("passed", false)),
		"before_min_contrast": b_min,
		"after_min_contrast": a_min,
		"contrast_delta": snappedf(a_min - b_min, 0.001),
		"before_failed_rois": int(b.get("failed_roi_count", 0)),
		"after_failed_rois": int(a.get("failed_roi_count", 0)),
		"before_max_washout": float(b.get("max_clipped_white_ratio", 0.0)),
		"after_max_washout": float(a.get("max_clipped_white_ratio", 0.0)),
	}


func _parse_args() -> Dictionary:
	var opts := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			var eq := arg.find("=")
			var key := arg.substr(2, eq - 2).replace("-", "_")
			opts[key] = arg.substr(eq + 1)
	return opts
