extends Node2D
## Background layer (orbit, coverage, sticky patches, base) and owner of the enemy and overlay layers drawn above it.
## Origin = orbit center.

const EnemyLayer := preload("res://scripts/game/enemy_layer.gd")
const OverlayView := preload("res://scripts/game/overlay_view.gd")

const ORBIT_SAMPLES := 128
const BASE_RADIUS := 12.0
const RING_GAP := 5.0
const SAFE_COLOR := Color(0.45, 0.5, 0.6)
const DANGER_COLOR := Color(0.95, 0.25, 0.25)
const ZONE_ALPHA := 0.25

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
	_enemies.sync(game.stage_run.swarm)
	_overlay.queue_redraw()


func _draw() -> void:
	if game.stage_run == null:
		return
	_draw_orbit()
	if game.show_coverage and game.stage_run.loadout.tower_ready:
		_draw_coverage()
	_draw_zones()
	_draw_base()


## Every track of the stage; the current segment's tracks are drawn bright (red as the orbit fills).
func _draw_orbit() -> void:
	var r: StageRun = game.stage_run
	var danger := clampf(float(r.swarm.size()) / float(r.cfg.orbit_cap), 0.0, 1.0)
	var current := r.active_tracks()
	var drawn := {}
	for scale in r.stage_info().tracks.values() + current:
		if drawn.has(float(scale)):
			continue
		drawn[float(scale)] = true
		var is_current := float(scale) in current
		var color := SAFE_COLOR.lerp(DANGER_COLOR, danger) if is_current else Color(SAFE_COLOR, 0.3)
		draw_polyline(_ellipse(float(scale)), color, 2.0 if is_current else 1.0, true)


func _ellipse(scale: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in ORBIT_SAMPLES + 1:
		points.append(game.stage_run.orbit.point_at(TAU * i / ORBIT_SAMPLES) * scale)
	return points


## Each ranged tower's reach, and the parts of the current tracks it covers.
func _draw_coverage() -> void:
	var r: StageRun = game.stage_run
	var tracks: Array[Orbit] = []
	for scale in r.active_tracks():
		tracks.append(Orbit.new(r.orbit.a * scale, r.orbit.b * scale))
	var shown := {}
	for i in r.loadout.build.muzzles.size():
		var muzzle: Dictionary = r.loadout.build.muzzles[i]
		if "homing" in muzzle.abilities or str(muzzle.get("attack", "shot")) in ["pull", "none"]:
			continue
		var radius: float = TowerBuild.muzzle_stats(r.loadout.build, i, r.tower_cfg(), r.cfg.abilities).range
		if shown.has(radius):
			continue
		shown[radius] = true
		var color := TowerSystem.muzzle_color(muzzle, r.tower_cfg(), r.cfg.abilities)
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 96, Color(color, 0.15), 1.0, true)
		for track in tracks:
			for arc in track.covered_arcs(radius):
				draw_polyline(arc, Color(color, 0.55), 6.0, true)


## One ring per muzzle, colored by its first ability.
## Sticky lines: a thick band from the base outward that fades as it nears going off.
func _draw_zones() -> void:
	var sticky: Dictionary = game.stage_run.cfg.abilities.get("sticky", {})
	if sticky.is_empty():
		return
	var color := Color.html(sticky.color)
	for zone: Dictionary in game.stage_run.towers.zones:
		var fade := clampf(float(zone.left) / float(zone.on), 0.0, 1.0)
		var tip: Vector2 = zone.direction * float(sticky.length)
		draw_line(Vector2.ZERO, tip, Color(color, ZONE_ALPHA * fade), float(zone.radius) * 2.0)
		draw_line(Vector2.ZERO, tip, Color(color, fade), 1.5, true)


func _draw_base() -> void:
	draw_circle(Vector2.ZERO, BASE_RADIUS, Color(0.85, 0.85, 0.9))
	if not game.stage_run.loadout.tower_ready:
		return
	for i in game.stage_run.loadout.build.muzzles.size():
		var color := TowerSystem.muzzle_color(game.stage_run.loadout.build.muzzles[i], game.stage_run.tower_cfg(), game.stage_run.cfg.abilities)
		draw_arc(Vector2.ZERO, BASE_RADIUS + RING_GAP * (i + 1), 0.0, TAU, 48, color, 2.0, true)
