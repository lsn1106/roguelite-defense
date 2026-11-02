extends RefCounted
## Meta progression: node costs and purchases, config overlay, run harvest, save file.

const TREE_PATH := "res://data/meta_tree.json"
const SAVE_PATH := "user://test_save.json"

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_costs_and_buying()
	_test_apply_overlay()
	_test_harvest()
	_test_after_run()
	_test_save_roundtrip()
	_test_real_tree()


func _tree() -> Dictionary:
	return {"nodes": [
		{"id": "dmg", "max_level": 3, "base_cost": 10, "cost_growth": 2.0,
			"effect": {"op": "mult", "paths": ["hero.damage"], "value": 1.5}},
		{"id": "cap", "max_level": 2, "base_cost": 5, "cost_growth": 1.0,
			"effect": {"op": "add", "paths": ["orbit_cap"], "value": 10}},
		{"id": "early", "max_level": 3, "base_cost": 1, "cost_growth": 1.0,
			"effect": {"op": "add", "paths": ["tower_install_segment"], "value": -1, "min": 0}},
		{"id": "laser", "max_level": 1, "base_cost": 7, "cost_growth": 1.0,
			"effect": {"op": "set", "paths": ["abilities.laser.locked"], "value": false}},
		{"id": "beam", "max_level": 1, "base_cost": 1, "cost_growth": 1.0, "requires": "laser",
			"effect": {"op": "add", "paths": ["orbit_cap"], "value": 1}},
	]}


func _cfg() -> Dictionary:
	return {"hero": {"damage": 4.0}, "orbit_cap": 100, "tower_install_segment": 2, "abilities": {"laser": {"locked": true}}}


func _test_costs_and_buying() -> void:
	var tree := _tree()
	var node := MetaTree.node(tree, "dmg")
	t.check(MetaTree.cost(node, 0) == 10 and MetaTree.cost(node, 2) == 40, "cost grows geometrically per level")
	var meta := MetaState.initial().merged({"shards": 25}, true)
	t.check(MetaTree.can_buy(meta, tree, "dmg"), "affordable node can be bought")
	var bought := MetaTree.buy(meta, tree, "dmg")
	t.check(bought.shards == 15 and MetaState.level(bought, "dmg") == 1, "buying spends shards and raises the level")
	t.check(meta.shards == 25 and MetaState.level(meta, "dmg") == 0, "buy returns a new state")
	t.check(not MetaTree.can_buy(bought, tree, "dmg"), "cannot buy without enough shards (next level costs 20)")
	var rich := MetaState.initial().merged({"shards": 999}, true)
	rich = MetaTree.buy(rich, tree, "laser")
	t.check(not MetaTree.can_buy(rich, tree, "laser"), "cannot buy past max level")
	t.check(not MetaTree.can_buy(rich, tree, "missing"), "unknown node cannot be bought")
	var fresh := MetaState.initial().merged({"shards": 999}, true)
	t.check(not MetaTree.can_buy(fresh, tree, "beam") and not MetaTree.is_available(fresh, tree, MetaTree.node(tree, "beam")), "node needs its requirement first")
	t.check(MetaTree.can_buy(rich, tree, "beam"), "requirement met -> node can be bought")


func _test_apply_overlay() -> void:
	var tree := _tree()
	var cfg := _cfg()
	var meta := MetaState.initial().merged({"levels": {"dmg": 2, "cap": 1, "early": 3, "laser": 1}}, true)
	var applied := MetaTree.apply(cfg, tree, meta)
	t.check(is_equal_approx(applied.hero.damage, 4.0 * 1.5 * 1.5), "mult compounds per level")
	t.check(applied.orbit_cap == 110, "add stacks per level")
	t.check(applied.tower_install_segment == 0, "add respects its minimum")
	t.check(applied.abilities.laser.locked == false, "set unlocks")
	t.check(cfg.hero.damage == 4.0 and cfg.abilities.laser.locked, "apply leaves the base config untouched")
	t.check(MetaTree.apply(cfg, tree, MetaState.initial()) == cfg, "no levels -> same config")


func _test_harvest() -> void:
	var cfg := {"shards": {"per_xp": 2.0, "cursor_bonus": 0.5, "gain_mult": 1.0}, "gold": {"per_xp": 1.5, "start": 4},
		"chest": {"shards": 10.0}}
	var stage := {"reward_mult": 3.0, "clear_bonus": 50}
	var harvest := RunHarvest.new(cfg, stage)
	t.check(harvest.gold == 4.0 and harvest.shards == 0.0, "harvest starts with the starting gold")
	t.check(harvest.shards_for_kill(3, false) == 18.0, "kill shards = xp * per_xp * gain * stage reward")
	t.check(harvest.shards_for_kill(3, true) == 27.0, "cursor kill adds the bonus")
	var enemy := EnemyFactory.create("normal", {"hp": 1.0, "speed": 0.0, "radius": 8.0, "color": "#ffffff", "xp": 2}, Orbit.new(300.0, 160.0))
	enemy.killed_by_cursor = true
	harvest.on_kill(enemy)
	t.check(harvest.kills == 1 and harvest.shards == 18.0 and harvest.gold == 7.0, "on_kill adds shards, gold and the kill")
	t.check(harvest.on_chest() == 30.0 and harvest.shards == 48.0, "chest pays chest shards * stage reward")
	harvest.on_clear()
	t.check(harvest.shards == 98.0, "clear adds the stage bonus")
	t.check(not harvest.spend(100.0) and harvest.gold == 7.0, "cannot spend more gold than held")
	t.check(harvest.spend(5.0) and harvest.gold == 2.0, "spend deducts gold")
func _test_after_run() -> void:
	var meta := MetaState.initial()
	var after := MetaState.after_run(meta, {"shards": 42.7, "stage": 0, "segment": 4, "cleared": false})
	t.check(after.shards == 42 and after.runs == 1 and MetaState.best_segment(after, 0) == 4, "run result adds floored shards and records best")
	t.check(MetaState.unlocked_stages(after, 3) == 1, "only the first stage is open before any clear")
	var cleared := MetaState.after_run(after, {"shards": 1.0, "stage": 0, "segment": 6, "cleared": true})
	t.check(MetaState.clears(cleared, 0) == 1 and MetaState.unlocked_stages(cleared, 3) == 2, "clearing a stage opens the next")
	var worse := MetaState.after_run(cleared, {"shards": 0.0, "stage": 0, "segment": 2, "cleared": false})
	t.check(MetaState.best_segment(worse, 0) == 6, "best keeps the maximum")
	var all_clear := cleared.merged({"stage_clears": {"0": 1, "1": 2, "2": 1}}, true)
	t.check(MetaState.unlocked_stages(all_clear, 3) == 3, "unlocked stages are capped by the stage count")
	t.check(meta.runs == 0, "after_run returns a new state")

func _test_save_roundtrip() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	t.check(SaveStore.load_meta(SAVE_PATH) == MetaState.initial(), "missing save gives a fresh state")
	var meta := MetaState.initial().merged({"shards": 12, "levels": {"dmg": 2}, "runs": 3}, true)
	t.check(SaveStore.save_meta(SAVE_PATH, meta), "save succeeds")
	var loaded := SaveStore.load_meta(SAVE_PATH)
	t.check(loaded.shards == 12 and MetaState.level(loaded, "dmg") == 2 and loaded.runs == 3, "save round-trips")
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	file.store_string("{not json")
	file.close()
	t.check(SaveStore.load_meta(SAVE_PATH) == MetaState.initial(), "corrupt save falls back to a fresh state")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func _test_real_tree() -> void:
	var tree := MetaTree.load_tree(TREE_PATH)
	t.check(tree.nodes.size() >= 10, "tree has its nodes (got %d)" % tree.nodes.size())
	var cfg: Dictionary = t.load_config()
	var maxed := {}
	for node in tree.nodes:
		maxed[node.id] = int(node.max_level)
		if node.has("requires"):
			t.check(not MetaTree.node(tree, node.requires).is_empty(), "%s requires an existing node" % node.id)
	var applied := MetaTree.apply(cfg, tree, MetaState.initial().merged({"levels": maxed}, true))
	for node in tree.nodes:
		for path in node.effect.paths:
			t.check(MetaTree.get_path_value(cfg, path) != null, "%s: path %s exists in config" % [node.id, path])
			t.check(MetaTree.get_path_value(applied, path) != MetaTree.get_path_value(cfg, path), "%s changes %s at max level" % [node.id, path])
	t.check(int(applied.muzzle.count) <= int(cfg.muzzle.max) and int(applied.muzzle.count) <= cfg.muzzle.loadout.size(), "muzzle nodes stay within the cap and the loadout")
	t.check(MetaTree.node(tree, "build_tower").is_empty(), "the tower is not bought in the 성도 (installed in-stage)")
	t.check(tree.nodes.filter(func(n): return "muzzle.unlocked" in n.effect.paths).size() == 3, "three muzzle unlock nodes")
	var first_buys: Array = tree.nodes.filter(func(n): return not n.has("requires") and MetaTree.cost(n, 0) <= 15)
	t.check(not first_buys.is_empty(), "a first-run harvest can buy something")
