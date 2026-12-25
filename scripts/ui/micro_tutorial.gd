class_name MicroTutorial
extends Control

## Formal interactive 1-board micro-tutorial shell mounting real game boards
## with 3 guided moves via MicroTutorialGuides.

signal step_changed(step_index: int, total_steps: int)
signal completed
signal skipped
signal closed(was_completed: bool)

const SCENE_PATH := "res://scenes/components/micro_tutorial.tscn"
const SUPPORTED_GAMES: Array[String] = MicroTutorialGuides.SUPPORTED_GAMES
const SETTINGS_SECTION := "tutorials"
const LAYER_NAME := "_MicroTutorialLayer"
const WATER_TICK_INTERVAL := 1.0 / 30.0

var game_id: String = ""
var step_index: int = 0
var is_completed: bool = false
var mark_seen_on_close: bool = true
var settings_store: Object = null
var reduce_motion: bool = false

var active_board: Control = null
var active_logic: RefCounted = null
var board_dock: Control = null
var steps: Array[Dictionary] = []
var last_nudge: String = ""

var _guides: MicroTutorialGuides = null
var _accent: Color = Color("83e9ee")
var _scenery: Texture2D = null
var _step_pills: Array[Panel] = []
var _pulse_phase: float = 0.0
var _nudge_pulse: float = 0.0
var _water_accum: float = 0.0
var _bold := MenuStyle.bold()
var _closing := false
var _layout_queued := false
var _last_layout_size := Vector2.ZERO
var _board_dock_ratio: float = 0.0
var _board_dock_min_h: float = 48.0
var _board_dock_max_h: float = 88.0
var _board_dock_gap: float = 8.0


static func is_supported(p_game_id: String) -> bool:
	return MicroTutorialGuides.is_supported(p_game_id)


static func _find_slitherlink_edge(model: SlitherlinkLogic, dot_a: int, dot_b: int) -> int:
	return MicroTutorialGuides.find_slitherlink_edge(model, dot_a, dot_b)


func _slitherlink_edge_midpoint(edge_idx: int) -> Vector2:
	return _guides._slitherlink_edge_midpoint(edge_idx) if _guides != null else Vector2.ZERO


static func _seen_key(p_game_id: String) -> String:
	return "seen_" + p_game_id


static func _resolve_store(p_store: Object) -> Object:
	if p_store != null:
		return p_store
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("PlatformSettings")
	return null


static func has_seen(p_game_id: String, p_store: Object = null) -> bool:
	var store := _resolve_store(p_store)
	if store == null:
		return false
	return bool(store.get_section_value(SETTINGS_SECTION, _seen_key(p_game_id), false))


static func mark_seen(p_game_id: String, seen := true, p_store: Object = null) -> void:
	var store := _resolve_store(p_store)
	if store == null:
		return
	store.set_section_value(SETTINGS_SECTION, _seen_key(p_game_id), seen)


static func present(
	host: Node,
	p_game_id: String,
	on_finish: Callable = Callable(),
	p_mark_seen_on_close := true,
	p_store: Object = null
) -> MicroTutorial:
	if host == null or not is_instance_valid(host) or not is_supported(p_game_id):
		return null
	var existing_layer := host.get_node_or_null(LAYER_NAME)
	if existing_layer != null:
		for child in existing_layer.get_children():
			if child is MicroTutorial and not child.is_queued_for_deletion():
				return child as MicroTutorial
	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		push_error("MicroTutorial: failed to load scene %s" % SCENE_PATH)
		return null
	var layer := CanvasLayer.new()
	layer.name = LAYER_NAME
	layer.layer = 20
	var tutorial := packed.instantiate() as MicroTutorial
	tutorial.settings_store = p_store
	tutorial.mark_seen_on_close = p_mark_seen_on_close
	layer.add_child(tutorial)
	host.add_child(layer)
	tutorial.setup(p_game_id)
	tutorial.closed.connect(func(_was_completed: bool) -> void:
		if is_instance_valid(layer):
			layer.queue_free()
		if on_finish.is_valid():
			on_finish.call()
	, CONNECT_ONE_SHOT)
	tutorial.tree_exiting.connect(func() -> void:
		if is_instance_valid(layer) and not layer.is_queued_for_deletion():
			layer.queue_free()
	, CONNECT_ONE_SHOT)
	return tutorial


func _ready() -> void:
	%SkipButton.pressed.connect(skip_tutorial)
	%ReplayButton.pressed.connect(replay_tutorial)
	%StartPlayingButton.pressed.connect(finish_tutorial)
	%RotateButton.pressed.connect(_on_rotate_pressed)
	%CueOverlay.draw.connect(_draw_cue_overlay)
	%Backdrop.draw.connect(_draw_backdrop)
	%LayoutRoot.resized.connect(_schedule_layout)
	%CoachPanel.minimum_size_changed.connect(_on_chrome_min_size_changed)
	%StatusStrip.minimum_size_changed.connect(_on_chrome_min_size_changed)
	%FooterBar.minimum_size_changed.connect(_on_chrome_min_size_changed)
	get_viewport().size_changed.connect(_on_viewport_resized)
	_apply_safe_margins()
	AppTheme.bind_theme_changed(self, _apply_theme)
	_schedule_layout()


func _exit_tree() -> void:
	var vp := get_viewport()
	if vp and vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.disconnect(_on_viewport_resized)


func _process(delta: float) -> void:
	if not visible:
		return
	var redraw_cue := false
	if animations_enabled() and not is_completed and active_board != null:
		_pulse_phase = fmod(_pulse_phase + delta * 3.6, TAU)
		redraw_cue = true
	if _nudge_pulse > 0.0:
		_nudge_pulse = maxf(0.0, _nudge_pulse - delta * 2.5)
	if redraw_cue:
		%CueOverlay.queue_redraw()
	if OS.low_processor_usage_mode and not reduce_motion and not PlatformSettings.reduce_motion \
			and active_board != null and MicroTutorialGuides.needs_water_tick(game_id):
		_water_accum += delta
		if _water_accum >= WATER_TICK_INTERVAL:
			_water_accum = fmod(_water_accum, WATER_TICK_INTERVAL)
			active_board.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _closing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			skip_tutorial()
			return
		if game_id == "domino_weave" and not is_completed \
				and event.keycode == KEY_R and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed:
			var dboard := active_board as DominoWeaveBoard
			if dboard and dboard.can_turn():
				get_viewport().set_input_as_handled()
				dboard.turn()
				return
		if _guides != null and not is_completed and _guides.handle_key_input(game_id, event):
			get_viewport().set_input_as_handled()
			return


func setup(p_game_id: String) -> bool:
	if not is_supported(p_game_id):
		push_warning("MicroTutorial: unsupported game_id '%s'" % p_game_id)
		return false
	game_id = p_game_id
	_closing = false
	var entry := GameRegistry.get_entry(game_id)
	var title_name := entry.title if entry else game_id.capitalize()
	%HeaderTitle.text = "%s · Quick Guide" % title_name
	_scenery = entry.banner if entry and entry.banner else null
	if entry and entry.cover:
		%GameIcon.texture = entry.cover
		%GameIconFrame.visible = true
	else:
		%GameIconFrame.visible = false
	_build_tutorial()
	_apply_theme()
	_schedule_layout()
	return true


func replay_tutorial() -> void:
	if game_id.is_empty():
		return
	FeedbackManager.play_select()
	_build_tutorial()
	_apply_theme()
	_schedule_layout()


func skip_tutorial() -> void:
	if _closing:
		return
	_closing = true
	if mark_seen_on_close and not game_id.is_empty():
		mark_seen(game_id, true, settings_store)
	FeedbackManager.play_select()
	skipped.emit()
	closed.emit(false)
	queue_free()


func finish_tutorial() -> void:
	if _closing:
		return
	_closing = true
	if mark_seen_on_close and not game_id.is_empty():
		mark_seen(game_id, true, settings_store)
	FeedbackManager.play_select()
	closed.emit(is_completed)
	queue_free()


func animations_enabled() -> bool:
	if reduce_motion:
		return false
	var store := _resolve_store(settings_store)
	if store != null and "particle_effects_enabled" in store:
		return bool(store.particle_effects_enabled)
	return PlatformSettings.particle_effects_enabled


func pulse_phase() -> float:
	return _pulse_phase


func cue_overlay() -> Control:
	return %CueOverlay


func action_button() -> Button:
	return %RotateButton


func redraw_cue() -> void:
	%CueOverlay.queue_redraw()


func mount_board(board: Control, model: RefCounted) -> void:
	active_logic = model
	active_board = board
	board_dock = null
	board.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	%BoardMount.add_child(board)


func mount_board_with_dock(
	board: Control,
	dock: Control,
	model: RefCounted,
	dock_ratio: float,
	min_h: float = 48.0,
	max_h: float = 88.0,
	gap: float = 8.0
) -> void:
	active_logic = model
	active_board = board
	board_dock = dock
	_board_dock_ratio = dock_ratio
	_board_dock_min_h = min_h
	_board_dock_max_h = max_h
	_board_dock_gap = gap
	%BoardMount.add_child(board)
	%BoardMount.add_child(dock)
	_layout_board_mount()


func _layout_board_mount() -> void:
	if active_board == null or not is_instance_valid(active_board):
		return
	if board_dock == null or not is_instance_valid(board_dock):
		return
	var mount_size: Vector2 = %BoardFrame.size
	if mount_size.x < 20.0 or mount_size.y < 20.0:
		return
	var fw := floorf(mount_size.x)
	var fh := floorf(mount_size.y)
	var dock_h := floorf(clampf(fh * _board_dock_ratio, _board_dock_min_h, _board_dock_max_h))
	var board_h := floorf(maxf(120.0, fh - dock_h - _board_dock_gap))
	var dock_y := board_h + _board_dock_gap
	dock_h = maxf(0.0, fh - dock_y)
	active_board.position = Vector2.ZERO
	active_board.size = Vector2(fw, board_h)
	board_dock.position = Vector2(0.0, dock_y)
	board_dock.size = Vector2(fw, dock_h)


func set_copy(complete_body: String, footer_hint: String) -> void:
	%CompleteBody.text = complete_body
	%FooterHint.text = footer_hint


func set_status_meters(primary_text: String, val_a: int, max_a: int, secondary_text: String = "") -> void:
	%StatusPrimary.text = primary_text
	%MeterA.max_value = maxf(1.0, float(max_a))
	%MeterA.value = float(val_a)
	%MeterA.visible = true
	if secondary_text.is_empty():
		%StatusSecondary.visible = false
	else:
		%StatusSecondary.text = secondary_text
		%StatusSecondary.visible = true
	%MeterB.visible = false


func set_dual_meters(
	primary_text: String,
	val_a: int,
	max_a: int,
	secondary_text: String,
	val_b: int,
	max_b: int
) -> void:
	%StatusPrimary.text = primary_text
	%MeterA.max_value = maxf(1.0, float(max_a))
	%MeterA.value = float(val_a)
	%MeterA.visible = true
	%StatusSecondary.text = secondary_text
	%StatusSecondary.visible = true
	%MeterB.max_value = maxf(1.0, float(max_b))
	%MeterB.value = float(val_b)
	%MeterB.visible = true


func _clear_board() -> void:
	if active_board != null and is_instance_valid(active_board):
		active_board.queue_free()
	if board_dock != null and is_instance_valid(board_dock):
		board_dock.queue_free()
	active_board = null
	board_dock = null
	active_logic = null


func _build_tutorial() -> void:
	_clear_board()
	if _guides == null:
		_guides = MicroTutorialGuides.new(self)
	steps.clear()
	step_index = 0
	is_completed = false
	last_nudge = ""
	_pulse_phase = 0.0
	%NudgeCard.visible = false
	%CompleteCard.visible = false
	%CoachCard.visible = true
	%SkipButton.visible = true
	%RotateButton.visible = false
	%MeterB.visible = false
	%StatusSecondary.visible = false

	_guides.build(game_id)
	_guides.update_action_button(game_id)

	_rebuild_step_pills()
	_update_step_ui()
	_update_status_strip()
	step_changed.emit(step_index, steps.size())


func _on_rotate_pressed() -> void:
	if _guides != null:
		_guides.handle_action_button(game_id)


func _update_rotate_button() -> void:
	if _guides != null:
		_guides.update_action_button(game_id)


# ---------------------------------------------------------------------------
# Step progression, nudges & feedback
# ---------------------------------------------------------------------------

func advance_step(effect_pos: Vector2) -> void:
	_clear_nudge()
	step_index += 1
	if step_index >= steps.size():
		is_completed = true
		FeedbackManager.play_win()
		FeedbackManager.vibrate_success()
		if animations_enabled() and active_board != null:
			var ring_color := AppTheme.custom_color("text_secondary", _accent)
			EffectFactory.neon_ring(active_board, effect_pos, ring_color, 110.0, 0.45, 1.0)
			EffectFactory.neon_burst(active_board, effect_pos, ring_color, 14, 0.9)
		_show_completion()
		completed.emit()
	else:
		FeedbackManager.play_place()
		FeedbackManager.vibrate_light()
		if animations_enabled() and active_board != null:
			var ring_color := AppTheme.custom_color("text_secondary", _accent)
			EffectFactory.neon_ring(active_board, effect_pos, ring_color, 54.0, 0.3, 0.7)
		_update_step_ui()
	_update_status_strip()
	_update_rotate_button()
	%CueOverlay.queue_redraw()
	step_changed.emit(step_index, steps.size())
	_schedule_layout()


func show_nudge(message: String) -> void:
	if message.is_empty():
		return
	last_nudge = message
	_nudge_pulse = 1.0
	%NudgeLabel.text = "Tip: " + message
	%NudgeCard.visible = true
	FeedbackManager.play_select()
	FeedbackManager.vibrate_light()
	_schedule_layout()


func _clear_nudge() -> void:
	last_nudge = ""
	%NudgeCard.visible = false


func _show_completion() -> void:
	%CoachCard.visible = false
	%NudgeCard.visible = false
	%CompleteCard.visible = true
	%SkipButton.visible = false
	%RotateButton.visible = false
	%FooterHint.text = "Replay anytime from How to Play (?)."
	_update_step_pills()
	%StepCounter.text = "%d / %d ✓" % [steps.size(), steps.size()]
	%StartPlayingButton.grab_focus()


func _update_step_ui() -> void:
	if step_index >= steps.size():
		return
	var step := steps[step_index]
	%CoachStepTag.text = "MOVE %d OF %d" % [step_index + 1, steps.size()]
	%CoachInstruction.text = str(step["instruction"])
	%CoachWhy.text = str(step["why"])
	%StepCounter.text = "%d / %d" % [step_index + 1, steps.size()]
	_update_step_pills()


func _update_status_strip() -> void:
	if _guides != null:
		_guides.update_status_strip(game_id)


func _rebuild_step_pills() -> void:
	for child in %StepPills.get_children():
		child.queue_free()
	_step_pills.clear()
	for i in steps.size():
		var pill := Panel.new()
		pill.custom_minimum_size = Vector2(26, 7)
		pill.size_flags_vertical = SIZE_SHRINK_CENTER
		pill.mouse_filter = MOUSE_FILTER_IGNORE
		%StepPills.add_child(pill)
		_step_pills.append(pill)
	_update_step_pills()


func _update_step_pills() -> void:
	var bg := MenuStyle.background()
	var ink := _ensure_contrast(MenuStyle.ink(), bg, 4.5)
	var accent := _readable_accent(bg)
	for i in _step_pills.size():
		var pill := _step_pills[i]
		var done := is_completed or i < step_index
		var current := not is_completed and i == step_index
		pill.custom_minimum_size = Vector2(34 if current else 22, 8 if current else 7)
		var fill := accent if done or current else Color(ink, 0.22)
		var border := Color(ink, 0.85) if current else Color.TRANSPARENT
		var box := MenuStyle.panel(fill, 4, border)
		if current:
			box.set_border_width_all(1)
		pill.add_theme_stylebox_override("panel", box)


# ---------------------------------------------------------------------------
# Pulsing target cue overlay (real board coordinates only)
# ---------------------------------------------------------------------------

func _draw_cue_overlay() -> void:
	if is_completed or active_board == null or step_index >= steps.size() or _guides == null:
		return
	var pulse := 0.5 + 0.5 * sin(_pulse_phase) if animations_enabled() else 0.78
	var cue_color := _cue_highlight_color()
	var backing := Color(0.03, 0.05, 0.12, 0.86) if AppTheme.is_dark or not AppTheme.palette.is_custom() else Color(1.0, 1.0, 1.0, 0.9)
	_guides.draw_cue(game_id, steps[step_index], pulse, cue_color, backing)


func draw_domino_target_frame(rect: Rect2, side: float, color: Color, backing: Color, width: float) -> void:
	var notch_x := minf(rect.size.x * 0.45, side * 0.48)
	var notch_y := minf(rect.size.y * 0.36, side * 0.28)
	var pts := PackedVector2Array([
		Vector2(rect.position.x + notch_x, rect.position.y),
		Vector2(rect.end.x, rect.position.y),
		Vector2(rect.end.x, rect.end.y),
		Vector2(rect.position.x, rect.end.y),
		Vector2(rect.position.x, rect.position.y + notch_y),
	])
	if backing.a > 0.0:
		%CueOverlay.draw_polyline(pts, backing, width + 2.4, true)
	%CueOverlay.draw_polyline(pts, color, width, true)


func draw_curved_arrow(start: Vector2, ctrl: Vector2, end: Vector2, color: Color, backing: Color, width: float, head_len: float) -> void:
	var pts := PackedVector2Array()
	var segments := 18
	for i in segments + 1:
		var t := float(i) / float(segments)
		var omt := 1.0 - t
		pts.append(omt * omt * start + 2.0 * omt * t * ctrl + t * t * end)
	var dir := (end - pts[segments - 1]).normalized()
	var ortho := dir.orthogonal()
	var wing_a := end - dir * head_len + ortho * head_len * 0.65
	var wing_b := end - dir * head_len - ortho * head_len * 0.65
	%CueOverlay.draw_polyline(pts, backing, width + 2.4, true)
	%CueOverlay.draw_polyline([wing_a, end, wing_b], backing, width + 2.4, true)
	%CueOverlay.draw_polyline(pts, color, width, true)
	%CueOverlay.draw_polyline([wing_a, end, wing_b], color, width, true)


func draw_rounded_cue_box(rect: Rect2, radius: int, color: Color, backing: Color, width: float) -> void:
	var back_box := MenuStyle.panel(Color.TRANSPARENT, radius + 1, backing)
	back_box.set_border_width_all(maxi(2, roundi(width + 2.2)))
	%CueOverlay.draw_style_box(back_box, rect)
	var fg_box := MenuStyle.panel(Color.TRANSPARENT, radius, color)
	fg_box.set_border_width_all(maxi(2, roundi(width)))
	%CueOverlay.draw_style_box(fg_box, rect)


func draw_directional_arrow(start: Vector2, end: Vector2, color: Color, backing: Color, width: float, head_len: float) -> void:
	var dir := (end - start).normalized()
	var ortho := dir.orthogonal()
	var wing_a := end - dir * head_len + ortho * head_len * 0.65
	var wing_b := end - dir * head_len - ortho * head_len * 0.65
	%CueOverlay.draw_line(start, end, backing, width + 2.4, true)
	%CueOverlay.draw_polyline([wing_a, end, wing_b], backing, width + 2.4, true)
	%CueOverlay.draw_line(start, end, color, width, true)
	%CueOverlay.draw_polyline([wing_a, end, wing_b], color, width, true)


# ---------------------------------------------------------------------------
# Responsive layout (390×844 portrait & 1280×844 desktop)
# ---------------------------------------------------------------------------

func _on_viewport_resized() -> void:
	_apply_safe_margins()
	_schedule_layout()


func _apply_safe_margins() -> void:
	var insets := SafeAreaManager.get_insets()
	%SafeMargin.add_theme_constant_override("margin_left", maxi(16, int(insets["left"])))
	%SafeMargin.add_theme_constant_override("margin_right", maxi(16, int(insets["right"])))
	%SafeMargin.add_theme_constant_override("margin_top", maxi(14, int(insets["top"])))
	%SafeMargin.add_theme_constant_override("margin_bottom", maxi(14, int(insets["bottom"])))


func _on_chrome_min_size_changed() -> void:
	if _layout_queued or not is_node_ready():
		return
	_layout_queued = true
	_run_deferred_layout.call_deferred()


func _run_deferred_layout() -> void:
	_layout_queued = false
	_layout_children()


func _schedule_layout() -> void:
	_layout_children()
	if not _layout_queued:
		_layout_queued = true
		_run_deferred_layout.call_deferred()


func _board_aspect_ratio() -> float:
	return MicroTutorialGuides.board_aspect_ratio(game_id)


func _draw_backdrop() -> void:
	var backdrop: Control = %Backdrop
	var page := Rect2(Vector2.ZERO, backdrop.size)
	var bg := Color("0e0b24") if MenuStyle.neon() else MenuStyle.background().clamp()
	backdrop.draw_rect(page, bg)
	if _scenery == null or page.size.x < 20.0 or page.size.y < 20.0:
		return
	var sky := Rect2(Vector2.ZERO, Vector2(page.size.x, page.size.y * 0.46))
	var source := _scenery.get_size()
	if source.x <= 0.0 or source.y <= 0.0:
		return
	var crop := sky.size / maxf(sky.size.x / source.x, sky.size.y / source.y)
	backdrop.draw_texture_rect_region(_scenery, sky, Rect2((source - crop) * 0.5, crop), MenuStyle.content_tint())
	var top := Color("100b28c4")
	var middle := Color("100b2868")
	if not AppTheme.is_dark:
		top = Color(bg, 0.88)
		middle = Color(bg, 0.62)
	elif AppTheme.palette.is_custom():
		top = Color(bg, 0.84)
		middle = Color(bg, 0.56)
	backdrop.draw_polygon(
		[sky.position, sky.position + Vector2(sky.size.x, 0.0), sky.end, sky.position + Vector2(0.0, sky.size.y)],
		[top, top, middle, middle]
	)
	var fade := sky.position + Vector2(0.0, sky.size.y * 0.34)
	backdrop.draw_polygon(
		[fade, fade + Vector2(sky.size.x, 0.0), sky.end, sky.position + Vector2(0.0, sky.size.y)],
		[Color(bg, 0.0), Color(bg, 0.0), bg, bg]
	)


func _layout_children() -> void:
	if not is_node_ready():
		return
	var area: Vector2 = %LayoutRoot.size
	if area.x < 40.0 or area.y < 40.0:
		return
	_last_layout_size = area
	var ratio := _board_aspect_ratio()
	var wide := area.x > area.y and area.x >= 760.0

	if wide:
		var total_w := minf(area.x, 1080.0)
		var col_gap := 32.0
		var side_w := clampf(total_w * 0.39, 340.0, 430.0)
		var max_board_w := maxf(200.0, total_w - side_w - col_gap)
		var max_board_h := maxf(200.0, area.y - 16.0)
		var board_w := minf(max_board_w, max_board_h / ratio)
		var board_h := board_w * ratio
		var block_w := board_w + col_gap + side_w
		var left_x := (area.x - block_w) * 0.5
		var right_x := left_x + board_w + col_gap

		%BoardFrame.position = Vector2(left_x, (area.y - board_h) * 0.5)
		%BoardFrame.size = Vector2(board_w, board_h)

		var gap := 10.0
		var top_h := _measure_height(%TopBar, side_w)
		var status_h := _measure_height(%StatusStrip, side_w)
		var coach_h := _measure_height(%CoachPanel, side_w)
		var footer_h := _measure_height(%FooterBar, side_w)
		var side_total := top_h + status_h + coach_h + footer_h + gap * 3.0
		if side_total > area.y:
			gap = 6.0
			var budget := maxf(80.0, area.y - top_h - status_h - footer_h - gap * 3.0)
			coach_h = minf(coach_h, budget)
			side_total = top_h + status_h + coach_h + footer_h + gap * 3.0
		var y := maxf(0.0, (area.y - side_total) * 0.5)

		_place(%TopBar, right_x, y, side_w, top_h)
		y += top_h + gap
		_place(%StatusStrip, right_x, y, side_w, status_h)
		y += status_h + gap
		_place(%CoachPanel, right_x, y, side_w, coach_h)
		y += coach_h + gap
		_place(%FooterBar, right_x, y, side_w, footer_h)
	else:
		var col_w := minf(area.x, 460.0)
		var col_x := (area.x - col_w) * 0.5
		var gap := 8.0
		var top_h := _measure_height(%TopBar, col_w)
		var coach_h := _measure_height(%CoachPanel, col_w)
		var status_h := _measure_height(%StatusStrip, col_w)
		var footer_h := _measure_height(%FooterBar, col_w)

		# Guarantee generous board room and strict viewport containment even when NudgeCard appears.
		var min_board_h := minf(col_w * ratio, maxf(220.0, area.y * 0.44))
		var max_coach_h := maxf(92.0, area.y - top_h - status_h - footer_h - min_board_h - gap * 4.0)
		if coach_h > max_coach_h:
			gap = 6.0
			max_coach_h = maxf(92.0, area.y - top_h - status_h - footer_h - min_board_h - gap * 4.0)
			coach_h = minf(coach_h, max_coach_h)

		var avail_board_h := maxf(180.0, area.y - top_h - coach_h - status_h - footer_h - gap * 4.0)
		var board_w := minf(col_w, avail_board_h / ratio)
		var board_h := board_w * ratio
		var total_h := top_h + coach_h + status_h + board_h + footer_h + gap * 4.0
		var y := maxf(0.0, (area.y - total_h) * 0.5)

		_place(%TopBar, col_x, y, col_w, top_h)
		y += top_h + gap
		_place(%CoachPanel, col_x, y, col_w, coach_h)
		y += coach_h + gap
		_place(%StatusStrip, col_x, y, col_w, status_h)
		y += status_h + gap
		_place(%BoardFrame, (area.x - board_w) * 0.5, y, board_w, board_h)
		y += board_h + gap
		_place(%FooterBar, col_x, y, col_w, footer_h)

	_layout_board_mount()
	%Backdrop.queue_redraw()
	%CueOverlay.queue_redraw()


func _measure_height(ctrl: Control, width: float) -> float:
	if ctrl == null or not ctrl.visible:
		return 0.0
	ctrl.size.x = width
	return ceilf(_measure_control_height(ctrl, width))


func _measure_control_height(ctrl: Control, width: float) -> float:
	if ctrl == null or not ctrl.visible:
		return 0.0
	var safe_w := maxf(40.0, width)
	if ctrl is Label:
		var lbl := ctrl as Label
		if lbl.autowrap_mode != TextServer.AUTOWRAP_OFF:
			var font := lbl.get_theme_font("font")
			var font_size := lbl.get_theme_font_size("font_size")
			var line_spacing := float(lbl.get_theme_constant("line_spacing"))
			if font != null and not lbl.text.is_empty():
				var sz := font.get_multiline_string_size(lbl.text, lbl.horizontal_alignment, safe_w, font_size)
				var line_h := font.get_height(font_size)
				var est_lines := maxi(1, roundi(sz.y / maxf(1.0, line_h)))
				return maxf(lbl.custom_minimum_size.y, sz.y + float(est_lines - 1) * maxf(0.0, line_spacing) + 2.0)
			return maxf(lbl.custom_minimum_size.y, float(font_size) + 4.0)
		return lbl.get_combined_minimum_size().y
	if ctrl is PanelContainer:
		var box := ctrl.get_theme_stylebox("panel")
		var pad_x := 0.0
		var pad_y := 0.0
		if box != null:
			pad_x = maxf(0.0, box.content_margin_left) + maxf(0.0, box.content_margin_right)
			pad_y = maxf(0.0, box.content_margin_top) + maxf(0.0, box.content_margin_bottom)
		var inner_w := maxf(40.0, safe_w - pad_x)
		var max_child_h := 0.0
		for child in ctrl.get_children():
			if child is Control and (child as Control).visible:
				max_child_h = maxf(max_child_h, _measure_control_height(child as Control, inner_w))
		return maxf(ctrl.custom_minimum_size.y, max_child_h + pad_y)
	if ctrl is VBoxContainer:
		var sep := float(ctrl.get_theme_constant("separation"))
		var total := 0.0
		var vis_count := 0
		for child in ctrl.get_children():
			if child is Control and (child as Control).visible:
				total += _measure_control_height(child as Control, safe_w)
				vis_count += 1
		if vis_count > 1:
			total += sep * float(vis_count - 1)
		return maxf(ctrl.custom_minimum_size.y, total)
	if ctrl is HBoxContainer:
		var sep := float(ctrl.get_theme_constant("separation"))
		var fixed_w := 0.0
		var expand_children: Array[Control] = []
		var vis_count := 0
		var max_h := ctrl.custom_minimum_size.y
		for child in ctrl.get_children():
			if not (child is Control) or not (child as Control).visible:
				continue
			var c := child as Control
			vis_count += 1
			if (c.size_flags_horizontal & Control.SIZE_EXPAND) != 0:
				expand_children.append(c)
			else:
				var min_sz := c.get_combined_minimum_size()
				fixed_w += min_sz.x
				max_h = maxf(max_h, min_sz.y)
		if vis_count > 1:
			fixed_w += sep * float(vis_count - 1)
		if not expand_children.is_empty():
			var each_w := maxf(40.0, (safe_w - fixed_w) / float(expand_children.size()))
			for c in expand_children:
				max_h = maxf(max_h, _measure_control_height(c, each_w))
		return max_h
	return ctrl.get_combined_minimum_size().y


func _fit_width_recursive(ctrl: Control, width: float) -> void:
	if ctrl == null or not ctrl.visible:
		return
	var safe_w := maxf(40.0, width)
	if ctrl is Label:
		var lbl := ctrl as Label
		if lbl.autowrap_mode != TextServer.AUTOWRAP_OFF and absf(lbl.size.x - safe_w) > 0.5:
			lbl.size.x = safe_w
		return
	if ctrl is PanelContainer:
		var box := ctrl.get_theme_stylebox("panel")
		var pad_x := 0.0
		if box != null:
			pad_x = maxf(0.0, box.content_margin_left) + maxf(0.0, box.content_margin_right)
		var inner_w := maxf(40.0, safe_w - pad_x)
		for child in ctrl.get_children():
			if child is Control and (child as Control).visible:
				_fit_width_recursive(child as Control, inner_w)
		return
	if ctrl is VBoxContainer:
		for child in ctrl.get_children():
			if child is Control and (child as Control).visible:
				_fit_width_recursive(child as Control, safe_w)
		return
	if ctrl is HBoxContainer:
		var sep := float(ctrl.get_theme_constant("separation"))
		var fixed_w := 0.0
		var expand_children: Array[Control] = []
		var vis_count := 0
		for child in ctrl.get_children():
			if not (child is Control) or not (child as Control).visible:
				continue
			var c := child as Control
			vis_count += 1
			if (c.size_flags_horizontal & Control.SIZE_EXPAND) != 0:
				expand_children.append(c)
			else:
				fixed_w += c.get_combined_minimum_size().x
		if vis_count > 1:
			fixed_w += sep * float(vis_count - 1)
		if not expand_children.is_empty():
			var each_w := maxf(40.0, (safe_w - fixed_w) / float(expand_children.size()))
			for c in expand_children:
				_fit_width_recursive(c, each_w)


func _place(ctrl: Control, x: float, y: float, w: float, h: float) -> void:
	_fit_width_recursive(ctrl, w)
	ctrl.position = Vector2(x, y)
	ctrl.size = Vector2(w, h)
	if ctrl is Container:
		(ctrl as Container).queue_sort()


# ---------------------------------------------------------------------------
# Live theming & WCAG >= 4.5:1 contrast across all palettes
# ---------------------------------------------------------------------------

static func _ensure_contrast(fg: Color, bg: Color, min_ratio := 4.5) -> Color:
	var clean_fg := fg.clamp()
	var clean_bg := bg.clamp()
	if ThemePalette.contrast_ratio(clean_fg, clean_bg) >= min_ratio:
		return clean_fg
	var white := Color.WHITE
	var dark := Color("0b1220")
	return white if ThemePalette.contrast_ratio(white, clean_bg) >= ThemePalette.contrast_ratio(dark, clean_bg) else dark


func _readable_accent(surface: Color) -> Color:
	var entry := GameRegistry.get_entry(game_id)
	var base := MenuStyle.game_accent(entry)
	if AppTheme.palette.is_custom():
		base = AppTheme.get_color("text_secondary").clamp()
	return _ensure_contrast(base, surface, 4.5)


func _cue_highlight_color() -> Color:
	var base := AppTheme.custom_color("text_secondary", Color("ffda83"))
	if not AppTheme.is_dark and AppTheme.palette.is_custom():
		base = _ensure_contrast(base, AppTheme.get_color("cell_background").clamp(), 4.5)
	return base


func _apply_theme() -> void:
	if not is_node_ready():
		return
	var entry := GameRegistry.get_entry(game_id)
	_accent = MenuStyle.game_accent(entry)
	var neon := MenuStyle.neon()
	var custom := AppTheme.palette.is_custom()
	var bg := (Color("0e0b24") if neon else MenuStyle.background()).clamp()
	var tint := MenuStyle.content_tint()

	# Tint chrome containers (never the real GlassBoard, which tints itself).
	%TopBar.modulate = tint
	%CoachPanel.modulate = tint
	%StatusStrip.modulate = tint
	%FooterBar.modulate = tint
	%CueOverlay.modulate = tint

	%Backdrop.color = bg
	%Backdrop.queue_redraw()
	var ink := _ensure_contrast(MenuStyle.ink(), bg, 4.5)
	var muted := _ensure_contrast(MenuStyle.muted(), bg, 4.5)
	var accent := _readable_accent(bg)
	var rim := ink.clamp()
	var shade := Color(AppTheme.get_color("background"), 0.86)

	# Top bar — matches PuzzleLayout header over game scenery
	var icon_box := MenuStyle.panel(Color(bg, 0.45), 11, Color(accent, 0.45))
	%GameIconFrame.add_theme_stylebox_override("panel", icon_box)
	%HeaderTitle.add_theme_color_override("font_color", ink)
	%HeaderTitle.add_theme_color_override("font_outline_color", Color(bg, 0.78) if not AppTheme.is_dark else Color("0d0a25bb"))
	%HeaderTitle.add_theme_constant_override("outline_size", 4)
	%StepCounter.add_theme_color_override("font_color", accent)

	var skip_fill := Color("140d29a8") if not custom and AppTheme.is_dark else (shade if custom else Color(ink, 0.08))
	var skip_border := Color(rim, 0.52) if neon else (Color(rim, 0.32) if custom else Color(ink, 0.24))
	var skip_surface := bg.blend(skip_fill)
	var skip_text := _ensure_contrast(ink, skip_surface, 4.5)
	MenuStyle.button(%SkipButton, skip_text, skip_fill, skip_border, 22)

	# Coach card — unified native glass card matching PuzzleLayout & GameDialog
	var card_fill := Color("110e27d9") if neon else (shade if custom else (Color("141a2ad9") if AppTheme.is_dark else Color.WHITE))
	var card_surface := bg.blend(card_fill)
	var card_border := Color(accent, 0.45) if neon or custom else Color(ink, 0.16)
	var coach_box := MenuStyle.panel(card_fill, 18, card_border)
	coach_box.set_content_margin_all(12)
	coach_box.content_margin_left = 14
	coach_box.content_margin_right = 14
	%CoachCard.add_theme_stylebox_override("panel", coach_box)
	%CoachStepTag.add_theme_color_override("font_color", _ensure_contrast(accent, card_surface, 4.5))
	%CoachInstruction.add_theme_color_override("font_color", _ensure_contrast(ink, card_surface, 4.5))
	%CoachWhy.add_theme_color_override("font_color", _ensure_contrast(muted, card_surface, 4.5))

	# Nudge card — compact native feedback banner
	var warn := AppTheme.custom_color("text_error", Color("ff848d")).clamp()
	var nudge_fill := Color(warn, 0.16) if AppTheme.is_dark else Color(warn, 0.11)
	var nudge_surface := bg.blend(nudge_fill)
	var nudge_box := MenuStyle.panel(nudge_fill, 14, Color(warn, 0.58))
	nudge_box.content_margin_left = 14
	nudge_box.content_margin_right = 14
	nudge_box.content_margin_top = 8
	nudge_box.content_margin_bottom = 8
	%NudgeCard.add_theme_stylebox_override("panel", nudge_box)
	%NudgeLabel.add_theme_color_override("font_color", _ensure_contrast(ink, nudge_surface, 4.5))

	# Completion card — matches GameDialog modal styling
	var done_fill := card_fill
	var done_surface := bg.blend(done_fill)
	var done_box := MenuStyle.panel(done_fill, 20, Color(accent, 0.6))
	done_box.set_content_margin_all(14)
	%CompleteCard.add_theme_stylebox_override("panel", done_box)
	%CompleteTitle.add_theme_color_override("font_color", _ensure_contrast(ink, done_surface, 4.5))
	%CompleteBody.add_theme_color_override("font_color", _ensure_contrast(muted, done_surface, 4.5))

	var primary_fill := _accent.clamp()
	if custom:
		primary_fill = AppTheme.get_color("text_primary").clamp()
	var primary_ink := _ensure_contrast(MenuStyle.on_accent(primary_fill), primary_fill, 4.5)
	MenuStyle.button(%StartPlayingButton, primary_ink, primary_fill, Color.TRANSPARENT, 14)
	%StartPlayingButton.self_modulate = Color(0.84, 0.84, 0.84) if neon else Color.WHITE
	%StartPlayingButton.add_theme_font_override("font", _bold)

	var replay_fill := Color(ink, 0.08)
	var replay_surface := done_surface.blend(replay_fill)
	var replay_ink := _ensure_contrast(ink, replay_surface, 4.5)
	MenuStyle.button(%ReplayButton, replay_ink, replay_fill, Color(ink, 0.28), 14)

	# Status strip — matches PuzzleLayout's ProgressPanel
	var strip_fill := Color("110e27d9") if neon else (shade if custom else (Color("141a2ad9") if AppTheme.is_dark else Color(bg.darkened(0.05), 1.0)))
	var strip_surface := bg.blend(strip_fill)
	var strip_border := Color("ffffff36") if neon else (Color(rim, 0.22) if custom else Color(ink, 0.16))
	var strip_box := MenuStyle.panel(strip_fill, 15, strip_border)
	strip_box.content_margin_left = 14
	strip_box.content_margin_right = 14
	strip_box.content_margin_top = 8
	strip_box.content_margin_bottom = 8
	%StatusStrip.add_theme_stylebox_override("panel", strip_box)

	var track_color := Color("ffffff38") if neon else Color(ink, 0.2)
	var meter_a_color := accent
	var meter_b_color := accent
	if game_id == "charge_grid":
		meter_a_color = _ensure_contrast(ChargeGridBoard.battery_color(true), strip_surface, 4.5)
		meter_b_color = _ensure_contrast(ChargeGridBoard.battery_color(false), strip_surface, 4.5)
		%StatusPrimary.add_theme_color_override("font_color", meter_a_color)
		%StatusSecondary.add_theme_color_override("font_color", meter_b_color)
	else:
		%StatusPrimary.add_theme_color_override("font_color", _ensure_contrast(ink, strip_surface, 4.5))
		%StatusSecondary.add_theme_color_override("font_color", _ensure_contrast(accent, strip_surface, 4.5))
	%MeterA.add_theme_stylebox_override("background", MenuStyle.panel(track_color, 3))
	%MeterA.add_theme_stylebox_override("fill", MenuStyle.panel(meter_a_color, 3))
	%MeterB.add_theme_stylebox_override("background", MenuStyle.panel(track_color, 3))
	%MeterB.add_theme_stylebox_override("fill", MenuStyle.panel(meter_b_color, 3))

	# Footer hint & Rotate button
	%FooterHint.add_theme_color_override("font_color", muted)
	_update_rotate_button()
	_update_step_pills()
	if _guides != null:
		_guides.apply_theme(game_id)
	%CueOverlay.queue_redraw()


func style_action_button(emphasize: bool) -> void:
	var neon := MenuStyle.neon()
	var bg := (Color("0e0b24") if neon else MenuStyle.background()).clamp()
	var ink := _ensure_contrast(MenuStyle.ink(), bg, 4.5)
	var accent := _readable_accent(bg)
	var fill := Color(accent, 0.22) if emphasize else (AppTheme.get_color("button_bg") if neon else Color(ink, 0.06))
	var border := accent if emphasize else Color(ink, 0.52 if neon else 0.22)
	var surface := bg.blend(fill)
	var label_color := _ensure_contrast(accent if emphasize else ink, surface, 4.5)
	%RotateButton.expand_icon = true
	%RotateButton.alignment = HORIZONTAL_ALIGNMENT_LEFT
	%RotateButton.add_theme_constant_override("icon_max_width", 21)
	%RotateButton.add_theme_constant_override("h_separation", 8)
	MenuStyle.button(%RotateButton, label_color, fill, border, 16)
	if emphasize:
		var box := %RotateButton.get_theme_stylebox("normal") as StyleBoxFlat
		if box:
			box.set_border_width_all(2)
	if not %RotateButton.resized.is_connected(_center_rotate_button):
		%RotateButton.resized.connect(_center_rotate_button)
	_center_rotate_button()


func _center_rotate_button() -> void:
	var btn: Button = %RotateButton
	var font := btn.get_theme_font("font")
	var font_size := btn.get_theme_font_size("font_size")
	var width := font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	width += btn.get_theme_constant("icon_max_width") + btn.get_theme_constant("h_separation")
	var margin := maxf(10.0, floorf((btn.size.x - width) * 0.5))
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var box := btn.get_theme_stylebox(state) as StyleBoxFlat
		if box:
			box.content_margin_left = margin
