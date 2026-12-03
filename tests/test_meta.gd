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


## root - a - b, root - c (c is pricey to apply); links go both ways. Each node has its own cost.
func _tree() -> Dictionary:
	return {"root": "root", "nodes": [
		{"id": "root", "pos": [0, 0], "links": ["a", "c"]},
		{"id": "a", "cost": 10, "pos": [1, 0], "links": ["b"], "effect": {"op": "mult", "paths": ["hero.damage"], "value": 1.5}},
		{"id": "b", "cost": 20, "pos": [2, 0], "links": [], "effect": {"op": "add", "paths": ["orbit_cap"], "value": 10}},
		{"id": "c", "cost": 5, "pos": [0, 1], "links": [], "effect": {"op": "set", "paths": ["abilities.laser.locked"], "value": false}},
	]}


func _cfg() -> Dictionary:
	return {"hero": {"damage": 4.0}, "orbit_cap": 100, "tower_install_segment": 2, "abilities": {"laser": {"locked": true}}}


func _rich(levels := {}) -> Dictionary:
	return MetaState.initial().merged({"shards": 999, "levels": levels}, true)


func _test_costs_and_buying() -> void:
	var tree := _tree()
	t.check(MetaTree.cost(tree, "a") == 10 and MetaTree.cost(tree, "b") == 20 and MetaTree.cost(tree, "c") == 5, "each node has its own fixed cost")
	t.check(MetaTree.cost(tree, "root") == 0 and MetaTree.cost(tree, "missing") == 0, "the root and unknown nodes cost nothing")
	t.check(MetaTree.is_owned(MetaState.initial(), tree, "root"), "the root is owned from the start")
	t.check(MetaTree.can_buy(_rich(), tree, "a") and MetaTree.can_buy(_rich(), tree, "c"), "nodes linked to the root can be bought")
	t.check(not MetaTree.can_buy(_rich(), tree, "b"), "a node needs an owned neighbour")
	t.check(MetaTree.can_buy(_rich({"a": 1}), tree, "b"), "links work both ways: owning a opens b")
	t.check(not MetaTree.can_buy(_rich(), tree, "root") and not MetaTree.can_buy(_rich({"a": 1}), tree, "a"), "the root and owned nodes cannot be bought")
	t.check(not MetaTree.can_buy(_rich(), tree, "missing"), "unknown node cannot be bought")
	var meta := MetaState.initial().merged({"shards": 12}, true)
	var bought := MetaTree.buy(meta, tree, "a")
	t.check(bought.shards == 2 and MetaTree.is_owned(bought, tree, "a"), "buying spends the node's cost and owns the node")
	t.check(meta.shards == 12 and not MetaTree.is_owned(meta, tree, "a"), "buy returns a new state")
	t.check(not MetaTree.can_buy(bought, tree, "c"), "cannot buy without enough shards (c costs 5)")
	var after_a := MetaTree.buy(_rich(), tree, "a")
	t.check(MetaTree.buy(after_a, tree, "c").shards == after_a.shards - 5, "the cost does not grow with owned nodes")
	var spree := MetaTree.buy_in_order(MetaState.initial().merged({"shards": 30}, true), tree)
	t.check(MetaTree.is_owned(spree, tree, "a") and MetaTree.is_owned(spree, tree, "b") and not MetaTree.is_owned(spree, tree, "c") and spree.shards == 0, "buy_in_order buys open nodes in tree order until nothing is affordable")
	t.check(MetaTree.buy_in_order(MetaState.initial(), tree) == MetaState.initial(), "with nothing affordable it buys nothing")
	t.check(MetaTree.total_cost(tree) == 35, "total_cost sums every node's cost")
	t.check(MetaTree.can_refund(_rich({"a": 1, "gone": 3}), tree, "a"), "ids no longer in the tree (old saves) are ignored")
	_test_refund(tree)
	_test_visibility(tree)
	_test_prerequisites()


## root - a - d, root - c - d, a - c: d comes after both a and c, so it needs both (AND). a and c are both one
## link from the root, so the a - c link makes neither the other's prerequisite.
func _test_prerequisites() -> void:
	var tree := {"root": "root", "nodes": [
		{"id": "root", "pos": [0, 0], "links": ["a", "c"]},
		{"id": "a", "cost": 1, "pos": [1, -1], "links": ["d", "c"]},
		{"id": "c", "cost": 1, "pos": [1, 1], "links": ["d"]},
		{"id": "d", "cost": 1, "pos": [2, 0], "links": []},
	]}
	t.check(MetaTree.prerequisites(tree, "d") == ["a", "c"] and MetaTree.prerequisites(tree, "a") == ["root"], "a node's prerequisites are its neighbours one link closer to the root")
	t.check(not MetaTree.can_buy(_rich({"a": 1}), tree, "d") and MetaTree.can_buy(_rich({"a": 1, "c": 1}), tree, "d"), "a node needs every prerequisite owned (AND)")
	t.check(MetaTree.is_visible(_rich({"a": 1}), tree, "d") and not MetaTree.is_available(_rich({"a": 1}), tree, "d"), "with one prerequisite owned the node shows but stays locked")
	t.check(MetaTree.can_buy(_rich(), tree, "c") and MetaTree.can_buy(_rich({"a": 1}), tree, "c"), "a link between nodes the same distance from the root is not a prerequisite")
	var gated := tree.merged({"nodes": tree.nodes.map(func(n): return n.merged({"clear_stage": 1}, true) if n.id == "c" else n)}, true)
	t.check(MetaTree.is_visible(_rich(), gated, "c") and not MetaTree.can_buy(_rich(), gated, "c"), "a node needing a stage clear shows but cannot be bought before it")
	var cleared := _rich().merged({"stage_clears": {"0": 1}}, true)
	t.check(MetaTree.can_buy(cleared, gated, "c"), "once that stage is cleared it can be bought")
	var all := _rich({"a": 1, "c": 1, "d": 1})
	t.check(not MetaTree.can_refund(all, tree, "a") and not MetaTree.can_refund(all, tree, "c") and MetaTree.can_refund(all, tree, "d"), "a prerequisite of an owned node cannot be refunded")


## Refund gives back the node's cost, and only when no owned node needs it as a prerequisite.
func _test_refund(tree: Dictionary) -> void:
	var ab := MetaTree.buy(MetaTree.buy(_rich(), tree, "a"), tree, "b")
	t.check(not MetaTree.can_refund(ab, tree, "a"), "a node holding up another owned node cannot be refunded")
	t.check(MetaTree.can_refund(ab, tree, "b"), "an end node can be refunded")
	t.check(not MetaTree.can_refund(ab, tree, "root") and not MetaTree.can_refund(ab, tree, "c"), "the root and unowned nodes cannot be refunded")
	t.check(MetaTree.refund(ab, tree, "b").shards == int(ab.shards) + 20, "refund gives back the node's cost")
	var back := MetaTree.refund(MetaTree.refund(ab, tree, "b"), tree, "a")
	t.check(back.shards == 999 and back.levels.is_empty(), "refunding everything restores the shards")
	t.check(MetaTree.is_owned(ab, tree, "b"), "refund returns a new state")


## Owned nodes and their neighbours show; the rest stay hidden until the reveal toggle.
func _test_visibility(tree: Dictionary) -> void:
	var fresh := MetaState.initial()
	t.check(MetaTree.is_visible(fresh, tree, "root") and MetaTree.is_visible(fresh, tree, "a"), "owned nodes and their neighbours are visible")
	t.check(not MetaTree.is_visible(fresh, tree, "b"), "nodes further out are hidden")
	t.check(MetaTree.is_visible(_rich({"a": 1}), tree, "b"), "owning a node reveals its neighbours")
	t.check(MetaTree.neighbors(tree, "b") == ["a"], "neighbours include links declared on the other node")


func _test_apply_overlay() -> void:
	var tree := _tree()
	var cfg := _cfg()
	var applied := MetaTree.apply(cfg, tree, _rich({"a": 1, "b": 1, "c": 1}))
	t.check(is_equal_approx(applied.hero.damage, 4.0 * 1.5), "mult multiplies")
	t.check(applied.orbit_cap == 110, "add adds")
	t.check(applied.abilities.laser.locked == false, "set unlocks")
	t.check(cfg.hero.damage == 4.0 and cfg.abilities.laser.locked, "apply leaves the base config untouched")
	t.check(MetaTree.apply(cfg, tree, MetaState.initial()) == cfg, "no nodes -> same config")
	var steps := {"root": "root", "nodes": [
		{"id": "root", "pos": [0, 0], "links": ["low", "high"]},
		{"id": "high", "pos": [1, 0], "links": [], "effect": {"op": "max", "paths": ["orbit_cap"], "value": 300}},
		{"id": "low", "pos": [2, 0], "links": [], "effect": {"op": "max", "paths": ["orbit_cap"], "value": 150}},
		{"id": "add", "pos": [3, 0], "links": ["root"], "effect": {"op": "add", "paths": ["tower_install_segment"], "value": -5, "min": 0}},
	]}
	var both := MetaTree.apply(cfg, steps, _rich({"low": 1, "high": 1, "add": 1}))
	t.check(int(both.orbit_cap) == 300, "max keeps the larger value, whatever the node order")
	t.check(int(both.tower_install_segment) == 0, "add respects its minimum")


func _harvest_cfg() -> Dictionary:
	return {"gold": {"start": 4, "kill_budget": 24, "segment_bonus": 6},
		"enemies": {"normal": {}, "elite": {"bounty": {"gold": 5}, "first_kill_shards": 3}}}


func _harvest_stage() -> Dictionary:
	return {"clear_bonus": 50, "segments": [{"shards": 4}, {"shards": 6}, {}]}


func _kill(harvest: RunHarvest, type := "normal") -> void:
	harvest.on_kill(EnemyFactory.create(type, {"hp": 1.0, "speed": 0.0, "radius": 8.0, "color": "#ffffff"}, Orbit.new(300.0, 160.0)))


## Gold drops from kills; shards come only from firsts: passing a segment, killing an enemy type
## (first_kill_shards) and clearing the stage, each paid once ever (`claimed` = what earlier runs got).
func _test_harvest() -> void:
	var harvest := RunHarvest.new(_harvest_cfg(), _harvest_stage(), 1)
	t.check(harvest.gold == 4.0 and harvest.shards == 0.0, "harvest starts with the starting gold")
	harvest.set_segment_size(24)
	t.check(is_equal_approx(harvest.gold_chance(), 1.0), "kills share the segment's gold budget: 24 gold over 24 enemies")
	_kill(harvest)
	t.check(harvest.kills == 1 and harvest.gold == 5.0, "a kill with chance 1 always drops 1 gold")
	harvest.set_segment_size(2400)
	var gold_before := harvest.gold
	for i in 2400:
		_kill(harvest)
	var gold_gain := harvest.gold - gold_before
	t.check(gold_gain >= 12.0 and gold_gain <= 40.0 and gold_gain == floorf(gold_gain), "over a whole segment kills drop about the gold budget, whole (got %d)" % gold_gain)
	t.check(harvest.shards == 0.0, "ordinary kills drop no shards")
	gold_before = harvest.gold
	harvest.on_segment_clear()
	t.check(harvest.gold - gold_before == 6.0 and harvest.shards == 0.0, "emptying the orbit pays the gold bonus only")
	harvest.set_segment_size(1000000)
	gold_before = harvest.gold
	_kill(harvest, "elite")
	t.check(harvest.gold - gold_before == 5.0 and harvest.shards == 3.0, "the first kill of a type pays its shards; its gold bounty pays every kill")
	_kill(harvest, "elite")
	t.check(harvest.gold - gold_before == 10.0 and harvest.shards == 3.0 and harvest.first_kills == ["elite"], "a type pays its shards once")
	harvest.on_segment_pass(0)
	harvest.on_segment_pass(0)
	harvest.on_segment_pass(1)
	harvest.on_segment_pass(2)
	t.check(harvest.shards == 3.0 + 4.0 + 6.0, "passing a segment pays its shards once")
	harvest.on_clear()
	t.check(harvest.shards == 63.0, "clearing pays the stage bonus")
	var held := harvest.gold
	t.check(not harvest.spend(held + 1.0) and harvest.gold == held, "cannot spend more gold than held")
	t.check(harvest.spend(5.0) and harvest.gold == held - 5.0, "spend deducts gold")
	var a := RunHarvest.new(_harvest_cfg(), _harvest_stage(), 7)
	var b := RunHarvest.new(_harvest_cfg(), _harvest_stage(), 7)
	for h in [a, b]:
		h.set_segment_size(100)
		for i in 100:
			_kill(h)
	t.check(a.gold == b.gold, "drops are seeded")
	var veteran := RunHarvest.new(_harvest_cfg(), _harvest_stage(), 1, {"segments": 1, "cleared": true, "first_kills": ["elite"]})
	_kill(veteran, "elite")
	veteran.on_segment_pass(0)
	veteran.on_clear()
	t.check(veteran.shards == 0.0 and veteran.first_kills.is_empty(), "what earlier runs got pays nothing")
	veteran.on_segment_pass(1)
	t.check(veteran.shards == 6.0, "a segment never passed before still pays")
	var stuck := RunHarvest.new(_harvest_cfg(), _harvest_stage(), 1, {"segments": 1, "cleared": false, "best": 2})
	stuck.on_segment_reach(0)
	t.check(stuck.shards == 0.0, "reaching a segment below the best pays nothing")
	stuck.on_segment_reach(1)
	stuck.on_segment_reach(1)
	t.check(stuck.shards == 6.0, "reaching the best segment again pays its shards again, once a run")
	stuck.on_segment_pass(1)
	t.check(stuck.shards == 12.0, "passing it at last still pays the first pass")
	var done := RunHarvest.new(_harvest_cfg(), _harvest_stage(), 1, {"segments": 3, "cleared": true, "best": 2})
	done.on_segment_reach(1)
	t.check(done.shards == 0.0, "a cleared stage pays no repeat")
	var fresh := RunHarvest.new(_harvest_cfg(), _harvest_stage(), 1)
	fresh.on_segment_reach(0)
	t.check(fresh.shards == 0.0, "with no best yet nothing repeats")


func _test_after_run() -> void:
	var meta := MetaState.initial()
	var after := MetaState.after_run(meta, {"shards": 42.7, "stage": 0, "segment": 4, "cleared": false, "first_kills": ["elite"]})
	t.check(after.shards == 42 and after.runs == 1 and MetaState.best_segment(after, 0) == 4, "run result adds floored shards and records best")
	t.check(after.first_kills == ["elite"], "first kills are recorded")
	t.check(MetaState.unlocked_stages(after, 3) == 1, "only the first stage is open before any clear")
	t.check(MetaState.claimed(after, 0, 10) == {"segments": 3, "cleared": false, "first_kills": ["elite"], "best": 4}, "reaching segment 4 means 3 segments passed; 4 is the best reached")
	t.check(MetaState.claimed(meta, 0, 10) == {"segments": 0, "cleared": false, "first_kills": [], "best": 0}, "a fresh state has claimed nothing")
	var cleared := MetaState.after_run(after, {"shards": 1.0, "stage": 0, "segment": 6, "cleared": true, "first_kills": ["elite", "boss"]})
	t.check(MetaState.clears(cleared, 0) == 1 and MetaState.unlocked_stages(cleared, 3) == 2, "clearing a stage opens the next")
	t.check(cleared.first_kills == ["elite", "boss"], "first kills are kept once each")
	t.check(MetaState.claimed(cleared, 0, 6) == {"segments": 6, "cleared": true, "first_kills": ["elite", "boss"], "best": 6}, "a cleared stage has every segment passed")
	var worse := MetaState.after_run(cleared, {"shards": 0.0, "stage": 0, "segment": 2, "cleared": false})
	t.check(MetaState.best_segment(worse, 0) == 6, "best keeps the maximum")
	var all_clear := cleared.merged({"stage_clears": {"0": 1, "1": 2, "2": 1}}, true)
	t.check(MetaState.unlocked_stages(all_clear, 3) == 3, "unlocked stages are capped by the stage count")
	t.check(meta.runs == 0, "after_run returns a new state")
	var old_save := {"version": 2, "shards": 0, "levels": {}, "runs": 0, "stage_clears": {}, "best_segment": {}}
	t.check(MetaState.claimed(old_save, 0, 10).first_kills == [], "saves from before first kills claim none")


func _test_save_roundtrip() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	t.check(SaveStore.load_meta(SAVE_PATH) == MetaState.initial(), "missing save gives a fresh state")
	var meta := MetaState.initial().merged({"shards": 12, "levels": {"a": 1}, "runs": 3}, true)
	t.check(SaveStore.save_meta(SAVE_PATH, meta), "save succeeds")
	var loaded := SaveStore.load_meta(SAVE_PATH)
	t.check(loaded.shards == 12 and MetaState.level(loaded, "a") == 1 and loaded.runs == 3, "save round-trips")
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	file.store_string("{not json")
	file.close()
	t.check(SaveStore.load_meta(SAVE_PATH) == MetaState.initial(), "corrupt save falls back to a fresh state")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func _test_real_tree() -> void:
	var tree := MetaTree.load_tree(TREE_PATH)
	t.check(not tree.is_empty(), "the 성도 tree loads")
	var cfg: Dictionary = t.load_config()
	var applied := MetaTree.apply(cfg, tree, MetaState.initial().merged({"levels": MetaTree.all_owned(tree)}, true))
	for node in tree.nodes:
		if not node.has("effect"):
			continue
		for path in node.effect.paths:
			t.check(MetaTree.get_path_value(cfg, path) != null, "%s: path %s exists in config" % [node.id, path])
	for kind in ["missile", "slower"]:
		t.check(bool(cfg.slot.towers[kind].locked) and not bool(applied.slot.towers[kind].locked), "%s starts locked and the 성도 unlocks it" % kind)
	t.check(int(applied.gold.start) > int(cfg.gold.start), "start gold grows")
	t.check(int(applied.orbit_cap) > int(cfg.orbit_cap), "orbit room grows")
	t.check(int(cfg.slot.max_towers) == 2 and int(applied.slot.max_towers) > 2, "the run starts with 2 tower slots and the 성도 adds more")


## The 성도 shows what a node does, read from its effect (no numbers in `desc`).
func _test_next_effect() -> void:
	t.check(MetaTree.effect_text({"effect": {"op": "add", "paths": ["gold.start"], "value": 5}}) == "+5", "add nodes show their step")
	t.check(MetaTree.effect_text({"effect": {"op": "max", "paths": ["orbit_cap"], "value": 300}}) == "300", "max nodes show their value")
	t.check(MetaTree.effect_text({"effect": {"op": "mult", "paths": ["x"], "value": 1.5}}) == "×1.5", "mult nodes show their factor")
	t.check(MetaTree.effect_text({"effect": {"op": "set", "paths": ["y"], "value": false}}) == "" and MetaTree.effect_text({}) == "", "switch nodes and the root show nothing")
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

