class_name RunLogger
extends RefCounted
## Collects playtest data for one run and writes it to user://logs as JSON.

const LOG_DIR := "user://logs"

var is_active := false
var _data: Dictionary = {}


func begin(run_seed: int) -> void:
	_data = {
		"seed": run_seed,
		"started_at": Time.get_datetime_string_from_system(),
		"picks": [],
		"segments": [],
		"targeting_changes": [],
		"chests": [],
	}
	is_active = true


func log_pick(segment: int, offered: Array, chosen: String, muzzle_index: int, preview: Dictionary, decision_ms: int) -> void:
	if not is_active:
		return
	_data.picks.append({
		"segment": segment, "offered": offered, "chosen": chosen, "muzzle": muzzle_index,
		"preview": preview, "decision_ms": decision_ms,
	})


func log_segment_end(segment: int, orbit_count: int, kills: int, heal_pulses_total: int) -> void:
	if not is_active:
		return
	_data.segments.append({"segment": segment, "orbit_count": orbit_count, "kills": kills, "heal_pulses_total": heal_pulses_total})


## `axis` is "mode" (targeting mode) or "prefer" (preferred enemy type).
func log_targeting(segment: int, run_time: float, muzzle_index: int, axis: String, value: String) -> void:
	if not is_active:
		return
	_data.targeting_changes.append({"segment": segment, "time": run_time, "muzzle": muzzle_index, axis: value})


func log_chest(segment: int, run_time: float, cards: Array) -> void:
	if not is_active:
		return
	_data.chests.append({"segment": segment, "time": run_time, "cards": cards})


## Writes the log and returns its absolute path, or "" on failure.
func finish(result: String, segment: int, run_time: float, run: Dictionary) -> String:
	if not is_active:
		return ""
	is_active = false
	_data.merge({"result": result, "final_segment": segment, "run_time": run_time, "tower": run.get("build", {}), "hero": run.get("hero", {}), "card_picks": run.get("picks", {})})
	var err := DirAccess.make_dir_recursive_absolute(LOG_DIR)
	if err != OK:
		push_error("RunLogger: cannot create %s (%s)" % [LOG_DIR, error_string(err)])
		return ""
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := "%s/run_%s_%d.json" % [LOG_DIR, stamp, _data.seed]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("RunLogger: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return ""
	file.store_string(JSON.stringify(_data, "  "))
	return ProjectSettings.globalize_path(path)
