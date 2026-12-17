class_name CaromBotConfig
extends RefCounted

## Configuration and CLI argument parser for running Carom in automated AI multiplayer mode.
##
## Supported modes:
##   "host"       — create a remote room on the signaling server (default; ideal for phone play)
##   "matchmake"  — enter remote matchmaking queue on the signaling server
##   "join"       — join an existing remote room code on the signaling server
##   "local"      — local TCP auto-host/join (CaromLocalNetwork)
##   "local_host" — explicitly host local TCP
##   "local_join" — explicitly join local TCP

const MODE_HOST := "host"
const MODE_MATCHMAKE := "matchmake"
const MODE_JOIN := "join"
const MODE_LOCAL := "local"
const MODE_LOCAL_HOST := "local_host"
const MODE_LOCAL_JOIN := "local_join"

const VALID_MODES := [
	MODE_HOST,
	MODE_MATCHMAKE,
	MODE_JOIN,
	MODE_LOCAL,
	MODE_LOCAL_HOST,
	MODE_LOCAL_JOIN,
]

var enabled: bool = false
var mode: String = MODE_HOST
var room_code: String = ""
var difficulty: int = 1  ## 0=Easy, 1=Medium, 2=Hard, 3=Brutal
var signaling_url: String = ""
var force_relay: bool = false
var auto_rematch: bool = true
var auto_renew: bool = true
var exit_on_disconnect: bool = false


static func from_cmdline() -> CaromBotConfig:
	var user_args := OS.get_cmdline_user_args()
	var cfg := parse_args(user_args)
	if cfg.enabled:
		return cfg
	return parse_args(OS.get_cmdline_args())


static func parse_args(args: PackedStringArray) -> CaromBotConfig:
	var cfg := CaromBotConfig.new()
	var mode_explicit := false

	for i in range(args.size()):
		var arg := args[i].strip_edges()
		if arg == "--carom-bot":
			cfg.enabled = true
		elif arg.begins_with("--bot-mode=") or arg.begins_with("--mode="):
			var val := arg.substr(arg.find("=") + 1).strip_edges().to_lower()
			cfg.mode = normalize_mode(val)
			mode_explicit = true
		elif arg == "--bot-mode" and i + 1 < args.size():
			cfg.mode = normalize_mode(args[i + 1].strip_edges().to_lower())
			mode_explicit = true
		elif arg.begins_with("--room=") or arg.begins_with("--room-code="):
			cfg.room_code = arg.substr(arg.find("=") + 1).strip_edges().to_upper()
		elif (arg == "--room" or arg == "--room-code") and i + 1 < args.size():
			cfg.room_code = args[i + 1].strip_edges().to_upper()
		elif arg.begins_with("--difficulty="):
			cfg.difficulty = parse_difficulty(arg.substr(arg.find("=") + 1))
		elif arg == "--difficulty" and i + 1 < args.size():
			cfg.difficulty = parse_difficulty(args[i + 1])
		elif arg.begins_with("--signaling-url="):
			cfg.signaling_url = arg.substr(arg.find("=") + 1).strip_edges()
		elif arg == "--signaling-url" and i + 1 < args.size():
			cfg.signaling_url = args[i + 1].strip_edges()
		elif arg == "--force-relay":
			cfg.force_relay = true
		elif arg.begins_with("--force-relay="):
			var flag_val := arg.substr(arg.find("=") + 1).strip_edges().to_lower()
			cfg.force_relay = flag_val in ["1", "true", "yes", "on"]
		elif arg == "--no-auto-rematch":
			cfg.auto_rematch = false
		elif arg == "--no-auto-renew":
			cfg.auto_renew = false
		elif arg == "--exit-on-disconnect":
			cfg.exit_on_disconnect = true

	if cfg.room_code != "" and not mode_explicit:
		cfg.mode = MODE_JOIN

	return cfg


static func normalize_mode(raw: String) -> String:
	var normalized := raw.strip_edges().to_lower().replace("-", "_")
	if normalized in VALID_MODES:
		return normalized
	return MODE_HOST


static func parse_difficulty(raw: String) -> int:
	var normalized := raw.strip_edges().to_lower()
	match normalized:
		"0", "easy":
			return 0
		"1", "medium", "med":
			return 1
		"2", "hard":
			return 2
		"3", "brutal":
			return 3
		_:
			return 1


static func difficulty_label(level: int) -> String:
	match clampi(level, 0, 3):
		0: return "Easy"
		1: return "Medium"
		2: return "Hard"
		3: return "Brutal"
		_: return "Medium"


static func mode_label(mode_value: String) -> String:
	match mode_value:
		MODE_HOST: return "Remote Room"
		MODE_MATCHMAKE: return "Remote Matchmake"
		MODE_JOIN: return "Join Remote Room"
		MODE_LOCAL: return "Local TCP"
		MODE_LOCAL_HOST: return "Local TCP Host"
		MODE_LOCAL_JOIN: return "Local TCP Join"
		_: return "Remote Room"


func is_remote_mode() -> bool:
	return mode in [MODE_HOST, MODE_MATCHMAKE, MODE_JOIN]


func to_cmdline_args() -> PackedStringArray:
	var args := PackedStringArray()
	args.append("--carom-bot")
	args.append("--bot-mode=%s" % mode)
	args.append("--difficulty=%s" % difficulty_label(difficulty).to_lower())
	if room_code != "":
		args.append("--room=%s" % room_code.to_upper())
	if signaling_url != "":
		args.append("--signaling-url=%s" % signaling_url)
	if force_relay:
		args.append("--force-relay")
	if not auto_rematch:
		args.append("--no-auto-rematch")
	if not auto_renew:
		args.append("--no-auto-renew")
	if exit_on_disconnect:
		args.append("--exit-on-disconnect")
	return args
