class_name CaromNetworkTransport
extends Node

## Base transport seam for Carom multiplayer networking adapters.
## Concrete adapters (CaromNetwork for WebRTC, CaromLocalNetwork for local TCP)
## extend this class so CaromMultiplayerController can bind to any transport
## with static typing instead of duck-typing signals and methods.

const DEFAULT_SIGNALING_URL: String = "wss://carom-signaling-dae9dadjh0h9aqgb.westus3-01.azurewebsites.net"

@warning_ignore("unused_signal")
signal room_created(code: String)
@warning_ignore("unused_signal")
signal room_expired(code: String)
@warning_ignore("unused_signal")
signal connected
@warning_ignore("unused_signal")
signal disconnected
@warning_ignore("unused_signal")
signal connection_failed(reason: String)
@warning_ignore("unused_signal")
signal sync_received  ## Emitted when remote peer's sync packet arrives
@warning_ignore("unused_signal")
signal queued  ## Emitted when server confirms we're in the matchmaking queue
@warning_ignore("unused_signal")
signal rematch_requested  ## Remote peer wants a rematch
@warning_ignore("unused_signal")
signal rematch_accepted  ## Remote peer agreed to rematch
@warning_ignore("unused_signal")
signal routing_info_updated(info: Dictionary)


## Resolve the signaling server URL using canonical precedence:
##   1. Explicit caller-provided URL (if non-empty)
##   2. DebugFlags.signaling_url_override (if non-empty)
##   3. DEFAULT_SIGNALING_URL
static func resolve_signaling_url(explicit_url: String = "") -> String:
	if explicit_url != "":
		return explicit_url
	if DebugFlags != null and DebugFlags.signaling_url_override != "":
		return DebugFlags.signaling_url_override
	return DEFAULT_SIGNALING_URL


## Configure the signaling server URL (no-op for transports without signaling).
func set_signaling_url(_url: String) -> void:
	pass


## Request relay-only routing when supported by the transport.
func set_force_relay(_enabled: bool) -> void:
	pass


func is_force_relay() -> bool:
	return false


func supports_keepalive() -> bool:
	return false


func get_routing_info() -> Dictionary:
	return {}


## Register a callback for received remote inputs: fn(frame: int, input_packed: int)
func set_input_callback(_callback: Callable) -> void:
	pass


## Host a new room. Emits room_created(code) on success.
func create_room() -> void:
	pass


## Join an existing room by code. Emits connected() on success.
func join_room(_code: String) -> void:
	pass


## Enter matchmaking queue when supported by the transport.
func matchmake() -> void:
	pass


## Send encoded input bytes for the given simulation frame.
func send_input(_frame: int, _encoded: PackedByteArray) -> void:
	pass


## Send a reliable frame-sync handshake packet.
func send_sync() -> void:
	pass


## Request a rematch from the remote peer.
func send_rematch_request() -> void:
	pass


## Accept the remote peer's rematch request.
func send_rematch_accept() -> void:
	pass


## Explicitly poll the transport for newly arrived data (no-op if event-driven).
func poll() -> void:
	pass


func is_connected_to_peer() -> bool:
	return false


func is_host() -> bool:
	return false


func get_room_code() -> String:
	return ""


## Close all active connections and return to idle.
func close() -> void:
	pass
