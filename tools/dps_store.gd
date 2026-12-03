class_name DpsStore
extends RefCounted
## DPS bench data on disk (plan/reports/dps_<group>.csv): one csv per tower kind, one for combos, one per
## stage's segment demand. Rows carry a fingerprint of the config they were measured with, so the report
## can mark rows whose inputs changed since. rows = [{label, key, fp, values: {scenario id: {endless, base}}}].

const UTF8_BOM := "﻿"  # so Excel reads the Korean headers as UTF-8
const MODES := ["endless", "base"]
const MODE_NAMES := {"endless": "∞", "base": "기본", "rate": "처리율", "left": "남은적", "over": "포화", "dps": "DPS", "won": "클리어", "time": "시간"}
const FIXED_COLUMNS := 3  # 이름, key, fp
const DISPLAY_KEYS := ["name", "short", "desc", "tradeoff", "color", "concept"]


static func file(group: String) -> String:
	return "dps_%s.csv" % group


static func rows_csv(scenarios: Array, rows: Array) -> String:
	var header := ["이름", "key", "fp"]
	for scenario in scenarios:
		for mode in scenario.get("modes", MODES):
			header.append("%s %s" % [scenario.id, MODE_NAMES.get(mode, mode)])
	var lines := [",".join(header)]
	for row in rows:
		var cells := [row.label, row.key, row.fp]
		for scenario in scenarios:
			for mode in scenario.get("modes", MODES):
				cells.append(("%.3f" if mode == "rate" or mode.begins_with("m") else "%.1f") % float(row.values[scenario.id][mode]))  # clear rates (also at earlier marks) need three decimals
		lines.append(",".join(cells))
	return "\n".join(lines) + "\n"


static func parse_rows(text: String) -> Array:
	var lines := Array(text.trim_prefix(UTF8_BOM).strip_edges().split("\n")).filter(func(line): return line != "")
	if lines.is_empty():
		return []
	var columns: Array = Array(lines[0].split(",")).slice(FIXED_COLUMNS).map(_column)
	return lines.slice(1).map(func(line):
		var cells: PackedStringArray = line.split(",")
		var values := {}
		for i in columns.size():
			var column: Dictionary = columns[i]
			values[column.id] = values.get(column.id, {}).merged({column.mode: float(cells[FIXED_COLUMNS + i])})
		return {"label": cells[0], "key": cells[1], "fp": cells[2], "values": values})


## Clear odds of stage checks replayed over several seeds: rows [{label, key, fp, odds: {seeds, wins}}].
static func odds_csv(rows: Array) -> String:
	var lines := ["이름,key,fp,시드,클리어"]
	for row in rows:
		lines.append("%s,%s,%s,%d,%d" % [row.label, row.key, row.fp, int(row.odds.seeds), int(row.odds.wins)])
	return "\n".join(lines) + "\n"


static func parse_odds(text: String) -> Array:
	var lines := Array(text.trim_prefix(UTF8_BOM).strip_edges().split("\n")).filter(func(line): return line != "")
	return lines.slice(1).map(func(line):
		var cells: PackedStringArray = line.split(",")
		return {"label": cells[0], "key": cells[1], "fp": cells[2], "odds": {"seeds": int(cells[3]), "wins": int(cells[4])}})


static func demand_csv(demand: Array) -> String:
	var lines := ["구간,스폰,정리,적 수,대형,요구 DPS"]
	for d in demand:
		lines.append("%d,%d,%d,%d,%d,%.1f" % [d.segment, roundi(float(d.spawn)), roundi(float(d.clear)), d.count, d.big, float(d.dps)])
	return "\n".join(lines) + "\n"


## A hash of everything a measurement of `kinds` depends on in config and bench.
static func fingerprint(cfg: Dictionary, bench: Dictionary, kinds: Array) -> String:
	var inputs := {
		"kinds": kinds.map(func(kind): return cfg.slot.towers[kind]),
		"shared": [cfg.muzzle, cfg.abilities, cfg.enemies, cfg.orbit, cfg.towers, cfg.slot.fusion, cfg.stages, cfg.get("spawn_group", {})],
		"bench": [bench.seconds, bench.scenarios, bench.get("sweep_marks", []), bench.get("stage_orbit_caps", [])],
	}
	return JSON.stringify(_numbers_only(inputs)).md5_text().substr(0, 8)


## `value` without display-only keys (name, desc, …), so rewording a description keeps measurements fresh.
static func _numbers_only(value: Variant) -> Variant:
	if value is Dictionary:
		var kept := {}
		for key in value:
			if not key in DISPLAY_KEYS:
				kept[key] = _numbers_only(value[key])
		return kept
	if value is Array:
		return value.map(_numbers_only)
	return value


## "scattered ∞" → {id: "scattered", mode: "endless"}.
static func _column(name: String) -> Dictionary:
	var parts := name.rsplit(" ", true, 1)
	var known := MODE_NAMES.values().find(parts[1])
	return {"id": parts[0], "mode": MODE_NAMES.keys()[known] if known >= 0 else parts[1]}
