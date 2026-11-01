class_name Combat
extends RefCounted
## Targeting queries and hit resolution. Attacks originate from the orbit center (origin).


## Picks a living enemy within `attack_range` of the center, ranked by the targeting `mode` (see Targeting).
## When `prefer_type` names an enemy type present in range, only that type is considered;
## otherwise every enemy in range is, so the muzzle never idles.
static func pick_target(enemies: Array[Enemy], attack_range: float, mode := Targeting.DEFAULT_MODE, prefer_type := TowerBuild.ANY_TYPE) -> Enemy:
	if prefer_type != TowerBuild.ANY_TYPE:
		var preferred := _best(enemies, attack_range, mode, prefer_type)
		if preferred != null:
			return preferred
	return _best(enemies, attack_range, mode, TowerBuild.ANY_TYPE)


static func _best(enemies: Array[Enemy], attack_range: float, mode: String, only_type: String) -> Enemy:
	var best: Enemy = null
	var best_score := -INF
	for enemy in enemies:
		if enemy.is_dead() or enemy.position.length() > attack_range:
			continue
		if only_type != TowerBuild.ANY_TYPE and enemy.type != only_type:
			continue
		var score := Targeting.score(enemy, mode)
		if best == null or score > best_score:
			best = enemy
			best_score = score
	return best


static func in_circle(enemies: Array[Enemy], center: Vector2, radius: float) -> Array[Enemy]:
	var hits: Array[Enemy] = []
	for enemy in enemies:
		if enemy.position.distance_to(center) <= radius + enemy.radius:
			hits.append(enemy)
	return hits


## Heals every living enemy within `radius` of `center` by `ratio` of its max hp. Returns how many were healed.
static func heal_pulse(enemies: Array[Enemy], center: Vector2, radius: float, ratio: float) -> int:
	var healed := 0
	for enemy in in_circle(enemies, center, radius):
		if enemy.is_dead() or enemy.hp >= enemy.max_hp:
			continue
		enemy.heal(enemy.max_hp * ratio)
		healed += 1
	return healed


## Resolves one muzzle hit on `target` with the muzzle's abilities (see config.abilities).
## Splash damages others around the target; slow and poison affect the target only.
static func apply_hit(enemies: Array[Enemy], target: Enemy, damage: float, abilities: Array, abilities_cfg: Dictionary) -> void:
	target.take_damage(damage)
	if "splash" in abilities:
		var splash: Dictionary = abilities_cfg.splash
		for enemy in in_circle(enemies, target.position, float(splash.radius)):
			if enemy != target:
				enemy.take_damage(damage * float(splash.ratio))
	if "slow" in abilities:
		target.apply_slow(float(abilities_cfg.slow.duration), float(abilities_cfg.slow.factor))
	if "poison" in abilities:
		var poison: Dictionary = abilities_cfg.poison
		target.apply_poison(float(poison.duration), damage * float(poison.dps_ratio))
