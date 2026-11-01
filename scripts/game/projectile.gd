class_name Projectile
extends RefCounted
## Homing missile from a muzzle with the "homing" ability. Flies toward its target every step;
## hits on contact or fizzles if the target dies first.

var position: Vector2
var target: Enemy
var damage: float
var abilities: Array
var speed: float
var has_hit := false


func _init(origin: Vector2, target_enemy: Enemy, hit_damage: float, muzzle_abilities: Array, flight_speed: float) -> void:
	position = origin
	target = target_enemy
	damage = hit_damage
	abilities = muzzle_abilities
	speed = flight_speed


## Returns true when the projectile is finished (hit or fizzled).
func step(dt: float) -> bool:
	if target.is_dead():
		return true
	var to_target := target.position - position
	var travel := speed * dt
	if to_target.length() <= travel + target.radius:
		position = target.position
		has_hit = true
		return true
	position += to_target.normalized() * travel
	return false
