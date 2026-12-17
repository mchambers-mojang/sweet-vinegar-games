extends GutTest

## Unit tests for the CaromNetworkTransport seam, concrete transport adapters,
## signaling URL precedence, and CaromMultiplayerController binding.

const REQUIRED_SIGNALS: Array[StringName] = [
	&"room_created",
	&"room_expired",
	&"connected",
	&"disconnected",
	&"connection_failed",
	&"sync_received",
	&"queued",
	&"rematch_requested",
	&"rematch_accepted",
	&"routing_info_updated",
]

const REQUIRED_METHODS: Array[StringName] = [
	&"set_signaling_url",
	&"set_force_relay",
	&"is_force_relay",
	&"supports_keepalive",
	&"get_routing_info",
	&"set_input_callback",
	&"create_room",
	&"join_room",
	&"matchmake",
	&"send_input",
	&"send_sync",
	&"send_rematch_request",
	&"send_rematch_accept",
	&"poll",
	&"is_connected_to_peer",
	&"is_host",
	&"get_room_code",
	&"close",
]

const REQUIRED_ROUTING_KEYS: Array[String] = [
	"transport",
	"signaling_url",
	"ice_mode",
	"has_turn",
	"force_relay",
	"keepalive_supported",
	"local_candidates",
	"remote_candidates",
	"dropped_local_candidates",
	"dropped_remote_candidates",
	"route_summary",
]

var _saved_signaling_override: String = ""


func before_each() -> void:
	_saved_signaling_override = DebugFlags.signaling_url_override
	DebugFlags.signaling_url_override = ""


func after_each() -> void:
	DebugFlags.signaling_url_override = _saved_signaling_override


func test_adapters_extend_carom_network_transport() -> void:
	var webrtc := CaromNetwork.new()
	var local := CaromLocalNetwork.new()
	add_child_autofree(webrtc)
	add_child_autofree(local)

	assert_true(webrtc is CaromNetworkTransport, "CaromNetwork should extend CaromNetworkTransport")
	assert_true(local is CaromNetworkTransport, "CaromLocalNetwork should extend CaromNetworkTransport")


func test_required_signals_and_methods_exist_on_both_adapters() -> void:
	var adapters: Array[CaromNetworkTransport] = [
		CaromNetwork.new(),
		CaromLocalNetwork.new(),
	]
	for adapter in adapters:
		add_child_autofree(adapter)
		for sig in REQUIRED_SIGNALS:
			assert_true(
				adapter.has_signal(sig),
				"%s should expose transport signal '%s'" % [adapter.get_script().get_global_name(), sig]
			)
		for method in REQUIRED_METHODS:
			assert_true(
				adapter.has_method(method),
				"%s should expose transport method '%s'" % [adapter.get_script().get_global_name(), method]
			)


func test_routing_info_shape_on_both_adapters() -> void:
	var webrtc := CaromNetwork.new()
	var local := CaromLocalNetwork.new()
	add_child_autofree(webrtc)
	add_child_autofree(local)

	var webrtc_info: Dictionary = webrtc.get_routing_info()
	var local_info: Dictionary = local.get_routing_info()

	for key in REQUIRED_ROUTING_KEYS:
		assert_true(webrtc_info.has(key), "CaromNetwork routing info missing key '%s'" % key)
		assert_true(local_info.has(key), "CaromLocalNetwork routing info missing key '%s'" % key)

	assert_eq(webrtc_info["transport"], "webrtc")
	assert_eq(local_info["transport"], "local_tcp")
	assert_true(webrtc_info["local_candidates"] is Dictionary)
	assert_true(local_info["local_candidates"] is Dictionary)


func test_resolve_signaling_url_precedence() -> void:
	# Default fallback when both explicit URL and DebugFlags override are empty
	DebugFlags.signaling_url_override = ""
	assert_eq(
		CaromNetworkTransport.resolve_signaling_url(),
		CaromNetwork.DEFAULT_SIGNALING_URL
	)
	assert_eq(
		CaromNetwork.DEFAULT_SIGNALING_URL,
		CaromNetworkTransport.DEFAULT_SIGNALING_URL
	)
	assert_eq(
		CaromOnlineFlow.SIGNALING_URL_DEFAULT,
		CaromNetworkTransport.DEFAULT_SIGNALING_URL
	)

	# DebugFlags override beats default when explicit URL is empty
	DebugFlags.signaling_url_override = "ws://127.0.0.1:8080"
	assert_eq(
		CaromNetworkTransport.resolve_signaling_url(""),
		"ws://127.0.0.1:8080"
	)

	# Explicit URL beats DebugFlags override and default
	assert_eq(
		CaromNetworkTransport.resolve_signaling_url("wss://explicit.example.test"),
		"wss://explicit.example.test"
	)


func test_online_flow_and_bot_session_use_unified_signaling_url_resolution() -> void:
	var flow := CaromOnlineFlow.new()
	var bot := CaromBotSession.new()
	add_child_autofree(flow)
	add_child_autofree(bot)
	bot._config = CaromBotConfig.new()

	DebugFlags.signaling_url_override = ""
	flow._resolve_signaling_url("")
	bot._config.signaling_url = ""
	bot._resolve_signaling_url()
	assert_eq(flow._signaling_url, CaromNetworkTransport.DEFAULT_SIGNALING_URL)
	assert_eq(bot._signaling_url, CaromNetworkTransport.DEFAULT_SIGNALING_URL)

	DebugFlags.signaling_url_override = "ws://127.0.0.1:9001"
	flow._resolve_signaling_url("")
	bot._config.signaling_url = ""
	bot._resolve_signaling_url()
	assert_eq(flow._signaling_url, "ws://127.0.0.1:9001")
	assert_eq(bot._signaling_url, "ws://127.0.0.1:9001")

	flow._resolve_signaling_url("wss://flow-explicit.example.test")
	bot._config.signaling_url = "wss://bot-explicit.example.test"
	bot._resolve_signaling_url()
	assert_eq(flow._signaling_url, "wss://flow-explicit.example.test")
	assert_eq(bot._signaling_url, "wss://bot-explicit.example.test")


func test_base_transport_safe_defaults() -> void:
	var base := CaromNetworkTransport.new()
	add_child_autofree(base)

	assert_false(base.is_force_relay())
	assert_false(base.supports_keepalive())
	assert_eq(base.get_routing_info(), {})
	assert_false(base.is_connected_to_peer())
	assert_false(base.is_host())
	assert_eq(base.get_room_code(), "")

	# Virtual no-ops should execute without error
	base.set_signaling_url("ws://localhost:9000")
	base.set_force_relay(true)
	base.set_input_callback(Callable())
	base.create_room()
	base.join_room("ABCD")
	base.matchmake()
	base.send_input(0, PackedByteArray())
	base.send_sync()
	base.send_rematch_request()
	base.send_rematch_accept()
	base.poll()
	base.close()


func test_multiplayer_controller_binds_to_default_webrtc_adapter() -> void:
	var ctrl := CaromMultiplayerController.new()
	add_child_autofree(ctrl)
	ctrl.setup(null, null, null, null)

	assert_true(ctrl.get_network() is CaromNetwork)
	assert_true(ctrl.get_network() is CaromNetworkTransport)
	assert_eq(ctrl.get_routing_info().get("transport", ""), "webrtc")
	assert_false(ctrl.supports_keepalive())

	var routing_updates := { "count": 0, "force_relay": false }
	ctrl.routing_info_updated.connect(func(info: Dictionary) -> void:
		routing_updates["count"] += 1
		routing_updates["force_relay"] = bool(info.get("force_relay", false))
	)
	ctrl.set_force_relay(true)
	assert_eq(routing_updates["count"], 1)
	assert_true(routing_updates["force_relay"])

	ctrl.shutdown()


func test_multiplayer_controller_binds_to_local_adapter_and_forwards_signals() -> void:
	var local := CaromLocalNetwork.new()
	var ctrl := CaromMultiplayerController.new()
	add_child_autofree(ctrl)
	ctrl.setup(null, null, null, local)

	assert_eq(ctrl.get_network(), local)
	assert_eq(ctrl.get_routing_info().get("transport", ""), "local_tcp")
	assert_true(ctrl.supports_keepalive())

	var events := {
		"room_created": "",
		"room_expired": "",
		"queued": 0,
		"rematch_requested": 0,
		"rematch_accepted": 0,
		"routing_info_updated": 0,
	}
	ctrl.room_created.connect(func(code: String) -> void: events["room_created"] = code)
	ctrl.room_expired.connect(func(code: String) -> void: events["room_expired"] = code)
	ctrl.matchmake_queued.connect(func() -> void: events["queued"] += 1)
	ctrl.rematch_requested.connect(func() -> void: events["rematch_requested"] += 1)
	ctrl.rematch_accepted.connect(func() -> void: events["rematch_accepted"] += 1)
	ctrl.routing_info_updated.connect(func(_info: Dictionary) -> void: events["routing_info_updated"] += 1)

	local.room_created.emit("LOCAL")
	local.room_expired.emit("LOCAL")
	local.queued.emit()
	local.rematch_requested.emit()
	local.rematch_accepted.emit()
	local.routing_info_updated.emit(local.get_routing_info())

	assert_eq(events["room_created"], "LOCAL")
	assert_eq(events["room_expired"], "LOCAL")
	assert_eq(events["queued"], 1)
	assert_eq(events["rematch_requested"], 1)
	assert_eq(events["rematch_accepted"], 1)
	assert_eq(events["routing_info_updated"], 1)

	ctrl.shutdown()
