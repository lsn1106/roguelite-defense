class_name Bullet
extends RefCounted
## Straight-line shot from a plain muzzle. Flies toward where its target was when fired and hits
## the first living enemy on its path, which may not be the one it was aimed at.
## Expires after `max_distance` from its origin.

const HIT_RADIUS := 2.0

var position: Vector2
var direction: Vector2
var damage: float
var abilities: Array
var speed: float
var distance_left: float
var color: Color
var is_done := false


## Where to aim from the origin: `lead` 0 aims at the target's current position, 1 at where it will
## be when a bullet of `flight_speed` arrives (assuming constant velocity).
static func aim_point(target_position: Vector2, target_velocity: Vector2, flight_speed: float, lead: float) -> Vector2:
	var flight_time := target_position.length() / flight_speed
	return target_position + target_velocity * flight_time * lead


func _init(origin: Vector2, aim: Vector2, hit_damage: float, muzzle_abilities: Array, flight_speed: float, max_distance: float, draw_color: Color) -> void:
	position = origin
	direction = (aim - origin).normalized()
	damage = hit_damage
	abilities = muzzle_abilities
	speed = flight_speed
	distance_left = max_distance
	color = draw_color


## Advances one step. Returns the enemy hit along the swept segment (closest first), or null.
func step(dt: float, enemies: Array[Enemy]) -> Enemy:
	var travel := minf(speed * dt, distance_left)
	var from := position
	var to := position + direction * travel
	var hit := _first_hit(from, to, enemies)
	if hit != null:
		position = Geometry2D.get_closest_point_to_segment(hit.position, from, to)
		is_done = true
		return hit
	position = to
	distance_left -= travel
	is_done = distance_left <= 0.0
	return null


func _first_hit(from: Vector2, to: Vector2, enemies: Array[Enemy]) -> Enemy:
	var best: Enemy = null
	var best_distance := INF
	for enemy in enemies:
		if enemy.is_dead():
			continue
		var closest := Geometry2D.get_closest_point_to_segment(enemy.position, from, to)
		if closest.distance_to(enemy.position) > enemy.radius + HIT_RADIUS:
			continue
		var along := from.distance_to(closest)
		if along < best_distance:
			best = enemy
			best_distance = along
	return best
