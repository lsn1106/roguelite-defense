class_name EnemySwarm
extends SwarmCore
## The enemies on the orbit, stored as a plain data array in the native SwarmCore (native/src/swarm_core.h):
## add, size, is_empty, enemy_at, step, in_circle, heal_pulse, first_on_segment, take_dead, render_buffer
## and the read-only `heal_pulses`. Enemies come back as Enemy handles (one per enemy, so `==` works).
## This script adds the config constructor and the prefer-type targeting rule.


## `motion_cfg` = config.orbit (pull recovery + jitter), `regen_cfg` = config.regen; {} disables each.
func _init(orbit: Orbit, motion_cfg := {}, regen_cfg := {}) -> void:
	configure(orbit, EnemyMotion.from_config(motion_cfg, regen_cfg), float(regen_cfg.get("radius", 0.0)), float(regen_cfg.get("ratio", 0.0)))


## Picks a living enemy within `attack_range` of the center, ranked by the targeting `mode` (see Targeting).
## `prefer` lists enemy types in priority order: the first one present in range is the only one considered;
## when none is (or the list is empty) every enemy in range is, so the muzzle never idles.
## "random" draws from `rng` (a fresh unseeded one when null).
func pick_target(attack_range: float, mode := Targeting.DEFAULT_MODE, prefer: Array = [], rng: RandomNumberGenerator = null) -> Enemy:
	if mode == "random":
		return _random_target(attack_range, prefer, rng if rng != null else RandomNumberGenerator.new())
	for type: String in prefer:
		var preferred: Enemy = best_target(attack_range, mode, type)
		if preferred != null:
			return preferred
	return best_target(attack_range, mode, "")


func _random_target(attack_range: float, prefer: Array, rng: RandomNumberGenerator) -> Enemy:
	var alive: Array = in_circle(Vector2.ZERO, attack_range).filter(func(e): return not e.is_dead())
	for type: String in prefer:
		var preferred: Array = alive.filter(func(e): return e.type == type)
		if not preferred.is_empty():
			return preferred[rng.randi_range(0, preferred.size() - 1)]
	return null if alive.is_empty() else alive[rng.randi_range(0, alive.size() - 1)]
