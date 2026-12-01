extends RefCounted
## Pure logic: orbit, waves, xp, targeting modes, tower/hero builds, card pool.

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_orbit_coverage()
	_test_orbit_advance_constant_speed()
	_test_config_coverage_targets()
	_test_wave_plan()
	_test_spawn_schedule()
	_test_xp()
	_test_targeting_cycle()
	_test_tower_build_muzzles()
	_test_tower_build_abilities()
	_test_tower_build_upgrades()
	_test_install_costs()
	_test_hero_build()
	_test_muzzle_progression()
	_test_ability_penalties()
	_test_card_pool()
	_test_tower_from_meta()


func _test_orbit_coverage() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	t.check(orbit.coverage_ratio(150.0) == 0.0, "range below b covers nothing")
	t.check(is_equal_approx(orbit.coverage_ratio(301.0), 1.0), "range above a covers all")
	var mid := orbit.coverage_ratio(230.0)
	t.check(mid > 0.0 and mid < 1.0, "range between b and a covers partially")
	t.check(orbit.covered_arcs(230.0).size() == 2, "mid range yields two arcs near minor axis")
	t.check(orbit.covered_arcs(150.0).is_empty(), "no arcs below b")
	t.check(absf(Orbit.new(100.0, 100.0 - 0.001).perimeter() - TAU * 100.0) < 1.0, "perimeter of near-circle")


func _test_orbit_advance_constant_speed() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	for start in [0.0, PI / 4.0, PI / 2.0]:
		var t1 := orbit.advance(start, 1.0)
		var moved := orbit.point_at(start).distance_to(orbit.point_at(t1))
		t.check(absf(moved - 1.0) < 0.01, "advance moves ~1px along orbit at t=%f" % start)


func _test_config_coverage_targets() -> void:
	var cfg: Dictionary = t.load_config()
	var orbit := Orbit.new(float(cfg.orbit.a), float(cfg.orbit.b))
	var reach := float(cfg.towers.gun.range)
	t.check(orbit.coverage_ratio(reach) == 0.0, "base gun cannot reach full-hp enemies anywhere on the orbit")
	t.check(float(cfg.orbit.pull_floor) > 0.0 and float(cfg.orbit.pull_floor) < 1.0, "pulls stop at a floor inside the orbit")
	var max_radius := float(cfg.hero.radius) + float(cfg.upgrades.hero_radius.add) * int(cfg.upgrades.hero_radius.max_picks)
	var hero_share := 2.0 * max_radius / orbit.perimeter()
	t.check(hero_share <= 0.15, "max hero radius covers only a small part of the orbit (got %.3f)" % hero_share)


func _test_wave_plan() -> void:
	var cfg: Dictionary = t.load_config()
	var stage: Dictionary = cfg.stages[0]
	t.check(stage.enemies == ["normal", "big", "elite"], "first stage mixes big enemies and elites into the basic ones")
	var mixed := WavePlanner.stage_enemies(cfg.enemies, stage)
	t.check(int(mixed.big.unlock) == 3 and is_equal_approx(float(mixed.big.weight), 0.13) and float(cfg.enemies.big.weight) != 0.13, "big enemies unlock in segment 4; the stage's enemy_mix overrides their weight")
	var mix_plan := WavePlanner.plan(mixed, stage.segments)
	var bigs := 0
	var late := 0
	for i in mix_plan.size():
		var counts := WavePlanner.merged(mix_plan[i])
		if i < 3:
			t.check(not counts.has("big"), "no big enemies before segment 4 (segment %d)" % (i + 1))
			continue
		bigs += int(counts.get("big", 0))
		for type in counts:
			late += int(counts[type])
	t.check(bigs > 0 and float(bigs) / late > 0.02 and float(bigs) / late < 0.045, "big enemies are ~3%% of segments 4-10 (got %.3f)" % (float(bigs) / late))
	var elites: Array = mix_plan.map(func(seg): return int(WavePlanner.merged(seg).get("elite", 0)))
	t.check(elites == [0, 0, 0, 0, 1, 0, 0, 1, 1], "one elite each in segments 5, 8 and 9 (got %s)" % [elites])
	t.check(stage.towers == ["gun", "missile", "slower"], "first stage hands out the gun, the missile and the slower")
	var segments: Array = stage.segments
	_check_stage_time(cfg, segments)
	var first_track := _segment_track(stage, 0)
	var first := Orbit.new(float(cfg.orbit.a) * first_track, float(cfg.orbit.b) * first_track)
	var gun_cover := first.coverage_ratio(float(cfg.slot.towers.gun.range))
	t.check(gun_cover >= 0.65 and gun_cover <= 0.75, "the first segments' short track is ~70%% inside the gun's range (got %.2f)" % gun_cover)
	t.check(_segment_track(stage, segments.size() - 1) > first_track, "later segments use a wider track")
	for i in segments.size():
		var spawners: Array = segments[i].spawns.keys()
		t.check(spawners == (["outer_e", "inner_e"] if i >= 5 else ["inner_e"] if i < 3 else ["outer_e"]) + ["core_e"], "segment %d spawns from %s" % [i + 1, spawners])
	t.check(is_equal_approx(float(stage.tracks.core), float(stage.tracks.inner) / 2.0), "the core track is half the inner one")
	t.check(stage.spawners.core_e.track == "core" and stage.spawners.core_e.enemies == ["normal"] and stage.spawners.core_e.group.map(func(n): return int(n)) == [1, 1], "the core spawner sends basic enemies one at a time")
	var core_counts: Array = segments.map(func(s): return int(s.spawns.core_e))
	t.check(core_counts.all(func(n): return n == core_counts[0] and n > 0 and n <= 60), "the core spawner sends a few, the same every segment from the first (got %s)" % [core_counts])
	var core_plan := WavePlanner.plan(mixed, segments, stage.spawners)
	t.check(core_plan.all(func(seg): return seg.core_e.keys() == ["normal"]), "the core track gets only basic enemies, even once big ones unlock")
	var enemies := WavePlanner.stage_enemies(cfg.enemies, stage)
	t.check(enemies.keys() == stage.enemies, "stage_enemies keeps only the stage's types")
	var spawns: Array = segments.map(func(s): return s.spawns)
	var a := WavePlanner.plan(enemies, segments)
	t.check(a.size() == segments.size(), "plan has one entry per stage segment")
	for i in a.size():
		t.check(a[i].keys() == spawns[i].keys(), "segment %d plans every spawner it uses" % i)
		for spawner in a[i]:
			var total := 0
			for type in a[i][spawner]:
				total += int(a[i][spawner][type])
				t.check(type in stage.enemies, "%s belongs to the stage" % type)
				t.check(int(enemies[type].get("unlock", 0)) <= i, "%s must not appear before unlock" % type)
			t.check(total == int(spawns[i][spawner]), "segment %d spawner %s spawns its count" % [i, spawner])
	for type in enemies.keys().filter(func(k): return float(enemies[k].get("weight", 0.0)) > 0.0):
		var unlock := int(enemies[type].unlock)
		if unlock < a.size():
			t.check(WavePlanner.merged(a[unlock]).has(type), "%s guaranteed on its unlock segment" % type)
	var shares := WavePlanner.plan({"normal": {"unlock": 0, "weight": 3}, "big": {"unlock": 0, "weight": 1}}, [{"spawns": {"x": 4}}, {"spawns": {"x": 11}}])
	t.check(shares[1].x == {"normal": 8, "big": 3}, "counts follow the weights exactly: 11 at 3:1 -> 8.25 / 2.75 -> 8 / 3 (got %s)" % [shares[1].x])
	t.check(shares[0].x == {"normal": 3, "big": 1}, "a newly unlocked type gets one, the rest split by weight")
	var two := WavePlanner.plan({"normal": cfg.enemies.normal}, [{"spawns": {"x": 2, "y": 3}}])
	t.check(WavePlanner.merged(two[0]) == {"normal": 5}, "merged sums a segment's spawners")
	var types := {"normal": {"unlock": 0, "weight": 1}, "elite": {}}
	var fixed := WavePlanner.plan(types, [{"spawns": {"x": 5, "y": 2}, "fixed": {"elite": 2}}, {"spawns": {"x": 50}}])
	t.check(fixed[0].x == {"elite": 2, "normal": 3} and fixed[0].y == {"normal": 2}, "a segment's fixed enemies are part of its first spawner's count")
	t.check(fixed[1].x == {"normal": 50}, "types without a weight appear only where fixed")
	var picky := WavePlanner.plan({"normal": {"unlock": 0, "weight": 1}, "big": {"unlock": 0, "weight": 1}}, [{"spawns": {"x": 40, "y": 40}}], {"y": {"enemies": ["normal"]}})
	t.check(picky[0].y == {"normal": 40} and picky[0].x.has("big"), "a spawner that lists its enemies sends only those")
	for s in cfg.stages:
		for key in ["name", "enemies", "tracks", "spawners", "segments", "hp_mult", "clear_bonus"]:
			t.check(s.has(key), "stage %s has %s" % [s.get("name", "?"), key])
		for id in s.spawners:
			t.check(s.tracks.has(s.spawners[id].track), "stage %s spawner %s rides a defined track" % [s.name, id])
		for segment in s.segments:
			t.check(segment.spawns.keys().all(func(id): return s.spawners.has(id)), "stage %s segments spawn from defined spawners" % s.name)
		t.check(s.segments.slice(0, -1).all(func(segment): return segment.has("shards")), "stage %s segments say what passing them first pays (shards)" % s.name)
		t.check(not s.segments.back().has("shards"), "stage %s: the last segment pays only the stage clear" % s.name)


## Stage time is the balancing backbone: 9 segments that spawn for their `spawn_seconds` and then wait their
## `clear_seconds`, longer as the stage goes on; the last one's clear seconds are the time limit. ~10 min in
## all; spawns grow from a few per second to thousands per minute.
func _check_stage_time(cfg: Dictionary, segments: Array) -> void:
	var timing: Array = segments.map(func(s): return [int(s.spawn_seconds), int(s.clear_seconds)])
	t.check(timing == [[30, 10], [30, 10], [30, 10], [45, 15], [45, 15], [45, 15], [60, 20], [60, 20], [90, 60]], "segments: 3 × 30/10 s, 3 × 45/15 s, 2 × 60/20 s, then 90 s of spawns and 60 s to clear (got %s)" % [timing])
	var total: float = timing.reduce(func(sum, pair): return sum + pair[0] + pair[1], 0.0)
	t.check(absf(total - 610.0) < 1.0, "a full stage takes ~10 min (got %.1f min)" % (total / 60.0))
	var per_minute := segments.map(func(s): return float(s.spawns.values().reduce(func(a, n): return a + int(n), 0)) / (float(s.spawn_seconds) / 60.0))
	t.check(per_minute[0] >= 10.0 and per_minute[0] < 300.0, "the first segment spawns at most a few per second (got %.0f per minute)" % per_minute[0])
	t.check(per_minute[-1] >= 1000.0 and per_minute[-1] < 10000.0, "the last segment spawns thousands per minute (got %.0f)" % per_minute[-1])
	t.check(range(1, per_minute.size()).all(func(i): return per_minute[i] > per_minute[i - 1]), "spawns grow every segment")
	t.check(range(1, segments.size()).all(func(i): return int(segments[i].group[1]) >= int(segments[i - 1].group[1])), "spawn groups never shrink")


## Track scale of the first spawner a segment uses.
func _segment_track(stage: Dictionary, index: int) -> float:
	var spawner: String = stage.segments[index].spawns.keys()[0]
	return float(stage.tracks[stage.spawners[spawner].track])


func _test_spawn_schedule() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var schedule := WavePlanner.spawn_schedule({"normal": 3, "fast": 2}, 10.0, rng)
	t.check(schedule.size() == 5, "schedule spawns every enemy")
	t.check(schedule.back().time < 10.0, "all spawns inside window")
	var is_sorted := true
	for i in range(1, schedule.size()):
		is_sorted = is_sorted and schedule[i].time >= schedule[i - 1].time
	t.check(is_sorted, "schedule is time-ordered")
	var grouped := WavePlanner.spawn_schedule({"normal": 7}, 9.0, rng, 3, 0.2)
	var times := grouped.map(func(e): return snappedf(e.time, 0.001))
	t.check(times == [0.0, 0.2, 0.4, 3.0, 3.2, 3.4, 6.0], "groups of 3, 0.2s apart inside a group, groups spread over the window (got %s)" % [times])
	var single := WavePlanner.spawn_schedule({"normal": 4}, 8.0, rng, 1, 0.2)
	var stage := {"segments": [{"spawns": {"a": 1, "b": 1}, "group": [4, 7]}, {"spawns": {"a": 1}}], "spawners": {"a": {}, "b": {"group": [1, 1]}}}
	t.check(WavePlanner.group_range(stage, 0, "a", {"size": 3}) == [4, 7], "a segment's group size applies to its spawners")
	t.check(WavePlanner.group_range(stage, 0, "b", {"size": 3}) == [1, 1], "a spawner's own group size wins")
	t.check(WavePlanner.group_range(stage, 1, "a", {"size": 3}) == [3, 3] and WavePlanner.group_range(stage, 1, "a", {}) == [1, 1], "without either, spawn_group.size (else 1)")
	var ranged := WavePlanner.spawn_schedule({"normal": 15}, 9.0, rng, 4, 0.2, 7)
	var sizes := {}
	for entry in ranged:
		sizes[entry.group] = int(sizes.get(entry.group, 0)) + 1
	var groups: Array = sizes.keys()
	var full_ok := groups.slice(0, groups.size() - 1).all(func(g): return sizes[g] >= 4 and sizes[g] <= 7)
	t.check(ranged.size() == 15 and full_ok and sizes[groups.back()] <= 7, "ranged groups hold 4..7 enemies (last one may be smaller): %s" % [sizes.values()])
	var in_group_gap := true
	for i in range(1, ranged.size()):
		if ranged[i].group == ranged[i - 1].group:
			in_group_gap = in_group_gap and is_equal_approx(ranged[i].time - ranged[i - 1].time, 0.2)
	t.check(in_group_gap, "members of a ranged group spawn 0.2s apart")
	var rng_a := RandomNumberGenerator.new()
	var rng_b := RandomNumberGenerator.new()
	rng_a.seed = 5
	rng_b.seed = 5
	t.check(WavePlanner.spawn_schedule({"normal": 15}, 9.0, rng_a, 4, 0.2, 7) == WavePlanner.spawn_schedule({"normal": 15}, 9.0, rng_b, 4, 0.2, 7), "ranged groups are seeded")
	t.check(single.map(func(e): return e.time) == [0.0, 2.0, 4.0, 6.0], "group size 1 = evenly spaced singles")


func _test_xp() -> void:
	var xp_cfg := {"base": 5, "growth": 3}
	var start := XpTrack.initial()
	var partial := XpTrack.gain(start, 4, xp_cfg)
	t.check(partial.xp == 4 and partial.pending == 0, "below threshold accumulates xp")
	t.check(start.xp == 0, "gain does not mutate input")
	var leveled := XpTrack.gain(partial, 1, xp_cfg)
	t.check(leveled.level == 1 and leveled.xp == 0 and leveled.pending == 1, "reaching threshold levels up")
	var multi := XpTrack.gain(start, 5 + 8 + 2, xp_cfg)
	t.check(multi.level == 2 and multi.xp == 2 and multi.pending == 2, "large gain levels up multiple times")
	t.check(XpTrack.ratio(partial, xp_cfg) == 0.8, "ratio is xp over threshold")
	var consumed := XpTrack.consume_pick(multi)
	t.check(consumed.pending == 1 and multi.pending == 2, "consume_pick decrements a copy")


func _test_targeting_cycle() -> void:
	t.check(Targeting.MODES.size() == 7 and Targeting.label("random") == "무작위", "seven targeting modes, random among them")
	t.check(Targeting.next("first") == "last", "next advances in order")
	t.check(Targeting.next(Targeting.MODES.back()) == Targeting.MODES[0], "next wraps around")
	t.check(Targeting.previous(Targeting.MODES[0]) == Targeting.MODES.back(), "previous wraps around")
	t.check(Targeting.is_valid("closest") and not Targeting.is_valid("bogus"), "is_valid checks mode names")
	t.check(Targeting.label("weakest") == "최저 체력", "modes have Korean labels")


## A config whose tower has one plain muzzle (the base config has none).
func _with_tower(cfg: Dictionary) -> Dictionary:
	return cfg.merged({"muzzle": cfg.muzzle.merged({"count": 1, "loadout": [[]]}, true)}, true)


func _muzzle_cfg() -> Dictionary:
	return {"max": 3, "ability_slots": 2, "default_targeting": "first", "exclusive_abilities": ["homing", "laser"]}


func _test_tower_build_muzzles() -> void:
	var build := TowerBuild.create("gun", _muzzle_cfg())
	t.check(build.muzzles.size() == 1, "tower starts with one muzzle")
	t.check(build.muzzles[0].targeting == "first", "muzzle starts with default targeting")
	var two := TowerBuild.with_muzzle(build, _muzzle_cfg())
	t.check(two.muzzles.size() == 2 and build.muzzles.size() == 1, "with_muzzle returns a new build")
	var three := TowerBuild.with_muzzle(two, _muzzle_cfg())
	t.check(not TowerBuild.can_add_muzzle(three, _muzzle_cfg()), "muzzle count is capped")
	var retargeted := TowerBuild.with_targeting(three, 1, "weakest")
	t.check(retargeted.muzzles[1].targeting == "weakest", "targeting is per muzzle")
	t.check(retargeted.muzzles[0].targeting == "first" and three.muzzles[1].targeting == "first", "other muzzles and input untouched")
	t.check(build.muzzles[0].prefer == [], "muzzle starts preferring any enemy type")
	var preferring := TowerBuild.with_prefer(three, 2, ["regen"])
	t.check(preferring.muzzles[2].prefer == ["regen"] and three.muzzles[2].prefer == [], "prefer is per muzzle and immutable")


func _test_tower_build_abilities() -> void:
	var cfg := _muzzle_cfg()
	var build := TowerBuild.with_muzzle(TowerBuild.create("gun", cfg), cfg)
	var poisoned := TowerBuild.with_ability(build, 0, "poison", cfg)
	t.check(poisoned.muzzles[0].abilities == ["poison"], "ability attached to chosen muzzle")
	t.check(build.muzzles[0].abilities.is_empty(), "with_ability does not mutate input")
	t.check(TowerBuild.eligible_muzzles(poisoned, "poison", cfg) == [1], "same ability cannot stack on one muzzle")
	var full := TowerBuild.with_ability(poisoned, 0, "splash", cfg)
	t.check(TowerBuild.eligible_muzzles(full, "slow", cfg) == [1], "full muzzle is not eligible")
	var all_full := TowerBuild.with_ability(TowerBuild.with_ability(full, 1, "slow", cfg), 1, "homing", cfg)
	t.check(TowerBuild.eligible_muzzles(all_full, "poison", cfg).is_empty(), "no eligible muzzle when all slots full")
	var homing := TowerBuild.with_ability(build, 0, "homing", cfg)
	t.check(TowerBuild.eligible_muzzles(homing, "laser", cfg) == [1], "laser and homing exclude each other")
	var lasered := TowerBuild.with_ability(build, 1, "laser", cfg)
	t.check(TowerBuild.eligible_muzzles(lasered, "homing", cfg) == [0], "homing cannot join a laser muzzle")


func _test_install_costs() -> void:
	var cfg := {"max": 4, "ability_slots": 2, "default_targeting": "first", "count": 0, "unlocked": 2,
		"install_costs": [5, 15, 30, 60], "loadout": [[], ["laser"], ["splash"], ["homing"]]}
	var empty := TowerBuild.create("gun", cfg)
	t.check(empty.muzzles.is_empty() and TowerBuild.install_cost(empty, cfg) == 5, "first install (the tower itself) costs install_costs[0]")
	var one := TowerBuild.with_muzzle(empty, cfg)
	t.check(one.muzzles.size() == 1 and one.muzzles[0].abilities.is_empty(), "first muzzle is the plain gun")
	t.check(TowerBuild.install_cost(one, cfg) == 15, "next install costs the next price")
	var two := TowerBuild.with_muzzle(one, cfg)
	t.check(two.muzzles[1].abilities == ["laser"], "added muzzles carry their loadout ability")
	t.check(TowerBuild.install_cost(two, cfg) == -1, "nothing to install past the unlocked count")
	t.check(TowerBuild.install_cost(two, cfg.merged({"unlocked": 9}, true)) == 30, "unlocks raise the install limit")
	var full := TowerBuild.with_muzzle(TowerBuild.with_muzzle(two, cfg), cfg)
	t.check(TowerBuild.install_cost(full, cfg.merged({"unlocked": 9}, true)) == -1, "install stops at the muzzle cap")


func _test_tower_build_upgrades() -> void:
	var tower_cfg := {"range": 200.0, "damage": 10.0, "interval": 0.5}
	var upgrades := {
		"tower_damage": {"mult": 1.25}, "tower_rate": {"mult": 1.25}, "tower_range": {"add": 20},
	}
	var build := TowerBuild.create("gun", _muzzle_cfg())
	for key in ["tower_damage", "tower_damage", "tower_rate", "tower_range"]:
		build = TowerBuild.with_upgrade(build, key, upgrades[key])
	var stats := TowerBuild.stats(build, tower_cfg)
	t.check(is_equal_approx(stats.damage, 10.0 * 1.25 * 1.25), "damage upgrades multiply")
	t.check(is_equal_approx(stats.interval, 0.5 / 1.25), "rate upgrade shortens interval")
	t.check(is_equal_approx(stats.range, 220.0), "range upgrade adds")


func _test_hero_build() -> void:
	var hero_cfg := {"damage": 3.0, "radius": 50.0, "interval": 0.5}
	var upgrades := {"hero_damage": {"mult": 2.0}, "hero_radius": {"add": 10}, "hero_rate": {"mult": 0.8}}
	var hero := HeroBuild.create(hero_cfg)
	var stronger := HeroBuild.with_upgrade(hero, "hero_damage", upgrades.hero_damage)
	t.check(stronger.damage == 6.0 and hero.damage == 3.0, "hero damage upgrade returns a copy")
	t.check(HeroBuild.with_upgrade(hero, "hero_radius", upgrades.hero_radius).radius == 60.0, "radius upgrade adds")
	t.check(is_equal_approx(HeroBuild.with_upgrade(hero, "hero_rate", upgrades.hero_rate).interval, 0.4), "rate upgrade shortens interval")


func _test_muzzle_progression() -> void:
	var unlocks := [3, 7, 12]
	t.check(Progression.muzzle_count(0, unlocks) == 1, "one muzzle at level 0")
	t.check(Progression.muzzle_count(3, unlocks) == 2, "second muzzle at first unlock level")
	t.check(Progression.muzzle_count(20, unlocks) == 4, "all unlocks reached")
	t.check(Progression.next_muzzle_level(3, unlocks) == 7, "next unlock after current level")
	t.check(Progression.next_muzzle_level(12, unlocks) == -1, "no next unlock at the end")


func _test_ability_penalties() -> void:
	var cfg := _muzzle_cfg()
	var tower_cfg := {"range": 200.0, "damage": 10.0, "interval": 0.5}
	var abilities := {"homing": {"damage_mult": 2.0, "interval_mult": 3.0}, "poison": {"damage_mult": 0.5}}
	var build := TowerBuild.with_ability(TowerBuild.create("gun", cfg), 0, "homing", cfg)
	build = TowerBuild.with_ability(build, 0, "poison", cfg)
	build = TowerBuild.with_muzzle(build, cfg)
	var armed := TowerBuild.muzzle_stats(build, 0, tower_cfg, abilities)
	t.check(is_equal_approx(armed.damage, 10.0) and is_equal_approx(armed.interval, 1.5), "ability modifiers multiply per muzzle")
	var plain := TowerBuild.muzzle_stats(build, 1, tower_cfg, abilities)
	t.check(plain.damage == 10.0 and plain.interval == 0.5, "other muzzles unaffected")
	t.check(armed.range == 200.0, "abilities keep tower range")


func _test_card_pool() -> void:
	var cfg: Dictionary = t.load_config()
	var run := CardPool.new_run(_with_tower(cfg))
	var ids := CardPool.eligible(run, cfg).map(func(card): return CardPool.id(card))
	t.check("ability:splash" in ids and "upgrade:hero_radius" in ids and "upgrade:tower_damage" in ids, "fresh run with a tower offers abilities and upgrades")
	t.check(not ids.any(func(id): return id.begins_with("muzzle")), "muzzle count is not a card")
	var damage_card := {"kind": "upgrade", "key": "tower_damage"}
	var max_damage := CardPool.max_picks(damage_card, cfg)
	t.check(CardPool.remaining(run, damage_card, cfg) == max_damage, "nothing picked yet")
	var picked := CardPool.apply(run, damage_card, cfg)
	t.check(CardPool.picked(picked, damage_card) == 1 and CardPool.picked(run, damage_card) == 0, "apply counts picks immutably")
	for i in max_damage - 1:
		picked = CardPool.apply(picked, damage_card, cfg)
	t.check(CardPool.remaining(picked, damage_card, cfg) == 0, "remaining reaches zero")
	t.check(not ("upgrade:tower_damage" in CardPool.eligible(picked, cfg).map(func(c): return CardPool.id(c))), "card hidden after max picks")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var hand := CardPool.deal(run, cfg, 3, rng)
	var unique := {}
	for card in hand:
		unique[CardPool.id(card)] = true
	t.check(hand.size() == 3 and unique.size() == 3, "deal returns distinct cards")
	var slowed := CardPool.apply(run, {"kind": "ability", "key": "slow"}, cfg, 0)
	t.check(slowed.build.muzzles[0].abilities == ["slow"], "apply attaches ability to given muzzle")
	var hero_up := CardPool.apply(run, {"kind": "upgrade", "key": "hero_damage"}, cfg)
	t.check(hero_up.hero.damage > run.hero.damage and hero_up.build == run.build, "hero upgrade leaves tower unchanged")


func _test_tower_from_meta() -> void:
	var cfg: Dictionary = t.load_config()
	t.check(int(cfg.muzzle.count) == 0 and int(cfg.muzzle.unlocked) >= 1, "runs start without a tower, which is installed in-stage")
	var run := CardPool.new_run(cfg)
	t.check(run.build.muzzles.is_empty() and not run.tower_ready, "no muzzles -> no tower")
	var ids := CardPool.eligible(run, cfg).map(func(card): return CardPool.id(card))
	t.check(not ids.is_empty() and ids.all(func(id): return id.begins_with("upgrade:hero_")), "only hero cards without a tower (got %s)" % [ids])
	var armed := CardPool.new_run(cfg.merged({"muzzle": cfg.muzzle.merged({"count": 3}, true)}, true))
	t.check(armed.tower_ready and armed.build.muzzles.size() == 3, "muzzle count builds the tower")
	for i in 3:
		t.check(armed.build.muzzles[i].abilities == cfg.muzzle.loadout[i], "muzzle %d gets its loadout abilities" % i)
	var locked_cfg := cfg.merged({"abilities": cfg.abilities.merged({"laser": cfg.abilities.laser.merged({"locked": true}, true)}, true)}, true)
	var ids_locked := CardPool.eligible(CardPool.new_run(_with_tower(cfg)), locked_cfg).map(func(card): return CardPool.id(card))
	t.check(not ("ability:laser" in ids_locked), "locked abilities are never dealt")

