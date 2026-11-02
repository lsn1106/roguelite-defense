class_name TowerBuild
extends RefCounted
## The single hero tower: tower-wide multipliers plus a list of muzzles.
## A build is an immutable Dictionary:
##   {type, damage_mult, rate_mult, range_bonus,
##    muzzles: [{abilities: [String], targeting: String, prefer: String}]}
## `prefer` is an enemy type the muzzle hits first, or ANY_TYPE.

const ANY_TYPE := "any"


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


static func with_prefer(build: Dictionary, index: int, enemy_type: String) -> Dictionary:
	return _with_muzzle_field(build, index, "prefer", enemy_type)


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


## Stats of one muzzle: tower stats times the trade-off multipliers of its abilities.
static func muzzle_stats(build: Dictionary, index: int, tower_cfg: Dictionary, abilities_cfg: Dictionary) -> Dictionary:
	var base := stats(build, tower_cfg)
	var damage: float = base.damage
	var interval: float = base.interval
	for ability in build.muzzles[index].abilities:
		damage *= float(abilities_cfg[ability].get("damage_mult", 1.0))
		interval *= float(abilities_cfg[ability].get("interval_mult", 1.0))
	return {"damage": damage, "interval": interval, "range": base.range}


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
	return {"abilities": [], "targeting": str(muzzle_cfg.default_targeting), "prefer": ANY_TYPE}


static func _with_muzzle_field(build: Dictionary, index: int, field: String, value: Variant) -> Dictionary:
	var muzzles: Array = build.muzzles.duplicate(true)
	muzzles[index] = muzzles[index].merged({field: value}, true)
	return build.merged({"muzzles": muzzles}, true)
