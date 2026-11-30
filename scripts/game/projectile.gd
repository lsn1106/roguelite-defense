class_name Projectile
extends RefCounted
## Homing missile from a muzzle with the "homing" ability. Flies toward its target every step and explodes
## on the first enemy in its way (its target, or one that blocks it). If the target dies first it turns to
## the nearest living enemy within `retarget_radius` (fizzles when there is none).
## A circling missile (`circling`) passes through enemies, circles its target at `circle_radius` once it
## gets there and strikes it after `circle_seconds` of circling.

const HIT_RADIUS := 2.0

var position: Vector2
var target: Enemy
var damage: float
var abilities: Array
var speed: float
var has_hit := false
var source := -1  # id of the tower that fired it (-1: untracked)
var splash_radius := 0.0  # blast radius with "splash" (0: the ability's own)
var pierce_bonus := 0  # pierce added to the bullets a tractor missile catches
var circle_radius := 0.0  # > 0: circles its target instead of flying into it
var circle_left := 0.0  # seconds of circling left


func _init(origin: Vector2, target_enemy: Enemy, hit_damage: float, muzzle_abilities: Array, flight_speed: float) -> void:
	position = origin
	target = target_enemy
	damage = hit_damage
	abilities = muzzle_abilities
	speed = flight_speed


func from_tower(tower_id: int) -> Projectile:
	source = tower_id
	return self


func with_splash_radius(radius: float) -> Projectile:
	splash_radius = radius
	return self


func with_pierce_bonus(bonus: int) -> Projectile:
	pierce_bonus = bonus
	return self


func circling(radius: float, seconds: float) -> Projectile:
	circle_radius = radius
	circle_left = seconds
	return self


## Returns true when the projectile is finished (hit or fizzled).
func step(dt: float, swarm: EnemySwarm = null, retarget_radius := 0.0) -> bool:
	if target.is_dead():
		var next := _nearest(swarm, retarget_radius)
		if next == null:
			return true
		target = next
	if circle_radius > 0.0:
		return _circle(dt)
	var to_target := target.position - position
	var travel := speed * dt
	if swarm != null:
		var to := position + to_target.normalized() * minf(travel, to_target.length())
		var first: Enemy = swarm.first_on_segment(position, to, HIT_RADIUS)
		if first != null:
			target = first
			position = Geometry2D.get_closest_point_to_segment(first.position, position, to)
			has_hit = true
			return true
	if to_target.length() <= travel + target.radius:
		position = target.position
		has_hit = true
		return true
	position += to_target.normalized() * travel
	return false


## Flies to `circle_radius` from the target, then goes around it at flight speed until the circle time runs
## out and strikes it.
func _circle(dt: float) -> bool:
	var offset := position - target.position
	if offset.length() > circle_radius + speed * dt:
		position += -offset.normalized() * speed * dt
		return false
	if offset == Vector2.ZERO:
		offset = Vector2.RIGHT
	position = target.position + offset.normalized().rotated(speed * dt / circle_radius) * circle_radius
	circle_left -= dt
	if circle_left > 0.0:
		return false
	position = target.position
	has_hit = true
	return true


func _nearest(swarm: EnemySwarm, radius: float) -> Enemy:
	if swarm == null or radius <= 0.0:
		return null
	var best: Enemy = null
	for enemy: Enemy in swarm.in_circle(position, radius):
		if not enemy.is_dead() and (best == null or enemy.position.distance_squared_to(position) < best.position.distance_squared_to(position)):
			best = enemy
	return best
