extends SceneTree
## Meta progression simulation on expected shards. Step n: buy 성도 nodes (in tree order) with the shards
## the previous steps earned on average, play stage 1 with the same META_SEEDS seeds (shards only for firsts
## the earlier steps have not claimed), record the clear rate and bank the best run's record and the mean
## shards. One table, one column group per tech combo.
## In a run the bot spins whenever it can, fuses its weakest tower into the strongest of its kind while the
## slot is locked, picks the combo's techs and skips a segment as soon as it may.
## Usage: Godot --headless --path . --script res://tools/meta_sim.gd
##   META_RUNS (steps, default 15), META_SEEDS (runs per step, default 10),
##   META_TECHS (combos split by ";", e.g. "sniper,cluster;buckshot,tractor"), META_VERBOSE (towers per run)

const STEP := 0.1
const MAX_STEPS := 21000  # 35 minutes of game time per run (a stage is ~22)
const TREE_PATH := "res://data/meta_tree.json"
const NO_CURSOR := Vector2(99999, 99999)  # cursor attack is off (ADR-0004)
const STAGE := 0


func _initialize() -> void:
	if root.get_node_or_null("Config") == null:
		var config_node: Node = load("res://scripts/autoload/config.gd").new()
		config_node.name = "Config"
		root.add_child(config_node)
	await process_frame
	var base: Dictionary = root.get_node("Config").data
	var tree := MetaTree.load_tree(TREE_PATH)
	var steps := _env_int("META_RUNS", 15)
	var seeds := _env_int("META_SEEDS", 10)
	var combos := _combos()
	var columns := combos.map(func(combo): return _progress(base, tree, combo, steps, seeds))
	print("판 | " + " | ".join(combos.map(func(c): return "%s: 구간 · 클리어 · 노드" % (",".join(c) if not c.is_empty() else "기본"))))
	for n in steps:
		print("%2d | " % (n + 1) + " | ".join(columns.map(func(rows): return "%4.1f · %3d%% · %d" % [rows[n].segment, rows[n].clear_pct, rows[n].nodes])))
	quit()


## One row per step: mean segment reached, clear %, 성도 levels owned.
func _progress(base: Dictionary, tree: Dictionary, techs: Array, steps: int, seeds: int) -> Array:
	var meta := MetaState.initial()
	var rows: Array = []
	var last := {}
	for n in steps:
		meta = MetaTree.buy_in_order(meta, tree)
		last = _play_seeds(MetaTree.apply(base, tree, meta), techs, seeds, MetaState.claimed(meta, STAGE, base.stages[STAGE].segments.size()))
		last = last.merged({"nodes": _total_levels(meta)})
		rows.append(last)
		meta = MetaState.after_run(meta, last.best.merged({"shards": roundi(last.shards)}, true))
	return rows


## Plays seeds 1..`seeds` (the same every step, so steps differ only by the 성도 and the claimed firsts):
## mean segment, clear %, mean shards and the furthest run's summary (`best`).
func _play_seeds(cfg: Dictionary, techs: Array, seeds: int, claimed: Dictionary) -> Dictionary:
	var segments := 0.0
	var clears := 0
	var shards := 0.0
	var best := {}
	for k in seeds:
		var run := StageRun.new(cfg, STAGE, k + 1, null, claimed)
		var summary := _play(run, techs)
		segments += summary.segment
		clears += 1 if summary.cleared else 0
		shards += float(summary.shards)
		if best.is_empty() or int(summary.segment) > int(best.segment) or summary.cleared:
			best = summary
		if OS.get_environment("META_VERBOSE") != "":
			print("%s seed %d: segment %d %s · %s" % [",".join(techs), k + 1, summary.segment, summary.reason, _towers_text(run)])
	return {"segment": segments / seeds, "clear_pct": roundi(100.0 * clears / seeds), "shards": shards / seeds, "best": best}


func _play(run: StageRun, techs: Array) -> Dictionary:
	var steps := 0
	while not run.is_over() and steps < MAX_STEPS:
		steps += 1
		while run.spin():
			pass
		_fuse(run, techs)
		run.step(STEP, NO_CURSOR)
		run.skip()
	return run.summary()


## While the slot is locked: fuses the lowest-level tower into the highest-level other tower of its kind
## (any kind when it is the only one); then picks a tech for every tower waiting for one.
func _fuse(run: StageRun, techs: Array) -> void:
	while run.is_slot_locked():
		var levels: Array = run.loadout.build.muzzles.map(func(m): return int(m.get("level", 1)))
		var from := levels.find(levels.min())
		var into := _fuse_target(run, from, true)
		if into < 0:
			into = _fuse_target(run, from, false)
		if into < 0 or not run.fuse(from, into):
			break
	for i in run.tower_count():
		if run.needs_tech(i):
			for tech in techs + run.loadout.build.muzzles[i].techs.keys():
				if run.choose_tech(i, tech):
					break


## Highest-level tower `from` can fuse into (`same_kind`: only towers of its kind).
func _fuse_target(run: StageRun, from: int, same_kind: bool) -> int:
	var muzzles: Array = run.loadout.build.muzzles
	var best := -1
	for i in muzzles.size():
		if same_kind and muzzles[i].get("kind", "") != muzzles[from].get("kind", ""):
			continue
		if i != from and TowerFusion.can_fuse(run.loadout.build, from, i, run.cfg.slot.fusion) and (best < 0 or int(muzzles[i].level) > int(muzzles[best].level)):
			best = i
	return best


## META_TECHS split by ";" into combos; one default combo (first listed techs) when unset.
func _combos() -> Array:
	var wanted := OS.get_environment("META_TECHS")
	if wanted == "":
		return [[]]
	return Array(wanted.split(";")).map(func(combo): return Array(combo.split(",")))


func _towers_text(run: StageRun) -> String:
	return ", ".join(run.loadout.build.muzzles.map(func(m): return "%s Lv%d %s" % [m.get("kind", "?"), int(m.get("level", 1)), m.get("tech", "")]))


func _total_levels(meta: Dictionary) -> int:
	var total := 0
	for id in meta.levels:
		total += int(meta.levels[id])
	return total


func _env_int(key: String, fallback: int) -> int:
	var value := OS.get_environment(key)
	return int(value) if value != "" else fallback
