class_name CaromNetwork
extends Node

## WebRTC networking layer for Carom multiplayer.
## Connects to the signaling server, exchanges SDP/ICE, and establishes
## a peer-to-peer DataChannel for unreliable input transport.
## Also maintains a reliable ordered channel for sync/control messages.

signal room_created(code: String)
signal room_expired(code: String)
signal connected
signal disconnected
signal connection_failed(reason: String)
signal sync_received  ## Emitted when remote peer's sync packet arrives
signal queued  ## Emitted when server confirms we're in the matchmaking queue
signal rematch_requested  ## Remote peer wants a rematch
signal rematch_accepted  ## Remote peer agreed to rematch
signal routing_info_updated(info: Dictionary)

const DEFAULT_SIGNALING_URL: String = "wss://carom-signaling-dae9dadjh0h9aqgb.westus3-01.azurewebsites.net"
const INPUT_CHANNEL_ID: int = 0
const SYNC_CHANNEL_ID: int = 1
const ICE_FETCH_TIMEOUT_SECONDS: float = 2.5
const KEEPALIVE_INTERVAL_SECONDS: float = 30.0

enum State { IDLE, CREATING, JOINING, SIGNALING, CONNECTED, DISCONNECTED }

var _state: State = State.IDLE
var _ws: WebSocketPeer = null
var _rtc: WebRTCPeerConnection = null
var _input_channel: WebRTCDataChannel = null
var _sync_channel: WebRTCDataChannel = null
var _ice_http: HTTPRequest = null
var _room_code: String = ""
var _is_host: bool = false
var _input_callback: Callable = Callable()
var _signaling_url: String = DEFAULT_SIGNALING_URL
var _force_relay: bool = false

# ICE candidates queued before remote description is set
var _ice_queue: Array[Dictionary] = []
# ICE candidates queued before room code is known (host) or before WS open
var _ice_send_queue: Array[Dictionary] = []
var _remote_description_set: bool = false
# Buffer local SDP until signaling WebSocket is open
var _pending_local_sdp: Dictionary = {}  # { type: String, sdp: String }
var _ws_open_handled: bool = false
# TURN credentials received from signaling server
var _ice_servers: Array = []
var _has_turn: bool = false
var _server_supports_keepalive: bool = false
var _peer_joined: bool = false
var _keepalive_timer: float = 0.0

# Routing telemetry (candidate types seen and filtered)
var _local_candidate_types: Dictionary = {}
var _remote_candidate_types: Dictionary = {}
var _dropped_local_candidates: int = 0
var _dropped_remote_candidates: int = 0


func _ready() -> void:
	set_process(false)


## Configure the signaling server URL (call before create/join).
func set_signaling_url(url: String) -> void:
	_signaling_url = url


## When enabled, drop LAN `typ host` candidates and (when TURN is available)
## advertise only `typ relay` candidates so WebRTC traffic routes remotely.
func set_force_relay(enabled: bool) -> void:
	_force_relay = enabled
	_emit_routing_info()


func is_force_relay() -> bool:
	return _force_relay


func supports_keepalive() -> bool:
	return _server_supports_keepalive


func get_routing_info() -> Dictionary:
	var info: Dictionary = {
		"transport": "webrtc",
		"signaling_url": _signaling_url,
		"ice_mode": "turn" if _has_turn else "stun",
		"has_turn": _has_turn,
		"force_relay": _force_relay,
		"keepalive_supported": _server_supports_keepalive,
		"local_candidates": _local_candidate_types.duplicate(),
		"remote_candidates": _remote_candidate_types.duplicate(),
		"dropped_local_candidates": _dropped_local_candidates,
		"dropped_remote_candidates": _dropped_remote_candidates,
	}
	info["route_summary"] = summarize_route(info)
	return info


## Create a room as host. Fetches TURN credentials when available, then opens signaling.
## Emits room_created(code) on success.
func create_room() -> void:
	if _state != State.IDLE:
		connection_failed.emit("Already active")
		return
	_reset_routing_stats()
	_is_host = true
	_state = State.CREATING
	_emit_routing_info()

	var http_base := derive_http_base_url(_signaling_url)
	if is_inside_tree() and http_base != "":
		_fetch_ice_servers_then_connect(http_base + "/ice-servers")
	else:
		_begin_host_signaling()


## Join an existing room by code. Emits connected() on success.
func join_room(code: String) -> void:
	if _state != State.IDLE:
		connection_failed.emit("Already active")
		return
	_reset_routing_stats()
	_is_host = false
	_room_code = code.to_upper()
	_state = State.JOINING
	_emit_routing_info()
	# Defer _setup_rtc() until room_joined arrives so server TURN iceServers apply.
	_connect_signaling()
	set_process(true)


## Enter the matchmaking queue. Server will pair with another queued player.
## Emits connected() when matched and WebRTC is established.
func matchmake() -> void:
	if _state != State.IDLE:
		connection_failed.emit("Already active")
		return
	_reset_routing_stats()
	_state = State.CREATING  # Re-use CREATING state until matched
	_is_host = false  # Will be assigned by server
	_emit_routing_info()
	_connect_signaling()
	set_process(true)


## Send encoded input bytes over the unreliable DataChannel.
func send_input(frame: int, encoded: PackedByteArray) -> void:
	if _input_channel == null or _input_channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return
	_input_channel.put_packet(encoded)


## Send a sync packet over the reliable channel.
func send_sync() -> void:
	if _sync_channel == null or _sync_channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return
	var buf := PackedByteArray()
	buf.resize(1)
	buf[0] = 0x01  # SYNC byte
	_sync_channel.put_packet(buf)


## Request a rematch from the remote peer.
func send_rematch_request() -> void:
	if _sync_channel == null or _sync_channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return
	var buf := PackedByteArray()
	buf.resize(1)
	buf[0] = 0x02  # REMATCH_REQUEST
	_sync_channel.put_packet(buf)


## Accept the remote peer's rematch request.
func send_rematch_accept() -> void:
	if _sync_channel == null or _sync_channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return
	var buf := PackedByteArray()
	buf.resize(1)
	buf[0] = 0x03  # REMATCH_ACCEPT
	_sync_channel.put_packet(buf)


## Register a callback for received remote inputs: fn(frame: int, input_packed: int)
func set_input_callback(callable: Callable) -> void:
	_input_callback = callable


## Close everything and return to idle.
func close() -> void:
	_cleanup()
	_state = State.IDLE


func is_connected_to_peer() -> bool:
	return _state == State.CONNECTED


func is_host() -> bool:
	return _is_host


func get_room_code() -> String:
	return _room_code


# ---------------------------------------------------------------------------
# Static ICE / routing helpers
# ---------------------------------------------------------------------------

static func derive_http_base_url(ws_url: String) -> String:
	var trimmed := ws_url.strip_edges()
	if trimmed.begins_with("wss://"):
		trimmed = "https://" + trimmed.substr(6)
	elif trimmed.begins_with("ws://"):
		trimmed = "http://" + trimmed.substr(5)
	elif not trimmed.begins_with("https://") and not trimmed.begins_with("http://"):
		return ""
	while trimmed.ends_with("/"):
		trimmed = trimmed.substr(0, trimmed.length() - 1)
	return trimmed


static func normalize_ice_servers(raw: Variant) -> Array:
	if raw is Array:
		var valid: Array = []
		for item in raw:
			if item is Dictionary and item.has("urls"):
				valid.append(item)
		return valid
	if raw is Dictionary and raw.has("urls"):
		return [raw]
	return []


static func has_turn_servers(servers: Array) -> bool:
	for entry in servers:
		if not (entry is Dictionary):
			continue
		var urls: Variant = entry.get("urls", [])
		if urls is String:
			var lower := (urls as String).to_lower()
			if lower.begins_with("turn:") or lower.begins_with("turns:"):
				return true
		elif urls is Array:
			for u in urls:
				if u is String:
					var lower := (u as String).to_lower()
					if lower.begins_with("turn:") or lower.begins_with("turns:"):
						return true
	return false


static func extract_candidate_type(candidate_str: String) -> String:
	var tokens := candidate_str.strip_edges().split(" ", false)
	for i in range(tokens.size() - 1):
		if tokens[i].to_lower() == "typ":
			return tokens[i + 1].to_lower()
	return "unknown"


static func should_allow_local_candidate(candidate_str: String, force_relay: bool, turn_available: bool) -> bool:
	if not force_relay:
		return true
	var cand_type := extract_candidate_type(candidate_str)
	if turn_available:
		return cand_type == "relay"
	# Without TURN, drop LAN `host` candidates so we still avoid LAN-direct routing.
	return cand_type != "host"


static func should_allow_remote_candidate(candidate_str: String, force_relay: bool, _turn_available: bool) -> bool:
	if not force_relay:
		return true
	# Drop LAN `host` candidates; allow both `relay` and `srflx` so an older
	# STUN-only remote peer can still route through our TURN relay allocation.
	return extract_candidate_type(candidate_str) != "host"


static func filter_sdp_candidates(sdp: String, force_relay: bool, turn_available: bool, is_local: bool) -> String:
	if not force_relay or sdp == "":
		return sdp
	var sep := "\r\n" if sdp.contains("\r\n") else "\n"
	var lines := sdp.split(sep)
	var kept := PackedStringArray()
	for line in lines:
		if line.begins_with("a=candidate:"):
			var allowed := should_allow_local_candidate(line, force_relay, turn_available) if is_local else should_allow_remote_candidate(line, force_relay, turn_available)
			if not allowed:
				continue
		kept.append(line)
	return sep.join(kept)


static func summarize_route(info: Dictionary) -> String:
	var has_turn: bool = info.get("has_turn", false)
	var force_relay: bool = info.get("force_relay", false)
	var local_cands: Dictionary = info.get("local_candidates", {})
	var remote_cands: Dictionary = info.get("remote_candidates", {})
	var saw_relay: bool = int(local_cands.get("relay", 0)) > 0 or int(remote_cands.get("relay", 0)) > 0
	var saw_srflx: bool = int(local_cands.get("srflx", 0)) > 0 or int(remote_cands.get("srflx", 0)) > 0
	var saw_host: bool = int(local_cands.get("host", 0)) > 0 or int(remote_cands.get("host", 0)) > 0

	if force_relay:
		if has_turn:
			return "TURN relay (forced)" if saw_relay else "TURN relay (forced, waiting)"
		return "STUN srflx (no TURN on server; host dropped)"
	if saw_relay:
		return "WebRTC (TURN relay available)"
	if saw_srflx:
		return "WebRTC P2P (STUN srflx)"
	if saw_host:
		return "WebRTC LAN (host)"
	return "WebRTC (%s)" % ("TURN" if has_turn else "STUN")


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_poll_websocket()
	_poll_rtc()
	_poll_keepalive(delta)


func _reset_routing_stats() -> void:
	_ice_servers = []
	_has_turn = false
	_server_supports_keepalive = false
	_peer_joined = false
	_keepalive_timer = 0.0
	_local_candidate_types.clear()
	_remote_candidate_types.clear()
	_dropped_local_candidates = 0
	_dropped_remote_candidates = 0


func _emit_routing_info() -> void:
	routing_info_updated.emit(get_routing_info())


func _fetch_ice_servers_then_connect(url: String) -> void:
	_cancel_ice_http()
	_ice_http = HTTPRequest.new()
	_ice_http.timeout = ICE_FETCH_TIMEOUT_SECONDS
	add_child(_ice_http)
	_ice_http.request_completed.connect(_on_ice_servers_fetched, CONNECT_ONE_SHOT)
	var err := _ice_http.request(url, PackedStringArray(), HTTPClient.METHOD_GET)
	if err != OK:
		_cancel_ice_http()
		_begin_host_signaling()


func _on_ice_servers_fetched(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_cancel_ice_http()
	if _state != State.CREATING:
		return

	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		var json := JSON.new()
		if json.parse(body.get_string_from_utf8()) == OK and json.data is Dictionary:
			var payload: Dictionary = json.data
			_apply_server_ice_servers(payload.get("iceServers", null))
			var caps: Variant = payload.get("capabilities", null)
			if caps is Dictionary:
				_server_supports_keepalive = bool(caps.get("keepalive", false))
	elif _force_relay:
		print("[CaromNetwork] /ice-servers unavailable (code=%d); force_relay will drop LAN host candidates and use STUN srflx" % response_code)

	_emit_routing_info()
	_begin_host_signaling()


func _begin_host_signaling() -> void:
	if _state != State.CREATING:
		return
	_setup_rtc()
	_connect_signaling()
	set_process(true)


func _apply_server_ice_servers(raw: Variant) -> void:
	var servers := normalize_ice_servers(raw)
	if servers.size() > 0:
		_ice_servers = servers
		_has_turn = has_turn_servers(servers)


func _cancel_ice_http() -> void:
	if is_instance_valid(_ice_http):
		_ice_http.cancel_request()
		_ice_http.queue_free()
	_ice_http = null


func _poll_keepalive(delta: float) -> void:
	if not _is_host or not _server_supports_keepalive or _peer_joined or _room_code == "":
		return
	if _state == State.CONNECTED or _state == State.IDLE:
		return
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_keepalive_timer += delta
	if _keepalive_timer >= KEEPALIVE_INTERVAL_SECONDS:
		_keepalive_timer = 0.0
		_ws_send({ "type": "keepalive", "code": _room_code })


func _setup_rtc() -> void:
	_rtc = WebRTCPeerConnection.new()
	var ice_servers: Array = []
	if _ice_servers.size() > 0:
		ice_servers = _ice_servers
	else:
		ice_servers = [{ "urls": ["stun:stun.l.google.com:19302"] }]
	_has_turn = has_turn_servers(ice_servers)
	var config: Dictionary = { "iceServers": ice_servers }
	_rtc.initialize(config)
	_rtc.session_description_created.connect(_on_session_description)
	_rtc.ice_candidate_created.connect(_on_ice_candidate)

	# Input channel: unreliable, unordered, negotiated on both sides
	var input_config: Dictionary = {
		"negotiated": true,
		"id": INPUT_CHANNEL_ID,
		"ordered": false,
		"maxRetransmits": 0,
	}
	_input_channel = _rtc.create_data_channel("inputs", input_config)

	# Sync channel: reliable, ordered, negotiated — for handshake/control
	var sync_config: Dictionary = {
		"negotiated": true,
		"id": SYNC_CHANNEL_ID,
		"ordered": true,
	}
	_sync_channel = _rtc.create_data_channel("sync", sync_config)
	_emit_routing_info()


func _connect_signaling() -> void:
	_ws = WebSocketPeer.new()
	_ws_open_handled = false
	var err := _ws.connect_to_url(_signaling_url)
	if err != OK:
		_state = State.IDLE
		connection_failed.emit("WebSocket connect failed: %d" % err)
		set_process(false)


func _poll_websocket() -> void:
	if _ws == null:
		return
	_ws.poll()
	var ws_state := _ws.get_ready_state()

	if ws_state == WebSocketPeer.STATE_CLOSED:
		if _state != State.CONNECTED and _state != State.IDLE:
			connection_failed.emit("Signaling connection closed")
			_cleanup()
		_ws = null
		return

	if ws_state != WebSocketPeer.STATE_OPEN:
		return

	# Handle the moment WS becomes open (once)
	if not _ws_open_handled:
		_ws_open_handled = true
		_on_ws_open()

	# Read incoming messages
	while _ws != null and _ws.get_available_packet_count() > 0:
		var text := _ws.get_packet().get_string_from_utf8()
		var json := JSON.new()
		if json.parse(text) != OK:
			continue
		var msg: Dictionary = json.data
		_handle_signaling_message(msg)


func _on_ws_open() -> void:
	if _state == State.CREATING:
		if _room_code == "" and not _is_host:
			# Matchmaking mode — send matchmake request
			_ws_send({ "type": "matchmake" })
		else:
			# Manual room creation — create the offer
			_rtc.create_offer()
	elif _state == State.JOINING:
		# Send join without SDP — server replies with room_joined + host's offer
		_ws_send({ "type": "join", "code": _room_code })
		_state = State.SIGNALING

	# Flush any buffered local SDP (shouldn't happen now but defensive)
	if not _pending_local_sdp.is_empty():
		_send_local_sdp(_pending_local_sdp.type, _pending_local_sdp.sdp)
		_pending_local_sdp = {}

	# Flush any buffered ICE candidates
	for ice_msg in _ice_send_queue:
		_ws_send(ice_msg)
	_ice_send_queue.clear()


func _handle_signaling_message(msg: Dictionary) -> void:
	var msg_type: String = msg.get("type", "")

	match msg_type:
		"room_created":
			_room_code = msg.get("code", "")
			_keepalive_timer = 0.0
			room_created.emit(_room_code)
			# Flush any ICE candidates that were waiting for room code
			for ice_msg in _ice_send_queue:
				ice_msg["code"] = _room_code
				_ws_send(ice_msg)
			_ice_send_queue.clear()

		"room_expired":
			var expired_code: String = msg.get("code", _room_code)
			print("[CaromNetwork] Room %s expired on server" % expired_code)
			_cleanup()
			room_expired.emit(expired_code)

		"keepalive_ack":
			pass

		"queued":
			# Acknowledged in matchmaking queue — wait for match
			queued.emit()

		"matched":
			# Server paired us with an opponent
			_room_code = msg.get("code", "")
			var role: String = msg.get("role", "")
			_is_host = (role == "host")
			_peer_joined = true
			# Use TURN credentials from server if provided
			_apply_server_ice_servers(msg.get("iceServers", null))
			print("[CaromNetwork] Matched! role=%s code=%s turn=%s force_relay=%s" % [
				role,
				_room_code,
				"yes" if _has_turn else "no",
				"on" if _force_relay else "off",
			])
			_setup_rtc()
			if _is_host:
				# Host creates the offer and sends it via "offer" message
				_state = State.SIGNALING
				print("[CaromNetwork] Creating RTC offer...")
				_rtc.create_offer()
			else:
				# Joiner waits for host's offer (arrives as room_joined)
				_state = State.SIGNALING
				print("[CaromNetwork] Waiting for host offer...")

		"peer_joined":
			# Host receives joiner's answer SDP
			_peer_joined = true
			print("[CaromNetwork] Received peer answer SDP")
			var sdp: String = msg.get("sdp", "")
			if sdp != "" and _rtc != null:
				var filtered_sdp := filter_sdp_candidates(sdp, _force_relay, _has_turn, false)
				_rtc.set_remote_description("answer", filtered_sdp)
				_remote_description_set = true
				_flush_ice_queue()

		"room_joined":
			# Joiner receives host's offer SDP — set_remote_description
			# will trigger session_description_created with type "answer"
			_peer_joined = true
			print("[CaromNetwork] Received host offer SDP")
			if _rtc == null:
				_apply_server_ice_servers(msg.get("iceServers", null))
				_setup_rtc()
			var sdp: String = msg.get("sdp", "")
			if sdp != "" and _rtc != null:
				var filtered_sdp := filter_sdp_candidates(sdp, _force_relay, _has_turn, false)
				_rtc.set_remote_description("offer", filtered_sdp)
				_remote_description_set = true
				_flush_ice_queue()

		"ice":
			var candidate: Dictionary = msg.get("candidate", {})
			if candidate.size() > 0:
				var media: String = candidate.get("sdpMid", "")
				var index: int = candidate.get("sdpMLineIndex", 0)
				var cand_str: String = candidate.get("candidate", "")
				var cand_type := extract_candidate_type(cand_str)
				if not should_allow_remote_candidate(cand_str, _force_relay, _has_turn):
					_dropped_remote_candidates += 1
					print("[CaromNetwork] Dropped remote ICE candidate (typ=%s, force_relay=on)" % cand_type)
					_emit_routing_info()
					return
				_remote_candidate_types[cand_type] = int(_remote_candidate_types.get(cand_type, 0)) + 1
				print("[CaromNetwork] Remote ICE candidate: typ=%s" % cand_type)
				_emit_routing_info()
				if _remote_description_set and _rtc != null:
					_rtc.add_ice_candidate(media, index, cand_str)
				else:
					_ice_queue.append({ "media": media, "index": index, "candidate": cand_str })

		"error":
			connection_failed.emit(msg.get("message", "Unknown signaling error"))
			_cleanup()


func _flush_ice_queue() -> void:
	if _rtc == null:
		return
	for entry in _ice_queue:
		_rtc.add_ice_candidate(entry.media, entry.index, entry.candidate)
	_ice_queue.clear()


func _on_session_description(type: String, sdp: String) -> void:
	print("[CaromNetwork] Session description created: type=%s len=%d" % [type, sdp.length()])
	_rtc.set_local_description(type, sdp)
	var wire_sdp := filter_sdp_candidates(sdp, _force_relay, _has_turn, true)

	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		# Buffer until WS is ready
		_pending_local_sdp = { "type": type, "sdp": wire_sdp }
		return

	_send_local_sdp(type, wire_sdp)


func _send_local_sdp(type: String, sdp: String) -> void:
	if _is_host and type == "offer":
		if _room_code != "":
			# Matchmade — use "offer" message (room already exists on server)
			_ws_send({ "type": "offer", "code": _room_code, "sdp": sdp })
		else:
			# Manual room creation — use "create" message
			_ws_send({ "type": "create", "sdp": sdp })
	elif not _is_host and type == "answer":
		_ws_send({ "type": "answer", "code": _room_code, "sdp": sdp })


func _on_ice_candidate(media: String, index: int, candidate: String) -> void:
	var cand_type := extract_candidate_type(candidate)
	if not should_allow_local_candidate(candidate, _force_relay, _has_turn):
		_dropped_local_candidates += 1
		print("[CaromNetwork] Dropped local ICE candidate (typ=%s, force_relay=on, turn=%s)" % [
			cand_type,
			"yes" if _has_turn else "no",
		])
		_emit_routing_info()
		return

	_local_candidate_types[cand_type] = int(_local_candidate_types.get(cand_type, 0)) + 1
	print("[CaromNetwork] Local ICE candidate: typ=%s" % cand_type)
	_emit_routing_info()

	var ice_msg: Dictionary = {
		"type": "ice",
		"code": _room_code,
		"candidate": { "sdpMid": media, "sdpMLineIndex": index, "candidate": candidate }
	}

	# Buffer if WS not open or room code not yet known (host before room_created)
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN or _room_code == "":
		_ice_send_queue.append(ice_msg)
		return

	_ws_send(ice_msg)


func _poll_rtc() -> void:
	if _rtc == null:
		return
	_rtc.poll()

	# Check if both channels are open before emitting connected
	var input_open: bool = _input_channel != null and _input_channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN
	var sync_open: bool = _sync_channel != null and _sync_channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN

	if input_open and sync_open:
		if _state != State.CONNECTED:
			var route_info := get_routing_info()
			print("[CaromNetwork] WebRTC connected! Route=%s local=%s remote=%s" % [
				route_info.route_summary,
				str(route_info.local_candidates),
				str(route_info.remote_candidates),
			])
			_state = State.CONNECTED
			_emit_routing_info()
			connected.emit()
			# Signaling no longer needed
			if _ws != null:
				_ws.close()
				_ws = null

	var rtc_state := _rtc.get_connection_state()
	if _state == State.CONNECTED and (
		rtc_state == WebRTCPeerConnection.STATE_DISCONNECTED
		or rtc_state == WebRTCPeerConnection.STATE_FAILED
		or rtc_state == WebRTCPeerConnection.STATE_CLOSED
	):
		_state = State.DISCONNECTED
		disconnected.emit()
		return
	elif _state == State.SIGNALING and rtc_state == WebRTCPeerConnection.STATE_FAILED:
		connection_failed.emit("WebRTC ICE connection failed")
		_cleanup()
		return

	# Only drain DataChannel packets once connected has been emitted so a
	# peer's SYNC packet cannot be consumed before _on_connected() resets state.
	if _state != State.CONNECTED:
		return

	if _input_channel != null:
		match _input_channel.get_ready_state():
			WebRTCDataChannel.STATE_OPEN:
				# Read incoming input packets
				while _input_channel.get_available_packet_count() > 0:
					var pkt := _input_channel.get_packet()
					_handle_input_packet(pkt)

			WebRTCDataChannel.STATE_CLOSED:
				if _state == State.CONNECTED:
					_state = State.DISCONNECTED
					disconnected.emit()

	# Check sync DataChannel for control messages
	if sync_open:
		while _sync_channel.get_available_packet_count() > 0:
			var pkt := _sync_channel.get_packet()
			if pkt.size() >= 1:
				match pkt[0]:
					0x01: sync_received.emit()
					0x02: rematch_requested.emit()
					0x03: rematch_accepted.emit()


func _handle_input_packet(data: PackedByteArray) -> void:
	if data.size() < 4 or not _input_callback.is_valid():
		return
	var decoded: Dictionary = InputCodec.decode(data)
	if decoded.is_empty():
		return
	var packed_input: int = InputCodec.pack_input(decoded.aim, decoded.fire, decoded.reload)
	_input_callback.call(decoded.frame, packed_input)


func _ws_send(msg: Dictionary) -> void:
	if _ws == null:
		return
	_ws.send_text(JSON.stringify(msg))


func _cleanup() -> void:
	_cancel_ice_http()
	if _input_channel != null:
		_input_channel.close()
		_input_channel = null
	if _sync_channel != null:
		_sync_channel.close()
		_sync_channel = null
	if _rtc != null:
		_rtc.close()
		_rtc = null
	if _ws != null:
		_ws.close()
		_ws = null
	_room_code = ""
	_remote_description_set = false
	_ws_open_handled = false
	_peer_joined = false
	_keepalive_timer = 0.0
	_ice_queue.clear()
	_ice_send_queue.clear()
	_pending_local_sdp = {}
	_state = State.IDLE
	set_process(false)


func _exit_tree() -> void:
	_cleanup()
