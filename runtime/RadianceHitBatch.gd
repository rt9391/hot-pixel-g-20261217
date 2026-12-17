extends RefCounted
## Batches contiguous, compatible native small-hit emission masks.

const HIT_SCENES := [
	"res://FX/small_explosion_hit.tscn",
	"res://FX/small_explosion_hit_blue.tscn",
	"res://FX/small_explosion_hit_green.tscn",
]
const MIN_INSTANCES := 32
const INSTANCE_FLOATS := 16
const MAX_BATCH_NODES := 128
# The light pass sets its own coordinates. Density and fine fire affect only
# visual filtering, and boost is applied after the authored radiance is computed.
const EXCLUDED := [&"hot_pixel_light_pass", &"hot_pixel_space_axes", &"hot_pixel_space_origin",
	&"hot_frame_fine_fire", &"hot_frame_boost", &"hot_pixel_density"]

class Batch:
	var draw: MultiMeshInstance2D
	var mesh: MultiMesh
	var parent: SubViewport
	var shader: Shader
	var atlas: Texture2D
	var parameters: Array

var enabled := true
var count := 0
var batches := 0
var uploaded := 0
var uniform_reads := 0
var fallbacks: Dictionary = {}
var _draws: Array[Batch] = []
var _proxy: Callable
var _pending: Array[Array] = []
var _run := Batch.new()
var _run_count := 0
var _run_names: Array[StringName] = []
var _buffer := PackedFloat32Array()
var _static_programs: Dictionary = {}
var _dynamic_programs: Dictionary = {}
var _static_uniforms: Dictionary = {}
var _dynamic_uniforms: Dictionary = {}
var _parameters: Array = []
var _atlas_sizes: Dictionary = {}
var _quad: ArrayMesh


func setup(proxy: Callable) -> void:
	_proxy = proxy


func begin() -> void:
	count = 0
	batches = 0
	uploaded = 0
	uniform_reads = 0
	fallbacks.clear()
	_atlas_sizes.clear()
	_run_count = 0
	_pending.clear()


func flush() -> void:
	if _run_count == 0:
		return
	if _run_count < MIN_INSTANCES:
		fallbacks[&"short_run"] = int(fallbacks.get(&"short_run", 0)) + _run_count
		for args in _pending:
			_proxy.callv(args)
	else:
		var batch := _batch(_run.parent, _run.shader, _run.atlas, _run.parameters)
		var capacity := nearest_po2(_run_count)
		var upload := _buffer.slice(0, capacity * INSTANCE_FLOATS)
		if batch.mesh.instance_count != capacity:
			batch.mesh.instance_count = capacity
		batch.mesh.buffer = upload
		batch.mesh.visible_instance_count = _run_count
		batch.draw.show()
		batches += 1
		count += _run_count
		uploaded += upload.size() * 4
	_pending.clear()
	_run_count = 0


func append(source: CanvasItem, parent: SubViewport, pose: Transform2D, shader: Shader,
		gain: float, texture: Texture2D) -> bool:
	var material := source.material as ShaderMaterial
	if material == null or material.shader == null or shader == null:
		return _reject(&"shader")
	if material.shader.get_meta(&"hot_effect_emission", "") not in ["authored_frame", "res://Shaders/AdditiveShader.gdshader"]:
		return _reject(StringName("native_effect_shader:" + str(material.shader.get_meta(&"hot_effect_emission", ""))))
	if parent.snap_2d_transforms_to_pixel or parent.snap_2d_vertices_to_pixel:
		return _reject(&"pixel_snap")
	if source.self_modulate != Color.WHITE:
		return _reject(&"tint")
	var frame := texture as AtlasTexture
	if frame == null or frame.atlas == null or frame.atlas is AtlasTexture or frame.margin != Rect2():
		return _reject(&"atlas")
	if not material.shader.get_meta(&"hot_pixel_bound", false):
		return _reject(&"pixel_sampling")
	var atlas := frame.atlas
	if not _atlas_sizes.has(atlas):
		_atlas_sizes[atlas] = atlas.get_size()
	var atlas_size: Vector2 = _atlas_sizes[atlas]
	if atlas_size.x <= 0.0 or atlas_size.y <= 0.0 or frame.region.size.x <= 0.0 or frame.region.size.y <= 0.0:
		return _reject(&"atlas")
	var uv := Rect2(frame.region.position / atlas_size, frame.region.size / atlas_size)
	var layout: Variant = material.get_shader_parameter(&"hot_pixel_layout")
	uniform_reads += 1
	var update_layout: bool = layout == Vector4(uv.position.x, uv.position.y, uv.size.x, uv.size.y)
	var program := _program(shader, update_layout)
	if program == null:
		return _reject(&"shader_template")
	var names := _names(material.shader, update_layout)
	_parameters.resize(names.size())
	for index in names.size():
		_parameters[index] = material.get_shader_parameter(names[index])
	uniform_reads += names.size()
	if _run_count == 0 or _run.parent != parent or _run.shader != program or _run.atlas != atlas or _run.parameters != _parameters:
		flush()
		if batches == MAX_BATCH_NODES:
			return _reject(&"capacity")
		_run.parent = parent
		_run.shader = program
		_run.atlas = atlas
		_run.parameters.assign(_parameters)
		_run_names = names
	if _run_count + 1 < MIN_INSTANCES:
		_pending.append([source, parent, pose, shader, gain, texture])
	elif _run_count + 1 == MIN_INSTANCES:
		_pending.clear()
	var local_rect := Rect2(source.offset, frame.region.size)
	if source.centered:
		local_rect.position -= local_rect.size * 0.5
	var tx := pose * Transform2D(0.0, local_rect.size, 0.0, local_rect.get_center())
	if source.flip_h:
		uv.position.x += uv.size.x
		uv.size.x = -uv.size.x
	if source.flip_v:
		uv.position.y += uv.size.y
		uv.size.y = -uv.size.y
	_pack(tx, uv, gain)
	return true


func finish() -> void:
	flush()
	for index in range(batches, _draws.size()):
		var batch := _draws[index]
		batch.draw.hide()
		batch.mesh.visible_instance_count = 0


func _reject(reason: StringName) -> bool:
	fallbacks[reason] = int(fallbacks.get(reason, 0)) + 1
	return false


func _batch(parent: SubViewport, program: Shader, texture: Texture2D, values: Array) -> Batch:
	var batch: Batch
	if batches == _draws.size():
		batch = Batch.new()
		batch.mesh = MultiMesh.new()
		batch.mesh.transform_format = MultiMesh.TRANSFORM_2D
		batch.mesh.use_colors = true
		batch.mesh.use_custom_data = true
		if _quad == null:
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = PackedVector2Array([
				Vector2(-.5, -.5), Vector2(.5, -.5), Vector2(.5, .5), Vector2(-.5, .5),
			])
			arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
				Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN,
			])
			arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
			_quad = ArrayMesh.new()
			_quad.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		batch.mesh.mesh = _quad
		batch.draw = MultiMeshInstance2D.new()
		batch.draw.multimesh = batch.mesh
		batch.draw.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		batch.draw.material = ShaderMaterial.new()
		parent.add_child(batch.draw)
		_draws.append(batch)
	else:
		batch = _draws[batches]
		if batch.draw.get_parent() != parent:
			batch.draw.reparent(parent, false)
	if batch.parent != parent or batch.shader != program or batch.atlas != texture or batch.parameters != values:
		batch.parent = parent
		batch.shader = program
		batch.atlas = texture
		batch.parameters.assign(values)
		batch.draw.texture = texture
		var material := batch.draw.material as ShaderMaterial
		material.shader = program
		for i in _run_names.size():
			material.set_shader_parameter(_run_names[i], batch.parameters[i])
		material.set_shader_parameter(&"hot_pixel_light_pass", true)
	return batch


func _pack(pose: Transform2D, uv: Rect2, gain: float) -> void:
	var slot := _run_count * INSTANCE_FLOATS
	if slot >= _buffer.size():
		_buffer.resize(maxi(MIN_INSTANCES * INSTANCE_FLOATS, _buffer.size() * 2))
	_buffer[slot] = pose.x.x
	_buffer[slot + 1] = pose.y.x
	_buffer[slot + 3] = pose.origin.x
	_buffer[slot + 4] = pose.x.y
	_buffer[slot + 5] = pose.y.y
	_buffer[slot + 7] = pose.origin.y
	# The vertex variant consumes the HDR gain and restores the original white tint.
	_buffer[slot + 8] = gain
	_buffer[slot + 9] = 1.0
	_buffer[slot + 10] = 1.0
	_buffer[slot + 11] = 1.0
	_buffer[slot + 12] = uv.position.x
	_buffer[slot + 13] = uv.position.y
	_buffer[slot + 14] = uv.size.x
	_buffer[slot + 15] = uv.size.y
	_run_count += 1


func _names(shader: Shader, dynamic_layout: bool) -> Array[StringName]:
	var cache := _dynamic_uniforms if dynamic_layout else _static_uniforms
	if not cache.has(shader):
		var names: Array[StringName] = []
		for uniform: Dictionary in shader.get_shader_uniform_list():
			var name := StringName(uniform.name)
			if name not in EXCLUDED and (not dynamic_layout or name != &"hot_pixel_layout"):
				names.append(name)
		cache[shader] = names
	return cache[shader]


func _program(shader: Shader, dynamic_layout: bool) -> Shader:
	var cache := _dynamic_programs if dynamic_layout else _static_programs
	if not cache.has(shader):
		var code := shader.code
		const VERTEX := "void vertex() {"
		const EMIT := "COLOR = vec4(hot_authored_radiance * hot_material_radiance, 0.0);"
		if VERTEX not in code or EMIT not in code or "blend_premul_alpha" not in code:
			cache[shader] = null
			return null
		var program := Shader.new()
		var declaration := code.find(";", code.find("render_mode")) + 1
		code = code.insert(declaration, "\nvarying flat float hot_instance_gain;\n")
		code = code.replace(VERTEX, """void vertex() {
	hot_instance_gain = COLOR.r;
	COLOR = vec4(1.0);
	UV = INSTANCE_CUSTOM.xy + UV * INSTANCE_CUSTOM.zw;
""")
		if dynamic_layout:
			const LAYOUT := "uniform vec4 hot_pixel_layout = vec4(0.0);"
			if LAYOUT not in code:
				cache[shader] = null
				return null
			code = code.replace(LAYOUT, "varying flat vec4 hot_pixel_layout;")
			code = code.replace("UV = INSTANCE_CUSTOM.xy + UV * INSTANCE_CUSTOM.zw;", """
	vec2 end_uv = INSTANCE_CUSTOM.xy + INSTANCE_CUSTOM.zw;
	hot_pixel_layout = vec4(min(INSTANCE_CUSTOM.xy, end_uv), abs(INSTANCE_CUSTOM.zw));
	UV = INSTANCE_CUSTOM.xy + UV * INSTANCE_CUSTOM.zw;
""")
		code = code.replace(EMIT, "COLOR = vec4(hot_authored_radiance * hot_instance_gain, 0.0);")
		program.code = code
		for uniform: Dictionary in shader.get_shader_uniform_list():
			var name := StringName(uniform.name)
			var default := shader.get_default_texture_parameter(name)
			if default != null:
				program.set_default_texture_parameter(name, default)
		cache[shader] = program
	return cache[shader]


