class_name TowerFusion
extends RefCounted
## Tower fusion on an immutable build (see TowerBuild): fusing A into B removes A and gives B xp.
## Levels come from `fusion.xp_levels` (cumulative xp per level-up); at `fusion.tech_level` the tower
## waits for a tech from its `techs` (techs with "ready": false are listed but cannot be picked yet).
## Slot-tower muzzles carry `level`, `xp`, `tech` plus their kind's `growth` and `techs` definitions.

const MATERIAL_XP := 1  # until rarity sets it


static func level_for(xp: int, xp_levels: Array) -> int:
	return 1 + xp_levels.filter(func(need): return xp >= int(need)).size()


static func max_level(xp_levels: Array) -> int:
	return xp_levels.size() + 1


static func can_fuse(build: Dictionary, from: int, into: int, fusion: Dictionary) -> bool:
	var count: int = build.muzzles.size()
	if from == into or from < 0 or into < 0 or from >= count or into >= count:
		return false
	return int(build.muzzles[into].get("level", 1)) < max_level(fusion.xp_levels)


## Index of the fusion target after the material at `from` is removed.
static func fused_index(from: int, into: int) -> int:
	return into - 1 if from < into else into


static func fuse(build: Dictionary, from: int, into: int, fusion: Dictionary) -> Dictionary:
	assert(can_fuse(build, from, into, fusion), "cannot fuse tower %d into %d" % [from, into])
	var muzzles: Array = build.muzzles.duplicate(true)
	var target: Dictionary = muzzles[into]
	var xp := int(target.get("xp", 0)) + MATERIAL_XP
	muzzles[into] = target.merged({"xp": xp, "level": level_for(xp, fusion.xp_levels)}, true)
	muzzles.remove_at(from)
	return build.merged({"muzzles": muzzles}, true)


## Tower `index` one level up without material: its xp becomes what the next level needs (debug).
static func level_up(build: Dictionary, index: int, fusion: Dictionary) -> Dictionary:
	var muzzle: Dictionary = build.muzzles[index]
	var level := int(muzzle.get("level", 1))
	assert(level < max_level(fusion.xp_levels), "tower %d is at the top level" % index)
	var muzzles: Array = build.muzzles.duplicate(true)
	muzzles[index] = muzzle.merged({"level": level + 1, "xp": int(fusion.xp_levels[level - 1])}, true)
	return build.merged({"muzzles": muzzles}, true)


static func needs_tech(muzzle: Dictionary, fusion: Dictionary) -> bool:
	return int(muzzle.get("level", 1)) >= int(fusion.tech_level) and str(muzzle.get("tech", "")) == "" and not muzzle.get("techs", {}).is_empty()


static func can_choose_tech(muzzle: Dictionary, tech: String, fusion: Dictionary) -> bool:
	var techs: Dictionary = muzzle.get("techs", {})
	return needs_tech(muzzle, fusion) and techs.has(tech) and bool(techs[tech].get("ready", true))


## Sets the tower's tech, adds the abilities it grants and its default strategy (`targeting`, `prefer`) and
## attack (`attack`, see TowerSystem), if any.
static func with_tech(build: Dictionary, index: int, tech: String) -> Dictionary:
	var muzzles: Array = build.muzzles.duplicate(true)
	var muzzle: Dictionary = muzzles[index]
	var tech_def: Dictionary = muzzle.techs[tech]
	var granted: Array = tech_def.get("abilities", [])
	muzzles[index] = muzzle.merged({"tech": tech, "abilities": muzzle.abilities + granted, "prefer": tech_def.get("prefer", muzzle.prefer), "targeting": str(tech_def.get("targeting", muzzle.targeting)), "attack": str(tech_def.get("attack", muzzle.get("attack", "shot")))}, true)
	return build.merged({"muzzles": muzzles}, true)
