class_name TowerBuild
extends RefCounted
## The single hero tower: tower-wide multipliers plus a list of muzzles.
## A build is an immutable Dictionary:
##   {type, damage_mult, rate_mult, range_bonus,
##    muzzles: [{abilities: [String], targeting: String, prefer: [String], kind?, ...tower def}]}
## `prefer` lists enemy types the muzzle hits first, in priority order (empty = any type).
## Slot towers (with_tower) are muzzles that also carry their config.slot.towers definition: kind, name,
## color, attack ("shot" default, "melee", "pull", "none") and optional damage_mult / interval_mult /
## range / pull / floor / gold_per_sec, and fusion state `level`, `xp`, `tech` (see TowerFusion).



## `muzzle_cfg.count` muzzles (default 1; 0 = no tower yet), muzzle i starting with `loadout[i]` abilities.
static func create(type: String, muzzle_cfg: Dictionary) -> Dictionary:
	var muzzles: Array = []
	for i in int(muzzle_cfg.get("count", 1)):
		muzzles.append(_loadout_muzzle(muzzle_cfg, i))
	return {
		"type": type,
		"damage_mult": 1.0,
		"rate_mult": 1.0,
		"range_bonus": 0.0,
		"muzzles": muzzles,
	}


static func can_add_muzzle(build: Dictionary, muzzle_cfg: Dictionary) -> bool:
	return build.muzzles.size() < int(muzzle_cfg.max)


## Adds the next muzzle, carrying its `loadout` abilities.
static func with_muzzle(build: Dictionary, muzzle_cfg: Dictionary) -> Dictionary:
	assert(can_add_muzzle(build, muzzle_cfg), "muzzle cap reached")
	var muzzles: Array = build.muzzles.duplicate(true)
	muzzles.append(_loadout_muzzle(muzzle_cfg, muzzles.size()))
	return build.merged({"muzzles": muzzles}, true)


## Adds a slot tower of `kind` (definition from config.slot.towers). No cap: over the tower limit the
## slot machine locks instead (see StageRun.is_slot_locked).
static func with_tower(build: Dictionary, kind: String, tower_def: Dictionary, muzzle_cfg: Dictionary) -> Dictionary:
	var muzzles: Array = build.muzzles.duplicate(true)
	var muzzle := tower_def.duplicate(true).merged(_new_muzzle(muzzle_cfg), true)
	if tower_def.has("targeting"):
		muzzle.targeting = str(tower_def.targeting)  # the tower's own default strategy
	muzzles.append(muzzle.merged({"kind": kind, "abilities": tower_def.get("abilities", []).duplicate(), "level": 1, "xp": 0, "tech": ""}, true))
	return build.merged({"muzzles": muzzles}, true)


## Gold price of installing the next muzzle in-stage (the first one is the tower itself),
## or -1 when the 성도 unlock count (`unlocked`) or the cap is reached.
static func install_cost(build: Dictionary, muzzle_cfg: Dictionary) -> int:
	var next: int = build.muzzles.size()
	if next >= int(muzzle_cfg.get("unlocked", 0)) or not can_add_muzzle(build, muzzle_cfg):
		return -1
	return int(muzzle_cfg.install_costs[next])


## Indices of muzzles that have a free slot, do not already carry `ability`, and hold no ability
## that excludes it (`muzzle_cfg.exclusive_abilities`: at most one of them per muzzle).
static func eligible_muzzles(build: Dictionary, ability: String, muzzle_cfg: Dictionary) -> Array[int]:
	var result: Array[int] = []
	for i in build.muzzles.size():
		var abilities: Array = build.muzzles[i].abilities
		if abilities.size() < int(muzzle_cfg.ability_slots) and not (ability in abilities) and not _excluded(abilities, ability, muzzle_cfg):
			result.append(i)
	return result


static func _excluded(abilities: Array, ability: String, muzzle_cfg: Dictionary) -> bool:
	var exclusive: Array = muzzle_cfg.get("exclusive_abilities", [])
	return ability in exclusive and abilities.any(func(a): return a in exclusive)


static func with_ability(build: Dictionary, index: int, ability: String, muzzle_cfg: Dictionary) -> Dictionary:
	assert(index in eligible_muzzles(build, ability, muzzle_cfg), "muzzle %d cannot take %s" % [index, ability])
	return _with_muzzle_field(build, index, "abilities", build.muzzles[index].abilities + [ability])


static func with_targeting(build: Dictionary, index: int, mode: String) -> Dictionary:
	assert(Targeting.is_valid(mode), "unknown targeting mode %s" % mode)
	return _with_muzzle_field(build, index, "targeting", mode)


static func with_prefer(build: Dictionary, index: int, enemy_types: Array) -> Dictionary:
	return _with_muzzle_field(build, index, "prefer", enemy_types)


## Applies a tower_* upgrade from config.upgrades.
static func with_upgrade(build: Dictionary, key: String, upgrade_cfg: Dictionary) -> Dictionary:
	match key:
		"tower_damage":
			return build.merged({"damage_mult": build.damage_mult * float(upgrade_cfg.mult)}, true)
		"tower_rate":
			return build.merged({"rate_mult": build.rate_mult * float(upgrade_cfg.mult)}, true)
		"tower_range":
			return build.merged({"range_bonus": build.range_bonus + float(upgrade_cfg.add)}, true)
	push_error("TowerBuild: unknown upgrade %s" % key)
	return build


## Stats of one muzzle: tower stats times the trade-off multipliers of its abilities, its level's
## `growth` entry and its tech. `pierce` = enemies a bullet passes through, `shots` = bullets per volley
## fanned over `spread` degrees, `speed_mult` = missile flight speed factor, `any_range` = fires at enemies
## beyond range (the bullets still expire at it), `splash_radius` = blast radius, `bullet_radius` = how far beside
## its path a bullet hits, `pierce_bonus` = pierce a tractor missile adds to the bullets it catches,
## `patch_blast_mult` = a sticky line's blast damage as a factor of the blast that sets it off (tech level `blast_mult`),
## `patch_slow_pct` / `patch_seconds` / `patch_lines` = how much a sticky line slows (%), how long it stays on
## (tech level `on_seconds`; it is then off for the ability's `off_seconds`, so interval = on + off) and how many,
## `hold_seconds` = how long a tractor missile holds a caught bullet, `pull` = how far a gauss pulls (orbit scale,
## times its level's `pull_mult`), `chains` = tesla jumps, `blades` / `blade_orbit` = how many blades circle the
## base and how far out, `net_radius` = what a net catches around its target, `hole_seconds` = how long a black
## hole lasts (all four from the tech's level). A tech's
## `levels` ({level: {interval?, shots?, spread?, pierce?, splash_radius?, bullet_radius?, pierce_bonus?}}) sets
## those values outright at that level; its `damage_mult` scales the damage at that level. `jitter` =
## [min, max] scatter in degrees, positive toward the target's motion: a tech's `jitter_deg` pair, else
## ± the tower's `jitter_deg`.
static func muzzle_stats(build: Dictionary, index: int, tower_cfg: Dictionary, abilities_cfg: Dictionary) -> Dictionary:
	var base := stats(build, tower_cfg)
	var muzzle: Dictionary = build.muzzles[index]
	var damage: float = base.damage * float(muzzle.get("damage_mult", 1.0))
	var interval: float = base.interval * float(muzzle.get("interval_mult", 1.0))
	for ability in muzzle.abilities:
		damage *= float(abilities_cfg[ability].get("damage_mult", 1.0))
		interval *= float(abilities_cfg[ability].get("interval_mult", 1.0))
	var growth := _growth(muzzle)
	var tech := _tech(muzzle)
	var tech_level: Dictionary = tech.get("levels", {}).get(str(int(muzzle.get("level", 1))), {})
	damage *= float(growth.get("damage_mult", 1.0)) * float(tech.get("damage_mult", 1.0)) * float(tech_level.get("damage_mult", 1.0))
	interval *= float(growth.get("interval_mult", 1.0)) * float(tech.get("interval_mult", 1.0))
	var reach: float = float(muzzle.range) + build.range_bonus if muzzle.has("range") else base.range
	reach *= float(tech.get("range_mult", 1.0))
	var is_sticky: bool = "sticky" in muzzle.abilities
	var on_seconds := float(tech_level.get("on_seconds", 0.0)) if is_sticky else 0.0
	if is_sticky:
		interval = on_seconds + float(abilities_cfg.sticky.off_seconds)
	return {
		"damage": damage, "interval": float(tech_level.get("interval", interval)), "range": reach,
		"pierce": int(tech_level.pierce) if tech_level.has("pierce") else int(growth.get("pierce", 0)) + int(tech.get("pierce", 0)),
		"shots": int(tech_level.get("shots", tech.get("shots", 1))), "spread": float(tech_level.get("spread", tech.get("spread", 0.0))),
		"speed_mult": float(tech.get("speed_mult", 1.0)), "any_range": bool(tech.get("any_range", false)),
		"splash_radius": float(tech_level.get("splash_radius", abilities_cfg.splash.radius)) if "splash" in muzzle.abilities else 0.0,
		"bullet_radius": float(tech_level.get("bullet_radius", tower_cfg.get("bullet_radius", 0.0))),
		"pierce_bonus": int(tech_level.get("pierce_bonus", 0)),
		"patch_blast_mult": float(tech_level.get("blast_mult", 0.0)) if is_sticky else 0.0,
		"patch_slow_pct": (1.0 - float(abilities_cfg.sticky.factor)) * 100.0 if "sticky" in muzzle.abilities else 0.0,
		"patch_seconds": on_seconds,
		"patch_lines": int(tech_level.get("lines", 0)) if is_sticky else 0,
		"hold_seconds": float(abilities_cfg.tractor.hold_seconds) if "tractor" in muzzle.abilities else 0.0,
		"pull": float(muzzle.get("pull", 0.0)) * float(growth.get("pull_mult", 1.0)),
		"chains": int(tech_level.get("chains", 0)), "chain_decay": float(tech_level.get("chain_decay", 1.0)),
		"cone_deg": float(tech_level.get("cone_deg", 0.0)),
		"blades": int(tech_level.get("blades", 0)), "blade_orbit": float(tech_level.get("blade_orbit", 0.0)),
		"net_radius": float(tech_level.get("net_radius", 0.0)),
		"hole_seconds": float(tech_level.get("hole_seconds", 0.0)),
		"jitter": _jitter(tech, tower_cfg),
	}


static func _jitter(tech: Dictionary, tower_cfg: Dictionary) -> Array:
	if tech.has("jitter_deg"):
		return [float(tech.jitter_deg[0]), float(tech.jitter_deg[1])]
	var spread := float(tower_cfg.get("jitter_deg", 0.0))
	return [-spread, spread]


static func _growth(muzzle: Dictionary) -> Dictionary:
	var growth: Array = muzzle.get("growth", [])
	if growth.is_empty():
		return {}
	return growth[mini(int(muzzle.get("level", 1)), growth.size()) - 1]


static func _tech(muzzle: Dictionary) -> Dictionary:
	var tech := str(muzzle.get("tech", ""))
	return muzzle.techs[tech] if tech != "" else {}


## Tower-wide stats after upgrades, before ability trade-offs.
static func stats(build: Dictionary, tower_cfg: Dictionary) -> Dictionary:
	return {
		"damage": float(tower_cfg.damage) * build.damage_mult,
		"interval": float(tower_cfg.interval) / build.rate_mult,
		"range": float(tower_cfg.range) + build.range_bonus,
	}


static func _loadout_muzzle(muzzle_cfg: Dictionary, index: int) -> Dictionary:
	var loadout: Array = muzzle_cfg.get("loadout", [])
	var abilities: Array = loadout[index].duplicate() if index < loadout.size() else []
	return _new_muzzle(muzzle_cfg).merged({"abilities": abilities}, true)


static func _new_muzzle(muzzle_cfg: Dictionary) -> Dictionary:
	return {"abilities": [], "targeting": str(muzzle_cfg.default_targeting), "prefer": []}


static func _with_muzzle_field(build: Dictionary, index: int, field: String, value: Variant) -> Dictionary:
	var muzzles: Array = build.muzzles.duplicate(true)
	muzzles[index] = muzzles[index].merged({field: value}, true)
	return build.merged({"muzzles": muzzles}, true)
