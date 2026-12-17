extends Node2D

const SURFACE := preload("FireParcel.gdshader")
static var jet_shader: Shader
const STEP := 1.0 / 60.0
const LIMIT := 384
const SMOKE := 0
const FLAME := 1
const EMBER := 2

class Parcel:
	var position: Vector2
	var velocity: Vector2
	var size: Vector2
	var age := 0.0
	var lifetime: float
	var heat: float
	var seed: float
	var strength: float
	var kind: int

var particles: Array[Parcel] = []
var emitted := 0
var mouth := Vector2.ZERO
var axis := Vector2.RIGHT
var stream_length := 0.0
var _source: Line2D
var _layers: Array[MultiMesh] = []
var _light: PointLight2D
var _lag := 0.0
var _rng := RandomNumberGenerator.new()
var _draw_fire := true


func bind(source: Line2D, local_light: bool = true) -> void:
	_source = source
	_rng.seed = 39013
	process_priority = 101
	for kind in 3:
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_2D
		batch.use_custom_data = true
		batch.mesh = quad
		batch.instance_count = LIMIT
		batch.visible_instance_count = 0
		var visual := MultiMeshInstance2D.new()
		var shader := ShaderMaterial.new()
		shader.shader = SURFACE
		if kind == FLAME:
			if jet_shader == null:
				var code := SURFACE.code.replace("texture(hot_jet,jet_uv)", "hot_pixel_color(hot_jet,hot_pixel_footprint(hot_jet,jet_uv))")
				jet_shader = preload("PixelGrid.gd").flow_shader(code)
			shader.shader = jet_shader
			shader.set_shader_parameter("hot_pixel_layout",Vector4(0,0,1.0/13,1.0/6))
		shader.set_shader_parameter("parcel_type", kind)
		shader.set_shader_parameter("hot_jet", preload("FlowAtlases.gd").page("jet"))
		visual.material = shader
		visual.multimesh = batch
		visual.z_index = 4 + kind
		add_child(visual)
		_layers.append(batch)

	if not local_light:
		return
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color.WHITE, Color(0, 0, 0, 0)])
	var falloff := GradientTexture2D.new()
	falloff.gradient = gradient
	falloff.fill = GradientTexture2D.FILL_RADIAL
	falloff.fill_from = Vector2(0.5, 0.5)
	falloff.fill_to = Vector2(0.5, 0)
	_light = PointLight2D.new()
	_light.texture = falloff
	_light.texture_scale = 2.3
	_light.height = 38.0
	_light.color = Color(1.0, 0.45, 0.16)
	_light.energy = 0.0
	add_child(_light)


func _process(delta: float) -> void:
	if _light == null and particles.is_empty() and (not is_instance_valid(_source) or not _source.is_inside_tree()):
		queue_free()
		return
	_lag = minf(_lag + delta, STEP * 4.0)
	while _lag + 0.00001 >= STEP:
		_advance()
		_lag -= STEP
	var counts := PackedInt32Array([0, 0, 0])
	var glow_center := Vector2.ZERO
	var glow_weight := 0.0
	for parcel in particles:
		var layer := _layers[parcel.kind]
		var index := counts[parcel.kind]
		var life := parcel.age / parcel.lifetime
		var expansion := lerpf(0.82, 1.75 if parcel.kind == SMOKE else 1.15, life)
		layer.set_instance_transform_2d(index, Transform2D(parcel.velocity.angle(), parcel.size * expansion, 0.0, to_local(parcel.position)))
		layer.set_instance_custom_data(index, Color(life, parcel.heat, parcel.seed, parcel.strength))
		counts[parcel.kind] += 1
		if parcel.kind == FLAME:
			var heat := parcel.heat * (1.0 - life) * parcel.strength
			glow_center += parcel.position * heat
			glow_weight += heat
	for kind in 3:
		_layers[kind].visible_instance_count = counts[kind]
	if _light != null:
		if glow_weight > 0.001:
			_light.global_position = glow_center / glow_weight
		_light.energy = clampf(glow_weight * 0.070, 0.0, 3.15)


func _advance() -> void:
	for index in range(particles.size() - 1, -1, -1):
		var parcel := particles[index]
		parcel.age += STEP
		if parcel.age >= parcel.lifetime:
			particles[index] = particles[-1]
			particles.pop_back()
			continue
		var curl := sin(parcel.seed * TAU + parcel.age * 9.0)
		var flow := parcel.velocity.normalized().orthogonal() * curl * (20.0 if parcel.kind == SMOKE else 12.0)
		parcel.velocity *= 0.992 if parcel.kind == SMOKE else 0.983
		parcel.velocity.y -= STEP * (43.0 if parcel.kind == SMOKE else 13.0)
		parcel.position += (parcel.velocity + flow) * STEP
	if is_instance_valid(_source) and _source.is_inside_tree():
		if _draw_fire:
			RenderingServer.canvas_item_set_visible(_source.get_canvas_item(), false)
		if _source.is_visible_in_tree() and _source.get_point_count() >= 2 and _source.width > 0.0:
			_emit()


func _emit() -> void:
	var points := _source.points
	var lengths := PackedFloat32Array([0.0])
	for index in range(1, points.size()):
		lengths.append(lengths[-1] + points[index - 1].distance_to(points[index]))
	var span := lengths[-1]
	if span < 1.0:
		return
	var material := _source.material as ShaderMaterial
	var opacity := _source.self_modulate.a
	var material_alpha: Variant = material.get_shader_parameter("opacity")
	if material_alpha is float:
		opacity *= float(material_alpha)
	var ancestor: CanvasItem = _source
	while ancestor != null:
		opacity *= ancestor.modulate.a
		ancestor = ancestor.get_parent_item()
	if opacity < 0.003:
		return
	mouth = _source.to_global(points[0])
	axis = mouth.direction_to(_source.to_global(points[-1]))
	stream_length = mouth.distance_to(_source.to_global(points[-1]))
	for index in 6:
		var along := (float(index) + _rng.randf_range(0.10, 0.84)) / 7.2
		_birth(points, lengths, along, FLAME, opacity)
	if emitted % 2 == 0:
		_birth(points, lengths, _rng.randf_range(0.26, 0.75), SMOKE, opacity)
	_birth(points, lengths, _rng.randf_range(0.06, 0.73), EMBER, opacity)
	emitted += 1


func _birth(points: PackedVector2Array, lengths: PackedFloat32Array, along: float, kind: int, opacity: float) -> void:
	if particles.size() >= LIMIT:
		return
	var distance := lengths[-1] * along
	var endpoint := 1
	while endpoint < lengths.size() - 1 and lengths[endpoint] < distance:
		endpoint += 1
	var span := lengths[endpoint] - lengths[endpoint - 1]
	if span < 0.001:
		return
	var a := points[endpoint - 1]
	var b := points[endpoint]
	var side := _rng.randf_range(-1.0, 1.0)
	var width := _source.width * (_source.width_curve.sample(along) if _source.width_curve else 1.0)
	var local := a.lerp(b, (distance - lengths[endpoint - 1]) / span)
	local += a.direction_to(b).orthogonal() * side * width * 0.28
	var direction := _source.to_global(a).direction_to(_source.to_global(b))
	var world_width := _source.global_transform.basis_xform(a.direction_to(b).orthogonal() * width).length()
	var parcel := Parcel.new()
	parcel.position = _source.to_global(local)
	parcel.kind = kind
	parcel.seed = _rng.randf()
	parcel.heat = clampf(1.0 - along * 0.67 - absf(side) * 0.18, 0.05, 1.0)
	var pressure := 0.82 + 0.18 * sin(float(emitted) * 0.18 + along * 3.0)
	parcel.strength = clampf(opacity * lerpf(0.43, 1.0, parcel.heat) * pressure * 1.42, 0.0, 1.0)
	var speed := maxf(24.0, minf(stream_length * 1.0, stream_length * (1.0 - along) * 2.4))
	if kind == SMOKE:
		parcel.lifetime = _rng.randf_range(0.62, 0.95)
		parcel.size = Vector2(world_width * 0.76, world_width * 0.65).clamp(Vector2(13, 11), Vector2(45, 39))
		speed *= 0.57
	elif kind == EMBER:
		parcel.lifetime = _rng.randf_range(0.35, 0.70)
		parcel.size = Vector2(_rng.randf_range(2.0, 4.3), _rng.randf_range(1.1, 2.1))
		speed *= 1.25
	else:
		parcel.lifetime = _rng.randf_range(0.28, 0.46)
		parcel.size = Vector2(world_width * 0.89, world_width * 0.51).clamp(Vector2(9, 6), Vector2(65, 36))
	parcel.velocity = direction * speed * _rng.randf_range(0.72, 1.15) + direction.orthogonal() * side * _rng.randf_range(9.0, 23.0)
	particles.append(parcel)


func active_light() -> float:
	return _light.energy if _light != null else 0.0


func set_global_light_rendering(enabled: bool) -> void:
	_draw_fire = enabled
	visible = enabled
	if is_instance_valid(_source):
		RenderingServer.canvas_item_set_visible(_source.get_canvas_item(), _source.visible and not enabled)


func light_clusters() -> Array[Dictionary]:
	var cells: Dictionary = {}
	for parcel in particles:
		if parcel.kind != FLAME:
			continue
		var energy := parcel.heat * parcel.strength * (1.0 - parcel.age / parcel.lifetime)
		var grid := parcel.position / 34.0
		var cell := Vector2i(grid.floor())
		var blend := grid - grid.floor()
		_spread_heat(cells, cell, parcel.position, energy * (1.0 - blend.x) * (1.0 - blend.y))
		_spread_heat(cells, cell + Vector2i.RIGHT, parcel.position, energy * blend.x * (1.0 - blend.y))
		_spread_heat(cells, cell + Vector2i.DOWN, parcel.position, energy * (1.0 - blend.x) * blend.y)
		_spread_heat(cells, cell + Vector2i.ONE, parcel.position, energy * blend.x * blend.y)
	var lights: Array[Dictionary] = []
	for value: Vector3 in cells.values():
		if value.z > 0.045:
			var power := minf(value.z * 0.31, 5.0) * smoothstep(0.045, 0.32, value.z)
			lights.append({"position": Vector2(value.x, value.y) / value.z, "power": power,
				"color": Color(1.0, 0.63, 0.30), "radius": 113.0})
	lights.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.power > b.power)
	const STREAM_LIGHT_LIMIT := 8
	if lights.size() > STREAM_LIGHT_LIMIT:
		var cutoff: float = lights[STREAM_LIGHT_LIMIT].power
		for i in STREAM_LIGHT_LIMIT:
			var light := lights[i]
			light.power *= smoothstep(cutoff, cutoff + 0.22, light.power)
	return lights.slice(0, STREAM_LIGHT_LIMIT)


func _spread_heat(cells: Dictionary, cell: Vector2i, location: Vector2, weight: float) -> void:
	var current: Vector3 = cells.get(cell, Vector3.ZERO)
	cells[cell] = current + Vector3(location.x * weight, location.y * weight, weight)
