extends GutTest

## Unit tests for tools/visual_verify/visual_metrics.gd — ensures the automated
## contrast, bloom-washout, monochrome, and screenshot-diff primitives remain
## accurate and regression-tested in headless CI.

const VisualMetrics := preload("res://tools/visual_verify/visual_metrics.gd")


func _make_badge_image(bg: Color, badge_fill: Color, ring_color: Color, digit_color: Color) -> Image:
	var img := Image.create_empty(96, 96, false, Image.FORMAT_RGBA8)
	img.fill(bg)
	var center := Vector2(48.0, 48.0)
	var radius := 22.0
	for y in range(96):
		for x in range(96):
			var d := Vector2(float(x) + 0.5, float(y) + 0.5).distance_to(center)
			if d <= radius:
				img.set_pixel(x, y, badge_fill)
			if absf(d - radius) <= 2.0:
				img.set_pixel(x, y, ring_color)
	# Draw a crisp blocky "1" glyph inside the inner zone
	for y in range(38, 59):
		for x in range(46, 51):
			img.set_pixel(x, y, digit_color)
	return img


# --- WCAG luminance and contrast math ---

func test_relative_luminance_black_and_white() -> void:
	assert_almost_eq(VisualMetrics.relative_luminance(Color.BLACK), 0.0, 0.0001)
	assert_almost_eq(VisualMetrics.relative_luminance(Color.WHITE), 1.0, 0.0001)


func test_contrast_ratio_black_white_is_21() -> void:
	assert_almost_eq(VisualMetrics.contrast_ratio(Color.BLACK, Color.WHITE), 21.0, 0.01)


func test_contrast_ratio_identical_colors_is_1() -> void:
	assert_almost_eq(VisualMetrics.contrast_ratio(Color(0.3, 0.6, 0.9), Color(0.3, 0.6, 0.9)), 1.0, 0.001)


# --- Monochrome conversion ---

func test_to_monochrome_produces_grayscale_image_with_same_dimensions() -> void:
	var src := Image.create_empty(8, 6, false, Image.FORMAT_RGBA8)
	src.fill(Color(0.2, 0.8, 0.4, 1.0))
	var mono := VisualMetrics.to_monochrome(src)
	assert_eq(mono.get_width(), 8)
	assert_eq(mono.get_height(), 6)
	var px := mono.get_pixel(3, 3)
	assert_almost_eq(px.r, px.g, 0.005)
	assert_almost_eq(px.g, px.b, 0.005)


# --- Badge legibility analyzer ---

func test_badge_legibility_fails_washed_out_white_on_bright_cyan() -> void:
	# Mirrors the Neon HDR bloom failure mode: near-white cyan fill + white digit
	var img := _make_badge_image(
		Color(0.05, 0.05, 0.12),
		Color(0.85, 0.98, 1.0),
		Color(0.5, 0.95, 1.0),
		Color.WHITE
	)
	var result := VisualMetrics.analyze_badge_legibility(img, Vector2(48, 48), 22.0)
	assert_false(result["passed"], "Washed-out white-on-cyan badge must fail legibility check")
	assert_lt(float(result["fg_bg_contrast"]), 2.0)
	assert_gt(float(result["clipped_white_ratio"]), 0.8)


func test_badge_legibility_passes_crisp_light_on_dark_badge() -> void:
	var img := _make_badge_image(
		Color(0.06, 0.06, 0.14),
		Color(0.03, 0.04, 0.09),
		Color(0.0, 0.95, 0.95),
		Color(0.96, 0.99, 1.0)
	)
	var result := VisualMetrics.analyze_badge_legibility(img, Vector2(48, 48), 22.0)
	assert_true(result["passed"], "High-contrast white digit on dark core with neon ring must pass: %s" % str(result))
	assert_gt(float(result["fg_bg_contrast"]), 10.0)
	assert_eq(str(result["polarity"]), "light_on_dark")


func test_badge_legibility_passes_crisp_dark_on_light_badge() -> void:
	var img := _make_badge_image(
		Color(0.06, 0.06, 0.14),
		Color(0.22, 0.78, 0.45),
		Color(0.05, 0.2, 0.1),
		Color(0.02, 0.04, 0.03)
	)
	var result := VisualMetrics.analyze_badge_legibility(img, Vector2(48, 48), 22.0)
	assert_true(result["passed"], "Dark ink digit on vivid green badge must pass: %s" % str(result))
	assert_gt(float(result["fg_bg_contrast"]), 7.0)
	assert_eq(str(result["polarity"]), "dark_on_light")


func test_badge_legibility_passes_dark_ink_on_pure_white_light_theme_badge() -> void:
	var img := _make_badge_image(
		Color.WHITE,
		Color(0.99, 0.99, 1.0),
		Color(0.10, 0.36, 0.80),
		Color(0.05, 0.10, 0.24)
	)
	var result := VisualMetrics.analyze_badge_legibility(img, Vector2(48, 48), 22.0)
	assert_true(result["passed"], "Crisp dark ink on white light-theme badge must not be flagged as bloom washout: %s" % str(result))
	assert_gt(float(result["fg_bg_contrast"]), 12.0)


# --- Screenshot comparison & visual diff ---

func test_compare_images_detects_identical_and_changed_regions() -> void:
	var a := _make_badge_image(Color(0.05, 0.05, 0.12), Color(0.85, 0.98, 1.0), Color(0.5, 0.95, 1.0), Color.WHITE)
	var b := _make_badge_image(Color(0.05, 0.05, 0.12), Color(0.03, 0.04, 0.09), Color(0.0, 0.95, 0.95), Color.WHITE)
	var rois := [{"label": "cp_1", "cx": 48.0, "cy": 48.0, "radius": 22.0}]

	var same := VisualMetrics.compare_images(a, a, rois)
	assert_eq(int(same["changed_pixels"]), 0)
	assert_almost_eq(float(same["mae"]), 0.0, 0.0001)

	var diff := VisualMetrics.compare_images(a, b, rois)
	assert_gt(int(diff["changed_pixels"]), 500)
	assert_gt(float(diff["mae"]), 0.05)
	assert_eq((diff["roi_diffs"] as Array).size(), 1)
	assert_gt(float(diff["roi_diffs"][0]["changed_percent"]), 50.0)

	var diff_img := VisualMetrics.build_diff_image(a, b)
	assert_eq(diff_img.get_width(), 96)
	assert_eq(diff_img.get_height(), 96)

	var sheet := VisualMetrics.build_comparison_sheet(a, b, diff_img, rois, 2)
	assert_gt(sheet.get_width(), 96 * 3)
	assert_gt(sheet.get_height(), 96)
