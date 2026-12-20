extends RefCounted

const SHADER := preload("RadianceMask.gdshader")
const HIT_BATCH := preload("RadianceHitBatch.gd")

const TRANSMISSION := """
global uniform sampler2D hot_rc_walls : filter_nearest, repeat_disable;
float hot_transmission(vec2 start, vec2 ray, bool area_light) {
	int steps = clamp(int(ceil(length(ray) * 1.5)), 1, 128);
	float transmission = 1.0;
	float peak = 0.0;
	bool caster = true;
	for (int k = 1; k <= steps; ++k) {
		ivec2 q = ivec2(floor(start + ray * (float(k) / float(steps))));
		if (any(lessThan(q, ivec2(0))) || any(greaterThanEqual(q, textureSize(hot_rc_walls, 0)))) { continue; }
		vec4 stamp = texelFetch(hot_rc_walls, q, 0);
		// RC draws black actor footprints first and reflective solids over them.
		// The area source stays continuous. Actors shadow it in the GI solve,
		// including overlapping footprints whose combined alpha reaches 0.98.
		if (area_light && max(stamp.r, max(stamp.g, stamp.b)) <= 0.0001) { stamp.a = 0.0; }
		float a = stamp.a;
		if (a >= 0.98) { return 0.0; }
		if (a <= 0.02) { caster = false; peak = 0.0; }
		else if (!caster && a > peak) {
			transmission *= (1.0 - a) / (1.0 - peak);
			peak = a;
		}
	}
	return transmission;
}
"""
const STROKE := TRANSMISSION + """
uniform vec2 hot_stroke_center;
float hot_stroke_visibility(vec2 uv) {
	return hot_transmission(hot_stroke_center, uv * vec2(textureSize(hot_rc_walls, 0)) - hot_stroke_center, false);
}
"""
var _stroke_shader: Shader
var _hit_batch := HIT_BATCH.new()
var _hit_candidates: Dictionary = {}
var _active: Dictionary = {}
var _seen: Dictionary = {}
var _frames: Dictionary = {}
var _material_uniforms: Dictionary = {}
var _ancestor_modulates: Dictionary = {}


func _init() -> void:
	_hit_batch.setup(_paint_hit_proxy)


func begin(emitters: Array[Dictionary]) -> void:
	_hit_batch.begin()
	_hit_candidates.clear()
	if _hit_batch.enabled:
		_mark_hit_runs(emitters)
	_seen.clear()
	_ancestor_modulates.clear()


func _mark_hit_runs(emitters: Array[Dictionary]) -> void:
	if emitters.size() < HIT_BATCH.MIN_INSTANCES:
		return
	var run: Array[CanvasItem] = []
	var run_scene := ""
	for light in emitters:
		var source: CanvasItem = light.get("mask")
		if source == null:
			continue
		var scene := source.scene_file_path
		var eligible: bool = source is AnimatedSprite2D and scene in HIT_BATCH.HIT_SCENES and light.get("mask_shader") != null and not light.get("local_light", false)
		if not eligible or run_scene != scene:
			_mark_hit_run(run)
			run.clear()
		if eligible:
			run.append(source)
			run_scene = scene
	_mark_hit_run(run)


func _mark_hit_run(run: Array[CanvasItem]) -> void:
	if run.size() < HIT_BATCH.MIN_INSTANCES:
		return
	var first := 0
	for index in run.size():
		var source := run[index]
		if source.self_modulate == Color.WHITE and _source_modulate(source) == Color.WHITE:
			continue
		_mark_hit_range(run, first, index)
		first = index + 1
	_mark_hit_range(run, first, run.size())


func _mark_hit_range(run: Array[CanvasItem], first: int, end: int) -> void:
	if end - first >= HIT_BATCH.MIN_INSTANCES:
		for index in range(first, end):
			_hit_candidates[run[index]] = true


func finish() -> void:
	_hit_batch.finish()
	for id in _active.keys():
		if not _seen.has(id):
			_active[id].hide()
			_active[id].queue_free()
			_active.erase(id)


func paint(source: CanvasItem, parent: SubViewport, transform: Transform2D, color: Color,
		blocker := false, authored_texture: Texture2D = null, mask_shader: Shader = null, material_gain := 1.0,
		frame: Texture2D = null, stroke := false) -> bool:
	if not is_instance_valid(source) or not source.is_visible_in_tree():
		return false
	if not _hit_candidates.is_empty() and not blocker and not stroke and mask_shader != null and _hit_candidates.has(source):
		var texture := frame if frame != null else _texture(source, authored_texture)
		if _hit_batch.append(source, parent, transform, mask_shader, material_gain, texture):
			return true
	_hit_batch.flush()
	return _paint_proxy(source, parent, transform, color, blocker, authored_texture, mask_shader, material_gain, frame, stroke)


func _paint_hit_proxy(source: CanvasItem, parent: SubViewport, transform: Transform2D,
		mask_shader: Shader, gain: float, texture: Texture2D) -> void:
	_paint_proxy(source, parent, transform, Color.WHITE, false, null, mask_shader, gain, texture, false)


func sync_shape(source: CanvasItem, parent: Node, transform: Transform2D, blocker := false,
		authored_texture: Texture2D = null, frame: Texture2D = null, mask_shader: Shader = null) -> Node2D:
	var id := source.get_instance_id()
	var proxy: Node2D = _active.get(id)
	if source is Line2D:
		if source.get_point_count() < 2 or source.width <= 0.0:
			return null
		if proxy == null:
			proxy = _create(Line2D.new(), parent, blocker)
		var line := proxy as Line2D
		line.points = source.points
		line.width = maxf(source.width, 1.35 / maxf(transform.get_scale().abs().y, 0.01))
		line.width_curve = source.width_curve
		line.texture = source.texture
		line.texture_mode = source.texture_mode
		line.joint_mode = source.joint_mode
		line.begin_cap_mode = source.begin_cap_mode
		line.end_cap_mode = source.end_cap_mode
		line.default_color = source.default_color
		line.gradient = source.gradient
	elif source is Polygon2D:
		if source.polygon.size() < 3:
			return null
		if proxy == null:
			proxy = _create(Polygon2D.new(), parent, blocker)
		var polygon := proxy as Polygon2D
		polygon.polygon = source.polygon
		polygon.offset = source.offset
		polygon.color = source.color
		polygon.uv = source.uv
		polygon.texture = source.texture
		polygon.texture_offset = source.texture_offset
		polygon.texture_rotation = source.texture_rotation
		polygon.texture_scale = source.texture_scale
	else:
		var texture := frame if frame != null else _texture(source, authored_texture)
		if texture == null:
			return null
		if proxy == null:
			proxy = _create(Sprite2D.new(), parent, blocker)
			if mask_shader != null and mask_shader.has_meta(&"hot_area_emitter"):
				proxy.visibility_layer = 2 # GI only, like player fill.
		var sprite := proxy as Sprite2D
		sprite.texture = texture
		if texture.has_meta(&"hot_baked_frame_cell"):
			var generation := int(texture.get_meta(&"hot_baked_frame_cell"))
			if generation != int(sprite.get_meta(&"hot_last_baked_generation", -1)):
				sprite.set_meta(&"hot_last_baked_generation", generation)
				sprite.queue_redraw()
		if source is TextureRect:
			transform = transform.scaled_local(source.size / texture.get_size())
			sprite.centered = false
			sprite.offset = Vector2.ZERO
			sprite.flip_h = source.flip_h
			sprite.flip_v = source.flip_v
		else:
			sprite.centered = source.centered
			sprite.offset = source.offset
			sprite.flip_h = source.flip_h
			sprite.flip_v = source.flip_v
			if source is Sprite2D:
				sprite.hframes = source.hframes
				sprite.vframes = source.vframes
				sprite.frame = source.frame
				sprite.region_enabled = source.region_enabled
				if source.region_enabled:
					sprite.region_rect = source.region_rect
	proxy.transform = transform
	_active[id] = proxy
	_seen[id] = true
	return proxy


func _paint_proxy(source: CanvasItem, parent: SubViewport, transform: Transform2D, color: Color,
		blocker: bool, authored_texture: Texture2D, mask_shader: Shader, material_gain: float,
		frame: Texture2D, stroke: bool) -> bool:
	var proxy := sync_shape(source, parent, transform, blocker, authored_texture, frame, mask_shader)
	if proxy == null:
		return false
	var material := proxy.material as ShaderMaterial
	if mask_shader != null:
		_copy_emissive_material(source, proxy, material, mask_shader, material_gain)
	else:
		var program := SHADER
		if stroke:
			if _stroke_shader == null:
				_stroke_shader = Shader.new()
				_stroke_shader.code = SHADER.code.replace("void fragment()", STROKE + "void fragment()").replace(
					"* coverage, 0.0", "* coverage * hot_stroke_visibility(SCREEN_UV), 0.0")
			program = _stroke_shader
		if material.shader != program:
			material.shader = program
			material.set_shader_parameter(&"blocker", blocker)
			proxy.modulate = Color.WHITE
			proxy.self_modulate = Color.WHITE
		material.set_shader_parameter(&"radiance", Vector3(color.r, color.g, color.b))
	if stroke:
		material.set_shader_parameter(&"hot_stroke_center", transform.origin)
	return true


func _copy_emissive_material(source: CanvasItem, proxy: Node2D, target: ShaderMaterial, shader: Shader, gain: float) -> void:
	var cached: Dictionary = proxy.get_meta(&"hot_mask_uniforms", {})
	if target.shader != shader:
		target.shader = shader
		cached.clear()
	var original := source.material as ShaderMaterial
	var id := original.shader.get_instance_id()
	if not _material_uniforms.has(id):
		var names: Array[StringName] = []
		for uniform: Dictionary in original.shader.get_shader_uniform_list():
			var name := StringName(uniform.name)
			if name not in [&"hot_pixel_light_pass", &"hot_pixel_space_axes", &"hot_pixel_space_origin"]:
				names.append(name)
		_material_uniforms[id] = names
	for name: StringName in _material_uniforms[id]:
		_set_mask_parameter(target, cached, name, original.get_shader_parameter(name))
	if original.shader.get_meta(&"hot_pixel_bound", false) and source is Node2D:
		_set_mask_parameter(target, cached, &"hot_pixel_light_pass", true)
		var pose := proxy.global_transform
		if absf(pose.determinant()) > 0.000001:
			var to_world: Transform2D = source.global_transform * pose.affine_inverse()
			_set_mask_parameter(target, cached, &"hot_pixel_space_axes", Vector4(to_world.x.x, to_world.x.y, to_world.y.x, to_world.y.y))
			_set_mask_parameter(target, cached, &"hot_pixel_space_origin", to_world.origin)
	_set_mask_parameter(target, cached, &"hot_material_radiance", gain)
	proxy.set_meta(&"hot_mask_uniforms", cached)
	proxy.modulate = _source_modulate(source)
	proxy.self_modulate = source.self_modulate


func _source_modulate(source: CanvasItem) -> Color:
	var parent: CanvasItem = source.get_parent_item()
	var ancestors: Array = _ancestor_modulates.get(parent, [])
	if parent != null and not _ancestor_modulates.has(parent):
		var item: CanvasItem = parent
		while item != null:
			ancestors.append(item.modulate)
			item = item.get_parent_item()
		_ancestor_modulates[parent] = ancestors
	# Preserve the original multiplication order, including intermediate rounding.
	var tint := source.modulate
	for modulate: Color in ancestors:
		tint *= modulate
	return tint


func _set_mask_parameter(material: ShaderMaterial, cache: Dictionary, name: StringName, value: Variant) -> void:
	if not cache.has(name) or cache[name] != value:
		cache[name] = value
		material.set_shader_parameter(name, value)


func _create(proxy: Node2D, parent: Node, blocker: bool) -> Node2D:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"blocker", blocker)
	proxy.material = material
	proxy.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	parent.add_child(proxy)
	return proxy


func _texture(source: CanvasItem, authored_texture: Texture2D) -> Texture2D:
	if source is Sprite2D or source is TextureRect:
		return authored_texture if authored_texture != null else source.texture
	if source is AnimatedSprite2D and source.sprite_frames != null and source.sprite_frames.has_animation(source.animation):
		if source.frame >= source.sprite_frames.get_frame_count(source.animation):
			return null
		var texture: Texture2D = source.sprite_frames.get_frame_texture(source.animation, source.frame)
		if authored_texture != null:
			if texture is AtlasTexture and texture.atlas.get_size() == authored_texture.get_size():
				var key := [texture, authored_texture]
				if _frames.has(key):
					return _frames[key]
				var atlas := AtlasTexture.new()
				atlas.atlas = authored_texture
				atlas.region = texture.region
				atlas.margin = texture.margin
				atlas.filter_clip = true
				_frames[key] = atlas
				return atlas
			if texture != null and texture.get_size() == authored_texture.get_size():
				return authored_texture
		return texture
	return null
