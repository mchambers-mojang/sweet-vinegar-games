class_name CaromMatchController
extends Node

## Match adapter — bridges CaromMatchState to the scene tree (turrets, pucks, HUD).

@export var score_limit: int = 5


var state: CaromMatchState = CaromMatchState.new()

@onready var arena: CaromArena = get_parent() as CaromArena
@onready var actors: Node3D = arena.get_node("Actors") as Node3D
@onready var setup: CaromMatchSetup = arena.get_node("MatchSetup") as CaromMatchSetup
@onready var hud: CaromHUD = arena.get_node("HUD/HUDController") as CaromHUD

var _effects: CaromEffectsController = null
var _match_round: CaromMatchRound = CaromMatchRound.new()
var _bridge: CaromSimBridge = null
var _runtime: CaromMatchRuntime = CaromMatchRuntime.new()

## Deterministic sim used as an authoritative match timer.
## Advanced at 30 ticks/sec via _process() accumulation.
var _sim: SimWorld = SimWorld.new()
var _sim_tick_accum: float = 0.0
const SIM_TICK_RATE: float = 1.0 / SimWorld.TICKS_PER_SECOND

const MATCH_WIN_SLOWMO_SCALE: float = 0.15
const MATCH_WIN_SLOWMO_REAL_SECONDS: float = 1.5
const MATCH_WIN_RECOVER_REAL_SECONDS: float = 0.5
const MATCH_WIN_TWEEN_SPEED_MULTIPLIER: float = 1.0 / MATCH_WIN_SLOWMO_SCALE


func _ready() -> void:
	arena.goal_scored.connect(_on_goal_scored)
	hud.rematch_requested.connect(_on_rematch)
	hud.menu_requested.connect(_on_menu)
	hud.difficulty_changed.connect(_on_difficulty_changed)
	hud.reload_requested.connect(_on_reload_requested)
	hud.pause_requested.connect(_on_pause)
	hud.resume_requested.connect(_on_resume)
	hud.camera_mode_changed.connect(_on_camera_mode_changed)
	state.score_changed.connect(hud.update_scores)


## Start the match at the given difficulty level (1 = easy, 2 = medium, 3 = hard).
## Must be called after the scene is in the tree (i.e. after _ready() has run).
## Called by CaromArena.launch() for single-player matches.
func start_match(difficulty: int) -> void:
	state.difficulty = difficulty
	_init_match()


var _is_paused: bool = false


func _exit_tree() -> void:
	_reset_time_scale()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if not _is_paused and state.phase == CaromMatchState.Phase.PLAYING:
			_on_pause()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_F3:
			hud.toggle_debug_overlay()
		elif key_event.keycode == KEY_ESCAPE:
			if _is_paused:
				_on_resume()
			elif state.phase == CaromMatchState.Phase.PLAYING:
				_on_pause()


func _process(delta: float) -> void:
	var ai_turret := _match_round.get_ai_turret()
	if ai_turret:
		hud.update_debug_overlay(_build_debug_info(ai_turret, _match_round.get_player_turret()))

	_tick_sim_timer(delta)


func _build_debug_info(ai_turret: CaromTurret, player_turret: CaromTurret) -> Dictionary:
	var info := {}
	if player_turret and player_turret.input is CaromHumanInput:
		info["touch"] = (player_turret.input as CaromHumanInput).get_touch_debug_state()
	if ai_turret.ai_controller:
		info["ai"] = ai_turret.ai_controller.get_debug_info()
		info["aim_offset"] = ai_turret.aim_offset_degrees
		info["ammo_current"] = ai_turret.current_ammo
		info["ammo_max"] = ai_turret.clip_size
		info["is_reloading"] = ai_turret.is_reloading
	return info


func _init_match() -> void:
	_spawn_and_configure()
	_start_match()


func _spawn_and_configure() -> void:
	_setup_sim_bridge()
	setup.spawn_entities(arena, actors, state.difficulty)
	_configure_sim_bridge()
	_match_round.configure(arena, setup)
	_wire_hud_signals()
	_setup_effects()


func _setup_sim_bridge() -> void:
	_bridge = _runtime.create_sim_bridge(arena)


func _configure_sim_bridge() -> void:
	setup.configure_sim_bridge(_bridge)


func _start_match() -> void:
	GameSaveManager.clear_last_played()
	state.init_match(state.difficulty, score_limit)
	_sim = SimWorld.new()
	_sim_tick_accum = 0.0
	_begin_round()


func _begin_round() -> void:
	state.on_round_ready()
	_match_round.start_round()
	_update_ammo_display()


func _on_goal_scored(scoring_side: StringName, goal_puck: CaromPuck) -> void:
	if state.phase != CaromMatchState.Phase.PLAYING:
		return

	var goal_position: Vector3 = goal_puck.global_position
	var goal_zone := _runtime.get_goal_zone_for_scoring_side(arena, scoring_side)
	var player_turret := _match_round.get_player_turret()
	var ai_turret := _match_round.get_ai_turret()
	var scoring_color := player_turret.team_color if scoring_side == &"south" else ai_turret.team_color

	# Only respawn the puck that scored — gameplay continues uninterrupted
	_runtime.reset_scored_puck(arena, setup, goal_puck)

	var scorer := "player" if scoring_side == &"south" else "ai"
	var result := state.on_goal_scored(scorer)

	# Haptic feedback for goals
	if scorer == "player":
		FeedbackManager.vibrate_success()
	else:
		FeedbackManager.vibrate_error()

	_update_ammo_display()

	if result.match_over:
		# Match-winning goal: start slow-mo FIRST, then play celebrations so
		# explosions and zoom happen together during the dramatic pause.
		await _play_match_win_sequence(goal_position, scoring_side, scoring_color, goal_puck, goal_zone)
		_finish_match(result.winner)
		return

	# Normal goal — play celebration at regular speed
	if _effects:
		_effects.play_goal_scored(goal_position, scoring_side, scoring_color, goal_puck, goal_zone)

	# Unlock goals so the next puck entry can score
	_match_round.unlock_goals()


func _finish_match(winner: String) -> void:
	FeedbackManager.play_cue(&"win" if winner == "player" else &"loss")
	_reset_time_scale()
	_match_round.end_round()
	hud.update_status("")
	hud.show_game_over(winner, state.player_score, state.ai_score, state.difficulty)


func _play_match_win_sequence(
	goal_position: Vector3,
	scoring_side: StringName,
	scoring_color: Color,
	goal_puck: CaromPuck,
	goal_zone: Area3D
) -> void:
	# Start slow-mo immediately so explosions and zoom play out dramatically.
	Engine.time_scale = MATCH_WIN_SLOWMO_SCALE

	# Fire all celebrations together — particles/explosions run on game time
	# so they look spectacular in slow-mo, while the camera zoom uses a
	# compensated speed_scale to run in real-time seconds.
	if _effects:
		_effects.play_goal_scored(goal_position, scoring_side, scoring_color, goal_puck, goal_zone)
		_effects.play_match_win(goal_position)

	var hold_tween := create_tween()
	hold_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	hold_tween.set_speed_scale(MATCH_WIN_TWEEN_SPEED_MULTIPLIER)
	hold_tween.tween_interval(MATCH_WIN_SLOWMO_REAL_SECONDS)
	await hold_tween.finished

	var recover_tween := create_tween()
	recover_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	recover_tween.set_speed_scale(MATCH_WIN_TWEEN_SPEED_MULTIPLIER)
	recover_tween.tween_property(Engine, "time_scale", 1.0, MATCH_WIN_RECOVER_REAL_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await recover_tween.finished


func _reset_time_scale() -> void:
	if not is_equal_approx(Engine.time_scale, 1.0):
		Engine.time_scale = 1.0


# --- Sim timer ---

func _tick_sim_timer(delta: float) -> void:
	if state.phase != CaromMatchState.Phase.PLAYING:
		return
	_sim_tick_accum += delta
	while _sim_tick_accum >= SIM_TICK_RATE:
		_sim_tick_accum -= SIM_TICK_RATE
		_sim.advance()
		if _sim.time_expired and not state.is_sudden_death:
			_on_time_expired()
			return
	hud.update_timer(_sim.get_timer_ticks_remaining(), state.is_sudden_death)


func _on_time_expired() -> void:
	var result := state.on_time_expired()
	if result.sudden_death:
		_sim.sudden_death = true
		hud.update_timer(0, true)
	elif result.match_over:
		_finish_match(result.winner)


# --- HUD signal wiring ---

func _wire_hud_signals() -> void:
	_runtime.bind_turret_ammo_hud(_match_round.get_player_turret(), hud.update_player_ammo)
	_runtime.bind_turret_ammo_hud(_match_round.get_ai_turret(), hud.update_ai_ammo)


func _update_ammo_display() -> void:
	_runtime.sync_turret_ammo_hud(_match_round.get_player_turret(), hud.update_player_ammo)
	_runtime.sync_turret_ammo_hud(_match_round.get_ai_turret(), hud.update_ai_ammo)


# --- Game-over panel callbacks ---

func _on_rematch() -> void:
	_spawn_and_configure()
	_start_match()


func _on_menu() -> void:
	get_tree().paused = false
	SceneTransition.navigate(Scenes.CAROM_MENU)


func _setup_effects() -> void:
	_effects = _runtime.setup_effects(arena, [_match_round.get_player_turret(), _match_round.get_ai_turret()])


func _on_difficulty_changed(level: int) -> void:
	state.difficulty = level


func _on_reload_requested() -> void:
	var player_turret := _match_round.get_player_turret()
	if player_turret and player_turret.is_active:
		player_turret.start_reload()


func _on_pause() -> void:
	if _is_paused:
		return
	_is_paused = true
	get_tree().paused = true
	hud.show_pause_overlay()
	hud.set_pause_button_visible(false)


func _on_resume() -> void:
	if not _is_paused:
		return
	_is_paused = false
	hud.hide_pause_overlay()
	hud.set_pause_button_visible(true)
	get_tree().paused = false


func _on_camera_mode_changed(mode: String) -> void:
	arena.set_camera_mode(mode, true)
