extends GutTest

## Unit tests for NumberPathBoard — interpolation and path state.

const BoardScript := preload("res://scripts/number_path/number_path_board.gd")

var board: Control


func before_each() -> void:
	board = Control.new()
	board.set_script(BoardScript)
	board.size = Vector2(300, 300)
	add_child_autofree(board)
	var checkpoints: Array[Dictionary] = []
	var barriers: Array[Dictionary] = []
	board.setup(5, 5, checkpoints, barriers)


# --- _interpolate_cells ---

func test_interpolate_same_cell_returns_empty() -> void:
	var result: Array = board._interpolate_cells(Vector2i(2, 2), Vector2i(2, 2))
	assert_eq(result.size(), 0)


func test_interpolate_adjacent_horizontal_returns_one_cell() -> void:
	var result: Array = board._interpolate_cells(Vector2i(1, 2), Vector2i(2, 2))
	assert_eq(result.size(), 1)
	assert_eq(result[0], Vector2i(2, 2))


func test_interpolate_adjacent_vertical_returns_one_cell() -> void:
	var result: Array = board._interpolate_cells(Vector2i(2, 1), Vector2i(2, 2))
	assert_eq(result.size(), 1)
	assert_eq(result[0], Vector2i(2, 2))


func test_interpolate_multi_step_horizontal() -> void:
	# (0,0) → (3,0): should yield (1,0), (2,0), (3,0)
	var result: Array = board._interpolate_cells(Vector2i(0, 0), Vector2i(3, 0))
	assert_eq(result.size(), 3)
	assert_eq(result[0], Vector2i(1, 0))
	assert_eq(result[1], Vector2i(2, 0))
	assert_eq(result[2], Vector2i(3, 0))


func test_interpolate_multi_step_vertical() -> void:
	# (0,0) → (0,3): should yield (0,1), (0,2), (0,3)
	var result: Array = board._interpolate_cells(Vector2i(0, 0), Vector2i(0, 3))
	assert_eq(result.size(), 3)
	assert_eq(result[0], Vector2i(0, 1))
	assert_eq(result[1], Vector2i(0, 2))
	assert_eq(result[2], Vector2i(0, 3))


# --- Regression fix 5: diagonal gestures are rejected ---

func test_interpolate_diagonal_1x1_returns_empty() -> void:
	# A move one step diagonally (dx=1, dy=1) must be rejected, not staircase-walked.
	var result: Array = board._interpolate_cells(Vector2i(1, 1), Vector2i(2, 2))
	assert_eq(result.size(), 0, "Diagonal transition must be rejected")


func test_interpolate_diagonal_2x1_returns_empty() -> void:
	# dx=2, dy=1 — both axes differ; must be rejected.
	var result: Array = board._interpolate_cells(Vector2i(0, 0), Vector2i(2, 1))
	assert_eq(result.size(), 0, "Non-orthogonal transition must be rejected")


func test_interpolate_diagonal_1x2_returns_empty() -> void:
	# dx=1, dy=2 — both axes differ; must be rejected.
	var result: Array = board._interpolate_cells(Vector2i(0, 0), Vector2i(1, 2))
	assert_eq(result.size(), 0, "Non-orthogonal transition must be rejected")


func test_interpolate_diagonal_negative_returns_empty() -> void:
	# dx=-2, dy=-3 — both axes differ; must be rejected.
	var result: Array = board._interpolate_cells(Vector2i(3, 4), Vector2i(1, 1))
	assert_eq(result.size(), 0, "Negative diagonal transition must be rejected")


func test_interpolate_pure_left_not_rejected() -> void:
	# dx=-2, dy=0 — pure horizontal move; must produce intermediate cells.
	var result: Array = board._interpolate_cells(Vector2i(3, 2), Vector2i(1, 2))
	assert_eq(result.size(), 2)
	assert_eq(result[0], Vector2i(2, 2))
	assert_eq(result[1], Vector2i(1, 2))


# --- Path state helpers ---

func test_extend_path_appends_cell() -> void:
	board.extend_path(Vector2i(0, 0))
	board.extend_path(Vector2i(1, 0))
	assert_eq(board._path.size(), 2)
	assert_eq(board._path[1], Vector2i(1, 0))


func test_truncate_path_reduces_length() -> void:
	board.extend_path(Vector2i(0, 0))
	board.extend_path(Vector2i(1, 0))
	board.extend_path(Vector2i(2, 0))
	board.truncate_path(2)
	assert_eq(board._path.size(), 2)


func test_set_path_replaces_path() -> void:
	board.extend_path(Vector2i(0, 0))
	var new_path: Array[Vector2i] = [Vector2i(1, 1), Vector2i(2, 1)]
	board.set_path(new_path)
	assert_eq(board._path.size(), 2)
	assert_eq(board._path[0], Vector2i(1, 1))


# --- Checkpoint visibility, contrast, sizing, and style regression tests ---

func test_checkpoint_colors_meet_wcag_aa_contrast_across_all_themes_and_styles() -> void:
	var VisualMetrics := preload("res://tools/visual_verify/visual_metrics.gd")
	var themes := {
		"neon": {
			"is_neon": true,
			"is_dark": true,
			"cell_background": Color(0.06, 0.06, 0.14),
			"text_primary": Color(0.0, 2.0, 1.6),
			"text_secondary": Color(2.0, 0.3, 1.8),
		},
		"custom_amber": {
			"is_neon": true,
			"is_dark": true,
			"cell_background": Color(0.08, 0.05, 0.14),
			"text_primary": Color(2.0, 1.4, 0.0),
			"text_secondary": Color(2.0, 0.2, 1.6),
		},
		"dark": {
			"is_neon": false,
			"is_dark": true,
			"cell_background": Color(0.15, 0.15, 0.18),
			"text_primary": Color(0.9, 0.9, 0.9),
			"text_secondary": Color(0.5, 0.7, 1.0),
		},
		"light": {
			"is_neon": false,
			"is_dark": false,
			"cell_background": Color.WHITE,
			"text_primary": Color(0.1, 0.1, 0.1),
			"text_secondary": Color(0.2, 0.4, 0.8),
		},
	}
	var styles := ["auto", "high_contrast", "dark_core", "solid_fill"]

	for theme_name in themes.keys():
		var t: Dictionary = themes[theme_name]
		for style in styles:
			for visited in [false, true]:
				var colors: Dictionary = NumberPathBoard.resolve_checkpoint_colors(
					visited, bool(t["is_neon"]), bool(t["is_dark"]), style, t
				)
				var fill: Color = colors["fill"]
				var text_col: Color = colors["text"]
				var ratio := VisualMetrics.contrast_ratio(fill, text_col)
				assert_gte(ratio, 7.0,
					"Theme=%s style=%s visited=%s contrast %.2f must be >= 7.0" % [
						theme_name, style, str(visited), ratio
					])
				# Checkpoint interior must be fully opaque so path lines underneath do not bleed through
				assert_almost_eq(fill.a, 1.0, 0.01,
					"Checkpoint fill must be opaque (%s/%s)" % [theme_name, style])
				# In neon modes, neither the badge fill nor text may exceed glow_hdr_threshold (0.8)
				# on all channels / blow out into additive bloom washout.
				if bool(t["is_neon"]):
					var fill_max := maxf(fill.r, maxf(fill.g, fill.b))
					assert_lte(fill_max, 0.78,
						"Neon checkpoint fill must stay below HDR glow threshold 0.8 (%s/%s visited=%s got %.2f)" % [
							theme_name, style, str(visited), fill_max
						])
					var text_max := maxf(text_col.r, maxf(text_col.g, text_col.b))
					assert_lte(text_max, 1.0,
						"Neon checkpoint text must stay SDR (<=1.0) so it stays razor-sharp (%s/%s)" % [
							theme_name, style
						])


func test_visited_and_unvisited_checkpoints_differ_without_relying_on_color_alone() -> void:
	var neon_pal := {
		"cell_background": Color(0.06, 0.06, 0.14),
		"text_primary": Color(0.0, 2.0, 1.6),
		"text_secondary": Color(2.0, 0.3, 1.8),
	}
	for style in ["auto", "high_contrast", "dark_core", "solid_fill"]:
		var unvis: Dictionary = NumberPathBoard.resolve_checkpoint_colors(false, true, true, style, neon_pal)
		var vis: Dictionary = NumberPathBoard.resolve_checkpoint_colors(true, true, true, style, neon_pal)
		assert_false(bool(unvis["double_ring"]), "Unvisited checkpoint uses single ring (%s)" % style)
		assert_true(bool(vis["double_ring"]), "Visited checkpoint adds double ring for monochrome clarity (%s)" % style)


func test_custom_visited_checkpoints_follow_moves_unless_high_contrast_is_selected() -> void:
	var colors := ThemePalette.build_custom(Color.BLACK, Color.SKY_BLUE, Color.GOLD, Color.PINK)
	for style in ["auto", "dark_core", "solid_fill"]:
		var visited := NumberPathBoard.resolve_checkpoint_colors(true, true, true, style, colors)
		assert_eq(visited.ring, Color.GOLD)
		assert_true(visited.double_ring)
	var high_contrast := NumberPathBoard.resolve_checkpoint_colors(true, true, true, "high_contrast", colors)
	assert_eq(high_contrast, NumberPathBoard.resolve_checkpoint_colors(true, true, true, "high_contrast"))


func test_multi_digit_checkpoint_font_scales_to_fit_inside_badge() -> void:
	var font := ThemeDB.fallback_font
	# 8x8 Expert board at 366px portrait width (~45px cells)
	var cell_size := 45.0
	var radius := cell_size * NumberPathBoard.CHECKPOINT_RADIUS_RATIO
	var single_sz: int = NumberPathBoard.compute_checkpoint_font_size(font, "8", cell_size, radius, "normal")
	var double_sz: int = NumberPathBoard.compute_checkpoint_font_size(font, "12", cell_size, radius, "normal")
	var single_w := font.get_string_size("8", HORIZONTAL_ALIGNMENT_LEFT, -1, single_sz).x
	var double_w := font.get_string_size("12", HORIZONTAL_ALIGNMENT_LEFT, -1, double_sz).x
	assert_lt(double_sz, single_sz, "Two-digit checkpoint must scale down compared to single digit")
	assert_lte(double_w, radius * 1.55, "Two-digit label width must fit comfortably inside badge")
	assert_lte(single_w, radius * 1.55, "Single-digit label width must fit comfortably inside badge")


func test_large_number_size_increases_badge_radius() -> void:
	var normal_r: float = board.get_checkpoint_radius_ratio("normal")
	var large_r: float = board.get_checkpoint_radius_ratio("large")
	assert_gt(large_r, normal_r, "Large number size mode must use a larger checkpoint badge")


func test_board_connects_to_theme_and_rule_change_signals() -> void:
	assert_true(GameRulesRegistry.rule_changed.is_connected(board._on_rule_changed),
		"NumberPathBoard must redraw when Number Path rules change")
	var baseline := AppTheme.theme_changed.get_connections().size()
	var second_board := Control.new()
	second_board.set_script(BoardScript)
	add_child(second_board)
	assert_eq(AppTheme.theme_changed.get_connections().size(), baseline + 1,
		"NumberPathBoard must bind to AppTheme.theme_changed while in tree")
	remove_child(second_board)
	assert_eq(AppTheme.theme_changed.get_connections().size(), baseline,
		"NumberPathBoard must disconnect from AppTheme.theme_changed on exit")
	add_child(second_board)
	assert_eq(AppTheme.theme_changed.get_connections().size(), baseline + 1,
		"NumberPathBoard must reconnect to AppTheme.theme_changed when re-entering tree")
	remove_child(second_board)
	second_board.free()

