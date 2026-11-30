class_name EnemyMotion
extends RefCounted
## Movement parameters read once from config.orbit / config.regen, so the per-enemy hot loop uses typed
## fields instead of dictionary lookups. `is_shaped` false = plain orbit (no pull recovery, no jitter).

var is_shaped := false
var return_speed := 0.0  # orbit scale per second a pulled enemy drifts back out
var wobble := 0.0
var wobble_speed := 0.0
var regen_cooldown := INF


static func from_config(motion_cfg: Dictionary, regen_cfg: Dictionary) -> EnemyMotion:
	var motion := EnemyMotion.new()
	motion.regen_cooldown = float(regen_cfg.get("cooldown", INF))
	if motion_cfg.is_empty():
		return motion
	motion.is_shaped = true
	motion.return_speed = float(motion_cfg.return_speed)
	motion.wobble = float(motion_cfg.wobble)
	motion.wobble_speed = float(motion_cfg.wobble_speed)
	return motion
