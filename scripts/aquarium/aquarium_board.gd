class_name AquariumBoard
extends Control

signal cell_tapped(index: int)

const TINTS: Array[Color] = [
	Color("ffb38b"), Color("87e5c2"), Color("c1a6fa"),
	Color("ffe27f"), Color("8ecafa"), Color("ff9ebc"),
	Color("c4e889"), Color("79e5eb"), Color("edacf0"),
]
const WALL := Color("101828")
const WATER := Color("093960")
const SURFACE := Color("6deaff")

var logic: AquariumLogic


func _ready() -> void:
	AppTheme.bind_theme_changed(self, queue_redraw, false)


func setup(model: AquariumLogic) -> void:
	logic = model
	queue_redraw()


func _get_cell_size() -> float:
	# Reserve a header cell along the top and left for current / target.
	return floorf((minf(size.x, size.y) - 6.0) / (logic.size + 1))


func grid_rect() -> Rect2:
	var cs := _get_cell_size()
	var extent := Vector2.ONE * cs * logic.size
	return Rect2(((size - extent + Vector2.ONE * cs) * 0.5).floor(), extent)


func _gui_input(event: InputEvent) -> void:
	if not logic or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
			return
	elif event is InputEventScreenTouch:
		if not event.pressed or event.canceled:
			return
	else:
		return
	var grid := grid_rect()
	if grid.has_point(event.position):
		var cell := Vector2i((event.position - grid.position) / _get_cell_size())
		cell_tapped.emit(cell.y * logic.size + cell.x)
		accept_event()


func _draw() -> void:
	if not logic or _get_cell_size() <= 0:
		return
	var cs := _get_cell_size()
	var grid := grid_rect()
	var n := logic.size
	var wall_width := maxf(3.0, roundf(cs * 0.065))
	var rim := roundf(cs * 0.14)
	draw_rect(grid.grow(wall_width * 0.5 + 1.0), Color("a4b3c7"))
	for i in n:
		_draw_count(grid.position + Vector2(-0.5, i + 0.5) * cs, cs,
				logic.row_counts[i], logic.row_targets[i])
		_draw_count(grid.position + Vector2(i + 0.5, -0.5) * cs, cs,
				logic.column_counts[i], logic.column_targets[i])

	var walls := PackedVector2Array()
	for index in logic.tanks.size():
		var row := index / n
		var col := index % n
		var tank := logic.tanks[index]
		var cell := Rect2(grid.position + Vector2(col, row) * cs, Vector2.ONE * cs)
		var top := row == 0 or logic.tanks[index - n] != tank
		var left := col == 0 or logic.tanks[index - 1] != tank
		var bottom := row == n - 1 or logic.tanks[index + n] != tank
		var right := col == n - 1 or logic.tanks[index + 1] != tank
		# Limit the bright area feeding the neon theme's additive glow.
		var tint := TINTS[tank].darkened(0.26) if AppTheme.is_neon else TINTS[tank]
		draw_rect(cell, tint)
		if logic.is_wet(index):
			# Keep a colored rim at walls, even between two completely full tanks.
			var surface := row == logic.levels[tank]
			var water := cell.grow_individual(-rim if left else 0.0,
					-rim if top or surface else 0.0, -rim if right else 0.0, -rim if bottom else 0.0)
			draw_rect(water, WATER.darkened(0.3) if AppTheme.is_neon else WATER)
			if surface:
				draw_rect(Rect2(water.position, Vector2(water.size.x, 3.0)), SURFACE)
			_draw_waves(cell.get_center(), cs)
		if top:
			walls.append(cell.position - Vector2.RIGHT * wall_width * 0.5)
			walls.append(cell.position + Vector2.RIGHT * (cs + wall_width * 0.5))
		if left:
			walls.append(cell.position - Vector2.DOWN * wall_width * 0.5)
			walls.append(cell.position + Vector2.DOWN * (cs + wall_width * 0.5))
		var seam := Color(Color.WHITE, 0.25) if logic.is_wet(index) else Color(WALL, 0.32)
		draw_rect(cell, seam, false, 1.0)
	draw_multiline(walls, WALL, wall_width)
	draw_rect(grid, WALL, false, wall_width)


func _draw_waves(center: Vector2, cs: float) -> void:
	var wave := PackedVector2Array()
	for i in 25:
		var t := i / 24.0
		wave.append(center + Vector2((t - 0.5) * 0.55, sin(t * TAU * 2.0) * 0.038 - 0.06) * cs)
	var stroke := maxf(1.8, cs * 0.04)
	draw_polyline(wave, Color.WHITE, stroke, true)
	for i in wave.size():
		wave[i].y += cs * 0.13
	draw_polyline(wave, SURFACE, stroke, true)


func _draw_count(center: Vector2, cs: float, current: int, target: int) -> void:
	var ink := AppTheme.get_color("text_primary")
	if current >= target:
		var badge := StyleBoxFlat.new()
		badge.bg_color = Color("68dfbe") if current == target else Color("ffac98")
		if AppTheme.is_neon:
			badge.bg_color = badge.bg_color.darkened(0.27)
		badge.set_corner_radius_all(roundi(cs * 0.16))
		var extent := Vector2(cs * 0.86, cs * 0.65)
		draw_style_box(badge, Rect2(center - extent * 0.5, extent))
		ink = WALL
	var font := ThemeDB.fallback_font
	var font_size := mini(26, floori(cs * 0.37))
	var text := "%d/%d" % [current, target]
	if current > target:
		text += "!"
	var baseline := (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	draw_string(font, (center + Vector2(-cs * 0.5, baseline)).round(), text,
			HORIZONTAL_ALIGNMENT_CENTER, cs, font_size, ink)
