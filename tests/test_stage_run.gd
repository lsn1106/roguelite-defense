extends RefCounted
## StageRun through its interface, without a scene: spawning, hero attack, harvest, installs,
## clear/overflow, card picks, determinism.

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_initial_state()
	_test_tower_fires()
	_test_targeting()
	_test_cards_disabled()
	_test_card_flow()
	_test_cursor_kill_harvest()
	_test_elite_chest_shards()
	_test_install()
	_test_stage_clear()
	_test_overflow()
	_test_determinism()


## Real config with `muzzles` installed from the start and optional overrides.
func _cfg(muzzles := 2, overrides := {}) -> Dictionary:
	var cfg: Dictionary = t.load_config()
	cfg = cfg.merged({"muzzle": cfg.muzzle.merged({"count": muzzles}, true)}, true)
	return cfg.merged(overrides, true)


## A one-stage config: `counts` per segment, no elites unless given.
func _single_stage(counts: Array, elites := [], overrides := {}) -> Dictionary:
	var cfg := _cfg(0, overrides)
	var stage: Dictionary = cfg.stages[0].merged({"counts": counts, "elites": elites if not elites.is_empty() else counts.map(func(_c): return 0)}, true)
	return cfg.merged({"stages": [stage]}, true)


func _enemy_at(r: StageRun, type: String, at_t: float, hp_ratio := 1.0) -> Enemy:
	var enemy := EnemyFactory.create(type, r.cfg.enemies[type], r.orbit)
	enemy.t = at_t
	enemy.position = r.orbit.point_at(at_t)
	enemy.hp = enemy.max_hp * hp_ratio
	r.swarm.add(enemy)
	return enemy


func _events_of(events: Array, type: String) -> Array:
	return events.filter(func(e): return e.type == type)


func _test_initial_state() -> void:
	var r := StageRun.new(_cfg(), 0, 1)
	t.check(not r.is_over() and r.segment == 0, "run starts at segment 0")
	t.check(r.loadout.build.muzzles.size() == 2 and r.loadout.tower_ready, "configured muzzles are installed from the start")
	t.check(r.loadout.build.muzzles[1].abilities == r.cfg.muzzle.loadout[1], "each muzzle carries its loadout ability")
	t.check(r.plan.size() == r.stage_info().counts.size(), "run plays the selected stage")
	t.check(r.harvest.gold == float(r.cfg.gold.start), "gold starts at gold.start")


func _test_tower_fires() -> void:
	var r := StageRun.new(_cfg(1), 0, 1)
	var target := _enemy_at(r, "normal", PI / 2.0, 0.2)  # worn down near the minor axis -> sinks into range
	target.speed = 0.0  # stays near the minor axis while its orbit shrinks
	for i in 30:  # the orbit shrinks slowly (shrink_speed), so give it time to come within range
		r.step(0.1, Vector2(99999, 99999))
	t.check(r.towers.bullets_fired > 0 or target.hp < target.max_hp * 0.2, "installed tower fires")


func _test_targeting() -> void:
	var r := StageRun.new(_cfg(), 0, 1)
	var before: Dictionary = r.loadout.build
	r.cycle_targeting(0, 1)
	t.check(r.loadout.build.muzzles[0].targeting == Targeting.next(before.muzzles[0].targeting), "cycle_targeting advances muzzle mode")
	t.check(before.muzzles[0].targeting == "first", "cycle_targeting does not mutate the previous build")
	r.cycle_targeting(0, -1)
	t.check(r.loadout.build.muzzles[0].targeting == "first", "cycle_targeting can go back")
	var types: Array = r.prefer_options()
	t.check(types[0] == TowerBuild.ANY_TYPE and types.size() == r.stage_info().enemies.size() + 1, "prefer options are any + the stage's enemy types")
	r.cycle_prefer(0, -1)
	t.check(r.loadout.build.muzzles[0].prefer == types.back(), "cycle_prefer wraps backwards")
	r.cycle_targeting(9, 1)
	r.cycle_prefer(9, 1)
	t.check(r.loadout.build.muzzles.size() == 2, "out-of-range muzzle index is ignored")


func _test_cards_disabled() -> void:
	var r := StageRun.new(_cfg(), 0, 1)
	t.check(not r.cfg.cards_enabled, "this version plays without in-stage cards")
	for i in 30:
		_enemy_at(r, "big", 0.0, 0.0)
	r.step(0.01, Vector2(99999, 99999))
	t.check(r.progress.level == 0 and not r.cards.is_open(), "kills do not level up or open a card pick")


func _test_card_flow() -> void:
	var r := StageRun.new(_cfg(), 0, 1)
	r.offer_cards([{"kind": "ability", "key": "poison"}])
	t.check(_events_of(r.take_events(), "offer").size() == 1, "an offer is announced")
	var time_before := r.run_time
	r.step(1.0, Vector2.ZERO)
	t.check(r.run_time == time_before, "the run waits while a pick is open")
	r.choose_card(0)
	t.check(r.cards.needs_muzzle() and _events_of(r.take_events(), "muzzle_choice").size() == 1, "ability card with several eligible muzzles asks for one")
	r.choose_muzzle(0)
	t.check(r.loadout.build.muzzles[0].abilities == ["poison"], "ability lands on the chosen muzzle")
	t.check(not r.cards.is_open() and _events_of(r.take_events(), "pick_closed").size() == 1, "pick closes and play resumes")
	t.check(int(r.loadout.picks.get("ability:poison", 0)) == 1, "picked cards are counted")


func _test_cursor_kill_harvest() -> void:
	var r := StageRun.new(_cfg(0), 0, 1)
	var victim := _enemy_at(r, "normal", PI / 2.0, 0.01)
	var expected := r.harvest.shards_for_kill(victim.xp, true)
	var shards_before := r.harvest.shards
	var gold_before := r.harvest.gold
	r.step(0.01, victim.position)
	t.check(victim.killed_by_cursor and r.harvest.kills == 1, "hero attack kills and is credited")
	t.check(is_equal_approx(r.harvest.shards - shards_before, expected), "cursor kill pays the cursor bonus")
	t.check(r.harvest.gold - gold_before == float(victim.xp) * float(r.cfg.gold.per_xp), "kills drop gold")


func _test_elite_chest_shards() -> void:
	var r := StageRun.new(_cfg(0), 0, 1)
	var elite := EnemyFactory.create("normal", r.cfg.enemies.normal, r.orbit, r.cfg.elite)
	elite.t = 0.0
	elite.position = r.orbit.point_at(0.0) * 0.4  # pulled deep inward before dying
	elite.hp = 0.0
	r.swarm.add(elite)
	r.step(0.01, Vector2(99999, 99999))
	t.check(r.chests.chests.size() == 1, "killing an elite drops a chest")
	var chest: Chest = r.chests.chests[0]
	t.check(chest.position.length() > float(r.cfg.orbit.a), "chest lands outside the full orbit even from a shrunken enemy")
	var shards_before := r.harvest.shards
	for i in 200:
		r.step(0.1, chest.position)
		if r.chests.chests.is_empty():
			break
	t.check(r.chests.chests.is_empty(), "hero attack breaks the chest")
	var expected := float(r.cfg.chest.shards) * float(r.stage_info().reward_mult) * float(r.cfg.shards.gain_mult)
	t.check(r.harvest.shards - shards_before >= expected, "chest pays shards while cards are off")
	t.check(r.loadout.picks.is_empty(), "chest grants no cards while cards are off")


func _test_install() -> void:
	var r := StageRun.new(_cfg(0), 0, 1)
	var costs: Array = r.cfg.muzzle.install_costs
	t.check(not r.loadout.tower_ready and r.install_cost() == int(costs[0]), "no tower yet; first install is offered")
	t.check(not r.install_next() and r.loadout.build.muzzles.is_empty(), "install needs enough gold")
	r.harvest.gold = 1000.0
	t.check(r.install_next() and r.loadout.tower_ready, "install builds the tower")
	t.check(r.harvest.gold == 1000.0 - float(costs[0]), "install spends gold")
	t.check(_events_of(r.take_events(), "flash").size() == 1, "install is announced")
	for i in 10:
		r.install_next()
	t.check(r.loadout.build.muzzles.size() == int(r.cfg.muzzle.unlocked), "installs stop at the 성도 unlock count")


func _test_stage_clear() -> void:
	var r := StageRun.new(_single_stage([1]), 0, 1)
	var far := Vector2(99999, 99999)
	while r.segment_time < float(r.cfg.segment_seconds) + 0.5:
		r.step(0.1, far)
	t.check(not r.is_over() and r.is_final_sweep() and r.swarm.size() == 1, "stage waits for remaining enemies after the last segment")
	var straggler: Enemy = r.swarm.enemy_at(0)
	straggler.hp = 0.0
	var shards_before := r.harvest.shards
	r.step(0.01, far)
	var ended := _events_of(r.take_events(), "ended")
	t.check(r.result == "win" and ended.size() == 1 and ended[0].summary.cleared, "killing the last enemy clears the stage")
	t.check(r.harvest.shards - shards_before >= float(r.stage_info().clear_bonus), "clear pays the stage bonus")
	var time_after := r.run_time
	r.step(30.0, far)
	t.check(r.run_time == time_after, "step is a no-op after the run ends")


func _test_overflow() -> void:
	var r := StageRun.new(_single_stage([5], [], {"orbit_cap": 3}), 0, 1)
	for i in 100:
		r.step(0.1, Vector2(99999, 99999))
		if r.is_over():
			break
	t.check(r.result == "lose" and r.summary().segment == 1 and not r.summary().cleared, "orbit overflow loses the stage")


func _test_determinism() -> void:
	var a := StageRun.new(_cfg(1), 0, 42)
	var b := StageRun.new(_cfg(1), 0, 42)
	for i in 300:
		var cursor := Vector2(0, 170)
		a.step(0.05, cursor)
		b.step(0.05, cursor)
	t.check(a.harvest.kills == b.harvest.kills and a.swarm.size() == b.swarm.size() and a.harvest.shards == b.harvest.shards, "same seed -> same run")
