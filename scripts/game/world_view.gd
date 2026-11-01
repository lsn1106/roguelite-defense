extends Node2D
## Draws orbit, coverage, base, enemies, missiles, effects and cursor. Origin = orbit center.

const ORBIT_SAMPLES := 128
const BASE_RADIUS := 12.0
const RING_GAP := 5.0
const HP_BAR_WIDTH := 18.0
const SAFE_COLOR := Color(0.45, 0.5, 0.6)
const DANGER_COLOR := Color(0.95, 0.25, 0.25)
const SLOW_COLOR := Color(0.35, 0.6, 1.0)
const POISON_COLOR := Color(0.75, 0.4, 0.95)
const MISSILE_RADIUS := 3.0
const BULLET_LENGTH := 8.0
const ELITE_RING_GAP := 3.0
const CHEST_BORDER := Color(1.0, 0.85, 0.3)

var game: Node  # game.gd; untyped to avoid a cyclic preload


func _draw() -> void:
	if game.orbit == null:
		return
	_draw_orbit()
	if game.show_coverage and game.run.tower_ready:
		_draw_coverage()
	_draw_base()
	_draw_chests()
	_draw_enemies()
	_draw_missiles()
	_draw_effects()
	_draw_cursor()


func _draw_orbit() -> void:
	var danger := clampf(float(game.enemies.size()) / float(game.cfg.orbit_cap), 0.0, 1.0)
	var points := PackedVector2Array()
	for i in ORBIT_SAMPLES + 1:
		points.append(game.orbit.point_at(TAU * i / ORBIT_SAMPLES))
	draw_polyline(points, SAFE_COLOR.lerp(DANGER_COLOR, danger), 2.0, true)


func _draw_coverage() -> void:
	var radius: float = TowerBuild.stats(game.run.build, game.tower_cfg()).range
	var color := Color.html(game.tower_cfg().color)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 96, Color(color, 0.15), 1.0, true)
	for arc in game.orbit.covered_arcs(radius):
		draw_polyline(arc, Color(color, 0.55), 6.0, true)


## One ring per muzzle, colored by its first ability.
func _draw_base() -> void:
	draw_circle(Vector2.ZERO, BASE_RADIUS, Color(0.85, 0.85, 0.9))
	if not game.run.tower_ready:
		return
	for i in game.run.build.muzzles.size():
		var color := TowerSystem.muzzle_color(game.run.build.muzzles[i], game.tower_cfg(), game.cfg.abilities)
		draw_arc(Vector2.ZERO, BASE_RADIUS + RING_GAP * (i + 1), 0.0, TAU, 48, color, 2.0, true)


## Square chest with an hp bar and a ring that drains as its lifetime runs out.
func _draw_chests() -> void:
	var fill := Color.html(game.cfg.chest.color)
	for chest: Chest in game.chests.chests:
		var half := Vector2(chest.radius, chest.radius)
		draw_rect(Rect2(chest.position - half, half * 2.0), fill)
		draw_rect(Rect2(chest.position - half, half * 2.0), CHEST_BORDER, false, 2.0)
		var life := chest.life_left / chest.lifetime
		draw_arc(chest.position, chest.radius * 1.8, -PI / 2.0, -PI / 2.0 + TAU * life, 32, CHEST_BORDER, 2.0, true)
		var bar := Rect2(chest.position + Vector2(-chest.radius, chest.radius + 4.0), Vector2(chest.radius * 2.0, 3.0))
		draw_rect(bar, Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * chest.hp / chest.max_hp, bar.size.y)), CHEST_BORDER)


func _draw_missiles() -> void:
	var color := Color.html(game.cfg.abilities.homing.color)
	for missile: Projectile in game.towers.projectiles:
		draw_circle(missile.position, MISSILE_RADIUS, color)
	for bullet: Bullet in game.towers.bullets:
		draw_line(bullet.position - bullet.direction * BULLET_LENGTH, bullet.position, bullet.color, 2.0, true)


func _draw_enemies() -> void:
	for enemy: Enemy in game.enemies:
		if enemy.is_elite:
			var glow := Color.html(game.cfg.elite.color)
			draw_circle(enemy.position, enemy.radius + ELITE_RING_GAP * 2.0, Color(glow, 0.25))
			draw_arc(enemy.position, enemy.radius + ELITE_RING_GAP, 0.0, TAU, 24, glow, 2.5, true)
		draw_circle(enemy.position, enemy.radius, enemy.color)
		if enemy.is_slowed():
			draw_arc(enemy.position, enemy.radius + 1.5, 0.0, TAU, 16, SLOW_COLOR, 2.0, true)
		if enemy.is_poisoned():
			draw_circle(enemy.position, enemy.radius * 0.4, POISON_COLOR)
		var charge := enemy.heal_charge
		if charge > 0.0:  # arc fills up toward the next heal pulse
			draw_arc(enemy.position, enemy.radius + 3.0, -PI / 2.0, -PI / 2.0 + TAU * charge, 24, game.HEAL_COLOR, 2.0, true)
		if enemy.hp < enemy.max_hp:
			var top_left := enemy.position + Vector2(-HP_BAR_WIDTH / 2.0, -enemy.radius - 6.0)
			draw_rect(Rect2(top_left, Vector2(HP_BAR_WIDTH, 3.0)), Color(0.2, 0.2, 0.2))
			draw_rect(Rect2(top_left, Vector2(HP_BAR_WIDTH * enemy.hp / enemy.max_hp, 3.0)), Color(0.9, 0.3, 0.3))


func _draw_effects() -> void:
	for effect in game.effects:
		var alpha: float = effect.ttl / game.EFFECT_TTL
		var color: Color = Color(effect.color, alpha)
		if effect.kind == "line":
			draw_line(Vector2.ZERO, effect.to, color, effect.width, true)
		else:
			draw_arc(effect.at, effect.radius, 0.0, TAU, 32, color, 2.0, true)


func _draw_cursor() -> void:
	draw_arc(game.cursor_position(), game.run.hero.radius, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 1.5, true)
