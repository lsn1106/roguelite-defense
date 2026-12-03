extends RefCounted
## StageRun through its interface, without a scene: spawning, hero attack, harvest, slot spins,
## clear/overflow, card picks, determinism.

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_initial_state()
	_test_tower_fires()
	_test_targeting()
	_test_cards_disabled()
	_test_card_flow()
	_test_hero_disabled()
	_test_cursor_kill_harvest()
	_test_segment_clear_bonus()
	_test_locked_tower()
	_test_elite_bounty()
	_test_segment_pass_shards()
	_test_start_tower()
	_test_spin()
	_test_nudge()
	_test_nudge_bank()
	_test_segment_event()
	_test_stage_towers()
	_test_fusion()
	_test_debug_towers()
	_test_mine_income()
	_test_stage_clear()
	_test_tracks()
	_test_skip()
	_test_overflow()
	_test_sweep_timeout()
	_test_forfeit()
	_test_determinism()


## Segment timing and per-segment counts for mechanics tests, independent of the balanced stage: segments
## spawn for 7.5 s and clear for 2.5 s; the last one has 60 s to clear the stage.
const TEST_TIMING := {"spawn_seconds": 7.5, "clear_seconds": 2.5}
const TEST_LAST_CLEAR := 60.0
const TEST_COUNTS := [5, 7, 9, 11, 13, 15]


## Real config with `muzzles` installed from the start (instead of the starting slot towers), test timing and optional overrides.
func _cfg(muzzles := 2, overrides := {}) -> Dictionary:
	var cfg: Dictionary = t.load_config()
	cfg = cfg.merged({"muzzle": cfg.muzzle.merged({"count": muzzles}, true), "slot": cfg.slot.merged({"start_towers": []}, true)}, true)
	cfg = cfg.merged({"stages": [_with_counts(cfg.stages[0], TEST_COUNTS)]}, true)
	var unlocked := {}
	for kind in cfg.slot.towers:
		unlocked[kind] = cfg.slot.towers[kind].merged({"locked": false}, true)
	cfg = cfg.merged({"slot": cfg.slot.merged({"towers": unlocked}, true)}, true)
	return cfg.merged(overrides, true)


## `stage` with `counts` per segment, all from its first spawner, handing out every tower.
func _with_counts(stage: Dictionary, counts: Array) -> Dictionary:
	var spawner: String = stage.spawners.keys()[0]
	var result := stage.merged({"segments": _timed(counts.map(func(n): return {"spawns": {spawner: n}}))}, true)
	result.erase("towers")
	return result


## `segments` with the test timing.
func _timed(segments: Array) -> Array:
	var timed: Array = segments.map(func(s): return s.merged(TEST_TIMING, true))
	timed[-1] = timed[-1].merged({"clear_seconds": TEST_LAST_CLEAR}, true)
	return timed


## A one-stage config: `counts` per segment, all from the stage's first spawner.
func _single_stage(counts: Array, overrides := {}) -> Dictionary:
	var cfg := _cfg(0, overrides)
	return cfg.merged({"stages": [_with_counts(cfg.stages[0], counts)]}, true)


## A one-stage config with its own tracks, spawners and segments.
func _spawner_stage(tracks: Dictionary, spawners: Dictionary, segments: Array) -> Dictionary:
	var cfg := _cfg(0)
	var stage: Dictionary = cfg.stages[0].merged({"tracks": tracks, "spawners": spawners, "segments": _timed(segments)}, true)
	return cfg.merged({"stages": [stage]}, true)


## Real config with the hero (cursor attack) switched on.
func _hero_cfg() -> Dictionary:
	var cfg := _cfg(0)
	return cfg.merged({"hero": cfg.hero.merged({"enabled": true}, true)}, true)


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
	t.check(r.plan.size() == r.stage_info().segments.size(), "run plays the selected stage")
	t.check(r.harvest.gold == float(r.cfg.gold.start), "gold starts at gold.start")


func _test_tower_fires() -> void:
	var r := StageRun.new(_cfg(1), 0, 1)
	var target := _enemy_at(r, "normal", PI / 2.0)
	target.speed = 0.0
	target.track = 0.5  # a small orbit near the minor axis: inside the muzzle's range
	for i in 30:
		r.step(0.1, Vector2(99999, 99999))
	t.check(r.towers.bullets_fired > 0 and target.hp < target.max_hp, "installed tower fires")


func _test_targeting() -> void:
	var r := StageRun.new(_cfg(), 0, 1)
	var before: Dictionary = r.loadout.build
	r.cycle_targeting(0, 1)
	t.check(r.loadout.build.muzzles[0].targeting == Targeting.next(before.muzzles[0].targeting), "cycle_targeting advances muzzle mode")
	t.check(before.muzzles[0].targeting == "first", "cycle_targeting does not mutate the previous build")
	r.cycle_targeting(0, -1)
	t.check(r.loadout.build.muzzles[0].targeting == "first", "cycle_targeting can go back")
	var types: Array = r.prefer_options()
	t.check(types[0] == [] and types[1] == [r.stage_info().enemies[0]] and types.size() == r.stage_info().enemies.size() + 1, "prefer options are any + each of the stage's enemy types")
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


func _test_hero_disabled() -> void:
	var r := StageRun.new(_cfg(0), 0, 1)
	t.check(not bool(r.cfg.hero.get("enabled", true)), "the cursor attack is off in this version")
	var enemy := _enemy_at(r, "normal", PI / 2.0)
	enemy.speed = 0.0
	for i in 10:
		r.step(0.1, enemy.position)
	t.check(enemy.hp == enemy.max_hp, "with the hero off the cursor deals no damage")
	t.check(r.harvest.gold == float(r.cfg.gold.start) and r.harvest.gold >= float(r.spin_cost()), "the stage starts with gold for spins (no cursor kills to earn it)")


func _test_cursor_kill_harvest() -> void:
	var r := StageRun.new(_hero_cfg(), 0, 1)
	var victim := _enemy_at(r, "normal", PI / 2.0, 0.01)
	var gold_before := r.harvest.gold
	var gold_floor := floorf(r.harvest.gold_chance())
	r.step(0.01, victim.position)
	t.check(victim.killed_by_cursor and r.harvest.kills == 1, "hero attack kills and is credited")
	t.check(r.harvest.gold - gold_before >= gold_floor and r.harvest.shards == float(r.cfg.enemies.normal.get("first_kill_shards", 0)), "kills drop gold from the segment budget; shards only for the type's first kill")
	t.check(is_equal_approx(r.harvest.gold_chance(), float(r.cfg.gold.kill_budget) / TEST_COUNTS[0]), "the gold chance follows the current segment's size")


func _test_segment_clear_bonus() -> void:
	var r := StageRun.new(_single_stage([2, 2]), 0, 1)
	var far := Vector2(99999, 99999)
	while r.segment_time < 5.0:
		r.step(0.1, far)
	var gold_before := r.harvest.gold
	_kill_all(r)
	var paid := r.harvest.gold - gold_before
	t.check(paid >= float(r.cfg.gold.segment_bonus), "clearing a segment pays its bonus")
	gold_before = r.harvest.gold
	r.step(0.1, far)
	t.check(r.harvest.gold == gold_before, "the bonus is paid once per segment")


func _test_locked_tower() -> void:
	var cfg := _cfg(0)
	cfg = cfg.merged({"slot": cfg.slot.merged({"towers": cfg.slot.towers.merged({"missile": cfg.slot.towers.missile.merged({"locked": true}, true)}, true)}, true)}, true)
	var r := StageRun.new(cfg, 0, 1)
	t.check(not "missile" in r.stage_towers() and "gun" in r.stage_towers(), "a locked tower is out of play (shows as X)")


func _test_elite_bounty() -> void:
	var r := StageRun.new(_cfg(0), 0, 1)
	var bounty: Dictionary = r.cfg.enemies.elite.bounty
	r.harvest.set_segment_size(1000000)  # kill drops practically never land, so the gain is the bounty
	var gold_before := r.harvest.gold
	for i in 2:
		_enemy_at(r, "elite", 0.0, 0.0)
		r.step(0.01, Vector2(99999, 99999))
	t.check(r.harvest.gold - gold_before >= 2.0 * float(bounty.gold), "every elite kill pays its gold bounty")
	t.check(r.harvest.shards == float(r.cfg.enemies.elite.first_kill_shards), "only the first elite kill pays shards")
	t.check(r.summary().first_kills == ["elite"], "the summary lists the types first killed")


## Passing a segment pays its shards; a segment earlier runs passed (claimed) pays none.
func _test_segment_pass_shards() -> void:
	var cfg := _single_stage([1, 1, 1])
	var stage: Dictionary = cfg.stages[0]
	stage = stage.merged({"segments": stage.segments.map(func(s): return s.merged({"shards": 4}, true))}, true)
	cfg = cfg.merged({"stages": [stage]}, true)
	var far := Vector2(99999, 99999)
	var fresh := StageRun.new(cfg, 0, 1)
	var veteran := StageRun.new(cfg, 0, 1, null, {"segments": 1, "cleared": false, "first_kills": []})
	for r in [fresh, veteran]:
		while r.segment < 2:
			r.step(0.1, far)
	t.check(fresh.harvest.shards == 8.0, "each segment passed pays its shards (got %s)" % fresh.harvest.shards)
	t.check(veteran.harvest.shards == 4.0, "segments passed in earlier runs pay nothing")
	var stuck := StageRun.new(cfg, 0, 1, null, {"segments": 1, "cleared": false, "first_kills": [], "best": 2})
	while stuck.segment < 1:
		stuck.step(0.1, far)
	t.check(stuck.harvest.shards == 4.0, "entering the best segment reached before pays its shards again (got %s)" % stuck.harvest.shards)


## `cfg` with its stage's last segment paying `shards` when passed.
func _with_last_shards(cfg: Dictionary, shards: int) -> Dictionary:
	var stage: Dictionary = cfg.stages[0]
	var segments: Array = stage.segments.duplicate()
	segments[-1] = segments[-1].merged({"shards": shards}, true)
	return cfg.merged({"stages": [stage.merged({"segments": segments}, true)]}, true)


## Real config whose slot reels show only `kind` (no jokers): every spin fills the grid and wins all 8 lines.
func _only(kind: String) -> Dictionary:
	var cfg := _single_stage([3, 3])
	var towers: Dictionary = {}
	for key in cfg.slot.towers:
		towers[key] = cfg.slot.towers[key].merged({"weight": 1.0 if key == kind else 0.0}, true)
	return cfg.merged({"slot": cfg.slot.merged({"towers": towers, "joker_weight": 0.0}, true)}, true)


func _test_spin() -> void:
	var r := StageRun.new(_only("laser"), 0, 1)
	var cost := r.spin_cost()
	r.harvest.gold = 0.0
	t.check(not r.loadout.tower_ready and cost == int(r.cfg.slot.cost), "no tower yet; spins cost slot.cost")
	t.check(not r.spin() and r.last_spin.is_empty(), "spinning needs enough gold")
	r.harvest.gold = 1000.0
	t.check(r.spin() and r.harvest.gold == 1000.0 - float(cost), "a spin spends gold")
	t.check(r.last_spin.grid.size() == 9 and r.last_spin.wins.size() == 8, "the spin result is kept for the view")
	t.check(r.loadout.build.muzzles.size() == 8 and r.loadout.tower_ready, "every winning line hands out a tower")
	t.check(r.loadout.build.muzzles.all(func(m): return m.kind == "laser"), "towers are of the winning symbol")
	t.check(_events_of(r.take_events(), "spin").size() == 1, "the spin is announced")
	t.check(r.is_slot_locked() and not r.spin() and r.harvest.gold == 1000.0 - float(cost), "over the tower cap the slot locks")
	var target := _enemy_at(r, "normal", PI / 2.0, 0.2)
	target.speed = 0.0
	target.orbit_scale = 0.3  # already worn down into laser range
	target.traveled = 1000.0  # the leader: "first" targeting picks it over fresh spawns
	r.step(0.1, Vector2(99999, 99999))
	t.check(target.hp < target.max_hp * 0.2, "towers over the cap keep fighting")


func _test_start_tower() -> void:
	var r := StageRun.new(t.load_config(), 0, 1)
	t.check(r.tower_count() == 1 and r.loadout.build.muzzles[0].kind == "gun" and r.loadout.tower_ready, "a stage starts with one gun tower")
	var cfg: Dictionary = t.load_config()
	var own := cfg.merged({"stages": [cfg.stages[0], cfg.stages[0].merged({"start_towers": ["laser"]}, true)]}, true)
	var second := StageRun.new(own, 1, 1)
	t.check(second.tower_count() == 1 and second.loadout.build.muzzles[0].kind == "laser", "a stage can name its own starting towers")


## Nudges are banked (start + one per segment clear); each spin allows at most one. A nudge re-judges the
## lines through the nudged column; the other two columns did not move, so their lines do not pay again.
func _test_nudge() -> void:
	var r := StageRun.new(_only("gun"), 0, 1)
	var slot: Dictionary = r.cfg.slot
	t.check(int(slot.nudges_start) == 1 and r.nudge_bank == 1 and not r.can_nudge(), "a stage starts with one banked nudge; nothing to nudge before a spin")
	r.nudge_bank = 2
	r.harvest.gold = 1000.0
	r.spin()
	t.check(r.tower_count() == 8 and r.is_slot_locked(), "a full grid of guns pays all 8 lines (and locks the slot)")
	t.check(r.nudges_usable() == 1 and r.can_nudge(), "after a spin one nudge is usable, even with the slot locked")
	var top: Array = r.last_spin.grid.slice(0, 3)
	t.check(r.nudge(0), "nudging a column")
	t.check(r.last_spin.grid[3] == top[0] and r.last_spin.grid[1] == "gun", "the column moves down one cell; other columns stay")
	t.check(r.tower_count() == 14 and r.last_spin.wins.size() == 6, "a nudge pays the lines through its column: 3 rows, that column and 2 diagonals (not the 2 unmoved columns)")
	t.check(r.nudge_bank == 1 and r.nudges_usable() == 0 and not r.nudge(1), "a nudge spends one from the bank; one per spin")
	t.check(r.nudge_bank == 1, "the rest stays banked")


## A nudge is banked every time a segment ends, whether or not its enemies were all killed.
func _test_nudge_bank() -> void:
	var r := StageRun.new(_single_stage([2, 2, 2]), 0, 1)
	var far := Vector2(99999, 99999)
	var start := r.nudge_bank
	var per := int(r.cfg.slot.nudges_per_segment)
	_kill_all(r)
	t.check(r.nudge_bank == start, "clearing the orbit banks nothing by itself")
	while r.segment == 0:
		r.step(0.1, far)
	t.check(per > 0 and r.nudge_bank == start + per, "the next segment starting banks a nudge")
	while r.segment == 1:
		r.step(0.1, far)
	t.check(r.swarm.size() > 0 and r.nudge_bank == start + 2 * per, "even with enemies still on the orbit")


## Moving on to the next segment is announced (the game pauses on it); the stage's first segment is not.
func _test_segment_event() -> void:
	var r := StageRun.new(_single_stage([2, 2, 2]), 0, 1)
	var far := Vector2(99999, 99999)
	t.check(_events_of(r.take_events(), "segment").is_empty(), "starting the stage announces no segment")
	var announced: Array = []
	while r.segment == 0:
		r.step(0.1, far)
		announced += _events_of(r.take_events(), "segment")
	t.check(announced.size() == 1 and int(announced[0].segment) == 1, "the next segment starting is announced once")
	t.check(r.segment_time == 0.0, "before any of it has played")


func _test_stage_towers() -> void:
	var cfg := _only("laser")
	cfg = cfg.merged({"stages": [cfg.stages[0].merged({"towers": ["gun", "missile"]}, true)]}, true)
	var r := StageRun.new(cfg, 0, 1)
	t.check(r.stage_towers() == ["gun", "missile"], "the stage lists the towers it hands out")
	r.harvest.gold = float(r.spin_cost())
	r.spin()
	t.check(r.last_spin.grid.all(func(s): return s == "laser") and r.last_spin.wins.is_empty() and r.tower_count() == 0, "towers outside the stage still show on the reels but never win")
	var all := StageRun.new(_only("gun"), 0, 1)
	t.check(all.stage_towers() == all.cfg.slot.towers.keys(), "without a stage list every tower is in play")


## Debug: add any tower (even locked or not in the stage) and raise a tower's level without material.
func _test_debug_towers() -> void:
	var cfg: Dictionary = t.load_config()
	var r := StageRun.new(cfg, 0, 1)
	t.check(r.debug_add_tower("gauss") and r.tower_count() == 2 and r.loadout.build.muzzles[1].kind == "gauss", "debug adds a tower of any kind, locked or not in the stage")
	t.check(not r.debug_add_tower("nothing"), "but not an unknown kind")
	var top := TowerFusion.max_level(cfg.slot.fusion.xp_levels)
	for i in top - 1:
		t.check(r.debug_level_up(1), "debug raises the level")
	var muzzle: Dictionary = r.loadout.build.muzzles[1]
	t.check(int(muzzle.level) == top and int(muzzle.xp) == int(cfg.slot.fusion.xp_levels[-1]), "up to the top level, with the xp that level needs")
	t.check(not r.debug_level_up(1) and r.needs_tech(1), "not past it; the tech still waits to be picked")
	t.check(not r.debug_level_up(5), "and not for a tower that is not there")


func _test_fusion() -> void:
	var r := StageRun.new(_cfg(0), 0, 1)
	r._grant_towers(["gun", "gun", "missile"])
	var ids: Array = r.loadout.build.muzzles.map(func(m): return int(m.id))
	t.check(ids.size() == 3 and ids[0] != ids[1] and ids[1] != ids[2] and ids[0] != ids[2], "every granted tower gets its own id")
	r.towers.damage_by_tower[ids[0]] = 120.0
	r.towers.kills_by_tower[ids[0]] = 9
	t.check(r.tower_stats().map(func(st): return st.damage) == [120.0, 0.0, 0.0] and r.tower_stats()[0].kills == 9, "tower_stats lists each tower's damage and kills in tower order")
	t.check(r.is_slot_locked(), "over the tower cap the slot is locked")
	t.check(not r.fuse(1, 1), "a tower cannot fuse into itself")
	t.check(r.fuse(1, 0), "fusing two towers")
	t.check(r.tower_count() == 2 and int(r.loadout.build.muzzles[0].level) == 2, "fusion removes the material and levels up the target")
	t.check(int(r.loadout.build.muzzles[0].id) == ids[0] and r.tower_stats()[0].damage == 120.0, "the fused tower keeps its id and its tally")
	t.check(not r.is_slot_locked(), "fusion back under the cap unlocks the slot")
	var fusion: Dictionary = r.cfg.slot.fusion
	while int(r.loadout.build.muzzles[0].level) < int(fusion.tech_level):
		r._grant_towers(["gun"])
		r.fuse(r.tower_count() - 1, 0)
	t.check(r.needs_tech(0) and not r.needs_tech(1), "the tower that reached the tech level waits for a tech")
	t.check(not r.choose_tech(0, "minigun"), "an unknown tech is refused")
	t.check(not r.choose_tech(1, "buckshot"), "only a tower waiting for a tech can pick one")
	t.check(r.choose_tech(0, "buckshot") and r.loadout.build.muzzles[0].tech == "buckshot", "picking buckshot")
	t.check(not r.needs_tech(0), "the tech is set")


func _test_mine_income() -> void:
	var r := StageRun.new(_only("mine"), 0, 1)
	r.harvest.gold = float(r.spin_cost())
	r.spin()
	var before := r.harvest.gold
	r.step(1.0, Vector2(99999, 99999))
	var expected := 8.0 * float(r.cfg.slot.towers.mine.gold_per_sec)
	t.check(is_equal_approx(r.harvest.gold - before, expected), "mines pay gold every second (%.2f, expected %.2f)" % [r.harvest.gold - before, expected])


func _test_stage_clear() -> void:
	var r := StageRun.new(_single_stage([1]), 0, 1)
	var far := Vector2(99999, 99999)
	while r.segment_time < r.segment_seconds() + 0.5:
		r.step(0.1, far)
	t.check(not r.is_over() and r.is_final_sweep() and r.swarm.size() == 1, "stage waits for remaining enemies after the last segment")
	var straggler: Enemy = r.swarm.enemy_at(0)
	straggler.hp = 0.0
	var shards_before := r.harvest.shards
	r.step(0.01, far)
	var ended := _events_of(r.take_events(), "ended")
	t.check(r.result == "win" and ended.size() == 1 and ended[0].summary.cleared, "killing the last enemy clears the stage")
	t.check(ended[0].summary.reason == "clear", "clear is reported as the end reason")
	t.check(r.harvest.shards - shards_before >= float(r.stage_info().clear_bonus), "clear pays the stage bonus")
	var paid := StageRun.new(_with_last_shards(_single_stage([1]), 7), 0, 1, null, {"first_kills": ["normal"]})
	while paid.segment_time < paid.segment_seconds() + 0.5:
		paid.step(0.1, far)
	_kill_all(paid)
	paid.step(0.01, far)
	t.check(paid.result == "win" and paid.harvest.shards == float(paid.stage_info().clear_bonus), "the last segment pays only the stage clear, not its own shards")
	var time_after := r.run_time
	r.step(30.0, far)
	t.check(r.run_time == time_after, "step is a no-op after the run ends")


func _test_tracks() -> void:
	var far := Vector2(99999, 99999)
	var tracks := {"in": 0.5, "out": 0.9}
	var spawners := {"a": {"track": "in", "angle": 0}, "b": {"track": "out", "angle": 90}}
	var r := StageRun.new(_spawner_stage(tracks, spawners, [{"spawns": {"a": 2}}, {"spawns": {"b": 2}}]), 0, 1)
	r.step(0.05, far)
	t.check(r.swarm.size() >= 1 and is_equal_approx(r.swarm.enemy_at(0).track, 0.5), "enemies ride their spawner's track")
	while r.segment == 0:
		r.step(0.1, far)
	r.step(0.05, far)
	var late := r.swarm.enemy_at(r.swarm.size() - 1)
	t.check(is_equal_approx(late.track, 0.9) and is_equal_approx(r.swarm.enemy_at(0).track, 0.5), "each spawner has its own track; earlier enemies keep theirs")
	t.check(absf(late.t - PI / 2.0) < 0.2 and late.position.y > 0.0, "enemies start at their spawner's angle")
	var both := StageRun.new(_spawner_stage(tracks, spawners, [{"spawns": {"a": 3, "b": 3}}, {"spawns": {"a": 1}}]), 0, 1)
	t.check(both.active_tracks() == [0.5, 0.9], "a segment's spawners make its active tracks")
	for i in 100:
		both.step(0.1, far)
		if both.segment > 0:
			break
	var scales := {}
	for i in both.swarm.size():
		scales[both.swarm.enemy_at(i).track] = int(scales.get(both.swarm.enemy_at(i).track, 0)) + 1
	t.check(scales.size() == 2 and scales.values().all(func(n): return n == 3), "spawners of one segment spawn together on their own tracks")
	var preview := StageRun.new(_spawner_stage(tracks, spawners, [{"spawns": {"a": 1}}, {"spawns": {"a": 2, "b": 3}}]), 0, 1)
	t.check(preview.next_segment_preview() == {"normal": 5}, "the preview sums the next segment's spawners")
	var lone := spawners.merged({"c": {"track": "in", "angle": 0, "group": [1, 1]}}, true)
	var steady := StageRun.new(_spawner_stage(tracks, lone, [{"spawns": {"a": 6, "c": 4}, "group": [3, 3]}]), 0, 1)
	var sizes := {}
	for entry in steady._spawn_queue:
		var key := "%s%d" % [entry.spawner, int(entry.group)]
		sizes[key] = int(sizes.get(key, 0)) + 1
	t.check(sizes == {"a0": 3, "a1": 3, "c0": 1, "c1": 1, "c2": 1, "c3": 1}, "a spawner's own group size overrides the segment's (got %s)" % sizes)


func _test_skip() -> void:
	var far := Vector2(99999, 99999)
	var r := StageRun.new(_single_stage([2, 2]), 0, 1)
	t.check(not r.can_skip() and not r.skip(), "no skip while the segment still has spawns")
	while r.segment_time < 5.0:
		r.step(0.1, far)
	t.check(not r.swarm.is_empty() and not r.can_skip(), "no skip while enemies are on the orbit")
	_kill_all(r)
	t.check(r.can_skip() and r.skip(), "skip once the segment has spawned everything and the orbit is empty")
	t.check(r.segment == 1 and r.segment_time == 0.0, "skip starts the next segment at once")
	while r.segment_time < 5.0:
		r.step(0.1, far)
	_kill_all(r)
	t.check(r.skip() and r.result == "win" and r.end_reason == "clear", "skipping the last segment clears the stage")
	t.check(not r.can_skip(), "no skip after the stage ends")


## Kills every enemy on the orbit and lets the run collect them.
func _kill_all(r: StageRun) -> void:
	for i in r.swarm.size():
		r.swarm.enemy_at(i).take_damage(1e9)
	r.step(0.001, Vector2(99999, 99999))


func _test_overflow() -> void:
	var r := StageRun.new(_single_stage([5], {"orbit_cap": 3}), 0, 1)
	for i in 100:
		r.step(0.1, Vector2(99999, 99999))
		if r.is_over():
			break
	t.check(r.result == "lose" and r.summary().segment == 1 and not r.summary().cleared, "orbit overflow loses the stage")
	t.check(r.summary().reason == "overflow", "overflow is reported as the end reason")


func _test_sweep_timeout() -> void:
	var r := StageRun.new(_single_stage([2, 1]), 0, 1)
	var far := Vector2(99999, 99999)
	r.step(0.1, far)
	t.check(r.sweep_time_left() == INF, "no time limit while segments remain")
	while r.segment == 0:
		r.step(0.1, far)
	r.step(0.1, far)  # the last segment's single enemy has spawned
	var limit := WavePlanner.clear_seconds(r.stage_info(), r.plan.size() - 1)
	t.check(limit == 60.0 and r.sweep_time_left() <= limit and r.sweep_time_left() > limit - 1.0, "the limit starts once the last segment has spawned everything")
	var started := r.run_time
	while not r.is_over() and r.run_time < started + 120.0:
		r.step(0.1, far)
	t.check(r.result == "lose" and r.summary().reason == "timeout", "enemies left when the limit runs out lose the stage")
	t.check(absf(r.run_time - started - limit) < 0.5, "the limit is the last segment's clear_seconds after the last spawn (%.1fs)" % (r.run_time - started))


## Forfeiting ends the run as a loss, with the shards gathered so far (banked like any loss).
func _test_forfeit() -> void:
	var r := StageRun.new(_single_stage([5]), 0, 1)
	r.step(0.1, Vector2(99999, 99999))
	r.take_events()
	r.harvest.shards = 12.0
	r.forfeit()
	t.check(r.result == "lose" and r.summary().reason == "forfeit" and r.summary().shards == 12.0, "forfeiting loses the stage, keeping the shards gathered")
	t.check(r.take_events().filter(func(e): return e.type == "ended").size() == 1, "forfeiting reports the end like any other")
	r.forfeit()
	t.check(r.take_events().is_empty(), "forfeiting an ended run does nothing")


func _test_determinism() -> void:
	var a := StageRun.new(_cfg(1), 0, 42)
	var b := StageRun.new(_cfg(1), 0, 42)
	for i in 300:
		var cursor := Vector2(0, 170)
		a.step(0.05, cursor)
		b.step(0.05, cursor)
	t.check(a.harvest.kills == b.harvest.kills and a.swarm.size() == b.swarm.size() and a.harvest.shards == b.harvest.shards, "same seed -> same run")
