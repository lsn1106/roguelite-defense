class_name EnemySwarm
extends SwarmCore
## The enemies on the orbit, stored as a plain data array in the native SwarmCore (native/src/swarm_core.h):
## add, size, is_empty, enemy_at, step, in_circle, heal_pulse, first_on_segment, take_dead, render_buffer
## and the read-only `heal_pulses`. Enemies come back as Enemy handles (one per enemy, so `==` works).
## This script adds the config constructor and the prefer-type targeting rule.


## `motion_cfg` = config.orbit (shrink + jitter), `regen_cfg` = config.regen; {} disables each.
func _init(orbit: Orbit, motion_cfg := {}, regen_cfg := {}) -> void:
	configure(orbit, EnemyMotion.from_config(motion_cfg, regen_cfg), float(regen_cfg.get("radius", 0.0)), float(regen_cfg.get("ratio", 0.0)))


## Picks a living enemy within `attack_range` of the center, ranked by the targeting `mode` (see Targeting).
## When `prefer_type` names an enemy type present in range, only that type is considered;
## otherwise every enemy in range is, so the muzzle never idles.
func pick_target(attack_range: float, mode := Targeting.DEFAULT_MODE, prefer_type := TowerBuild.ANY_TYPE) -> Enemy:
	if prefer_type != TowerBuild.ANY_TYPE:
		var preferred: Enemy = best_target(attack_range, mode, prefer_type)
		if preferred != null:
			return preferred
	return best_target(attack_range, mode, "")
