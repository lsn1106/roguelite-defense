extends Node
## Loads tuning values from data/config.json. F5 in-game calls reload().

const PATH := "res://data/config.json"
const REQUIRED_KEYS := [
	"seed", "orbit", "orbit_cap", "segment_seconds", "segment_count", "card_choices",
	"spawn_window_ratio", "hero", "towers", "muzzle", "abilities",
	"upgrades", "regen", "xp", "enemies", "waves", "elite", "chest", "tower_install_segment",
]

var data: Dictionary = {}


func _ready() -> void:
	reload()


## Returns false and keeps the previous data when the file is missing or invalid.
func reload() -> bool:
	var text := FileAccess.get_file_as_string(PATH)
	if text.is_empty():
		push_error("Config: cannot read %s (%s)" % [PATH, FileAccess.get_open_error()])
		return false
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Config: %s is not a JSON object" % PATH)
		return false
	var missing := REQUIRED_KEYS.filter(func(key): return not parsed.has(key))
	if not missing.is_empty():
		push_error("Config: missing keys %s" % [missing])
		return false
	data = parsed
	return true
