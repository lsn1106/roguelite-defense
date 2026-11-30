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
	_test_next_effect()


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
	var spree := MetaTree.buy_cheapest(MetaState.initial().merged({"shards": 35}, true), tree)
	t.check(MetaState.level(spree, "early") == 3 and MetaState.level(spree, "cap") == 2 and MetaState.level(spree, "beam") == 1, "buy_cheapest buys the cheapest affordable nodes first")
	t.check(MetaState.level(spree, "dmg") == 1 and spree.shards == 4, "and keeps buying until nothing is affordable (1+1+1+5+5+7+1+10 of 35)")
	t.check(MetaTree.buy_cheapest(MetaState.initial(), tree) == MetaState.initial(), "with nothing affordable it buys nothing")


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
	var table := {"nodes": [{"id": "room", "max_level": 3, "base_cost": 1, "cost_growth": 1.0,
		"effect": {"op": "table", "paths": ["orbit_cap"], "values": [25, 60, 150]}}]}
	var at_two := MetaTree.apply(cfg, table, MetaState.initial().merged({"levels": {"room": 2}}, true))
	t.check(int(at_two.orbit_cap) == 60, "table sets the value listed for the level")


func _harvest_cfg() -> Dictionary:
	return {"gold": {"start": 4, "kill_budget": 24, "segment_bonus": 6},
		"shards": {"kill_budget": 4, "segment_bonus": 2, "cursor_bonus": 0.5, "gain_mult": 1.0},
		"enemies": {"normal": {}, "elite": {"bounty": {"gold": 5, "shards": 3}}}}


func _kill(harvest: RunHarvest, by_cursor := false) -> void:
	var enemy := EnemyFactory.create("normal", {"hp": 1.0, "speed": 0.0, "radius": 8.0, "color": "#ffffff"}, Orbit.new(300.0, 160.0))
	enemy.killed_by_cursor = by_cursor
	harvest.on_kill(enemy)


func _test_harvest() -> void:
	var stage := {"reward_mult": 1.0, "clear_bonus": 50}
	var harvest := RunHarvest.new(_harvest_cfg(), stage, 1)
	t.check(harvest.gold == 4.0 and harvest.shards == 0.0, "harvest starts with the starting gold")
	harvest.set_segment_size(24)
	t.check(is_equal_approx(harvest.gold_chance(), 1.0), "kills share the segment's gold budget: 24 gold over 24 enemies")
	_kill(harvest)
	t.check(harvest.kills == 1 and harvest.gold == 5.0, "a kill with chance 1 always drops 1 gold")
	harvest.set_segment_size(2400)
	var gold_before := harvest.gold
	var shards_before := harvest.shards
	for i in 2400:
		_kill(harvest)
	var gold_gain := harvest.gold - gold_before
	var shard_gain := harvest.shards - shards_before
	t.check(gold_gain >= 12.0 and gold_gain <= 40.0, "over a whole segment kills drop about the gold budget (got %d)" % gold_gain)
	t.check(shard_gain >= 1.0 and shard_gain <= 10.0, "and about the shard budget (got %d)" % shard_gain)
	t.check(gold_gain == floorf(gold_gain) and shard_gain == floorf(shard_gain), "drops are whole")
	harvest.set_segment_size(4)
	t.check(is_equal_approx(harvest.shard_chance(true), 1.5), "cursor kills raise the shard chance by the cursor bonus")
	gold_before = harvest.gold
	shards_before = harvest.shards
	harvest.on_segment_clear()
	t.check(harvest.gold - gold_before == 6.0 and harvest.shards - shards_before == 2.0, "clearing a segment pays its gold and shard bonus")
	harvest.set_segment_size(1000000)
	var elite := EnemyFactory.create("elite", {"hp": 1.0, "speed": 0.0, "radius": 8.0, "color": "#ffffff"}, Orbit.new(300.0, 160.0))
	gold_before = harvest.gold
	shards_before = harvest.shards
	harvest.on_kill(elite)
	t.check(harvest.gold - gold_before == 5.0 and harvest.shards - shards_before == 3.0, "a type's bounty pays on top of the kill drops")
	shards_before = harvest.shards
	harvest.on_clear()
	t.check(harvest.shards - shards_before == 50.0, "clear adds the stage bonus")
	var held := harvest.gold
	t.check(not harvest.spend(held + 1.0) and harvest.gold == held, "cannot spend more gold than held")
	t.check(harvest.spend(5.0) and harvest.gold == held - 5.0, "spend deducts gold")
	var a := RunHarvest.new(_harvest_cfg(), stage, 7)
	var b := RunHarvest.new(_harvest_cfg(), stage, 7)
	for h in [a, b]:
		h.set_segment_size(100)
		for i in 100:
			_kill(h)
	t.check(a.gold == b.gold and a.shards == b.shards, "drops are seeded")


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
	var ids: Array = tree.nodes.map(func(n): return n.id)
	t.check(ids == ["start_gold", "orbit_room", "tower_slots", "missile_unlock"], "the 성도 sells start gold, orbit room, tower slots and the missile unlock (got %s)" % str(ids))
	var cfg: Dictionary = t.load_config()
	var maxed := {}
	for node in tree.nodes:
		maxed[node.id] = int(node.max_level)
	var applied := MetaTree.apply(cfg, tree, MetaState.initial().merged({"levels": maxed}, true))
	for node in tree.nodes:
		for path in node.effect.paths:
			t.check(MetaTree.get_path_value(cfg, path) != null, "%s: path %s exists in config" % [node.id, path])
			t.check(MetaTree.get_path_value(applied, path) != MetaTree.get_path_value(cfg, path), "%s changes %s at max level" % [node.id, path])
	var room := MetaTree.node(tree, "orbit_room")
	t.check(int(room.max_level) == 5 and room.effect.values.map(func(v): return int(v)) == [300, 1000, 3000, 10000, 30000], "orbit room has 5 levels, caps 300 up to 30000")
	t.check(bool(cfg.slot.towers.missile.locked) and not bool(applied.slot.towers.missile.locked), "the missile starts locked and the 성도 unlocks it")
	t.check(int(applied.gold.start) > int(cfg.gold.start), "start gold grows")
	t.check(int(cfg.slot.max_towers) == 2 and int(applied.slot.max_towers) > 2, "the run starts with 2 tower slots and the 성도 adds more")


## The 성도 shows what the next level does, read from the node's effect (no numbers in `desc`).
func _test_next_effect() -> void:
	var add := {"max_level": 3, "effect": {"op": "add", "paths": ["gold.start"], "value": 5}}
	var table := {"max_level": 3, "effect": {"op": "table", "paths": ["orbit_cap"], "values": [300, 1000, 3000]}}
	var mult := {"max_level": 2, "effect": {"op": "mult", "paths": ["x"], "value": 1.5}}
	var flag := {"max_level": 1, "effect": {"op": "set", "paths": ["y"], "value": false}}
	t.check(MetaTree.next_effect(add, 0) == "다음 +5" and MetaTree.next_effect(add, 2) == "다음 +5", "add nodes show their step")
	t.check(MetaTree.next_effect(table, 0) == "다음 300" and MetaTree.next_effect(table, 2) == "다음 3000", "table nodes show the next level's value")
	t.check(MetaTree.next_effect(mult, 1) == "다음 ×1.5", "mult nodes show their factor")
	t.check(MetaTree.next_effect(table, 3) == "" and MetaTree.next_effect(flag, 0) == "", "maxed and switch nodes show nothing")
	var tree := MetaTree.load_tree("res://data/meta_tree.json")
	t.check(tree.nodes.all(func(n): return not RegEx.create_from_string("\\d").search(str(n.desc))), "성도 descriptions carry no numbers; values come from the effect")
	var digits := RegEx.create_from_string("\\d")
	var texts: Array = []
	var cfg: Dictionary = t.load_config()
	for section in [cfg.abilities, cfg.enemies, cfg.slot.towers]:
		for id in section:
			texts.append(str(section[id].get("desc", "")) + str(section[id].get("tradeoff", "")))
			for tech in section[id].get("techs", {}).values():
				texts.append(str(tech.get("desc", "")))
	t.check(texts.all(func(text): return digits.search(text) == null), "config descriptions carry no numbers; the values themselves are the source")

