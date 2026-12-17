class_name CaromBotSession
extends Node

## Self-healing, watchable Carom multiplayer bot session controller.
##
## Drives CaromOnlineMatchController with CaromAI over the real multiplayer
## netcode stack (remote WebRTC via signaling server or local TCP).
## Displays room code, live ICE/routing diagnostics, mode/difficulty controls
## while waiting, and collapses to a slim non-blocking status bar during play.

const OVERLAY_LAYER_PATH := "HUD/OverlayLayer"
const FALLBACK_ROOM_RENEW_SECONDS: float = 55.0
const RETRY_DELAY_SECONDS: float = 2.5
const POST_DISCONNECT_RESTART_SECONDS: float = 1.2
const AUTO_REMATCH_DELAY_SECONDS: float = 0.8

const BG_COLOR := Color(0.04, 0.06, 0.12, 0.94)
const INSET_BG_COLOR := Color(0.02, 0.04, 0.08, 0.95)
const BORDER_COLOR := Color(0.2, 0.6, 1.0, 0.85)
const ACCENT_COLOR := Color(0.3, 0.85, 1.0)
const CODE_COLOR := Color(1.0, 0.9, 0.3)
const OK_COLOR := Color(0.35, 1.0, 0.65)
const WARN_COLOR := Color(1.0, 0.78, 0.35)
const ERROR_COLOR := Color(1.0, 0.4, 0.4)
const DIM_COLOR := Color(0.68, 0.76, 0.88)

var _config: CaromBotConfig = null
var _match_ctrl: CaromOnlineMatchController = null
var _signaling_url: String = CaromOnlineFlow.SIGNALING_URL_DEFAULT

var _waiting_overlay: Control = null
var _room_code_container: VBoxContainer = null
var _room_code_label: Label = null
var _copy_code_button: Button = null
var _status_label: Label = null
var _subtitle_label: Label = null
var _route_details_label: Label = null
var _renew_hint_label: Label = null
var _mode_option: OptionButton = null
var _difficulty_option: OptionButton = null
var _force_relay_check: CheckButton = null

var _live_banner: PanelContainer = null
var _live_primary_label: Label = null
var _live_secondary_label: Label = null

var _current_room_code: String = ""
var _current_status: String = "idle"
var _last_routing_info: Dictionary = {}
var _matches_played: int = 0
var _in_post_match: bool = false
var _waiting_for_opponent: bool = false
var _room_age_sec: float = 0.0
var _session_gen: int = 0
var _shutting_down: bool = false


func start(config: CaromBotConfig) -> void:
	_config = config if config != null else CaromBotConfig.new()
	_config.enabled = true
	_resolve_signaling_url()
	_build_ui()
	_ensure_match_controller()
	set_process(true)
	_start_session()


func get_config() -> CaromBotConfig:
	return _config


func get_match_controller() -> CaromOnlineMatchController:
	return _match_ctrl


func _process(delta: float) -> void:
	if _shutting_down or _config == null or _match_ctrl == null:
		return

	if _waiting_for_opponent and _config.mode == CaromBotConfig.MODE_HOST and _current_room_code != "":
		var keepalive_ok := _match_ctrl.supports_keepalive()
		if keepalive_ok:
			if _renew_hint_label:
				_renew_hint_label.text = "Room stays open automatically (server keepalive active)"
				_renew_hint_label.add_theme_color_override("font_color", OK_COLOR)
		elif _config.auto_renew:
			_room_age_sec += delta
			var remaining := ceili(maxf(0.0, FALLBACK_ROOM_RENEW_SECONDS - _room_age_sec))
			if _renew_hint_label:
				_renew_hint_label.text = "Auto-refreshes room in %ds (server keepalive unavailable)" % remaining
				_renew_hint_label.add_theme_color_override("font_color", WARN_COLOR)
			if _room_age_sec >= FALLBACK_ROOM_RENEW_SECONDS:
				print("[CaromBot] Renewing room %s before 60s server expiry" % _current_room_code)
				_restart_session()


# ---------------------------------------------------------------------------
# Session lifecycle
# ---------------------------------------------------------------------------

func _resolve_signaling_url() -> void:
	if _config.signaling_url != "":
		_signaling_url = _config.signaling_url
	elif DebugFlags.signaling_url_override != "":
		_signaling_url = DebugFlags.signaling_url_override
	else:
		_signaling_url = CaromOnlineFlow.SIGNALING_URL_DEFAULT


func _ensure_match_controller() -> void:
	if _match_ctrl != null:
		return
	_match_ctrl = CaromOnlineMatchController.new()
	_match_ctrl.name = "OnlineMatchController"
	get_parent().add_child(_match_ctrl)
	_match_ctrl.connection_status_changed.connect(_on_connection_status)
	_match_ctrl.room_created.connect(_on_room_created)
	_match_ctrl.room_expired.connect(_on_room_expired)
	_match_ctrl.routing_info_updated.connect(_on_routing_info_updated)
	_match_ctrl.peer_disconnected.connect(_on_peer_disconnected)
	_match_ctrl.match_ended.connect(_on_match_ended)
	_match_ctrl.rematch_agreed.connect(_on_rematch_agreed)


func _start_session() -> void:
	if _shutting_down or _match_ctrl == null:
		return
	_session_gen += 1
	_current_room_code = ""
	_in_post_match = false
	_waiting_for_opponent = false
	_room_age_sec = 0.0
	_last_routing_info = {}

	_match_ctrl.shutdown()
	_match_ctrl.configure_bot(_config.difficulty, _config.force_relay)

	_show_waiting_ui()
	_sync_controls_to_config()
	_update_room_code_display("")
	_update_routing_display({})

	print("[CaromBot] Starting mode=%s difficulty=%s force_relay=%s signaling=%s" % [
		_config.mode,
		CaromBotConfig.difficulty_label(_config.difficulty),
		str(_config.force_relay),
		_signaling_url if _config.is_remote_mode() else "local-tcp",
	])

	match _config.mode:
		CaromBotConfig.MODE_HOST:
			_match_ctrl.host(_signaling_url)
		CaromBotConfig.MODE_MATCHMAKE:
			_match_ctrl.matchmake(_signaling_url)
		CaromBotConfig.MODE_JOIN:
			if _config.room_code.length() == CaromOnlineMenu.CODE_LENGTH:
				_update_room_code_display(_config.room_code)
				_match_ctrl.join(_config.room_code, _signaling_url)
			else:
				_on_connection_status("error", "Missing valid 4-char --room code")
		CaromBotConfig.MODE_LOCAL_HOST:
			_match_ctrl.host_local()
		CaromBotConfig.MODE_LOCAL_JOIN:
			_match_ctrl.join_local()
		CaromBotConfig.MODE_LOCAL:
			var probe := TCPServer.new()
			var err := probe.listen(CaromLocalNetwork.DEFAULT_PORT)
			if err == OK:
				probe.stop()
				_match_ctrl.host_local()
			else:
				_match_ctrl.join_local()
		_:
			_match_ctrl.host(_signaling_url)

	_update_routing_display(_match_ctrl.get_routing_info())
	_update_window_title("Connecting...")


func _restart_session() -> void:
	if _shutting_down:
		return
	_start_session()


func _schedule_restart(delay_sec: float, reason_text: String) -> void:
	if _shutting_down:
		return
	var gen := _session_gen
	_set_status_text(reason_text, WARN_COLOR)
	var self_ref: WeakRef = weakref(self)
	var timer := get_tree().create_timer(delay_sec, false)
	timer.timeout.connect(func() -> void:
		var session := self_ref.get_ref() as CaromBotSession
		if session == null or session._shutting_down or session._session_gen != gen:
			return
		session._restart_session()
	)


# ---------------------------------------------------------------------------
# Match controller callbacks
# ---------------------------------------------------------------------------

func _on_room_created(code: String) -> void:
	_current_room_code = code
	_waiting_for_opponent = true
	_room_age_sec = 0.0
	_update_room_code_display(code)
	_update_routing_display(_match_ctrl.get_routing_info())
	_update_window_title("Room %s (Waiting)" % code)
	print("[CaromBot] Room ready: %s | route=%s | keepalive=%s" % [
		code,
		_last_routing_info.get("route_summary", "WebRTC"),
		"yes" if _match_ctrl.supports_keepalive() else "no",
	])


func _on_room_expired(code: String) -> void:
	_waiting_for_opponent = false
	print("[CaromBot] Room %s expired" % code)
	if _config.auto_renew and _config.mode == CaromBotConfig.MODE_HOST:
		_schedule_restart(0.5, "Room %s expired — creating fresh room..." % code)


func _on_routing_info_updated(info: Dictionary) -> void:
	_last_routing_info = info
	_update_routing_display(info)
	_update_live_banner()


func _on_connection_status(status: String, message: String) -> void:
	_current_status = status
	match status:
		"connecting":
			_waiting_for_opponent = (_config.mode == CaromBotConfig.MODE_MATCHMAKE)
			_show_waiting_ui()
			_set_status_text(message, ACCENT_COLOR)
			_update_window_title(message)
		"waiting":
			_waiting_for_opponent = true
			_show_waiting_ui()
			var wait_text := "Enter this code on your phone or PC to play"
			if _config.mode != CaromBotConfig.MODE_HOST:
				wait_text = message
			_set_status_text(wait_text, ACCENT_COLOR)
		"connected":
			_waiting_for_opponent = false
			_in_post_match = false
			_set_status_text("Opponent connected! Syncing...", OK_COLOR)
			_update_window_title("Syncing...")
			print("[CaromBot] Connected! %s" % _format_route_one_liner())
		"playing":
			_waiting_for_opponent = false
			_in_post_match = false
			_hide_waiting_ui()
			_update_live_banner()
			_update_window_title("Playing (%s)" % _last_routing_info.get("route_summary", "Online"))
			print("[CaromBot] Match started! Playing (%s)" % _last_routing_info.get("route_summary", "Online"))
		"error":
			_waiting_for_opponent = false
			_show_waiting_ui()
			_set_status_text("Error: %s" % message, ERROR_COLOR)
			_update_window_title("Error — %s" % message)
			print("[CaromBot] Error: %s" % message)
			if _config.exit_on_disconnect and _matches_played > 0:
				_quit_soon()
			elif _config.auto_renew:
				_schedule_restart(RETRY_DELAY_SECONDS, "%s — retrying in %.0fs..." % [message, RETRY_DELAY_SECONDS])


func _on_match_ended(won: bool, your_score: int, their_score: int, forfeit: bool) -> void:
	_matches_played += 1
	_in_post_match = true
	var outcome := "Bot Won" if won else "Opponent Won"
	if forfeit:
		outcome = "Opponent Left (Forfeit)"
	var summary := "Match #%d: %s %d–%d" % [_matches_played, outcome, your_score, their_score]
	print("[CaromBot] %s" % summary)

	if forfeit:
		if _config.exit_on_disconnect:
			_quit_soon()
			return
		_show_waiting_ui()
		_set_status_text("%s — resetting for next opponent..." % summary, WARN_COLOR)
		if _config.auto_renew:
			_schedule_restart(POST_DISCONNECT_RESTART_SECONDS, "%s — starting next session..." % summary)
		return

	_update_live_banner("%s · %s" % [summary, "Ready for rematch" if _config.auto_rematch else "Match finished"])
	_update_window_title("%s (Rematch ready)" % outcome)

	if _config.auto_rematch:
		var gen := _session_gen
		var self_ref: WeakRef = weakref(self)
		var timer := get_tree().create_timer(AUTO_REMATCH_DELAY_SECONDS, false)
		timer.timeout.connect(func() -> void:
			var session := self_ref.get_ref() as CaromBotSession
			if session == null or session._shutting_down or session._session_gen != gen:
				return
			if session._in_post_match and session._match_ctrl != null:
				session._match_ctrl.request_rematch()
		)


func _on_rematch_agreed() -> void:
	_in_post_match = false
	_hide_waiting_ui()
	_update_live_banner()
	_update_window_title("Rematch (%s)" % _last_routing_info.get("route_summary", "Online"))
	print("[CaromBot] Rematch started!")


func _on_peer_disconnected() -> void:
	if _shutting_down:
		return
	if _in_post_match:
		_in_post_match = false
		print("[CaromBot] Opponent disconnected after match")
		if _config.exit_on_disconnect:
			_quit_soon()
			return
		if _config.auto_renew:
			_show_waiting_ui()
			_schedule_restart(POST_DISCONNECT_RESTART_SECONDS, "Opponent left — opening next session...")


func _quit_soon() -> void:
	shutdown()
	get_tree().create_timer(0.3, false).timeout.connect(func() -> void:
		get_tree().quit()
	)


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var overlay_layer := get_parent().get_node_or_null(OVERLAY_LAYER_PATH) as Control
	if overlay_layer == null:
		return

	_build_waiting_overlay(overlay_layer)
	_build_live_banner(overlay_layer)


func _build_waiting_overlay(parent: Control) -> void:
	_waiting_overlay = Control.new()
	_waiting_overlay.name = "BotWaitingOverlay"
	_waiting_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_waiting_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(_waiting_overlay)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.0, 0.0, 0.0, 0.62)
	_waiting_overlay.add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	_waiting_overlay.add_child(margin)

	var center := CenterContainer.new()
	margin.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(336, 0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = BG_COLOR
	panel_style.border_color = BORDER_COLOR
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(12)
	panel_style.content_margin_left = 18.0
	panel_style.content_margin_right = 18.0
	panel_style.content_margin_top = 18.0
	panel_style.content_margin_bottom = 18.0
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "CAROM MULTIPLAYER BOT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", ACCENT_COLOR)
	vbox.add_child(title)

	_subtitle_label = Label.new()
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_label.add_theme_font_size_override("font_size", 13)
	_subtitle_label.add_theme_color_override("font_color", DIM_COLOR)
	vbox.add_child(_subtitle_label)

	# Room code display block
	_room_code_container = VBoxContainer.new()
	_room_code_container.add_theme_constant_override("separation", 4)
	vbox.add_child(_room_code_container)

	var code_caption := Label.new()
	code_caption.text = "ROOM CODE"
	code_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_caption.add_theme_font_size_override("font_size", 11)
	code_caption.add_theme_color_override("font_color", DIM_COLOR)
	_room_code_container.add_child(code_caption)

	_room_code_label = Label.new()
	_room_code_label.text = CaromOnlineMenu.CODE_PLACEHOLDER
	_room_code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_code_label.add_theme_font_size_override("font_size", 46)
	_room_code_label.add_theme_color_override("font_color", CODE_COLOR)
	_room_code_container.add_child(_room_code_label)

	_copy_code_button = Button.new()
	_copy_code_button.text = "Copy Room Code"
	_copy_code_button.custom_minimum_size = Vector2(0, 34)
	_copy_code_button.pressed.connect(_on_copy_code_pressed)
	_room_code_container.add_child(_copy_code_button)

	_status_label = Label.new()
	_status_label.text = "Starting..."
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", ACCENT_COLOR)
	vbox.add_child(_status_label)

	_renew_hint_label = Label.new()
	_renew_hint_label.text = ""
	_renew_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_renew_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_renew_hint_label.add_theme_font_size_override("font_size", 11)
	_renew_hint_label.add_theme_color_override("font_color", DIM_COLOR)
	vbox.add_child(_renew_hint_label)

	# Routing telemetry box
	var route_box := PanelContainer.new()
	var route_style := StyleBoxFlat.new()
	route_style.bg_color = INSET_BG_COLOR
	route_style.border_color = Color(0.2, 0.5, 0.8, 0.45)
	route_style.set_border_width_all(1)
	route_style.set_corner_radius_all(8)
	route_style.content_margin_left = 10.0
	route_style.content_margin_right = 10.0
	route_style.content_margin_top = 8.0
	route_style.content_margin_bottom = 8.0
	route_box.add_theme_stylebox_override("panel", route_style)
	vbox.add_child(route_box)

	_route_details_label = Label.new()
	_route_details_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_route_details_label.add_theme_font_size_override("font_size", 12)
	_route_details_label.add_theme_color_override("font_color", DIM_COLOR)
	route_box.add_child(_route_details_label)

	# Live controls: Mode, Difficulty, Force Relay
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 8)
	vbox.add_child(mode_row)
	var mode_lbl := Label.new()
	mode_lbl.text = "Mode"
	mode_lbl.custom_minimum_size = Vector2(72, 0)
	mode_lbl.add_theme_font_size_override("font_size", 13)
	mode_lbl.add_theme_color_override("font_color", DIM_COLOR)
	mode_row.add_child(mode_lbl)

	_mode_option = OptionButton.new()
	_mode_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_option.add_item("Remote Room (Phone)", 0)
	_mode_option.add_item("Remote Matchmake", 1)
	_mode_option.add_item("Local TCP", 2)
	_mode_option.item_selected.connect(_on_mode_selected)
	mode_row.add_child(_mode_option)

	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
	vbox.add_child(diff_row)
	var diff_lbl := Label.new()
	diff_lbl.text = "AI Tier"
	diff_lbl.custom_minimum_size = Vector2(72, 0)
	diff_lbl.add_theme_font_size_override("font_size", 13)
	diff_lbl.add_theme_color_override("font_color", DIM_COLOR)
	diff_row.add_child(diff_lbl)

	_difficulty_option = OptionButton.new()
	_difficulty_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_difficulty_option.add_item("Easy", 0)
	_difficulty_option.add_item("Medium", 1)
	_difficulty_option.add_item("Hard", 2)
	_difficulty_option.add_item("Brutal", 3)
	_difficulty_option.item_selected.connect(_on_difficulty_selected)
	diff_row.add_child(_difficulty_option)

	_force_relay_check = CheckButton.new()
	_force_relay_check.text = "Force Remote Relay (skip LAN)"
	_force_relay_check.add_theme_font_size_override("font_size", 13)
	_force_relay_check.toggled.connect(_on_force_relay_toggled)
	vbox.add_child(_force_relay_check)

	# Bottom action buttons
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	var reset_btn := Button.new()
	reset_btn.text = "New Session"
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.custom_minimum_size = Vector2(0, 40)
	reset_btn.pressed.connect(_restart_session)
	btn_row.add_child(reset_btn)

	var exit_btn := Button.new()
	exit_btn.text = "Menu"
	exit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	exit_btn.custom_minimum_size = Vector2(0, 40)
	exit_btn.pressed.connect(_on_exit_pressed)
	btn_row.add_child(exit_btn)


func _build_live_banner(parent: Control) -> void:
	_live_banner = PanelContainer.new()
	_live_banner.name = "BotLiveBanner"
	_live_banner.visible = false
	_live_banner.anchor_left = 0.5
	_live_banner.anchor_right = 0.5
	_live_banner.anchor_top = 0.0
	_live_banner.anchor_bottom = 0.0
	_live_banner.offset_left = -168.0
	_live_banner.offset_right = 168.0
	_live_banner.offset_top = 56.0
	_live_banner.offset_bottom = 104.0
	_live_banner.mouse_filter = Control.MOUSE_FILTER_PASS

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.06, 0.12, 0.78)
	style.border_color = Color(0.2, 0.7, 1.0, 0.65)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10.0
	style.content_margin_right = 8.0
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	_live_banner.add_theme_stylebox_override("panel", style)
	parent.add_child(_live_banner)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_live_banner.add_child(row)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", 1)
	row.add_child(text_col)

	_live_primary_label = Label.new()
	_live_primary_label.add_theme_font_size_override("font_size", 12)
	_live_primary_label.add_theme_color_override("font_color", ACCENT_COLOR)
	_live_primary_label.clip_text = true
	text_col.add_child(_live_primary_label)

	_live_secondary_label = Label.new()
	_live_secondary_label.add_theme_font_size_override("font_size", 11)
	_live_secondary_label.add_theme_color_override("font_color", DIM_COLOR)
	_live_secondary_label.clip_text = true
	text_col.add_child(_live_secondary_label)

	var reset_small := Button.new()
	reset_small.text = "Reset"
	reset_small.custom_minimum_size = Vector2(54, 28)
	reset_small.add_theme_font_size_override("font_size", 11)
	reset_small.pressed.connect(_restart_session)
	row.add_child(reset_small)


# ---------------------------------------------------------------------------
# UI updates
# ---------------------------------------------------------------------------

func _show_waiting_ui() -> void:
	if _waiting_overlay:
		_waiting_overlay.visible = true
	if _live_banner:
		_live_banner.visible = false


func _hide_waiting_ui() -> void:
	if _waiting_overlay:
		_waiting_overlay.visible = false
	if _live_banner:
		_live_banner.visible = true


func _sync_controls_to_config() -> void:
	if _subtitle_label:
		_subtitle_label.text = "%s · %s AI · Auto-rematch %s" % [
			CaromBotConfig.mode_label(_config.mode),
			CaromBotConfig.difficulty_label(_config.difficulty),
			"ON" if _config.auto_rematch else "OFF",
		]
	if _room_code_container:
		var show_code := _config.mode in [CaromBotConfig.MODE_HOST, CaromBotConfig.MODE_JOIN]
		_room_code_container.visible = show_code
	if _renew_hint_label:
		_renew_hint_label.visible = (_config.mode == CaromBotConfig.MODE_HOST)
	if _mode_option:
		match _config.mode:
			CaromBotConfig.MODE_MATCHMAKE:
				_mode_option.select(1)
			CaromBotConfig.MODE_LOCAL, CaromBotConfig.MODE_LOCAL_HOST, CaromBotConfig.MODE_LOCAL_JOIN:
				_mode_option.select(2)
			_:
				_mode_option.select(0)
	if _difficulty_option:
		_difficulty_option.select(clampi(_config.difficulty, 0, 3))
	if _force_relay_check:
		_force_relay_check.set_pressed_no_signal(_config.force_relay)
		_force_relay_check.disabled = not _config.is_remote_mode()


func _update_room_code_display(code: String) -> void:
	if _room_code_label:
		_room_code_label.text = code if code != "" else CaromOnlineMenu.CODE_PLACEHOLDER
	if _copy_code_button:
		_copy_code_button.disabled = (code == "")
		_copy_code_button.text = "Copy Room Code"


func _set_status_text(text: String, color: Color) -> void:
	if _status_label:
		_status_label.text = text
		_status_label.add_theme_color_override("font_color", color)


func _update_routing_display(info: Dictionary) -> void:
	if _route_details_label == null:
		return
	var route_summary: String = info.get("route_summary", "Connecting...")
	var server_display: String = _short_host(_signaling_url) if _config.is_remote_mode() else "127.0.0.1:%d" % CaromLocalNetwork.DEFAULT_PORT
	var ice_line := "ICE: Local TCP"
	if _config.is_remote_mode():
		var has_turn: bool = info.get("has_turn", false)
		ice_line = "ICE: %s | Force Relay: %s" % [
			"Cloudflare TURN" if has_turn else "STUN only",
			"ON" if _config.force_relay else "OFF",
		]
	var local_cands := _format_candidate_counts(info.get("local_candidates", {}))
	var remote_cands := _format_candidate_counts(info.get("remote_candidates", {}))
	var dropped_local: int = int(info.get("dropped_local_candidates", 0))
	var dropped_remote: int = int(info.get("dropped_remote_candidates", 0))
	var cand_line := "Candidates — local: %s | remote: %s" % [local_cands, remote_cands]
	if dropped_local > 0 or dropped_remote > 0:
		cand_line += " (filtered: %d/%d)" % [dropped_local, dropped_remote]

	_route_details_label.text = "Server: %s\nRoute: %s\n%s\n%s" % [
		server_display,
		route_summary,
		ice_line,
		cand_line,
	]


func _update_live_banner(custom_secondary: String = "") -> void:
	if _live_primary_label == null or _live_secondary_label == null:
		return
	var code_part := " · %s" % _current_room_code if _current_room_code != "" else ""
	var route_part: String = _last_routing_info.get("route_summary", CaromBotConfig.mode_label(_config.mode))
	_live_primary_label.text = "BOT (%s)%s · %s" % [
		CaromBotConfig.difficulty_label(_config.difficulty),
		code_part,
		route_part,
	]
	if custom_secondary != "":
		_live_secondary_label.text = custom_secondary
	else:
		_live_secondary_label.text = "%s · F3 AI Debug" % _format_route_one_liner()


func _format_route_one_liner() -> String:
	var local_cands := _format_candidate_counts(_last_routing_info.get("local_candidates", {}))
	var remote_cands := _format_candidate_counts(_last_routing_info.get("remote_candidates", {}))
	if _last_routing_info.get("transport", "") == "local_tcp":
		return "Local TCP"
	return "local[%s] remote[%s]" % [local_cands, remote_cands]


static func _format_candidate_counts(counts: Dictionary) -> String:
	if counts.is_empty():
		return "none"
	var parts := PackedStringArray()
	for key in ["relay", "srflx", "prflx", "host", "unknown"]:
		if counts.has(key) and int(counts[key]) > 0:
			parts.append("%s:%d" % [key, int(counts[key])])
	return ", ".join(parts) if parts.size() > 0 else "none"


static func _short_host(url: String) -> String:
	var s := url.strip_edges()
	var scheme_idx := s.find("://")
	if scheme_idx >= 0:
		s = s.substr(scheme_idx + 3)
	var slash_idx := s.find("/")
	if slash_idx >= 0:
		s = s.substr(0, slash_idx)
	return s


func _update_window_title(detail: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_title("Carom Bot [%s] — %s" % [
		CaromBotConfig.difficulty_label(_config.difficulty),
		detail,
	])


# ---------------------------------------------------------------------------
# UI signal handlers
# ---------------------------------------------------------------------------

func _on_copy_code_pressed() -> void:
	if _current_room_code == "":
		return
	DisplayServer.clipboard_set(_current_room_code)
	if _copy_code_button:
		_copy_code_button.text = "Copied %s!" % _current_room_code


func _on_mode_selected(idx: int) -> void:
	match idx:
		0: _config.mode = CaromBotConfig.MODE_HOST
		1: _config.mode = CaromBotConfig.MODE_MATCHMAKE
		2: _config.mode = CaromBotConfig.MODE_LOCAL
	_config.room_code = ""
	_restart_session()


func _on_difficulty_selected(idx: int) -> void:
	_config.difficulty = clampi(idx, 0, 3)
	_restart_session()


func _on_force_relay_toggled(pressed: bool) -> void:
	_config.force_relay = pressed
	_restart_session()


func _on_exit_pressed() -> void:
	shutdown()
	SceneTransition.navigate(Scenes.CAROM_MENU)


# ---------------------------------------------------------------------------
# Cleanup
# ---------------------------------------------------------------------------

func shutdown() -> void:
	_shutting_down = true
	_session_gen += 1
	set_process(false)
	if _match_ctrl:
		_match_ctrl.shutdown()


func _exit_tree() -> void:
	shutdown()
