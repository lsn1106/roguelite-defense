extends Node2D
## Drawn above the enemy layer: missiles, bullets, black holes, blades, hit/heal effects and the cursor. Origin = orbit center.

const MISSILE_RADIUS := 3.0
const BULLET_LENGTH := 8.0
const CONE_STEPS := 16  # arc segments of a flame cone

var game: Node  # game.gd; untyped to avoid a cyclic preload


func _draw() -> void:
	if game.stage_run == null:
		return
	_draw_missiles()
	_draw_fields()
	_draw_effects()
	_draw_cursor()


func _draw_missiles() -> void:
	var color := Color.html(game.stage_run.cfg.abilities.homing.color)
	for missile: Projectile in game.stage_run.towers.projectiles:
		draw_circle(missile.position, MISSILE_RADIUS, color)
	for bullet: Bullet in game.stage_run.towers.bullets:
		draw_line(bullet.position - bullet.direction * BULLET_LENGTH, bullet.position, bullet.color, 2.0, true)


## Black holes, flames, beams and the crusher's blades, which stay on screen while they last.
func _draw_fields() -> void:
	var abilities: Dictionary = game.stage_run.cfg.abilities
	var towers: TowerSystem = game.stage_run.towers
	for hole: Dictionary in towers.holes:
		draw_circle(hole.center, hole.radius, Color(Color.html(abilities.hole.color), 0.25))
	for flame: Dictionary in towers.flames:
		draw_colored_polygon(_cone(float(flame.aim), float(flame.range), float(flame.cone)), Color(Color.html(abilities.flame.color), 0.3))
	for beam: Dictionary in towers.beams:
		draw_polyline(PackedVector2Array(beam.path), Color.html(abilities.beam.color), float(abilities.beam.width) / 2.0, true)
	for spot: Vector2 in towers.blade_spots:
		draw_line(Vector2.ZERO, spot, Color(Color.html(abilities.blades.color), 0.6), float(abilities.blades.blade_radius) * 2.0, true)


## A fan from the base toward `aim` (radians), `reach` long and `cone_deg` wide.
func _cone(aim: float, reach: float, cone_deg: float) -> PackedVector2Array:
	var half := deg_to_rad(cone_deg) / 2.0
	var points := PackedVector2Array([Vector2.ZERO])
	for k in CONE_STEPS + 1:
		points.append(Vector2.from_angle(aim - half + 2.0 * half * k / CONE_STEPS) * reach)
	return points


func _draw_effects() -> void:
	for effect in game.effects:
		var alpha: float = effect.ttl / game.EFFECT_TTL
		var color: Color = Color(effect.color, alpha)
		if effect.kind == "line":
			draw_line(effect.get("from", Vector2.ZERO), effect.to, color, effect.width, true)
		else:
			draw_arc(effect.at, effect.radius, 0.0, TAU, 32, color, 2.0, true)


func _draw_cursor() -> void:
	if not game.stage_run.is_hero_enabled():
		return
	draw_arc(game.cursor_position(), game.stage_run.loadout.hero.radius, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 1.5, true)
