extends SceneTree
## Measures DPS into plan/reports/ csvs (DpsStore), one per group: dps_<kind>.csv for every stage's towers
## at each level (techs from the tech level), dps_combos.csv for the listed top-level tech pairs,
## dps_stage<N>.csv for each stage's segment demand and dps_stage<N>_checks.csv for its bench.stage_checks
## (combos meant to clear it, and each top-level tech filling its slots, meant to fail) replayed on it; with
## DPS_ODDS=<n>, dps_stage<N>_odds.csv too: each check replayed with seeds 1..n and how many cleared.
## Then renders the pages from the csvs (DpsReport: dps_<kind>.html with its combos, dps_stage<N>.html),
## marking rows measured with an older config. ∞ = enemies never die, 기본 = their config hp (killed ones are replaced).
## Usage: Godot --headless --path . --script res://tools/dps_bench.gd
##   DPS_ONLY=gun,combos measures only those groups (tower kinds, "combos", "stages"); DPS_ONLY=report only renders.
##   DPS_ODDS=5 also replays each stage check with 5 seeds (with "stages") and keeps its clear odds.

const BENCH_PATH := "res://data/dps_bench.json"
const META_TREE_PATH := "res://data/meta_tree.json"
const REPORT_DIR := "res://plan/reports"
const COMBOS := "combos"
const STAGES := "stages"
const STAGE_MODES := ["rate", "left", "over", "dps", "won", "time"]
const REPORT_ONLY := "report"
const LAYOUT_BAND_MIN := 0.45  # band edge drawn for layouts that do not state one
const WIN_SAMPLES := 20000  # grids sampled for the mean wins per nudge


func _initialize() -> void:
	if root.get_node_or_null("Config") == null:
		var config_node: Node = load("res://scripts/autoload/config.gd").new()
		config_node.name = "Config"
		root.add_child(config_node)
	await process_frame
	var cfg: Dictionary = root.get_node("Config").data
	var bench := DpsBench.load_bench(BENCH_PATH)
	var kinds := _stage_towers(cfg)
	var wanted = _wanted(kinds + [COMBOS, STAGES])
	if bench.is_empty() or wanted == null:
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(REPORT_DIR))
	var ok := true
	for kind in kinds.filter(func(k): return k in wanted):
		ok = ok and _write(DpsStore.file(kind), DpsStore.UTF8_BOM + DpsStore.rows_csv(bench.scenarios, _tower_rows(cfg, bench, kind)))
	if COMBOS in wanted:
		ok = ok and _write(DpsStore.file(COMBOS), DpsStore.UTF8_BOM + DpsStore.rows_csv(bench.scenarios, _combo_rows(cfg, bench)))
	if STAGES in wanted:
		for i in _checked_stages(cfg, bench):
			ok = ok and _write(_checks_file(i), DpsStore.UTF8_BOM + DpsStore.rows_csv([_stage_scenario(i)], _check_rows(cfg, bench, i)))
			if _odds_seeds() > 1:
				ok = ok and _write(_odds_file(i), DpsStore.UTF8_BOM + DpsStore.odds_csv(_odds_rows(cfg, bench, i, _odds_seeds())))
	var stages: Array = range(cfg.stages.size()).map(func(i): return _stage(cfg, i))
	for stage in stages:
		ok = ok and _write(DpsStore.file("stage%d" % stage.number), DpsStore.UTF8_BOM + DpsStore.demand_csv(stage.demand))
	ok = ok and _render(cfg, bench, kinds, stages)
	print("wrote %s" % ProjectSettings.globalize_path(REPORT_DIR) if ok else "dps bench: could not write the report")
	quit(0 if ok else 1)


## Every stage's towers, in stage order, each once.
func _stage_towers(cfg: Dictionary) -> Array:
	var kinds: Array = []
	for stage: Dictionary in cfg.stages:
		kinds += stage.towers.filter(func(k): return not k in kinds)
	return kinds


## Groups to measure from DPS_ONLY (all when unset, none for "report"); null on an unknown group.
func _wanted(groups: Array):
	var only := OS.get_environment("DPS_ONLY")
	if only == "":
		return groups
	var asked := Array(only.split(",")).map(func(g): return g.strip_edges())
	var unknown := asked.filter(func(g): return g != REPORT_ONLY and not g in groups)
	if not unknown.is_empty():
		push_error("dps bench: unknown DPS_ONLY %s (groups: %s, %s)" % [unknown, ", ".join(groups), REPORT_ONLY])
		return null
	return asked.filter(func(g): return g != REPORT_ONLY)


## `kind` at Lv1..max, and each of its techs from the tech level up.
func _tower_rows(cfg: Dictionary, bench: Dictionary, kind: String) -> Array:
	var fusion: Dictionary = cfg.slot.fusion
	var top := TowerFusion.max_level(fusion.xp_levels)
	var specs: Array = range(1, top + 1).map(func(level): return {"kind": kind, "level": level})
	for tech in cfg.slot.towers[kind].get("techs", {}):
		specs += range(int(fusion.tech_level), top + 1).map(func(level): return {"kind": kind, "level": level, "tech": tech})
	var fp := DpsStore.fingerprint(cfg, bench, [kind])
	return specs.map(func(spec): return {"label": _label(cfg, [spec]), "key": _key(spec), "fp": fp, "values": _measure(cfg, bench, [spec])})


## The combos listed in data/dps_bench.json (top-level techs fired together), plus each dealer of a dealer
## pair doubled (what a dealer pair is compared with; see DpsReport.combo_reference).
func _combo_rows(cfg: Dictionary, bench: Dictionary) -> Array:
	var groups := _pairs(cfg, bench)
	for pair in _pairs(cfg, bench).filter(func(p): return p.all(func(spec): return _role(cfg, spec) == "dealer")):
		for spec in pair:
			if not groups.any(func(g): return _combo_key(g) == _combo_key([spec, spec])):
				groups.append([spec, spec])
	return groups.map(func(group): return {"label": _combo_name(cfg, group), "key": _combo_key(group),
		"fp": DpsStore.fingerprint(cfg, bench, _kinds(group)), "values": _measure(cfg, bench, group)})


## Stages bench.stage_checks lists (one entry per stage, in order).
func _checked_stages(cfg: Dictionary, bench: Dictionary) -> Array:
	return range(mini(cfg.stages.size(), bench.get("stage_checks", []).size()))


## Stage `stage`'s checks, each replayed on it: {intent: "win" | "lose", group}.
func _check_rows(cfg: Dictionary, bench: Dictionary, stage: int) -> Array:
	return _check_groups(cfg, bench, stage).map(func(check): return {"label": _check_name(cfg, check.group), "key": _check_key(check),
		"fp": DpsStore.fingerprint(cfg, bench, _kinds(check.group)), "values": {_stage_scenario(stage).id: _replay(cfg, bench, check.group, stage)}})


## The combos meant to clear stage `stage` (its `win`), then every top-level dealer tech of its towers
## filling its `slots` (meant to fail; supports deal too little to be worth a replay), then the combos its
## `lose` lists (meant to fail too, e.g. an earlier stage's winners).
func _check_groups(cfg: Dictionary, bench: Dictionary, stage: int) -> Array:
	var top := TowerFusion.max_level(cfg.slot.fusion.xp_levels)
	var check: Dictionary = bench.stage_checks[stage]
	var specs := func(combo): return combo.map(func(member): return DpsBench.spec(member, top))
	var groups: Array = check.get("win", []).map(func(combo): return {"intent": "win", "group": specs.call(combo)})
	for kind in cfg.stages[stage].towers:
		for tech in cfg.slot.towers[kind].get("techs", {}):
			var spec := {"kind": kind, "level": top, "tech": tech}
			if _role(cfg, spec) != "dealer":
				continue
			groups.append({"intent": "lose", "group": range(int(check.slots)).map(func(_i): return spec)})
	return groups + check.get("lose", []).map(func(combo): return {"intent": "lose", "group": specs.call(combo)})


func _check_key(check: Dictionary) -> String:
	return "%s=%s" % [check.intent, _combo_key(check.group)]


## "저격 + 집속탄", or "저격 ×2" for one tech filling every slot.
func _check_name(cfg: Dictionary, group: Array) -> String:
	if group.size() > 1 and group.all(func(spec): return _combo_key([spec]) == _combo_key([group[0]])):
		return "%s ×%d" % [cfg.slot.towers[group[0].kind].techs[group[0].tech].name, group.size()]
	return _combo_name(cfg, group)


func _checks_file(stage: int) -> String:
	return DpsStore.file("stage%d_checks" % (stage + 1))


func _odds_file(stage: int) -> String:
	return DpsStore.file("stage%d_odds" % (stage + 1))


## Seeds to replay each stage check with for its clear odds (DPS_ODDS); 0 when unset.
func _odds_seeds() -> int:
	return int(OS.get_environment("DPS_ODDS"))


## Stage `stage`'s checks, each replayed with seeds 1..`seeds`: {label, key, fp, odds: {seeds, wins}}.
func _odds_rows(cfg: Dictionary, bench: Dictionary, stage: int, seeds: int) -> Array:
	return _check_groups(cfg, bench, stage).map(func(check):
		var wins := range(1, seeds + 1).filter(func(seed): return float(_replay(cfg, bench, check.group, stage, seed).won) > 0.0).size()
		return {"label": _check_name(cfg, check.group), "key": _check_key(check), "fp": DpsStore.fingerprint(cfg, bench, _kinds(check.group)),
			"odds": {"seeds": seeds, "wins": wins}})


## {slots, win, lose} for stage `stage`'s page from its checks csv ({} when it has none); stale rows marked.
func _checks(cfg: Dictionary, bench: Dictionary, stage: int) -> Dictionary:
	if not stage in _checked_stages(cfg, bench):
		return {}
	var measured := {}
	for row in _read(_checks_file(stage)):
		measured[row.key] = row
	var odds := {}
	for row in _read_odds(_odds_file(stage)):
		odds[row.key] = row
	var id: String = _stage_scenario(stage).id
	var rows := {"win": [], "lose": []}
	for check in _check_groups(cfg, bench, stage).filter(func(c): return measured.has(_check_key(c))):
		var row: Dictionary = measured[_check_key(check)]
		var fp := DpsStore.fingerprint(cfg, bench, _kinds(check.group))
		var shown := {"label": row.label, "values": row.values[id], "stale": row.fp != fp}
		if odds.has(_check_key(check)):
			var kept: Dictionary = odds[_check_key(check)]
			shown["odds"] = kept.odds.merged({"stale": kept.fp != fp})
		rows[check.intent].append(shown)
	return {"slots": int(bench.stage_checks[stage].slots), "win": rows.win, "lose": rows.lose}


## bench.combos ["kind:tech[@type>type]", …] as tower specs at the top level.
func _pairs(cfg: Dictionary, bench: Dictionary) -> Array:
	var top := TowerFusion.max_level(cfg.slot.fusion.xp_levels)
	return bench.get("combos", []).map(func(combo): return combo.map(func(member): return DpsBench.spec(member, top)))


func _role(cfg: Dictionary, spec: Dictionary) -> String:
	var tower: Dictionary = cfg.slot.towers[spec.kind]
	return str(tower.techs[spec.tech].get("concept", tower.get("concept", {})).get("role", "dealer"))


## Members' keys, each with "@type>type" when the combo sets its preferred types.
func _combo_key(pair: Array) -> String:
	return "+".join(pair.map(func(spec): return _key(spec) + ("@" + ">".join(spec.prefer) if spec.has("prefer") else "")))


## "저격 + 집속탄", "산탄(엘리트>대형) + 견인탄" when a member's preferred types are set, "끈끈이 투척 Lv3" below the top level.
func _combo_name(cfg: Dictionary, pair: Array) -> String:
	var top := TowerFusion.max_level(cfg.slot.fusion.xp_levels)
	return " + ".join(pair.map(func(spec):
		var name: String = cfg.slot.towers[spec.kind].techs[spec.tech].name
		var level := " Lv%d" % int(spec.level) if int(spec.level) < top else ""
		return name + level + ("(%s)" % ">".join(spec.prefer.map(func(type): return cfg.enemies[type].name)) if spec.has("prefer") else "")))


## Writes a picture of each layout (where DpsBench.layout puts its enemies) as layout_<id>.svg: {id: file}.
func _layout_pics(cfg: Dictionary, bench: Dictionary) -> Dictionary:
	var pics := {}
	for scenario in bench.scenarios.filter(func(s): return s.has("rows")):
		var swarm := DpsBench.layout(cfg, scenario, false, 1)
		var enemies: Array = range(swarm.size()).map(func(i): return [swarm.enemy_at(i).position.x, swarm.enemy_at(i).position.y, swarm.enemy_at(i).radius])
		var band: Array = scenario.rows[0].get("tracks", [LAYOUT_BAND_MIN, 1.0])
		var file := "layout_%s.svg" % scenario.id
		if _write(file, DpsReport.layout_svg(enemies, float(cfg.orbit.a), float(cfg.orbit.b), float(cfg.slot.towers.gun.range), band)):
			pics[scenario.id] = file
	return pics


## The orbit cap a stage replay runs with: bench.stage_orbit_caps[stage] if listed, else the 성도's best.
func _stage_cap(cfg: Dictionary, bench: Dictionary, stage: int) -> int:
	var caps: Array = bench.get("stage_orbit_caps", [])
	return int(caps[stage]) if stage < caps.size() else _max_orbit_cap(cfg)


## The orbit cap with every 성도 node bought.
func _max_orbit_cap(cfg: Dictionary) -> int:
	var tree := MetaTree.load_tree(META_TREE_PATH)
	return int(MetaTree.apply(cfg, tree, MetaState.initial().merged({"levels": MetaTree.all_owned(tree)}, true)).orbit_cap)


## One column per stage: its last segment replayed through StageRun (DpsBench.measure_stage).
## The csv column of stage `stage`'s replay.
func _stage_scenario(stage: int) -> Dictionary:
	return {"id": "stage%d" % (stage + 1), "modes": STAGE_MODES}


## Stage `stage`'s last segment replayed with `towers` (DpsBench.measure_stage), as it stood at the last of
## bench.sweep_marks seconds into the final sweep.
func _replay(cfg: Dictionary, bench: Dictionary, towers: Array, stage: int, seed := 1) -> Dictionary:
	var mark := float(bench.sweep_marks.back())
	return DpsBench.measure_stage(cfg, towers, stage, _stage_cap(cfg, bench, stage), [mark], seed).marks[mark]


## {scenario id: {endless, base}} for `towers` fired together, each with its own default strategy
func _measure(cfg: Dictionary, bench: Dictionary, towers: Array) -> Dictionary:
	var values := {}
	for scenario in bench.scenarios:
		values[scenario.id] = {
			"endless": DpsBench.measure(cfg, towers, scenario, true, float(bench.seconds)),
			"base": DpsBench.measure(cfg, towers, scenario, false, float(bench.seconds)),
		}
	return values


## Reads the csvs back into report data; rows whose fingerprint no longer matches are stale.
func _render(cfg: Dictionary, bench: Dictionary, kinds: Array, stages: Array) -> bool:
	var tower_kinds: Array = kinds.map(func(kind):
		var fp := DpsStore.fingerprint(cfg, bench, [kind])
		var rows := _read(DpsStore.file(kind)).map(func(row): return _tree_row(cfg, row, fp))
		return {"id": kind, "name": cfg.slot.towers[kind].name, "rows": rows, "concepts": _concepts(cfg.slot.towers[kind]), "strategies": _strategies(cfg, kind), "ranges": _ranges(cfg, kind)})
	var by_key := {}
	for kind in tower_kinds:
		for row in kind.rows:
			by_key[row.key] = row
	var measured := {}
	for row in _read(DpsStore.file(COMBOS)):
		measured[row.key] = row
	var combos: Array = []
	for pair in _pairs(cfg, bench).filter(func(p): return measured.has(_combo_key(p)) and p.all(func(spec): return by_key.has(_key(spec)))):
		var members: Array = pair.map(func(spec): return {"name": cfg.slot.towers[spec.kind].techs[spec.tech].name, "role": _role(cfg, spec),
			"alone": by_key[_key(spec)], "double": measured.get(_combo_key([spec, spec]), {})})
		var singles := DpsReport.combo_reference(members, bench.scenarios)
		var row: Dictionary = measured[_combo_key(pair)]
		var stale: bool = row.fp != DpsStore.fingerprint(cfg, bench, _kinds(pair)) or singles.is_empty()
		var names: Array = pair.map(func(spec): return "%s:%s" % [spec.kind, spec.tech])
		combos.append({"label": "%s (%s)" % [_combo_name(cfg, pair), _label(cfg, pair)], "members": names,
			"values": row.values, "singles": singles, "stale": stale, "synergy": str(bench.get("synergies", {}).get("+".join(names), ""))})
	var pics := _layout_pics(cfg, bench)
	var data := {"scenarios": bench.scenarios.map(func(s): return {"id": s.id, "name": s.name, "desc": s.desc, "modes": s.get("modes", DpsStore.MODES)}.merged({"pic": pics[s.id]} if pics.has(s.id) else {})),
		"kinds": tower_kinds, "combos": combos, "stages": stages, "enemy_names": _enemy_names(cfg), "hp_label": "%d" % int(cfg.enemies[DpsBench.DEFAULT_TYPE].hp)}
	var ok := true
	for kind in tower_kinds:
		ok = ok and _write(DpsReport.tower_file(kind.id), DpsReport.tower_html(data, kind))
	for stage in stages:
		ok = ok and _write(DpsReport.stage_file(stage.number), DpsReport.stage_html(data, stage.merged({"checks": _checks(cfg, bench, int(stage.number) - 1)})))
	var tree := MetaTree.load_tree(META_TREE_PATH)
	ok = ok and not tree.is_empty() and _write(MetaReport.FILE, MetaReport.html(data, tree, cfg))
	return ok


## {tech path: {targeting, prefer}}: the default strategy a tower (and each tech) starts with in a run.
func _strategies(cfg: Dictionary, kind: String) -> Dictionary:
	var paths: Array = [""] + cfg.slot.towers[kind].get("techs", {}).keys()
	var strategies := {}
	for path in paths:
		var spec := {"kind": kind, "level": TowerFusion.max_level(cfg.slot.fusion.xp_levels)}
		var muzzle: Dictionary = DpsBench.build(cfg, [spec.merged({"tech": path}) if path != "" else spec]).muzzles[0]
		strategies[path] = {"targeting": muzzle.targeting, "prefer": muzzle.prefer}
	return strategies


## {tech path: reach class} at the top level: against the gun's and the crusher's range (DpsReport.reach_class).
func _ranges(cfg: Dictionary, kind: String) -> Dictionary:
	var top := TowerFusion.max_level(cfg.slot.fusion.xp_levels)
	var ranges := {}
	for path in [""] + cfg.slot.towers[kind].get("techs", {}).keys():
		var spec := {"kind": kind, "level": top}
		var build := DpsBench.build(cfg, [spec.merged({"tech": path}) if path != "" else spec])
		var stats := TowerBuild.muzzle_stats(build, 0, cfg.towers.gun, cfg.abilities)
		ranges[path] = DpsReport.reach_class(float(stats.range), "homing" in build.muzzles[0].abilities, float(cfg.slot.towers.gun.range), float(cfg.slot.towers.crusher.range))
	return ranges


func _enemy_names(cfg: Dictionary) -> Dictionary:
	var names := {}
	for type in cfg.enemies:
		names[type] = cfg.enemies[type].name
	return names


## {tech path: concept} of a tower: its own for "" and each tech's (the tower's when a tech states none).
func _concepts(tower: Dictionary) -> Dictionary:
	var concepts := {"": tower.get("concept", {})}
	for tech in tower.get("techs", {}):
		concepts[tech] = tower.techs[tech].get("concept", concepts[""])
	return concepts


## A tower csv row with what the report needs: its tech path and level (from the key), group, staleness and
## `spec`, the stats the game computes for that tower from the current config, with its tech details.
func _tree_row(cfg: Dictionary, row: Dictionary, fp: String) -> Dictionary:
	var parts: PackedStringArray = row.key.split(":")
	var spec := {"kind": parts[0], "level": int(parts[1]), "tech": parts[2]}
	var build := DpsBench.build(cfg, [spec])
	var stats := TowerBuild.muzzle_stats(build, 0, cfg.towers.gun, cfg.abilities)
	stats.merge(DpsReport.spec_details(stats, build.muzzles[0].abilities, cfg.abilities, str(build.muzzles[0].get("attack", "shot"))), true)
	return row.merged({"level": int(parts[1]), "path": parts[2], "group": row.label.split(" Lv")[0], "stale": row.fp != fp, "spec": stats}, true)


func _read(name: String) -> Array:
	var path := REPORT_DIR.path_join(name)
	if not FileAccess.file_exists(path):
		push_warning("dps bench: %s not measured yet" % name)
		return []
	return DpsStore.parse_rows(FileAccess.get_file_as_string(path))


## Kept clear odds from `name`, or none (they are only measured on request).
func _read_odds(name: String) -> Array:
	var path := REPORT_DIR.path_join(name)
	return DpsStore.parse_odds(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else []


## kind:level:tech path ("" plain; deeper techs would join with "/").
func _key(spec: Dictionary) -> String:
	return "%s:%d:%s" % [spec.kind, int(spec.get("level", 1)), str(spec.get("tech", ""))]


func _kinds(towers: Array) -> Array:
	var kinds: Array = []
	for spec in towers:
		if not spec.kind in kinds:
			kinds.append(spec.kind)
	return kinds


func _label(cfg: Dictionary, towers: Array) -> String:
	return " + ".join(towers.map(func(spec):
		var tech := str(spec.get("tech", ""))
		var name: String = cfg.slot.towers[spec.kind].techs[tech].name if tech != "" else cfg.slot.towers[spec.kind].name
		return "%s Lv%d" % [name, int(spec.get("level", 1))]))


## A stage's segments: planned enemies, spawn and clear seconds, and their hp per second over the spawn time.
func _stage(cfg: Dictionary, index: int) -> Dictionary:
	var stage: Dictionary = cfg.stages[index]
	var enemies := WavePlanner.stage_enemies(cfg.enemies, stage)
	var planned := WavePlanner.plan(enemies, stage.segments, stage.spawners)
	var demand: Array = []
	for i in planned.size():
		var counts := WavePlanner.merged(planned[i])
		var count := 0
		var hp := 0.0
		for type in counts:
			count += int(counts[type])
			hp += int(counts[type]) * float(enemies[type].hp) * float(stage.hp_mult)
		var spawn := WavePlanner.spawn_seconds(stage, i)
		demand.append({"segment": i + 1, "count": count, "big": int(counts.get("big", 0)), "dps": hp / spawn, "spawn": spawn, "clear": WavePlanner.clear_seconds(stage, i)})
	return {"number": index + 1, "name": stage.name, "cap": int(cfg.orbit_cap), "chart_id": "stage%d" % (index + 1), "demand": demand, "economy": _economy(cfg, stage, planned), "enemies": DpsBench.stage_enemies(cfg, index),
		"spawns": DpsBench.stage_spawns(cfg, index)}


## Expected gold per segment and running totals of spins, wins (nudges included) and shards for a stage
## played to the end (see EconomyForecast).
func _economy(cfg: Dictionary, stage: Dictionary, planned: Array) -> Dictionary:
	var odds: Array = EconomyForecast.winning_sets(cfg).map(func(kinds): return EconomyForecast.spin_odds(cfg, kinds, WIN_SAMPLES, 1).merged({"kinds": kinds.size()}))
	var cost := float(cfg.slot.cost)
	var held := float(cfg.gold.start)
	var golds: Array = []
	var spins: Array = []
	for i in planned.size():
		var gold := EconomyForecast.segment_gold(cfg, WavePlanner.merged(planned[i]))
		held += gold
		golds.append(gold)
		spins.append(floorf(held / cost))
		held -= spins.back() * cost
	var nudges := EconomyForecast.nudges_used(spins, int(cfg.slot.nudges_start), int(cfg.slot.nudges_per_segment))
	var rows: Array = []
	var sums := {"spins": 0.0, "nudges": 0.0, "shards": 0.0}
	var wins: Array = odds.map(func(_o): return 0.0)
	var shards := EconomyForecast.first_run_shards(cfg, stage, planned)
	for i in planned.size():
		sums.spins += spins[i]
		sums.nudges += nudges[i]
		sums.shards += shards[i]
		for k in odds.size():
			wins[k] += spins[i] * odds[k].spin + nudges[i] * odds[k].nudge
		rows.append({"segment": i + 1, "gold": golds[i], "spins": sums.spins, "nudges": sums.nudges, "wins": wins.duplicate(), "shards": sums.shards})
	return {"cost": cost, "start": float(cfg.gold.start), "odds": odds, "rows": rows}


func _write(name: String, text: String) -> bool:
	var path := REPORT_DIR.path_join(name)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("dps bench: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(text)
	return true
