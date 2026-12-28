class_name EclipseGridBoard
extends GlassBoard

## Eclipse Grid board UI — draws the grid, cells, and relation clues; handles tap input.
##
## Accessibility: an invisible Button child is maintained for every cell so that
## screen readers can announce the cell state and relation clues.  These buttons
## have MOUSE_FILTER_IGNORE so they never intercept pointer events; focus handling
## and tap routing are done by the board's own _gui_input.

signal cell_tapped(index: int)

var grid_size: int = 0
var givens: Array[int] = []
var cells: Array[int] = []
var h_relations: Dictionary = {}
var v_relations: Dictionary = {}
var error_cells: Array[int] = []

## Sets of broken relation keys (Vector2i positions) for error highlighting.
var _broken_h_rel_keys: Dictionary = {}  ## {Vector2i: true} for broken horizontal relations
var _broken_v_rel_keys: Dictionary = {}  ## {Vector2i: true} for broken vertical relations

## Invisible accessibility buttons — one per cell, rebuilt on setup().
var _cell_buttons: Array[Button] = []
var _motion := BoardMotion.new(self)
var _starts := PackedVector2Array()

const EMPTY := EclipseGridSolver.EMPTY
const PLUS  := EclipseGridSolver.PLUS
const MINUS := EclipseGridSolver.MINUS
const EQ    := EclipseGridSolver.EQ
const NEQ   := EclipseGridSolver.NEQ

const OBSERVATORY_SHADER := preload("res://scripts/eclipse_grid/eclipse_observatory.gdshader")
const REL_BADGE_RADIUS_FRAC := 0.225
const REL_BADGE_MIN_RADIUS := 7.0
const REL_BADGE_MAX_RADIUS := 17.5


func _init() -> void:
	super(OBSERVATORY_SHADER)
	set_process(false)


func _apply_glass_theme() -> void:
	super()
	var custom := AppTheme.palette.is_custom()
	var dark := AppTheme.is_dark
	var glow := AppTheme.uses_glow()
	var rim := AppTheme.get_color("grid_line_thick").clamp()
	var frame_fill: Color
	var frame_border: Color
	var frame_shadow: Color
	if custom:
		frame_fill = AppTheme.get_color("background")
		frame_border = rim
		frame_shadow = Color(rim, 0.20) if glow else Color("090b1852")
	elif glow:
		frame_fill = Color("080616")
		frame_border = Color("b68a4c")
		frame_shadow = Color("c9984c2e")
	elif dark:
		frame_fill = Color("10121f")
		frame_border = Color("b99056")
		frame_shadow = Color("05040d78")
	else:
		frame_fill = Color("cdc4b6")
		frame_border = Color("6e5a44")
		frame_shadow = Color("2a21174a")

	var frame := MenuStyle.panel(frame_fill, 14, frame_border)
	frame.set_border_width_all(2)
	frame.set_expand_margin_all(5)
	frame.shadow_color = frame_shadow
	frame.shadow_size = 12
	frame.shadow_offset = Vector2.ZERO if glow else Vector2(0, 5)
	_tray.add_theme_stylebox_override("panel", frame)
	_surface.set_shader_parameter("dark_mode", dark)
	_surface.set_shader_parameter("uses_glow", glow)
	self_modulate = MenuStyle.content_tint()
	queue_redraw()


func setup(sz: int, gv: Array[int], cr: Array[int], hr: Dictionary, vr: Dictionary) -> void:
	_motion.clear()
	_starts.resize(cr.size())
	grid_size = sz
	if sz > 0:
		_setup_tiles(sz, sz, Color("2e1d36"))
	else:
		_tray.hide()
	givens = gv.duplicate()
	cells = cr.duplicate()
	h_relations = hr
	v_relations = vr
	error_cells.clear()
	_broken_h_rel_keys.clear()
	_broken_v_rel_keys.clear()
	_rebuild_cell_buttons()
	queue_redraw()


func update_cells(cr: Array[int]) -> void:
	for i in cells.size():
		if cells[i] != cr[i]:
			_starts[i] = _coin_pose(i)
			_motion.play(0.08 if cr[i] == EMPTY else 0.135, i)
	cells = cr.duplicate()
	_update_cell_button_texts()
	queue_redraw()


# Signed width selects the visible face, including when a tap interrupts a flip.
func _coin_pose(index: int) -> Vector2:
	var start := _starts[index]
	var t := _motion.progress(index)
	if cells[index] == EMPTY:
		return start * (1.0 - t * t)
	var end := Vector2(1.0 if cells[index] == PLUS else -1.0, 1.0)
	if start.x * end.x < 0.0:
		return start.lerp(end, smoothstep(0.0, 1.0, t))
	return start.lerp(end, BoardMotion.settle(t))


func update_errors(errs: Array[int]) -> void:
	error_cells = errs.duplicate()
	queue_redraw()


## Update which relation clues are currently violated.
## broken is the Array[Array] returned by EclipseGridLogic.get_broken_relations():
## each element is [left_cell_idx, right_cell_idx, is_horizontal: bool].
func update_error_relations(broken: Array[Array]) -> void:
	_broken_h_rel_keys.clear()
	_broken_v_rel_keys.clear()
	for entry in broken:
		if entry.size() < 3:
			continue
		var li: int = int(entry[0])
		var is_h: bool = bool(entry[2])
		if is_h:
			var r := li / grid_size
			var c := li % grid_size
			_broken_h_rel_keys[Vector2i(c, r)] = true
		else:
			var r := li / grid_size
			var c := li % grid_size
			_broken_v_rel_keys[Vector2i(c, r)] = true
	queue_redraw()


# ---------------------------------------------------------------------------
# Accessibility
# ---------------------------------------------------------------------------

## Rebuild invisible Button children used by screen readers.
func _rebuild_cell_buttons() -> void:
	for btn in _cell_buttons:
		if is_instance_valid(btn):
			btn.queue_free()
	_cell_buttons.clear()
	for idx in grid_size * grid_size:
		var btn := Button.new()
		btn.flat = true
		# Invisible to pointer; keyboard / AT navigation still works.
		btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.focus_mode = Control.FOCUS_NONE
		btn.self_modulate = Color(0.0, 0.0, 0.0, 0.0)
		btn.text = _cell_accessible_text(idx)
		add_child(btn)
		_cell_buttons.append(btn)


## Update accessible text for each cell without rebuilding the node tree.
func _update_cell_button_texts() -> void:
	for i in mini(cells.size(), _cell_buttons.size()):
		if is_instance_valid(_cell_buttons[i]):
			_cell_buttons[i].text = _cell_accessible_text(i)


## Return a human-readable description of the cell at flat index `idx`.
func _cell_accessible_text(idx: int) -> String:
	if grid_size <= 0:
		return ""
	var row := idx / grid_size
	var col := idx % grid_size
	var val: int = cells[idx] if idx < cells.size() else EMPTY
	var is_given: bool = idx < givens.size() and givens[idx] != EMPTY

	var glyph: String
	match val:
		PLUS:  glyph = "sun"
		MINUS: glyph = "moon"
		_:     glyph = "empty"

	var parts: Array[String] = [glyph]
	if is_given:
		parts.append("given")

	var pos := Vector2i(col, row)
	# Horizontal clues
	if h_relations.has(pos):
		parts.append("right neighbor %s" % ("equals" if h_relations[pos] == EQ else "not-equals"))
	if col > 0 and h_relations.has(Vector2i(col - 1, row)):
		parts.append("left neighbor %s" % ("equals" if h_relations[Vector2i(col - 1, row)] == EQ else "not-equals"))
	# Vertical clues
	if v_relations.has(pos):
		parts.append("below neighbor %s" % ("equals" if v_relations[pos] == EQ else "not-equals"))
	if row > 0 and v_relations.has(Vector2i(col, row - 1)):
		parts.append("above neighbor %s" % ("equals" if v_relations[Vector2i(col, row - 1)] == EQ else "not-equals"))

	return "Row %d col %d: %s" % [row + 1, col + 1, ", ".join(parts)]


# ---------------------------------------------------------------------------
# Layout helpers
# ---------------------------------------------------------------------------

func _get_cell_size() -> float:
	return grid_rect().size.x / grid_size if grid_size > 0 else 0.0


func _get_grid_origin() -> Vector2:
	return grid_rect().position


func get_cell_rect(col: int, row: int) -> Rect2:
	var cs := _get_cell_size()
	var origin := _get_grid_origin()
	return Rect2(origin + Vector2(col * cs, row * cs), Vector2(cs, cs))


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if mouse_filter == MOUSE_FILTER_IGNORE or grid_size <= 0:
		return
	var pos := Vector2.ZERO
	var fired := false

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			pos = st.position
			fired = true
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			pos = mb.position
			fired = true

	if not fired:
		return

	var index := _position_to_index(pos)
	if index < 0:
		return

	cell_tapped.emit(index)
	accept_event()


func _position_to_index(pos: Vector2) -> int:
	var cs := _get_cell_size()
	if grid_size <= 0 or cs <= 0.0:
		return -1
	if not grid_rect().has_point(pos):
		return -1
	var origin := _get_grid_origin()
	var col := int((pos.x - origin.x) / cs)
	var row := int((pos.y - origin.y) / cs)
	return row * grid_size + col


# ---------------------------------------------------------------------------
# Palette & Drawing
# ---------------------------------------------------------------------------

func _palette() -> Dictionary:
	var dark := AppTheme.is_dark
	var glow := AppTheme.uses_glow()
	var custom := AppTheme.palette.is_custom()

	var given_ring := AppTheme.custom_color(
		"text_primary",
		Color("eab86a") if dark else Color("6b4f2b")
	)
	if custom and not dark and ThemePalette.contrast_ratio(given_ring, Color("d2cec7")) < 3.0:
		given_ring = given_ring.darkened(0.35)

	var clasp_face := Color("f6e6c2") if dark else Color("fbf6ea")
	var clasp_rim := Color("c8984c") if dark else Color("7c5f39")
	var clasp_ink := Color("24130f")
	if custom:
		var primary := AppTheme.get_color("text_primary").clamp()
		clasp_face = primary.lightened(0.62) if dark else primary.lightened(0.76)
		if ThemePalette.contrast_ratio(clasp_face, Color("1a1426") if dark else Color("ebe7df")) < 2.2:
			clasp_face = Color("f6e6c2") if dark else Color("fbf6ea")
		clasp_rim = primary.darkened(0.18) if dark else primary.darkened(0.28)
		clasp_ink = _pick_readable_ink(clasp_face, Color("1c1018"), Color("fbf8f2"))

	var error_col := AppTheme.custom_color("text_error", Color("f23a5a") if dark else Color("c91c3e"))
	var broken_face := error_col.darkened(0.16) if not dark else error_col.darkened(0.10)
	var broken_ink := _pick_readable_ink(broken_face, Color("150910"), Color("fff8fa"))
	if ThemePalette.contrast_ratio(broken_ink, broken_face) < 4.5:
		broken_face = Color("b81434")
		broken_ink = Color("ffffff")

	return {
		"dark": dark,
		"glow": glow,
		"custom": custom,
		"pocket_ref": Color("0d0d1f") if (dark and glow) else (Color("181a2b") if dark else Color("cbc7bf")),
		"drop_shadow": Color(0.01, 0.01, 0.04, 0.52) if dark else Color(0.15, 0.12, 0.09, 0.28),
		# Sun medallion (sculpted warm solar gold)
		"sun_rim": Color("2a1407") if dark else Color("4a280a"),
		"sun_ray_light": Color("ffdf7a") if dark else Color("f7be3e"),
		"sun_ray_dark": Color("df8522") if dark else Color("c96f14"),
		"sun_body_outer": Color("e07e1b") if dark else Color("cf6f12"),
		"sun_body_mid": Color("fcc345") if dark else Color("f7b531"),
		"sun_core": Color("fff4bd") if dark else Color("fff0ab"),
		"sun_specular": Color(1.0, 0.99, 0.90, 0.85),
		# Moon medallion (sculpted silver-pearl crescent)
		"moon_rim": Color("11152c") if dark else Color("16203d"),
		"moon_body_outer": Color("aebfe2") if dark else Color("4f6494"),
		"moon_body_mid": Color("dbe5f9") if dark else Color("8ea3cf"),
		"moon_specular": Color("f7faff") if dark else Color("e9f0ff"),
		"moon_inner_shadow": Color("475785") if dark else Color("233057"),
		"moon_star": Color("fff1c7") if dark else Color("1d294d"),
		"moon_star_rim": Color("131730") if dark else Color("f2f5fc"),
		# Locked given precision bezel ring + diagonal brass rivets
		"given_wash": Color(given_ring.r, given_ring.g, given_ring.b, 0.11 if dark else 0.13),
		"given_ring": given_ring,
		"given_ring_shadow": Color(0.02, 0.02, 0.05, 0.82) if dark else Color(0.18, 0.13, 0.08, 0.45),
		"given_stud_core": Color("fff3cf") if dark else Color("fbf5e6"),
		# Engraved metallic brass/ivory clasp medallions
		"clasp_moat": Color("0d081a") if dark else Color("2b221a"),
		"clasp_rim": clasp_rim,
		"clasp_rim_hi": clasp_rim.lightened(0.45),
		"clasp_face": clasp_face,
		"clasp_ink": clasp_ink,
		# Broken relation high-contrast crimson clasp
		"clasp_broken_face": broken_face,
		"clasp_broken_rim": broken_face.lightened(0.32),
		"clasp_broken_ink": broken_ink,
		# Error cell highlight
		"error_frame": error_col,
		"error_wash": Color(error_col.r, error_col.g, error_col.b, 0.18 if dark else 0.15),
		"error_outline": Color("16060d") if dark else Color("ffffff"),
	}


static func _pick_readable_ink(bg: Color, dark_ink: Color, light_ink: Color) -> Color:
	return dark_ink if ThemePalette.contrast_ratio(dark_ink, bg) >= ThemePalette.contrast_ratio(light_ink, bg) else light_ink


func _draw() -> void:
	var cs := _get_cell_size()
	if cs < 1.0 or grid_size <= 0:
		return
	var origin := _get_grid_origin()
	var pal := _palette()

	for i in cells.size():
		var col := i % grid_size
		var row := i / grid_size
		var rect := Rect2(origin + Vector2(col, row) * cs, Vector2.ONE * cs)
		var center := rect.get_center()
		var is_given := i < givens.size() and givens[i] != EMPTY
		var is_error := error_cells.has(i)

		if is_error:
			_draw_error_cell(rect, cs, pal)

		if is_given:
			_draw_given_mount(center, cs, pal)

		if _motion.progress(i) < 1.0:
			_draw_turning_coin(i, center, cs, pal)
		elif cells[i] == PLUS:
			_draw_sun_medallion(center, cs, pal)
		elif cells[i] == MINUS:
			_draw_moon_medallion(center, cs, pal)

	_draw_relations(origin, cs, pal)


func _draw_turning_coin(index: int, center: Vector2, cs: float, pal: Dictionary) -> void:
	var pose := _coin_pose(index)
	if pose.y < 0.02:
		return
	var lift := sin(_motion.progress(index) * PI)
	var width := maxf(absf(pose.x), 0.085 * pose.y)
	draw_set_transform(center + Vector2.DOWN * cs * 0.22, 0, Vector2(pose.y, 0.24))
	draw_circle(Vector2.ZERO, cs * (0.19 + 0.10 * lift), pal["drop_shadow"], true, -1, true)
	draw_set_transform(center - Vector2.DOWN * cs * lift * 0.09, 0, Vector2(width, pose.y))
	if pose.x >= 0:
		_draw_sun_medallion(Vector2.ZERO, cs, pal)
	else:
		_draw_moon_medallion(Vector2.ZERO, cs, pal)
	var angle := lerpf(PI, TAU, _motion.progress(index))
	draw_arc(Vector2.ZERO, cs * 0.35, angle - 0.42, angle + 0.42, 12,
			Color(Color.WHITE, lift), cs * 0.042, true)
	draw_set_transform(Vector2.ZERO)


func _draw_error_cell(rect: Rect2, cs: float, pal: Dictionary) -> void:
	var inset := rect.grow(-cs * 0.045)
	var corner := roundi(cs * 0.15)
	var wash := MenuStyle.panel(pal["error_wash"], corner)
	draw_style_box(wash, inset)

	var outer_w := maxi(3, roundi(cs * 0.075))
	var backing := MenuStyle.panel(Color.TRANSPARENT, corner, pal["error_outline"])
	backing.set_border_width_all(outer_w)
	draw_style_box(backing, inset)

	var inner_w := maxi(2, roundi(cs * 0.05))
	var warning := MenuStyle.panel(Color.TRANSPARENT, corner, pal["error_frame"])
	warning.set_border_width_all(inner_w)
	draw_style_box(warning, inset.grow(-1.0))


func _draw_given_mount(center: Vector2, cs: float, pal: Dictionary) -> void:
	var ring_r := cs * 0.415
	var shadow_w := clampf(cs * 0.062, 2.6, 4.6)
	var ring_w := clampf(cs * 0.032, 1.6, 2.7)

	# Subtle inlaid backing plate inside the pocket to anchor locked givens.
	draw_circle(center, ring_r - ring_w * 0.4, pal["given_wash"], true, -1.0, true)

	# Engraved precision bezel ring (shadow groove + metallic ring + inner hairline).
	draw_arc(center, ring_r, 0.0, TAU, 40, pal["given_ring_shadow"], shadow_w, true)
	draw_arc(center, ring_r, 0.0, TAU, 40, pal["given_ring"], ring_w, true)
	draw_arc(center, ring_r - ring_w * 1.15, 0.0, TAU, 36, Color(pal["given_ring"], 0.42), maxf(1.0, ring_w * 0.45), true)

	# Four diagonal brass mounting studs at 45/135/225/315 deg (completely clear of edge clasps).
	var stud_r := clampf(cs * 0.044, 1.8, 3.2)
	for k in 4:
		var ang := PI * 0.25 + float(k) * PI * 0.5
		var pos := center + Vector2(cos(ang), sin(ang)) * ring_r
		draw_circle(pos, stud_r + 1.0, pal["given_ring_shadow"], true, -1.0, true)
		draw_circle(pos, stud_r, pal["given_ring"], true, -1.0, true)
		draw_circle(pos + Vector2(-stud_r * 0.22, -stud_r * 0.22), stud_r * 0.44, pal["given_stud_core"], true, -1.0, true)


func _draw_sun_medallion(center: Vector2, cs: float, pal: Dictionary) -> void:
	var shadow_off := Vector2(cs * 0.024, cs * 0.044)
	var body_r := cs * 0.235
	var rim_pad := clampf(cs * 0.022, 1.1, 2.0)

	# 1. Soft grounded drop shadow for the entire sunburst silhouette.
	var shadow_rays := _build_sunburst_polygon(center + shadow_off, body_r * 0.96, cs * 0.325, cs * 0.370)
	draw_colored_polygon(shadow_rays, pal["drop_shadow"])

	# 2. Dark engraved backing silhouette so golden rays read crisply on light & dark plates.
	var rim_rays := _build_sunburst_polygon(center, body_r * 0.96 + rim_pad, cs * 0.325 + rim_pad, cs * 0.370 + rim_pad)
	draw_colored_polygon(rim_rays, pal["sun_rim"])

	# 3. Eight sculpted two-tone faceted golden sunbeams (diagonals reach slightly longer toward corners).
	var base_r := body_r * 0.94
	var half_span := 0.22
	for k in 8:
		var ang := float(k) * (TAU / 8.0)
		var is_diag := (k % 2) == 1
		var tip_r := cs * (0.370 if is_diag else 0.325)
		var tip := center + Vector2(cos(ang), sin(ang)) * tip_r
		var mid_base := center + Vector2(cos(ang), sin(ang)) * (base_r * 0.85)
		var left_pt := center + Vector2(cos(ang - half_span), sin(ang - half_span)) * base_r
		var right_pt := center + Vector2(cos(ang + half_span), sin(ang + half_span)) * base_r
		# Facet illumination: upper-left facet catches bright light, lower-right holds warm amber depth.
		var left_sun := cos(ang - half_span + 2.3) > -0.1
		var col_l: Color = pal["sun_ray_light"] if left_sun else pal["sun_ray_dark"]
		var col_r: Color = pal["sun_ray_dark"] if left_sun else pal["sun_ray_light"]
		draw_colored_polygon(PackedVector2Array([mid_base, left_pt, tip]), col_l)
		draw_colored_polygon(PackedVector2Array([mid_base, tip, right_pt]), col_r)

	# 4. Sculpted golden solar orb with warm layered core and crisp top-left specular crescent.
	draw_circle(center, body_r + rim_pad, pal["sun_rim"], true, -1.0, true)
	draw_circle(center, body_r, pal["sun_body_outer"], true, -1.0, true)
	draw_circle(center + Vector2(-cs * 0.018, -cs * 0.022), body_r * 0.82, pal["sun_body_mid"], true, -1.0, true)
	draw_circle(center + Vector2(-cs * 0.036, -cs * 0.040), body_r * 0.48, pal["sun_core"], true, -1.0, true)

	# Delicate engraved solar collar + bright specular arc.
	draw_arc(center, body_r * 0.90, 0.0, TAU, 32, Color(pal["sun_core"], 0.48), maxf(1.0, cs * 0.014), true)
	draw_arc(center, body_r * 0.72, PI * 1.05, PI * 1.56, 16, pal["sun_specular"], maxf(1.4, cs * 0.028), true)


static func _build_sunburst_polygon(center: Vector2, base_r: float, cardinal_r: float, diag_r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var step := TAU / 16.0
	for i in 16:
		var ang := float(i) * step
		var r: float
		if (i % 2) == 0:
			var ray_idx := i / 2
			r = diag_r if (ray_idx % 2) == 1 else cardinal_r
		else:
			r = base_r
		pts.append(center + Vector2(cos(ang), sin(ang)) * r)
	return pts


func _draw_moon_medallion(center: Vector2, cs: float, pal: Dictionary) -> void:
	var shadow_off := Vector2(cs * 0.024, cs * 0.044)
	var outer_r := cs * 0.340
	var inner_r := cs * 0.275
	var cutout_off := Vector2(cs * 0.145, -cs * 0.105)
	var rim_w := clampf(cs * 0.042, 1.8, 3.4)

	var moon_data := _build_crescent_geometry(center, outer_r, inner_r, cutout_off, 24)
	var poly: PackedVector2Array = moon_data["polygon"]
	var outer_arc: PackedVector2Array = moon_data["outer_arc"]
	var inner_arc: PackedVector2Array = moon_data["inner_arc"]

	# 1. Grounded cast drop shadow beneath the crescent silhouette.
	var shadow_poly := PackedVector2Array()
	shadow_poly.resize(poly.size())
	for i in poly.size():
		shadow_poly[i] = poly[i] + shadow_off
	draw_colored_polygon(shadow_poly, pal["drop_shadow"])

	# 2. Sculpted outer metallic rim outline (closed polyline) framing the crescent cleanly.
	var outline_loop := PackedVector2Array()
	outline_loop.append_array(poly)
	outline_loop.append(poly[0])
	draw_polyline(outline_loop, pal["moon_rim"], rim_w * 1.35, true)

	# 3. Sculpted silver-pearl crescent body.
	draw_colored_polygon(poly, pal["moon_body_outer"])

	# 4. Luminous pearl-white inner spine band (slightly inset crescent shifted toward outer curve).
	var highlight_data := _build_crescent_geometry(
		center + Vector2(-cs * 0.012, cs * 0.008),
		outer_r * 0.89,
		inner_r * 1.03,
		cutout_off + Vector2(cs * 0.022, -cs * 0.016),
		20
	)
	var hi_poly: PackedVector2Array = highlight_data["polygon"]
	if hi_poly.size() >= 3:
		draw_colored_polygon(hi_poly, pal["moon_body_mid"])

	# 5. Crisp inner concave crescent shadow & outer metallic specular sheen.
	if inner_arc.size() >= 2:
		draw_polyline(inner_arc, pal["moon_inner_shadow"], maxf(1.5, cs * 0.030), true)
	if outer_arc.size() >= 4:
		var spec_arc := PackedVector2Array()
		var i_start := int(outer_arc.size() * 0.34)
		var i_end := int(outer_arc.size() * 0.82)
		for idx in range(i_start, i_end + 1):
			spec_arc.append(outer_arc[idx])
		if spec_arc.size() >= 2:
			draw_polyline(spec_arc, pal["moon_specular"], maxf(1.3, cs * 0.026), true)

	# Re-stroke crisp thin dark perimeter for razor-sharp edge definition on light & dark plates.
	draw_polyline(outline_loop, pal["moon_rim"], maxf(1.1, rim_w * 0.45), true)

	# 6. Delicate 4-point celestial observatory star nestled in the lunar bay (non-color cue).
	var star_center := center + Vector2(cs * 0.145, -cs * 0.110)
	var star_outer := clampf(cs * 0.095, 3.2, 7.6)
	var star_inner := star_outer * 0.30
	var star_rim := _build_four_point_star(star_center, star_outer + 1.1, star_inner + 0.7)
	var star_pts := _build_four_point_star(star_center, star_outer, star_inner)
	draw_colored_polygon(star_rim, pal["moon_star_rim"])
	draw_colored_polygon(star_pts, pal["moon_star"])


static func _build_crescent_geometry(
		center: Vector2,
		outer_r: float,
		inner_r: float,
		cutout_offset: Vector2,
		steps: int = 24) -> Dictionary:
	var d := cutout_offset.length()
	if d <= absf(outer_r - inner_r) + 0.01 or d >= outer_r + inner_r - 0.01:
		return {"polygon": PackedVector2Array(), "outer_arc": PackedVector2Array(), "inner_arc": PackedVector2Array()}

	var a := (outer_r * outer_r - inner_r * inner_r + d * d) / (2.0 * d)
	var h := sqrt(maxf(0.0, outer_r * outer_r - a * a))
	var base_ang := cutout_offset.angle()
	var delta_out := atan2(h, a)
	var delta_in := atan2(h, d - a)

	var out_start := base_ang + delta_out
	var out_end := base_ang + TAU - delta_out
	var outer_arc := PackedVector2Array()
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var ang := lerpf(out_start, out_end, t)
		outer_arc.append(center + Vector2(cos(ang), sin(ang)) * outer_r)

	var c2 := center + cutout_offset
	var in_start := base_ang + PI + delta_in
	var in_end := base_ang + PI - delta_in
	var inner_arc := PackedVector2Array()
	for j in range(steps + 1):
		var t := float(j) / float(steps)
		var ang := lerpf(in_start, in_end, t)
		inner_arc.append(c2 + Vector2(cos(ang), sin(ang)) * inner_r)

	var poly := PackedVector2Array()
	poly.append_array(outer_arc)
	for j in range(1, steps):
		poly.append(inner_arc[j])

	return {
		"polygon": poly,
		"outer_arc": outer_arc,
		"inner_arc": inner_arc,
	}


static func _build_four_point_star(center: Vector2, outer_r: float, inner_r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 8:
		var ang := float(i) * (PI * 0.25)
		var r := outer_r if (i % 2) == 0 else inner_r
		pts.append(center + Vector2(cos(ang), sin(ang)) * r)
	return pts


func _get_relation_badge_radius(cs: float) -> float:
	return clampf(cs * REL_BADGE_RADIUS_FRAC, REL_BADGE_MIN_RADIUS, REL_BADGE_MAX_RADIUS)


func _get_relation_center(origin: Vector2, cs: float, cell: Vector2i, is_horizontal: bool) -> Vector2:
	if is_horizontal:
		return Vector2(origin.x + (cell.x + 1) * cs, origin.y + (cell.y + 0.5) * cs)
	return Vector2(origin.x + (cell.x + 0.5) * cs, origin.y + (cell.y + 1) * cs)


func _draw_relations(origin: Vector2, cs: float, pal: Dictionary) -> void:
	var radius := _get_relation_badge_radius(cs)

	# Horizontal relations: drawn on the vertical edge between (col, row) and (col+1, row)
	for pos in h_relations.keys():
		var cell: Vector2i = pos
		var rel: int = h_relations[pos]
		var center := _get_relation_center(origin, cs, cell, true)
		_draw_relation_badge(center, radius, rel, _broken_h_rel_keys.has(pos), pal)

	# Vertical relations: drawn on the horizontal edge between (col, row) and (col, row+1)
	for pos in v_relations.keys():
		var cell: Vector2i = pos
		var rel: int = v_relations[pos]
		var center := _get_relation_center(origin, cs, cell, false)
		_draw_relation_badge(center, radius, rel, _broken_v_rel_keys.has(pos), pal)


func _draw_relation_badge(center: Vector2, radius: float, rel: int, broken: bool, pal: Dictionary) -> void:
	var shadow_off := Vector2(0.0, maxf(1.2, radius * 0.14))
	if broken:
		# Broken relation: chamfered diamond/octagonal crimson alert clasp (distinct shape for monochrome).
		var alert_r := radius * 1.18
		var shadow_oct := _build_octagon(center + shadow_off, alert_r + 1.0)
		var moat_oct := _build_octagon(center, alert_r + 1.2)
		var rim_oct := _build_octagon(center, alert_r)
		var face_oct := _build_octagon(center, alert_r * 0.84)
		draw_colored_polygon(shadow_oct, pal["drop_shadow"])
		draw_colored_polygon(moat_oct, pal["clasp_moat"])
		draw_colored_polygon(rim_oct, pal["clasp_broken_rim"])
		draw_colored_polygon(face_oct, pal["clasp_broken_face"])
		_draw_relation_symbol(center, radius * 0.96, rel, pal["clasp_broken_ink"])
		return

	# Engraved metallic brass & ivory clasp medallion straddling the cell seam.
	draw_circle(center + shadow_off, radius * 1.05, pal["drop_shadow"], true, -1.0, true)
	draw_circle(center, radius * 1.07, pal["clasp_moat"], true, -1.0, true)
	draw_circle(center, radius * 0.98, pal["clasp_rim"], true, -1.0, true)
	draw_arc(center, radius * 0.91, PI * 1.05, PI * 1.65, 16, pal["clasp_rim_hi"], maxf(1.1, radius * 0.13), true)
	draw_circle(center, radius * 0.79, pal["clasp_face"], true, -1.0, true)
	draw_arc(center, radius * 0.79, 0.0, TAU, 28, Color(pal["clasp_moat"], 0.35), maxf(0.9, radius * 0.08), true)
	_draw_relation_symbol(center, radius * 0.88, rel, pal["clasp_ink"])


static func _build_octagon(center: Vector2, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 8:
		var ang := float(i) * (TAU / 8.0) + PI * 0.125
		pts.append(center + Vector2(cos(ang), sin(ang)) * radius)
	return pts


func _draw_relation_symbol(center: Vector2, radius: float, rel: int, color: Color) -> void:
	var bar_half_w := radius * 0.48
	var bar_thick := maxf(radius * 0.20, 1.8)
	var bar_offset := maxf(radius * 0.26, bar_thick * 1.25)

	# Top and bottom horizontal bars of '=' / '≠'
	draw_rect(Rect2(center.x - bar_half_w, center.y - bar_offset - bar_thick * 0.5,
			bar_half_w * 2.0, bar_thick), color)
	draw_rect(Rect2(center.x - bar_half_w, center.y + bar_offset - bar_thick * 0.5,
			bar_half_w * 2.0, bar_thick), color)

	if rel == NEQ:
		# Bold diagonal slash extending cleanly past both bars
		var slash_dx := radius * 0.35
		var slash_dy := radius * 0.62
		var slash_thick := maxf(radius * 0.20, 1.8)
		draw_line(
			Vector2(center.x - slash_dx, center.y + slash_dy),
			Vector2(center.x + slash_dx, center.y - slash_dy),
			color,
			slash_thick,
			true
		)


## Flash all cells for the win celebration.
func flash_all(_color: Color, duration: float) -> void:
	if PlatformSettings.reduce_motion or mouse_filter == MOUSE_FILTER_IGNORE:
		return
	var original := modulate
	modulate = Color(1.16, 1.08, 0.88)
	if AppTheme.uses_glow():
		var cs := _get_cell_size()
		var orig := _get_grid_origin()
		EffectFactory.neon_burst(self, orig + Vector2(cs * grid_size * 0.5, cs * grid_size * 0.5),
				Color(0.0, 1.5, 1.5), 16, 1.4)
		AppTheme.screen_shake(8.0, 0.25)
	var t := create_tween()
	t.tween_interval(duration)
	t.tween_callback(func() -> void: modulate = original)
