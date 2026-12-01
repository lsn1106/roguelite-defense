extends RefCounted
## Tower fusion (TowerFusion): A → B removes A and gives B xp; levels raise stats; level 3 picks a tech.

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_levels()
	_test_new_tower()
	_test_fuse()
	_test_max_level()
	_test_tech()
	_test_level_stats()
	_test_tech_stats()
	_test_concepts()


func _cfg() -> Dictionary:
	return t.load_config()


## A build holding slot towers of `kinds`, in order.
func _build(kinds: Array) -> Dictionary:
	var cfg := _cfg()
	var build := TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true))
	for kind in kinds:
		build = TowerBuild.with_tower(build, kind, cfg.slot.towers[kind], cfg.muzzle)
	return build


## `build` with muzzle `index` fused up `times` times (fresh guns as material).
func _leveled_missile(times: int) -> Dictionary:
	var build := _build(["missile"])
	for i in times:
		build = TowerBuild.with_tower(build, "missile", _cfg().slot.towers.missile, _cfg().muzzle)
		build = TowerFusion.fuse(build, 1, 0, _cfg().slot.fusion)
	return build


func _leveled(times: int) -> Dictionary:
	var build := _build(["gun"])
	var fusion: Dictionary = _cfg().slot.fusion
	for i in times:
		build = TowerBuild.with_tower(build, "gun", _cfg().slot.towers.gun, _cfg().muzzle)
		build = TowerFusion.fuse(build, 1, 0, fusion)
	return build


func _test_levels() -> void:
	var levels := [1, 3, 6, 10]
	var got := [0, 1, 2, 3, 9, 10, 99].map(func(xp): return TowerFusion.level_for(xp, levels))
	t.check(got == [1, 2, 2, 3, 4, 5, 5], "xp thresholds set the level, capped at the top (got %s)" % str(got))
	t.check(TowerFusion.max_level(levels) == 5, "max level is one past the thresholds")


func _test_new_tower() -> void:
	var muzzle: Dictionary = _build(["gun"]).muzzles[0]
	t.check(int(muzzle.level) == 1 and int(muzzle.xp) == 0 and muzzle.tech == "", "a new tower starts at level 1 without a tech")


func _test_fuse() -> void:
	var fusion: Dictionary = _cfg().slot.fusion
	var build := _build(["gun", "missile", "gun"])
	t.check(not TowerFusion.can_fuse(build, 1, 1, fusion), "a tower cannot fuse into itself")
	t.check(TowerFusion.can_fuse(build, 1, 2, fusion), "different kinds can fuse")
	var fused := TowerFusion.fuse(build, 0, 2, fusion)
	t.check(fused.muzzles.size() == 2 and build.muzzles.size() == 3, "fusing removes the material and returns a new build")
	var into: Dictionary = fused.muzzles[TowerFusion.fused_index(0, 2)]
	t.check(into.kind == "gun" and int(into.xp) == 1 and int(into.level) == 2, "the target gains xp and levels up")
	t.check(fused.muzzles[0].kind == "missile" and int(fused.muzzles[0].level) == 1, "other towers stay")
	t.check(TowerFusion.fused_index(2, 0) == 0 and TowerFusion.fused_index(0, 2) == 1, "the target index shifts when the material sat before it")


func _test_max_level() -> void:
	var fusion: Dictionary = _cfg().slot.fusion
	var top := _leveled(int(fusion.xp_levels.back()))
	top = TowerBuild.with_tower(top, "gun", _cfg().slot.towers.gun, _cfg().muzzle)
	t.check(int(top.muzzles[0].level) == TowerFusion.max_level(fusion.xp_levels), "enough fusions reach the max level")
	t.check(not TowerFusion.can_fuse(top, 1, 0, fusion), "a max-level tower takes no more material")


func _test_tech() -> void:
	var fusion: Dictionary = _cfg().slot.fusion
	var below := _leveled(1)
	t.check(not TowerFusion.needs_tech(below.muzzles[0], fusion), "no tech before the tech level")
	var build := _leveled(int(fusion.xp_levels[int(fusion.tech_level) - 2]))
	var gun: Dictionary = build.muzzles[0]
	t.check(int(gun.level) == int(fusion.tech_level) and TowerFusion.needs_tech(gun, fusion), "reaching the tech level asks for a tech")
	t.check(gun.techs.keys() == ["sniper", "buckshot"], "the gun offers sniper and buckshot")
	t.check(TowerFusion.can_choose_tech(gun, "sniper", fusion) and TowerFusion.can_choose_tech(gun, "buckshot", fusion), "both gun techs can be picked")
	t.check(not TowerFusion.can_choose_tech(gun, "minigun", fusion), "unknown techs cannot be picked")
	var teched := TowerFusion.with_tech(build, 0, "buckshot")
	t.check(teched.muzzles[0].tech == "buckshot" and build.muzzles[0].tech == "", "with_tech returns a new build")
	t.check(not TowerFusion.needs_tech(teched.muzzles[0], fusion) and not TowerFusion.can_choose_tech(teched.muzzles[0], "buckshot", fusion), "a tech is picked once")


func _test_level_stats() -> void:
	var cfg := _cfg()
	var growth: Array = cfg.slot.towers.gun.growth
	var base := TowerBuild.muzzle_stats(_build(["gun"]), 0, cfg.towers.gun, cfg.abilities)
	t.check(int(base.pierce) == 0 and int(base.shots) == 1, "a level-1 gun fires one bullet that stops at its first hit")
	var two := TowerBuild.muzzle_stats(_leveled(1), 0, cfg.towers.gun, cfg.abilities)
	t.check(is_equal_approx(two.damage, base.damage * float(growth[1].damage_mult)) and int(two.pierce) == int(growth[1].pierce), "levels raise damage and pierce from the growth table")
	var pierces: Array = growth.map(func(g): return int(g.get("pierce", 0)))
	t.check(pierces[0] == 0 and pierces.back() > pierces[0] and range(1, pierces.size()).all(func(i): return pierces[i] >= pierces[i - 1]), "gun pierce grows with level")


func _test_tech_stats() -> void:
	var cfg := _cfg()
	var fusion: Dictionary = cfg.slot.fusion
	var times := int(fusion.xp_levels[int(fusion.tech_level) - 2])
	var plain := TowerBuild.muzzle_stats(_leveled(times), 0, cfg.towers.gun, cfg.abilities)
	var buck := TowerBuild.muzzle_stats(TowerFusion.with_tech(_leveled(times), 0, "buckshot"), 0, cfg.towers.gun, cfg.abilities)
	var tech: Dictionary = cfg.slot.towers.gun.techs.buckshot
	t.check(int(buck.shots) > 1 and buck.spread > 0.0, "buckshot fires a fan of bullets")
	var buck_levels: Array = range(int(fusion.tech_level), int(fusion.xp_levels.size()) + 2).map(func(level):
		var leveled := _leveled(0 if level == 1 else int(fusion.xp_levels[level - 2]))
		return TowerBuild.muzzle_stats(TowerFusion.with_tech(leveled, 0, "buckshot"), 0, cfg.towers.gun, cfg.abilities))
	t.check(buck_levels.map(func(st): return int(st.shots)) == [5, 10, 20], "buckshot fans grow 5 → 10 → 20 pellets with level")
	t.check(buck_levels.map(func(st): return int(st.pierce)) == [0, 0, 0], "buckshot pellets never pierce")
	t.check(buck_levels.map(func(st): return roundi(st.spread)) == [48, 60, 72], "the buckshot fan widens with level: 48° → 60° → 72°")
	t.check(is_equal_approx(buck_levels[0].interval, 1.28), "a Lv3 buckshot fires every 1.28 s (got %.2f)" % buck_levels[0].interval)
	t.check(float(buck_levels.back().damage) >= 10.0, "a top-level buckshot pellet deals 10 or more, one-shotting a normal enemy (got %.1f)" % buck_levels.back().damage)
	t.check(bool(buck.any_range) and not bool(plain.any_range), "buckshot fires at enemies beyond its range; the plain gun does not")
	t.check(is_equal_approx(buck.damage, plain.damage * float(tech.damage_mult)), "buckshot bullets deal reduced damage")
	var missile := _build(["missile"])
	for i in times:
		missile = TowerBuild.with_tower(missile, "missile", cfg.slot.towers.missile, cfg.muzzle)
		missile = TowerFusion.fuse(missile, 1, 0, fusion)
	t.check(TowerFusion.needs_tech(missile.muzzles[0], fusion) and missile.muzzles[0].techs.keys() == ["cluster", "tractor"], "the missile offers cluster and tractor")
	var cluster := TowerFusion.with_tech(missile, 0, "cluster")
	t.check("splash" in cluster.muzzles[0].abilities and "homing" in cluster.muzzles[0].abilities, "cluster missiles explode on hit")
	var missile_stats := TowerBuild.muzzle_stats(missile, 0, cfg.towers.gun, cfg.abilities)
	var first := TowerBuild.muzzle_stats(_build(["missile"]), 0, cfg.towers.gun, cfg.abilities)
	t.check(first.interval >= 2.0 and first.damage >= 10.0, "a Lv1 missile fires every 2 s or slower and hits for 10 or more (got %.2f s, %.1f)" % [first.interval, first.damage])
	var tractor_three := TowerBuild.muzzle_stats(TowerFusion.with_tech(missile, 0, "tractor"), 0, cfg.towers.gun, cfg.abilities)
	t.check(int(missile.muzzles[0].level) == int(fusion.tech_level) and tractor_three.interval >= 3.0, "a Lv3 tractor missile fires every 3 s or slower (got %.2f s)" % tractor_three.interval)
	var cluster_stats := TowerBuild.muzzle_stats(cluster, 0, cfg.towers.gun, cfg.abilities)
	t.check(cluster_stats.interval >= 3.0 and cluster_stats.damage < missile_stats.damage, "a Lv3 cluster missile fires every 3 s or slower, with a smaller hit (got %.2f s)" % cluster_stats.interval)
	var radii: Array = range(int(fusion.tech_level), int(fusion.xp_levels.size()) + 2).map(func(level):
		var leveled := _leveled_missile(int(fusion.xp_levels[level - 2]))
		return float(TowerBuild.muzzle_stats(TowerFusion.with_tech(leveled, 0, "cluster"), 0, cfg.towers.gun, cfg.abilities).splash_radius))
	t.check(radii == [70.0, 104.0, 156.0], "cluster blasts widen with level: 70 → 104 → 156 (got %s)" % [radii])
	t.check(float(missile_stats.splash_radius) == 0.0, "towers without the splash ability have no blast radius")
	var top_cluster := TowerBuild.muzzle_stats(DpsBench.build(cfg, [{"kind": "missile", "level": TowerFusion.max_level(fusion.xp_levels), "tech": "cluster"}]), 0, cfg.towers.gun, cfg.abilities)
	t.check(top_cluster.interval >= 3.0, "a top-level cluster missile fires every 3 s or slower (got %.2f s)" % top_cluster.interval)
	var sniper_stats := TowerBuild.muzzle_stats(DpsBench.build(cfg, [{"kind": "gun", "level": 3, "tech": "sniper"}]), 0, cfg.towers.gun, cfg.abilities)
	var plain_gun := TowerBuild.muzzle_stats(DpsBench.build(cfg, [{"kind": "gun", "level": 1}]), 0, cfg.towers.gun, cfg.abilities)
	t.check(sniper_stats.jitter == [0.0, 4.0], "the sniper scatters 0~+4° toward the target's motion (got %s)" % [sniper_stats.jitter])
	t.check(plain_gun.jitter == [-float(cfg.towers.gun.jitter_deg), float(cfg.towers.gun.jitter_deg)], "other shots scatter evenly by the tower's jitter_deg (got %s)" % [plain_gun.jitter])
	t.check(absf(top_cluster.damage - 19.0) < 0.5, "a top-level cluster blast hits for about 19 (got %.2f)" % top_cluster.damage)
	var mid_cluster := TowerBuild.muzzle_stats(DpsBench.build(cfg, [{"kind": "missile", "level": int(fusion.tech_level), "tech": "cluster"}]), 0, cfg.towers.gun, cfg.abilities)
	t.check(absf(mid_cluster.damage - 9.0) < 0.5, "a cluster blast at the tech level hits for about 9 (got %.2f)" % mid_cluster.damage)
	var slower := _build(["slower"])
	for i in times:
		slower = TowerBuild.with_tower(slower, "slower", cfg.slot.towers.slower, cfg.muzzle)
		slower = TowerFusion.fuse(slower, 1, 0, fusion)
	t.check(TowerFusion.needs_tech(slower.muzzles[0], fusion) and slower.muzzles[0].techs.keys() == ["sticky", "frost"], "the slower offers sticky throw and frost spray")
	var slower_stats := TowerBuild.muzzle_stats(slower, 0, cfg.towers.gun, cfg.abilities)
	var frost_stats := TowerBuild.muzzle_stats(TowerFusion.with_tech(slower, 0, "frost"), 0, cfg.towers.gun, cfg.abilities)
	t.check(frost_stats.range < slower_stats.range * 0.6, "frost spray is close range")
	t.check("sticky" in TowerFusion.with_tech(slower, 0, "sticky").muzzles[0].abilities and "frost" in TowerFusion.with_tech(slower, 0, "frost").muzzles[0].abilities, "each slower tech grants its ability")
	var tractor := TowerFusion.with_tech(missile, 0, "tractor")
	t.check("tractor" in tractor.muzzles[0].abilities, "tractor missiles carry the tractor ability")
	var top := missile
	for i in int(fusion.xp_levels.back()) - times:
		top = TowerBuild.with_tower(top, "missile", cfg.slot.towers.missile, cfg.muzzle)
		top = TowerFusion.fuse(top, 1, 0, fusion)
	var top_plain := TowerBuild.muzzle_stats(top, 0, cfg.towers.gun, cfg.abilities)
	var top_tractor := TowerBuild.muzzle_stats(TowerFusion.with_tech(top, 0, "tractor"), 0, cfg.towers.gun, cfg.abilities)
	t.check(int(top.muzzles[0].level) == int(fusion.xp_levels.size()) + 1, "the missile reached the top level")
	t.check(top_tractor.damage > 0.0 and top_tractor.damage < float(cfg.enemies.normal.hp), "a top-level tractor missile cannot one-shot a normal enemy (got %.1f)" % top_tractor.damage)
	t.check(top_tractor.interval >= top_plain.interval * 1.8, "tractor missiles fire about half as often")
	t.check(float(top_tractor.speed_mult) < 1.0 and float(top_plain.speed_mult) == 1.0, "tractor missiles fly slower")
	var sniper := TowerBuild.muzzle_stats(TowerFusion.with_tech(_leveled(times), 0, "sniper"), 0, cfg.towers.gun, cfg.abilities)
	var snipe: Dictionary = cfg.slot.towers.gun.techs.sniper
	t.check(is_equal_approx(sniper.range, plain.range * float(snipe.range_mult)) and is_equal_approx(sniper.damage, plain.damage * float(snipe.damage_mult) * float(snipe.levels.get(str(int(fusion.tech_level)), {}).get("damage_mult", 1.0))), "sniper reaches farther and hits harder")
	t.check(is_equal_approx(sniper.interval, plain.interval * float(snipe.interval_mult)) and int(sniper.shots) == 1, "sniper fires slower, one bullet")
	t.check(sniper.range >= float(cfg.orbit.a), "a sniper reaches the whole outer orbit")
	var top_sniper := TowerBuild.muzzle_stats(DpsBench.build(cfg, [{"kind": "gun", "level": TowerFusion.max_level(fusion.xp_levels), "tech": "sniper"}]), 0, cfg.towers.gun, cfg.abilities)
	t.check(top_sniper.damage >= 90.0, "a top-level sniper hits for 90 or more (got %.1f)" % top_sniper.damage)
	var sniper_muzzle: Dictionary = TowerFusion.with_tech(_leveled(times), 0, "sniper").muzzles[0]
	t.check(sniper_muzzle.prefer == ["elite", "big"], "snipers aim for elites, then big enemies")
	t.check(TowerFusion.with_tech(missile, 0, "tractor").muzzles[0].prefer == ["elite", "big"], "tractor missiles aim for elites, then big enemies")
	t.check(TowerFusion.with_tech(_leveled(times), 0, "buckshot").muzzles[0].prefer == _leveled(times).muzzles[0].prefer, "techs without a preference keep the tower's")
	t.check(int(sniper.pierce) > int(buck.pierce), "sniper bullets pierce deep, buckshot pellets barely")
	var snipe_levels: Array = range(int(fusion.tech_level), int(fusion.xp_levels.size()) + 2).map(func(level):
		return TowerBuild.muzzle_stats(TowerFusion.with_tech(_leveled(int(fusion.xp_levels[level - 2])), 0, "sniper"), 0, cfg.towers.gun, cfg.abilities))
	t.check(snipe_levels.map(func(st): return int(st.pierce)) == [2, 2, 4], "sniper pierce per level: 2 → 2 → 4")
	var hits: Array = snipe_levels.map(func(st): return float(st.damage))
	t.check(hits[0] >= 60.0 and hits[1] > hits[0] and hits[2] > hits[1] and is_equal_approx(hits[2], 91.8), "sniper hits for 60+ at Lv3, rising to 91.8 at Lv5 (got %s)" % [hits])
	var widths: Array = snipe_levels.map(func(st): return float(st.bullet_radius))
	t.check(widths[0] > float(plain.bullet_radius) and widths[1] > widths[0] and widths[2] > widths[1], "sniper bullets are wider than plain ones and widen with level (got %s)" % [widths])
	t.check(not "ride" in sniper_muzzle.abilities, "sniper bullets fly straight (no orbit ride)")


## Every stage tower and tech states its concept (hit type, role) in config, for the report.
func _test_concepts() -> void:
	var cfg := _cfg()
	for kind in cfg.stages[0].towers:
		var tower: Dictionary = cfg.slot.towers[kind]
		for concept in [tower.get("concept", {})] + tower.techs.values().map(func(tech): return tech.get("concept", tower.get("concept", {}))):
			t.check(concept.get("hit") in ["single", "multi", "area", "none"] and concept.get("role") in ["dealer", "support"], "%s states its hit type and role (got %s)" % [kind, concept])
		var build := TowerBuild.with_tower(TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true)), kind, tower, cfg.muzzle)
		t.check(build.muzzles[0].targeting == str(tower.targeting) and Targeting.is_valid(build.muzzles[0].targeting), "%s starts with its own default targeting" % kind)
		for tech in tower.techs:
			var teched: Dictionary = TowerFusion.with_tech(build, 0, tech).muzzles[0]
			t.check(teched.targeting == str(tower.techs[tech].get("targeting", tower.targeting)), "%s %s takes its tech's targeting" % [kind, tech])

