extends Node2D
## Drawn above the enemy layer: missiles, bullets, hit/heal effects and the cursor. Origin = orbit center.

const MISSILE_RADIUS := 3.0
const BULLET_LENGTH := 8.0

var game: Node  # game.gd; untyped to avoid a cyclic preload


func _draw() -> void:
	if game.stage_run == null:
		return
	_draw_missiles()
	_draw_effects()
	_draw_cursor()


func _draw_missiles() -> void:
	var color := Color.html(game.stage_run.cfg.abilities.homing.color)
	for missile: Projectile in game.stage_run.towers.projectiles:
		draw_circle(missile.position, MISSILE_RADIUS, color)
	for bullet: Bullet in game.stage_run.towers.bullets:
		draw_line(bullet.position - bullet.direction * BULLET_LENGTH, bullet.position, bullet.color, 2.0, true)


func _draw_effects() -> void:
	for effect in game.effects:
		var alpha: float = effect.ttl / game.EFFECT_TTL
		var color: Color = Color(effect.color, alpha)
		if effect.kind == "line":
			draw_line(Vector2.ZERO, effect.to, color, effect.width, true)
		else:
			draw_arc(effect.at, effect.radius, 0.0, TAU, 32, color, 2.0, true)


func _draw_cursor() -> void:
	if not game.stage_run.is_hero_enabled():
		return
	draw_arc(game.cursor_position(), game.stage_run.loadout.hero.radius, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 1.5, true)
