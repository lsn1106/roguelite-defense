extends SceneTree
## Meta progression simulation: a bot plays the highest unlocked stage, banks shards, buys the cheapest
## affordable 성도 nodes, and plays again. Prints per-run stage, progress and cumulative play time.
## In-stage, the bot installs the tower / next muzzle as soon as it has the gold.
## The cursor chases like balance_sim but moves at CURSOR_SPEED px/s instead of teleporting.
## Usage: Godot --headless --path . --script res://tools/meta_sim.gd   (META_SEEDS, META_RUNS env to override)

const STEP := 0.1
const MAX_STEPS := 18000  # 30 minutes of game time per run
const CURSOR_SPEED := 1200.0
const TREE_PATH := "res://data/meta_tree.json"

var _rng := RandomNumberGenerator.new()
var _tower_at := 0.0  # run time when the tower was installed in the last run (run length if never)


func _initialize() -> void:
	if root.get_node_or_null("Config") == null:
		var config_node: Node = load("res://scripts/autoload/config.gd").new()
		config_node.name = "Config"
		root.add_child(config_node)
	await process_frame
	var tree := MetaTree.load_tree(TREE_PATH)
	var seeds := int(OS.get_environment("META_SEEDS")) if OS.get_environment("META_SEEDS") != "" else 3
	var runs := int(OS.get_environment("META_RUNS")) if OS.get_environment("META_RUNS") != "" else 25
	var rows: Array = []
	for s in seeds:
		rows.append(_campaign(tree, s, runs))
	print("run | stage | segment | run sec | total min | kills | shards | nodes | tower at | cleared   (mean over %d seeds)" % seeds)
	for r in runs:
		var mean := func(key): return rows.map(func(c): return float(c[r][key])).reduce(func(a, b): return a + b, 0.0) / seeds
		print("%3d | %5.1f | %7.1f | %7.0f | %9.1f | %5.0f | %6d | %5.1f | %7.0fs | %d/%d" % [
			r + 1, mean.call("stage") + 1.0, mean.call("segment"), mean.call("run_sec"), mean.call("total_min"),
			mean.call("kills"), roundi(mean.call("shards")), mean.call("nodes"), mean.call("tower_at"),
			rows.filter(func(c): return c[r].cleared).size(), seeds,
		])
	quit()


func _campaign(tree: Dictionary, campaign_seed: int, runs: int) -> Array:
	_rng.seed = campaign_seed
	var meta := MetaState.initial()
	var total_min := 0.0
	var history: Array = []
	var base: Dictionary = root.get_node("Config").data
	for r in runs:
		var stage := MetaState.unlocked_stages(meta, base.stages.size()) - 1
		var stage_run := StageRun.new(MetaTree.apply(base, tree, meta), stage, campaign_seed * 1000 + r + 1)
		var summary := _play(stage_run)
		var kills: int = stage_run.harvest.kills
		var tower_at: float = _tower_at
		meta = MetaState.after_run(meta, summary)
		meta = _shop(meta, tree)
		total_min += summary.run_time / 60.0
		history.append({
			"stage": summary.stage, "segment": summary.segment, "run_sec": summary.run_time, "total_min": total_min,
			"kills": kills, "tower_at": tower_at, "shards": floori(summary.shards), "nodes": _total_levels(meta), "cleared": summary.cleared,
		})
	return history


func _play(run: StageRun) -> Dictionary:
	var cursor := Vector2.ZERO
	var steps := 0
	_tower_at = -1.0
	while not run.is_over() and steps < MAX_STEPS:
		steps += 1
		if run.cards.needs_muzzle():
			var eligible := run.cards.eligible_muzzles(run.loadout, run.cfg)
			run.choose_muzzle(eligible[_rng.randi_range(0, eligible.size() - 1)])
		elif run.cards.is_open():
			run.choose_card(_rng.randi_range(0, run.cards.offered.size() - 1))
		else:
			run.install_next()
			if _tower_at < 0.0 and run.loadout.tower_ready:
				_tower_at = run.run_time
			cursor = SimBot.approach(cursor, SimBot.chase_target(run), CURSOR_SPEED * STEP)
			run.step(STEP, cursor)
	if _tower_at < 0.0:
		_tower_at = run.run_time
	return run.summary()


## Buys the cheapest affordable node until nothing is affordable.
func _shop(meta: Dictionary, tree: Dictionary) -> Dictionary:
	var current := meta
	while true:
		var best := ""
		var best_cost := 0
		for entry in tree.nodes:
			if MetaTree.can_buy(current, tree, entry.id):
				var price := MetaTree.cost(entry, MetaState.level(current, entry.id))
				if best == "" or price < best_cost:
					best = entry.id
					best_cost = price
		if best == "":
			return current
		current = MetaTree.buy(current, tree, best)
	return current


func _total_levels(meta: Dictionary) -> int:
	var total := 0
	for id in meta.levels:
		total += int(meta.levels[id])
	return total
