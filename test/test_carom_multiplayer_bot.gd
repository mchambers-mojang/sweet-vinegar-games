extends GutTest

## Focused unit and integration tests for Carom multiplayer bot configuration,
## WebRTC TURN/ICE candidate filtering, and CaromAI netcode wiring.

const ArenaScene := preload("res://carom/scenes/carom_arena.tscn")


# ---------------------------------------------------------------------------
# CaromBotConfig CLI parsing & round-trip serialization
# ---------------------------------------------------------------------------

func test_bot_config_defaults_disabled_without_flag() -> void:
	var cfg := CaromBotConfig.parse_args(PackedStringArray(["--mode=matchmake", "--difficulty=hard"]))
	assert_false(cfg.enabled)


func test_bot_config_parses_all_cli_flags_and_roundtrips() -> void:
	var args := PackedStringArray([
		"--carom-bot",
		"--bot-mode=matchmake",
		"--difficulty=brutal",
		"--signaling-url=wss://example.test/ws",
		"--force-relay",
		"--no-auto-rematch",
		"--no-auto-renew",
		"--exit-on-disconnect",
	])
	var cfg := CaromBotConfig.parse_args(args)
	assert_true(cfg.enabled)
	assert_eq(cfg.mode, CaromBotConfig.MODE_MATCHMAKE)
	assert_eq(cfg.difficulty, 3)
	assert_eq(cfg.signaling_url, "wss://example.test/ws")
	assert_true(cfg.force_relay)
	assert_false(cfg.auto_rematch)
	assert_false(cfg.auto_renew)
	assert_true(cfg.exit_on_disconnect)

	var reparsed := CaromBotConfig.parse_args(cfg.to_cmdline_args())
	assert_true(reparsed.enabled)
	assert_eq(reparsed.mode, cfg.mode)
	assert_eq(reparsed.difficulty, cfg.difficulty)
	assert_eq(reparsed.signaling_url, cfg.signaling_url)
	assert_eq(reparsed.force_relay, cfg.force_relay)
	assert_eq(reparsed.auto_rematch, cfg.auto_rematch)
	assert_eq(reparsed.auto_renew, cfg.auto_renew)
	assert_eq(reparsed.exit_on_disconnect, cfg.exit_on_disconnect)


func test_bot_config_room_implies_join_mode_when_mode_omitted() -> void:
	var cfg := CaromBotConfig.parse_args(PackedStringArray(["--carom-bot", "--room=a3k7"]))
	assert_true(cfg.enabled)
	assert_eq(cfg.mode, CaromBotConfig.MODE_JOIN)
	assert_eq(cfg.room_code, "A3K7")


# ---------------------------------------------------------------------------
# CaromNetwork TURN / ICE candidate & SDP routing helpers
# ---------------------------------------------------------------------------

func test_derive_http_base_url_converts_ws_schemes() -> void:
	assert_eq(
		CaromNetwork.derive_http_base_url("wss://carom.example.com/"),
		"https://carom.example.com"
	)
	assert_eq(
		CaromNetwork.derive_http_base_url("ws://127.0.0.1:8080"),
		"http://127.0.0.1:8080"
	)
	assert_eq(CaromNetwork.derive_http_base_url(""), "")


func test_normalize_ice_servers_and_turn_detection() -> void:
	var single_turn := {
		"urls": ["stun:stun.cloudflare.com:3478", "turn:turn.cloudflare.com:3478?transport=udp"],
		"username": "u",
		"credential": "p",
	}
	var normalized := CaromNetwork.normalize_ice_servers(single_turn)
	assert_eq(normalized.size(), 1)
	assert_true(CaromNetwork.has_turn_servers(normalized))

	var stun_only := [{ "urls": ["stun:stun.l.google.com:19302"] }]
	assert_false(CaromNetwork.has_turn_servers(stun_only))


func test_candidate_type_extraction_and_force_relay_filtering() -> void:
	var host_cand := "candidate:1 1 udp 2122260223 192.168.1.10 54321 typ host generation 0"
	var srflx_cand := "candidate:2 1 udp 1686052607 203.0.113.5 54321 typ srflx raddr 192.168.1.10 rport 54321"
	var relay_cand := "candidate:3 1 udp 41885439 172.64.10.2 50000 typ relay raddr 203.0.113.5 rport 54321"

	assert_eq(CaromNetwork.extract_candidate_type(host_cand), "host")
	assert_eq(CaromNetwork.extract_candidate_type(srflx_cand), "srflx")
	assert_eq(CaromNetwork.extract_candidate_type(relay_cand), "relay")

	# Normal mode allows everything
	assert_true(CaromNetwork.should_allow_local_candidate(host_cand, false, true))
	assert_true(CaromNetwork.should_allow_remote_candidate(host_cand, false, true))

	# Force relay WITH TURN: local advertises only relay; remote drops host but accepts srflx/relay
	assert_false(CaromNetwork.should_allow_local_candidate(host_cand, true, true))
	assert_false(CaromNetwork.should_allow_local_candidate(srflx_cand, true, true))
	assert_true(CaromNetwork.should_allow_local_candidate(relay_cand, true, true))
	assert_false(CaromNetwork.should_allow_remote_candidate(host_cand, true, true))
	assert_true(CaromNetwork.should_allow_remote_candidate(srflx_cand, true, true))
	assert_true(CaromNetwork.should_allow_remote_candidate(relay_cand, true, true))

	# Force relay WITHOUT TURN (STUN-only server): drops LAN host, allows srflx
	assert_false(CaromNetwork.should_allow_local_candidate(host_cand, true, false))
	assert_true(CaromNetwork.should_allow_local_candidate(srflx_cand, true, false))


func test_filter_sdp_candidates_removes_disallowed_lines_only() -> void:
	var sdp := "v=0\r\n" \
		+ "a=candidate:1 1 udp 2122260223 192.168.1.10 54321 typ host\r\n" \
		+ "a=candidate:2 1 udp 1686052607 203.0.113.5 54321 typ srflx\r\n" \
		+ "a=candidate:3 1 udp 41885439 172.64.10.2 50000 typ relay\r\n" \
		+ "a=end-of-candidates"

	var filtered := CaromNetwork.filter_sdp_candidates(sdp, true, true, true)
	assert_true(filtered.contains("v=0\r\n"))
	assert_false(filtered.contains("typ host"))
	assert_false(filtered.contains("typ srflx"))
	assert_true(filtered.contains("typ relay"))
	assert_true(filtered.contains("a=end-of-candidates"))


# ---------------------------------------------------------------------------
# End-to-end bot AI + CaromOnlineMatchController + CaromLocalNetwork wiring
# ---------------------------------------------------------------------------

func test_bot_drives_local_turret_through_real_netcode_and_rematches() -> void:
	# Create two live CaromArena instances: host runs as a Hard AI bot, joiner runs as peer.
	var host_arena := ArenaScene.instantiate() as CaromArena
	var joiner_arena := ArenaScene.instantiate() as CaromArena
	add_child_autofree(host_arena)
	add_child_autofree(joiner_arena)
	await get_tree().process_frame

	# Remove single-player match controllers just like online/bot mode does
	host_arena.get_node("MatchController").queue_free()
	joiner_arena.get_node("MatchController").queue_free()
	await get_tree().process_frame

	var host_ctrl := CaromOnlineMatchController.new()
	host_ctrl.name = "OnlineMatchController"
	host_ctrl.configure_bot(2, false)  # Hard AI
	host_arena.add_child(host_ctrl)

	var joiner_ctrl := CaromOnlineMatchController.new()
	joiner_ctrl.name = "OnlineMatchController"
	joiner_arena.add_child(joiner_ctrl)
	await get_tree().process_frame

	host_ctrl.host_local()
	joiner_ctrl.join_local()

	# Wait for TCP connect + sync handshake to enter PLAYING
	for _i in range(60):
		await get_tree().process_frame
		if host_ctrl.phase == CaromOnlineMatchController.Phase.PLAYING \
				and joiner_ctrl.phase == CaromOnlineMatchController.Phase.PLAYING:
			break

	assert_eq(host_ctrl.phase, CaromOnlineMatchController.Phase.PLAYING, "Host bot should reach PLAYING")
	assert_eq(joiner_ctrl.phase, CaromOnlineMatchController.Phase.PLAYING, "Joiner peer should reach PLAYING")
	_assert_puck_pair(host_ctrl, joiner_ctrl)

	var bot_turret := host_ctrl.get_local_turret()
	assert_not_null(bot_turret)
	assert_eq(bot_turret.control_mode, CaromTurret.ControlMode.AI)
	assert_not_null(bot_turret.ai_controller, "Bot local turret must be driven by CaromAI")
	assert_true(bot_turret.multiplayer_driven, "Bot turret must remain multiplayer_driven for netcode")

	# Track projectiles fired by the bot's remote representation on the joiner peer
	var remote_shots_received := { "count": 0 }
	joiner_ctrl._remote_turret.projectile_fired.connect(func(_proj: CaromProjectile) -> void:
		remote_shots_received["count"] += 1
	)

	# Speed up initial AI fire timer slightly so test completes quickly and deterministically
	bot_turret.ai_controller._fire_timer = 0.05

	for _i in range(90):
		await get_tree().process_frame
		if remote_shots_received["count"] > 0:
			break

	assert_gt(
		remote_shots_received["count"],
		0,
		"Joiner should receive bot AI shots over the real InputCodec + CaromLocalNetwork pipeline"
	)

	# Verify local TCP rematch handshake between joiner and bot
	var host_rematched := { "ok": false }
	var joiner_rematched := { "ok": false }
	host_ctrl.rematch_agreed.connect(func() -> void: host_rematched["ok"] = true)
	joiner_ctrl.rematch_agreed.connect(func() -> void: joiner_rematched["ok"] = true)

	host_ctrl.request_rematch()
	joiner_ctrl.request_rematch()

	for _i in range(60):
		await get_tree().process_frame
		if host_rematched["ok"] and joiner_rematched["ok"] \
				and host_ctrl.phase == CaromOnlineMatchController.Phase.PLAYING \
				and joiner_ctrl.phase == CaromOnlineMatchController.Phase.PLAYING:
			break

	assert_true(host_rematched["ok"], "Host bot should complete rematch handshake")
	assert_true(joiner_rematched["ok"], "Joiner should complete rematch handshake")
	assert_eq(host_ctrl.phase, CaromOnlineMatchController.Phase.PLAYING)
	assert_eq(joiner_ctrl.phase, CaromOnlineMatchController.Phase.PLAYING)
	_assert_puck_pair(host_ctrl, joiner_ctrl)

	host_ctrl.shutdown()
	joiner_ctrl.shutdown()


func _assert_puck_pair(host: CaromOnlineMatchController, joiner: CaromOnlineMatchController) -> void:
	assert_eq(host.get_local_turret().ai_controller.puck, host.setup.pucks[1],
		"The south bot should open on the star, not the first puck in spawn order")
	for controller in [host, joiner]:
		var bridge: CaromSimBridge = controller._bridge
		assert_eq(bridge._puck_body_ids.size(), 2)
		assert_eq(bridge._sim.get_body(bridge._puck_body_ids[0]).shape, SimBody.Shape.POLYGON)
		assert_eq(bridge._sim.get_body(bridge._puck_body_ids[1]).shape, SimBody.Shape.STAR)
