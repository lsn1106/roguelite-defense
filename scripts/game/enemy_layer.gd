extends MultiMeshInstance2D
## Draws every enemy in one MultiMesh draw call. Status decorations (hp ring, slow ring, poison dot,
## heal charge arc, elite glow) are drawn by shaders/enemy.gdshader from per-instance custom data.

const SHADER := preload("res://shaders/enemy.gdshader")
const EXTENT := 2.1  # must match the shader: quad half-size in enemy radii
const FLAG_SLOWED := 1  # flags: = SwarmCore.FLAG_*
const FLAG_POISONED := 2
const FLAG_ELITE := 4
const MIN_CAPACITY := 256
const STRIDE := 16  # floats per instance: 2D transform (8) + color (4) + custom data (4); = SwarmCore.RENDER_STRIDE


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


## Uploads every enemy's instance data in one call; SwarmCore.render_buffer fills the floats natively
## (much cheaper than per-enemy setters or a GDScript loop).
func sync(swarm: SwarmCore) -> void:
	var count := swarm.size()
	if count > multimesh.instance_count:
		multimesh.instance_count = maxi(count, multimesh.instance_count * 2)
	multimesh.buffer = swarm.render_buffer(multimesh.instance_count)
	multimesh.visible_instance_count = count
