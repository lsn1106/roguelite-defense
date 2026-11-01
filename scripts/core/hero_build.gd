class_name HeroBuild
extends RefCounted
## Hero cursor attack stats as an immutable Dictionary {damage, radius, interval}.
## Growth is bounded by each upgrade card's max_picks, which keeps the hero from covering the orbit.


static func create(hero_cfg: Dictionary) -> Dictionary:
	return {
		"damage": float(hero_cfg.damage),
		"radius": float(hero_cfg.radius),
		"interval": float(hero_cfg.interval),
	}


static func with_upgrade(hero: Dictionary, key: String, upgrade_cfg: Dictionary) -> Dictionary:
	match key:
		"hero_damage":
			return hero.merged({"damage": hero.damage * float(upgrade_cfg.mult)}, true)
		"hero_radius":
			return hero.merged({"radius": hero.radius + float(upgrade_cfg.add)}, true)
		"hero_rate":
			return hero.merged({"interval": hero.interval * float(upgrade_cfg.mult)}, true)
	push_error("HeroBuild: unknown upgrade %s" % key)
	return hero
