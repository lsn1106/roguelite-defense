extends Node2D
## Background layer (orbit, coverage, base, chests) and owner of the enemy and overlay layers drawn above it.
## Origin = orbit center.

const EnemyLayer := preload("res://scripts/game/enemy_layer.gd")
const OverlayView := preload("res://scripts/game/overlay_view.gd")

const ORBIT_SAMPLES := 128
const BASE_RADIUS := 12.0
const RING_GAP := 5.0
const SAFE_COLOR := Color(0.45, 0.5, 0.6)
const DANGER_COLOR := Color(0.95, 0.25, 0.25)
const CHEST_BORDER := Color(1.0, 0.85, 0.3)

var game: Node  # game.gd; untyped to avoid a cyclic preload
var _enemies: MultiMeshInstance2D
var _overlay: Node2D


func _ready() -> void:
	_enemies = EnemyLayer.new()
	add_child(_enemies)
	_overlay = OverlayView.new()
	_overlay.game = game
	add_child(_overlay)


## Called once per frame by the game: redraws every layer.
func refresh() -> void:
	if game.stage_run == null:
		return
	queue_redraw()
	_enemies.sync(game.stage_run.swarm.enemies)
	_overlay.queue_redraw()


func _draw() -> void:
	if game.stage_run == null:
		return
	_draw_orbit()
	if game.show_coverage and game.stage_run.loadout.tower_ready:
		_draw_coverage()
	_draw_base()
	_draw_chests()


func _draw_orbit() -> void:
	var danger := clampf(float(game.stage_run.swarm.enemies.size()) / float(game.stage_run.cfg.orbit_cap), 0.0, 1.0)
	var points := PackedVector2Array()
	for i in ORBIT_SAMPLES + 1:
		points.append(game.stage_run.orbit.point_at(TAU * i / ORBIT_SAMPLES))
	draw_polyline(points, SAFE_COLOR.lerp(DANGER_COLOR, danger), 2.0, true)
	var inner := PackedVector2Array()  # how far worn-down enemies sink toward the base
	for point in points:
		inner.append(point * float(game.stage_run.cfg.orbit.min_scale))
	draw_polyline(inner, Color(SAFE_COLOR, 0.25), 1.0, true)


func _draw_coverage() -> void:
	var radius: float = TowerBuild.stats(game.stage_run.loadout.build, game.stage_run.tower_cfg()).range
	var color := Color.html(game.stage_run.tower_cfg().color)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 96, Color(color, 0.15), 1.0, true)
	for arc in game.stage_run.orbit.covered_arcs(radius):
		draw_polyline(arc, Color(color, 0.55), 6.0, true)


## One ring per muzzle, colored by its first ability.
func _draw_base() -> void:
	draw_circle(Vector2.ZERO, BASE_RADIUS, Color(0.85, 0.85, 0.9))
	if not game.stage_run.loadout.tower_ready:
		return
	for i in game.stage_run.loadout.build.muzzles.size():
		var color := TowerSystem.muzzle_color(game.stage_run.loadout.build.muzzles[i], game.stage_run.tower_cfg(), game.stage_run.cfg.abilities)
		draw_arc(Vector2.ZERO, BASE_RADIUS + RING_GAP * (i + 1), 0.0, TAU, 48, color, 2.0, true)


## Square chest with an hp bar and a ring that drains as its lifetime runs out.
func _draw_chests() -> void:
	var fill := Color.html(game.stage_run.cfg.chest.color)
	for chest: Chest in game.stage_run.chests.chests:
		var half := Vector2(chest.radius, chest.radius)
		draw_rect(Rect2(chest.position - half, half * 2.0), fill)
		draw_rect(Rect2(chest.position - half, half * 2.0), CHEST_BORDER, false, 2.0)
		var life := chest.life_left / chest.lifetime
		draw_arc(chest.position, chest.radius * 1.8, -PI / 2.0, -PI / 2.0 + TAU * life, 32, CHEST_BORDER, 2.0, true)
		var bar := Rect2(chest.position + Vector2(-chest.radius, chest.radius + 4.0), Vector2(chest.radius * 2.0, 3.0))
		draw_rect(bar, Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * chest.hp / chest.max_hp, bar.size.y)), CHEST_BORDER)
