extends Node

## Per-game rule registry — games register their own keys with defaults on load

signal rule_changed(game_id: String, key: String)

## Optional override for unit-test isolation; defaults to the PlatformSettings autoload.
var settings_store: Object = null

# _rules[game_id][key] = value
var _rules: Dictionary = {}
# _registered[game_id] = true once register_rules has been called
var _registered: Dictionary = {}


## Register rules for a game. Persisted values take precedence over defaults.
## Safe to call multiple times — subsequent calls are no-ops.
func register_rules(game_id: String, defaults: Dictionary) -> void:
	if _registered.get(game_id, false):
		return
	_registered[game_id] = true
	var store := _get_settings_store()
	if store == null:
		_rules[game_id] = defaults.duplicate()
		return
	var persisted: Dictionary = store.read_section(game_id, defaults)
	var stored: Dictionary = {}
	for key in defaults.keys():
		stored[key] = persisted.get(key, defaults[key])
	_rules[game_id] = stored


func get_rule(game_id: String, key: String, default: Variant = null) -> Variant:
	if not _rules.has(game_id):
		push_warning("GameRulesRegistry: game_id '%s' not registered" % game_id)
		return default
	return _rules[game_id].get(key, default)


func set_rule(game_id: String, key: String, value: Variant) -> void:
	if not _rules.has(game_id):
		push_warning("GameRulesRegistry: game_id '%s' not registered" % game_id)
		return
	_rules[game_id][key] = value
	rule_changed.emit(game_id, key)


func save() -> void:
	var store := _get_settings_store()
	if store == null:
		return
	for game_id in _rules.keys():
		store.write_section(str(game_id), _rules[game_id])


func _get_settings_store() -> Object:
	if settings_store != null:
		return settings_store
	return PlatformSettings
