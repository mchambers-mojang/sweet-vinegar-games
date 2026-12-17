extends RefCounted

## Reusable perceptual visual verification metrics, contrast analyzers, and
## screenshot diff / comparison sheet builders for Sweet Vinegar Games.
##
## Pure GDScript + Image API — works both in GPU-rendered capture runs and in
## headless comparison/GUT test runs with zero external dependencies.

const DEFAULT_THRESHOLDS := {
	"min_contrast": 4.5,
	"min_edge_p95": 0.20,
	"min_badge_cell_contrast": 1.6,
	"max_clipped_white_ratio": 0.55,
	"min_stroke_ratio": 0.03,
}


## Convert a single sRGB channel in [0, 1] to linear light intensity.
static func srgb_to_linear(channel: float) -> float:
	var c := clampf(channel, 0.0, 1.0)
	if c <= 0.04045:
		return c / 12.92
	return pow((c + 0.055) / 1.055, 2.4)


## WCAG 2.1 relative luminance in [0, 1] for an sRGB Color.
static func relative_luminance(color: Color) -> float:
	var r := srgb_to_linear(color.r)
	var g := srgb_to_linear(color.g)
	var b := srgb_to_linear(color.b)
	return 0.2126 * r + 0.7152 * g + 0.0722 * b


## WCAG 2.1 contrast ratio in [1, 21] from two relative luminances.
static func contrast_from_luminance(l1: float, l2: float) -> float:
	var hi := maxf(l1, l2)
	var lo := minf(l1, l2)
	return (hi + 0.05) / (lo + 0.05)


## WCAG 2.1 contrast ratio in [1, 21] between two sRGB Colors.
static func contrast_ratio(c1: Color, c2: Color) -> float:
	return contrast_from_luminance(relative_luminance(c1), relative_luminance(c2))


## Convert an Image to perceptual monochrome (Rec. 709 sRGB luminance) to verify
## accessibility and monochrome readability requirements.
static func to_monochrome(src: Image) -> Image:
	var w := src.get_width()
	var h := src.get_height()
	var out := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var px := src.get_pixel(x, y)
			var y_lin := relative_luminance(px)
			var y_srgb := _linear_to_srgb(y_lin)
			out.set_pixel(x, y, Color(y_srgb, y_srgb, y_srgb, px.a))
	return out


static func _linear_to_srgb(linear: float) -> float:
	var c := clampf(linear, 0.0, 1.0)
	if c <= 0.0031308:
		return c * 12.92
	return 1.055 * pow(c, 1.0 / 2.4) - 0.055


## Analyze pixel-level legibility of a circular numbered badge / checkpoint in
## a real rendered screenshot (post-tonemapping and post-bloom).
static func analyze_badge_legibility(
		img: Image,
		center: Vector2,
		radius: float,
		thresholds: Dictionary = {}) -> Dictionary:
	var cfg := DEFAULT_THRESHOLDS.duplicate()
	for k in thresholds:
		cfg[k] = thresholds[k]

	var w := img.get_width()
	var h := img.get_height()
	var inner_r := maxf(radius * 0.68, 4.0)
	var ring_r_min := radius * 0.85
	var ring_r_max := radius * 1.10
	var outer_r_min := radius * 1.18
	var outer_r_max := radius * 1.55

	var x0 := maxi(0, int(floor(center.x - outer_r_max)))
	var x1 := mini(w - 1, int(ceil(center.x + outer_r_max)))
	var y0 := maxi(0, int(floor(center.y - outer_r_max)))
	var y1 := mini(h - 1, int(ceil(center.y + outer_r_max)))

	var inner_lums: Array[float] = []
	var ring_lums: Array[float] = []
	var outer_lums: Array[float] = []
	var inner_grads: Array[float] = []
	var clipped_white_count := 0

	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var dx := float(x) + 0.5 - center.x
			var dy := float(y) + 0.5 - center.y
			var dist := sqrt(dx * dx + dy * dy)
			if dist > outer_r_max:
				continue
			var px := img.get_pixel(x, y)
			var lum := relative_luminance(px)
			if dist <= inner_r:
				inner_lums.append(lum)
				if lum >= 0.82 or (px.r >= 0.94 and px.g >= 0.94 and px.b >= 0.94):
					clipped_white_count += 1
				if x > 0 and x < w - 1 and y > 0 and y < h - 1:
					var gx := relative_luminance(img.get_pixel(x + 1, y)) \
							- relative_luminance(img.get_pixel(x - 1, y))
					var gy := relative_luminance(img.get_pixel(x, y + 1)) \
							- relative_luminance(img.get_pixel(x, y - 1))
					inner_grads.append(sqrt(gx * gx + gy * gy) * 0.5)
			elif dist >= ring_r_min and dist <= ring_r_max:
				ring_lums.append(lum)
			elif dist >= outer_r_min and dist <= outer_r_max:
				outer_lums.append(lum)

	if inner_lums.is_empty():
		return {
			"passed": false,
			"failure_reasons": ["empty_roi"],
			"pixel_count": 0,
		}

	# Otsu 2-class threshold on inner luminance to separate glyph vs badge interior
	var split := _otsu_split(inner_lums)
	var lo_vals: Array[float] = split["lo_vals"]
	var hi_vals: Array[float] = split["hi_vals"]
	lo_vals.sort()
	hi_vals.sort()

	var sorted_all := inner_lums.duplicate()
	sorted_all.sort()
	var p05 := _percentile_sorted(sorted_all, 0.05)
	var p50 := _percentile_sorted(sorted_all, 0.50)
	var p95 := _percentile_sorted(sorted_all, 0.95)
	var p05_p95_contrast := contrast_from_luminance(p05, p95)

	# Determine which Otsu class is background (majority) vs glyph strokes (minority)
	var polarity := "light_on_dark"
	var bg_lum := p50
	var fg_lum := p95
	var stroke_ratio := 0.0
	var otsu_mean_contrast := 1.0

	if not lo_vals.is_empty() and not hi_vals.is_empty():
		var lo_mean := _mean(lo_vals)
		var hi_mean := _mean(hi_vals)
		otsu_mean_contrast = contrast_from_luminance(lo_mean, hi_mean)
		if lo_vals.size() >= hi_vals.size():
			polarity = "light_on_dark"
			# Background is dark majority; core glyph strokes are upper half of light class
			bg_lum = _percentile_sorted(lo_vals, 0.50)
			fg_lum = _percentile_sorted(hi_vals, 0.70)
			stroke_ratio = float(hi_vals.size()) / float(inner_lums.size())
		else:
			polarity = "dark_on_light"
			# Background is light majority; core glyph strokes are lower half of dark class
			bg_lum = _percentile_sorted(hi_vals, 0.50)
			fg_lum = _percentile_sorted(lo_vals, 0.30)
			stroke_ratio = float(lo_vals.size()) / float(inner_lums.size())

	var fg_bg_contrast := contrast_from_luminance(fg_lum, bg_lum)
	var clipped_white_ratio := float(clipped_white_count) / float(inner_lums.size())

	inner_grads.sort()
	var edge_p95 := _percentile_sorted(inner_grads, 0.95) if not inner_grads.is_empty() else 0.0

	# Contrast of badge body or badge ring against surrounding cell background
	var badge_cell_contrast := 1.0
	if not outer_lums.is_empty():
		outer_lums.sort()
		var outer_med := _percentile_sorted(outer_lums, 0.50)
		badge_cell_contrast = contrast_from_luminance(bg_lum, outer_med)
		if not ring_lums.is_empty():
			ring_lums.sort()
			var ring_p85 := _percentile_sorted(ring_lums, 0.85)
			var ring_p15 := _percentile_sorted(ring_lums, 0.15)
			badge_cell_contrast = maxf(
				badge_cell_contrast,
				maxf(
					contrast_from_luminance(ring_p85, outer_med),
					contrast_from_luminance(ring_p15, outer_med)
				)
			)

	var is_bloom_washout := clipped_white_ratio > float(cfg["max_clipped_white_ratio"]) \
			and (polarity == "light_on_dark" or (p95 - p05) < 0.45)

	var failures: Array[String] = []
	if fg_bg_contrast < float(cfg["min_contrast"]):
		failures.append("low_fg_bg_contrast(%.2f<%.2f)" % [fg_bg_contrast, float(cfg["min_contrast"])])
	if edge_p95 < float(cfg["min_edge_p95"]):
		failures.append("soft_or_missing_glyph_edges(%.3f<%.3f)" % [edge_p95, float(cfg["min_edge_p95"])])
	if stroke_ratio < float(cfg["min_stroke_ratio"]):
		failures.append("insufficient_glyph_pixels(%.3f<%.3f)" % [stroke_ratio, float(cfg["min_stroke_ratio"])])
	if is_bloom_washout:
		failures.append("bloom_washout(%.2f>%.2f)" % [clipped_white_ratio, float(cfg["max_clipped_white_ratio"])])
	if badge_cell_contrast < float(cfg["min_badge_cell_contrast"]):
		failures.append("low_badge_separation(%.2f<%.2f)" % [badge_cell_contrast, float(cfg["min_badge_cell_contrast"])])

	return {
		"passed": failures.is_empty(),
		"failure_reasons": failures,
		"polarity": polarity,
		"fg_bg_contrast": _round3(fg_bg_contrast),
		"otsu_mean_contrast": _round3(otsu_mean_contrast),
		"p05_p95_contrast": _round3(p05_p95_contrast),
		"mono_contrast": _round3(fg_bg_contrast),
		"bg_luminance": _round3(bg_lum),
		"fg_luminance": _round3(fg_lum),
		"luminance_span": _round3(p95 - p05),
		"edge_p95": _round3(edge_p95),
		"stroke_ratio": _round3(stroke_ratio),
		"clipped_white_ratio": _round3(clipped_white_ratio),
		"badge_cell_contrast": _round3(badge_cell_contrast),
		"pixel_count": inner_lums.size(),
	}


## Compare two screenshots pixel-by-pixel and optionally per ROI.
static func compare_images(
		before_img: Image,
		after_img: Image,
		rois: Array = [],
		pixel_tolerance: float = 0.02) -> Dictionary:
	var w := mini(before_img.get_width(), after_img.get_width())
	var h := mini(before_img.get_height(), after_img.get_height())
	var total := w * h
	if total <= 0:
		return {"error": "empty_image"}

	var sum_abs := 0.0
	var sum_sq := 0.0
	var max_diff := 0.0
	var changed := 0

	for y in range(h):
		for x in range(w):
			var a := before_img.get_pixel(x, y)
			var b := after_img.get_pixel(x, y)
			var dr := absf(a.r - b.r)
			var dg := absf(a.g - b.g)
			var db := absf(a.b - b.b)
			var d_mean := (dr + dg + db) / 3.0
			var d_max := maxf(dr, maxf(dg, db))
			sum_abs += d_mean
			sum_sq += (dr * dr + dg * dg + db * db) / 3.0
			if d_max > max_diff:
				max_diff = d_max
			if d_max > pixel_tolerance:
				changed += 1

	var roi_diffs: Array = []
	for roi in rois:
		if not (roi is Dictionary):
			continue
		var cx := float(roi.get("cx", 0.0))
		var cy := float(roi.get("cy", 0.0))
		var r := float(roi.get("radius", 16.0))
		var rx0 := maxi(0, int(floor(cx - r)))
		var rx1 := mini(w - 1, int(ceil(cx + r)))
		var ry0 := maxi(0, int(floor(cy - r)))
		var ry1 := mini(h - 1, int(ceil(cy + r)))
		var r_abs := 0.0
		var r_changed := 0
		var r_total := 0
		for y in range(ry0, ry1 + 1):
			for x in range(rx0, rx1 + 1):
				var dx := float(x) + 0.5 - cx
				var dy := float(y) + 0.5 - cy
				if dx * dx + dy * dy > r * r:
					continue
				var a := before_img.get_pixel(x, y)
				var b := after_img.get_pixel(x, y)
				var dr := absf(a.r - b.r)
				var dg := absf(a.g - b.g)
				var db := absf(a.b - b.b)
				r_abs += (dr + dg + db) / 3.0
				if maxf(dr, maxf(dg, db)) > pixel_tolerance:
					r_changed += 1
				r_total += 1
		if r_total > 0:
			roi_diffs.append({
				"label": str(roi.get("label", "")),
				"mae": _round3(r_abs / float(r_total)),
				"changed_percent": _round3(100.0 * float(r_changed) / float(r_total)),
			})

	return {
		"width": w,
		"height": h,
		"size_matched": before_img.get_width() == after_img.get_width() \
				and before_img.get_height() == after_img.get_height(),
		"mae": _round3(sum_abs / float(total)),
		"rmse": _round3(sqrt(sum_sq / float(total))),
		"max_channel_diff": _round3(max_diff),
		"changed_pixels": changed,
		"changed_percent": _round3(100.0 * float(changed) / float(total)),
		"roi_diffs": roi_diffs,
	}


## Build a visual diff image highlighting changed pixels in bright magenta/yellow
## over a dimmed version of the "after" frame.
static func build_diff_image(
		before_img: Image,
		after_img: Image,
		amplify: float = 4.0,
		pixel_tolerance: float = 0.02) -> Image:
	var w := mini(before_img.get_width(), after_img.get_width())
	var h := mini(before_img.get_height(), after_img.get_height())
	var out := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var a := before_img.get_pixel(x, y)
			var b := after_img.get_pixel(x, y)
			var d := maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))
			if d <= pixel_tolerance:
				var gray := relative_luminance(b) * 0.35
				out.set_pixel(x, y, Color(gray, gray, gray, 1.0))
			else:
				var heat := clampf(d * amplify, 0.0, 1.0)
				out.set_pixel(x, y, Color(1.0, heat * 0.9, 1.0 - heat * 0.85, 1.0))
	return out


## Build a zoomed nearest-neighbor strip of circular ROIs (e.g. checkpoints)
## from a single screenshot for rapid visual inspection.
static func build_crops_strip(img: Image, rois: Array, scale: int = 4) -> Image:
	if rois.is_empty():
		return Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	var pad := 8
	var max_box := 0
	var boxes: Array[Rect2i] = []
	for roi in rois:
		var cx := float(roi.get("cx", 0.0))
		var cy := float(roi.get("cy", 0.0))
		var r := float(roi.get("radius", 16.0))
		var half := int(ceil(r * 1.65))
		var x0 := clampi(int(round(cx)) - half, 0, maxi(0, img.get_width() - 1))
		var y0 := clampi(int(round(cy)) - half, 0, maxi(0, img.get_height() - 1))
		var bw := mini(half * 2, img.get_width() - x0)
		var bh := mini(half * 2, img.get_height() - y0)
		boxes.append(Rect2i(x0, y0, maxi(1, bw), maxi(1, bh)))
		max_box = maxi(max_box, maxi(bw, bh))

	var cell_px := max_box * scale
	var cols := mini(rois.size(), 6)
	var rows := int(ceil(float(rois.size()) / float(cols)))
	var out_w := cols * (cell_px + pad) + pad
	var out_h := rows * (cell_px + pad) + pad
	var out := Image.create_empty(out_w, out_h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.08, 0.08, 0.1, 1.0))

	for i in range(boxes.size()):
		var b := boxes[i]
		var crop := img.get_region(b)
		crop.resize(b.size.x * scale, b.size.y * scale, Image.INTERPOLATE_NEAREST)
		var col := i % cols
		var row := i / cols
		var dx := pad + col * (cell_px + pad)
		var dy := pad + row * (cell_px + pad)
		out.blit_rect(crop, Rect2i(0, 0, crop.get_width(), crop.get_height()), Vector2i(dx, dy))

	return out


## Build a side-by-side comparison sheet:
## Top row:    [ BEFORE ] | [ AFTER ] | [ DIFF ]
## Bottom row: zoomed nearest-neighbor crops of ROIs (Before on top, After below)
static func build_comparison_sheet(
		before_img: Image,
		after_img: Image,
		diff_img: Image,
		rois: Array = [],
		crop_scale: int = 4) -> Image:
	var gap := 12
	var w := mini(before_img.get_width(), after_img.get_width())
	var h := mini(before_img.get_height(), after_img.get_height())
	var top_w := w * 3 + gap * 4
	var top_h := h + gap * 2

	var before_strip: Image = null
	var after_strip: Image = null
	var bottom_h := 0
	var out_w := top_w
	if not rois.is_empty():
		var sample_rois := rois.slice(0, mini(rois.size(), 6))
		before_strip = build_crops_strip(before_img, sample_rois, crop_scale)
		after_strip = build_crops_strip(after_img, sample_rois, crop_scale)
		bottom_h = before_strip.get_height() + after_strip.get_height() + gap * 2
		out_w = maxi(out_w, maxi(before_strip.get_width(), after_strip.get_width()) + gap * 2)

	var out := Image.create_empty(out_w, top_h + bottom_h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.12, 0.12, 0.15, 1.0))

	var top_x := (out_w - top_w) / 2
	out.blit_rect(before_img, Rect2i(0, 0, w, h), Vector2i(top_x + gap, gap))
	out.blit_rect(after_img, Rect2i(0, 0, w, h), Vector2i(top_x + gap * 2 + w, gap))
	out.blit_rect(diff_img, Rect2i(0, 0, w, h), Vector2i(top_x + gap * 3 + w * 2, gap))

	if before_strip != null and after_strip != null:
		var bx := (out_w - before_strip.get_width()) / 2
		var by := top_h
		out.blit_rect(
			before_strip,
			Rect2i(0, 0, before_strip.get_width(), before_strip.get_height()),
			Vector2i(bx, by)
		)
		var ax := (out_w - after_strip.get_width()) / 2
		var ay := by + before_strip.get_height() + gap
		out.blit_rect(
			after_strip,
			Rect2i(0, 0, after_strip.get_width(), after_strip.get_height()),
			Vector2i(ax, ay)
		)

	return out


# --- Internal math helpers ---

static func _otsu_split(values: Array[float]) -> Dictionary:
	var hist: PackedInt32Array = PackedInt32Array()
	hist.resize(256)
	hist.fill(0)
	for v in values:
		var idx := clampi(int(round(v * 255.0)), 0, 255)
		hist[idx] += 1

	var total := values.size()
	var sum_all := 0.0
	for i in range(256):
		sum_all += float(i) * float(hist[i])

	var sum_bg := 0.0
	var weight_bg := 0
	var best_var := -1.0
	var best_thresh := 127

	for t in range(255):
		weight_bg += hist[t]
		if weight_bg == 0:
			continue
		var weight_fg := total - weight_bg
		if weight_fg == 0:
			break
		sum_bg += float(t) * float(hist[t])
		var mean_bg := sum_bg / float(weight_bg)
		var mean_fg := (sum_all - sum_bg) / float(weight_fg)
		var diff := mean_bg - mean_fg
		var between_var := float(weight_bg) * float(weight_fg) * diff * diff
		if between_var > best_var:
			best_var = between_var
			best_thresh = t

	var thresh_f := (float(best_thresh) + 0.5) / 255.0
	var lo_vals: Array[float] = []
	var hi_vals: Array[float] = []
	for v in values:
		if v <= thresh_f:
			lo_vals.append(v)
		else:
			hi_vals.append(v)
	return {"threshold": thresh_f, "lo_vals": lo_vals, "hi_vals": hi_vals}


static func _percentile_sorted(sorted_vals: Array[float], q: float) -> float:
	if sorted_vals.is_empty():
		return 0.0
	var idx := clampi(int(round(q * float(sorted_vals.size() - 1))), 0, sorted_vals.size() - 1)
	return sorted_vals[idx]


static func _mean(vals: Array[float]) -> float:
	if vals.is_empty():
		return 0.0
	var s := 0.0
	for v in vals:
		s += v
	return s / float(vals.size())


static func _round3(v: float) -> float:
	return snappedf(v, 0.001)
