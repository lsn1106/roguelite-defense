class_name Combat
extends RefCounted
## Hit resolution for tower shots. Attacks originate from the orbit center (origin).


## Resolves one muzzle hit on `target` with the muzzle's abilities (see config.abilities).
## Splash damages others in the swarm around the target; slow, burn and poison affect the target only.
static func apply_hit(swarm: EnemySwarm, target: Enemy, damage: float, abilities: Array, abilities_cfg: Dictionary) -> void:
	target.take_damage(damage)
	if "splash" in abilities:
		var splash: Dictionary = abilities_cfg.splash
		for enemy in swarm.in_circle(target.position, float(splash.radius)):
			if enemy != target:
				enemy.take_damage(damage * float(splash.ratio))
	if "slow" in abilities:
		target.apply_slow(float(abilities_cfg.slow.duration), float(abilities_cfg.slow.factor))
	if "burn" in abilities:  # burning is the poison status
		var burn: Dictionary = abilities_cfg.burn
		target.apply_poison(float(burn.duration), float(burn.dps))
	if "poison" in abilities:
		var poison: Dictionary = abilities_cfg.poison
		target.apply_poison(float(poison.duration), damage * float(poison.dps_ratio))
