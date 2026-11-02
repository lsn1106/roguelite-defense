extends MultiMeshInstance2D
## Draws every enemy in one MultiMesh draw call. Status decorations (hp ring, slow ring, poison dot,
## heal charge arc, elite glow) are drawn by shaders/enemy.gdshader from per-instance custom data.

const SHADER := preload("res://shaders/enemy.gdshader")
const EXTENT := 2.1  # must match the shader: quad half-size in enemy radii
const FLAG_SLOWED := 1
const FLAG_POISONED := 2
const FLAG_ELITE := 4
const MIN_CAPACITY := 256
const STRIDE := 16  # floats per instance: 2D transform (8) + color (4) + custom data (4)

var _buffer := PackedFloat32Array()


static func custom_data(enemy: Enemy) -> Color:
	var flags := 0
	if enemy.is_slowed():
		flags |= FLAG_SLOWED
	if enemy.is_poisoned():
		flags |= FLAG_POISONED
	if enemy.is_elite:
		flags |= FLAG_ELITE
	return Color(clampf(enemy.hp / enemy.max_hp, 0.0, 1.0), float(flags), enemy.heal_charge, 0.0)


static func instance_transform(enemy: Enemy) -> Transform2D:
	return Transform2D(0.0, Vector2(enemy.radius, enemy.radius), 0.0, enemy.position)


func _init() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * EXTENT * 2.0
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	multimesh.instance_count = MIN_CAPACITY
	multimesh.visible_instance_count = 0
	var shader_material := ShaderMaterial.new()
	shader_material.shader = SHADER
	material = shader_material


## Writes all instances into one float buffer and uploads it in a single call (much cheaper than
## three setter calls per enemy). Layout per instance matches MultiMesh TRANSFORM_2D + colors + custom data.
func sync(enemies: Array[Enemy]) -> void:
	if enemies.size() > multimesh.instance_count:
		multimesh.instance_count = maxi(enemies.size(), multimesh.instance_count * 2)
	var count := multimesh.instance_count
	if _buffer.size() != count * STRIDE:
		_buffer.resize(count * STRIDE)
	var o := 0
	for enemy in enemies:
		var r := enemy.radius
		var data := custom_data(enemy)
		_buffer[o] = r
		_buffer[o + 1] = 0.0
		_buffer[o + 2] = 0.0
		_buffer[o + 3] = enemy.position.x
		_buffer[o + 4] = 0.0
		_buffer[o + 5] = r
		_buffer[o + 6] = 0.0
		_buffer[o + 7] = enemy.position.y
		_buffer[o + 8] = enemy.color.r
		_buffer[o + 9] = enemy.color.g
		_buffer[o + 10] = enemy.color.b
		_buffer[o + 11] = enemy.color.a
		_buffer[o + 12] = data.r
		_buffer[o + 13] = data.g
		_buffer[o + 14] = data.b
		_buffer[o + 15] = data.a
		o += STRIDE
	multimesh.buffer = _buffer
	multimesh.visible_instance_count = enemies.size()
