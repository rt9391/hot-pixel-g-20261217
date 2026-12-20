extends RefCounted

enum Kernel { NONE, FIREBALL, BURST, COLUMN, GROUND_FIRE, ORB, SHARD, STRIKE, SPARK,
	PATCH, RING, VORTEX, FLASH, ARC, BLOOD_BEAM, SLASH, AFTERIMAGE, LANCE, METAL_TRAP, VINE, WAVE }

const TEMPLATE := preload("ProceduralEffect.gdshader")
const FIRE := Color(1.0, 0.38, 0.08)
const ICE := Color(0.45, 0.75, 1.0)
const VOID := Color(0.72, 0.34, 0.97)
const BLOOD := Color(1.0, 0.10, 0.08)
const GREEN := Color(0.42, 0.88, 0.22)
const GOLD := Color(1.0, 0.75, 0.29)
const NATIVE_PARAMETERS := [&"opacity", &"phase_progress", &"ability_alpha_weight", &"modulate_color"]
const WAVE_PARAMETERS := [&"progress", &"width", &"angle", &"fxColor", &"texture_factor"]
const WEAPON_WAVE := "res://FX/wave/wave_effect_ability.tscn"

class Effect:
	var node: Node2D
	var id := 0
	var slot := -1
	var original: Material
	var material: ShaderMaterial
	var seed: float
	var kernel: Kernel
	var bounds := Vector4.ZERO
	var power: float
	var uses_frames := false
	var hue: Color
	var phase := -1.0
	var heading := Vector2.ZERO
	var native_parameters := {}
	var burst: bool
	var local_light: bool
	var style := &""
	var reach := 0.0
	var second := false
	var paired := false
	var cached_parameters := {}
	var emitter := {}

var _materials: Dictionary = {}
var _effects: Array = []
var _shader: Shader
var _active := false


static func describe(scene: String, asset: String, node_name: String, node_class: String) -> Dictionary:
	var tag := scene.to_lower()
	var texture := asset.to_lower().get_file().get_basename()
	var label := node_name.to_lower()
	if "/monster_death/" in tag or label == "shadow" or texture in ["fireball_solid", "sphere_gradient"]:
		return {}
	if texture.begins_with("circle_telegraph") or texture == "arrow_telegraph" or "/area_telegraph/" in tag:
		return {}
	var hue := FIRE
	if "purple" in tag or "purple" in texture or "arcane" in tag or "void" in texture:
		hue = VOID
	elif "ice" in tag or "frost" in tag or "blue" in tag or "lightning" in tag:
		hue = ICE
	elif "green" in tag or "earth" in tag:
		hue = GREEN
	if node_class == "Line2D":
		if "/lightning/lightning_arc" in tag:
			return _profile(Kernel.ARC, Color(1.0, 0.84, 0.31) if "yellow" in tag else hue)
		if "/blood_ray/" in tag:
			return _profile(Kernel.BLOOD_BEAM, BLOOD)
		return {}
	if label.begins_with("torchfire") or "bonfire" in texture:
		return _profile(Kernel.COLUMN, FIRE)
	if texture == "fire_bolt_2":
		return _profile(Kernel.FIREBALL, FIRE)
	if asset == "res://FX/firewall/firewall_blue.png":
		return _accent(&"frost", ICE, 1.35, 68.0)
	if asset in ["res://FX/guiding_star_attack.png", "res://FX/guiding_star_move.png"]:
		var attack := asset.ends_with("_attack.png")
		return _accent(&"star", Color(1.0, 0.37, 0.22) if attack else ICE, 0.56, 38.0)
	if asset == "res://Sprites/objects/phantom_needle_glow.png":
		return _accent(&"needle", FIRE, 0.85, 44.0)
	if asset == "res://FX/rays/ray_aura.png" and label.begins_with("aurarays_"):
		return _accent(&"aura", GOLD, 0.44, 88.0)
	if texture in ["firewall", "firewall_purple"]:
		return _profile(Kernel.GROUND_FIRE, hue)
	if texture in ["lance_attack", "lance_particles"]:
		return _profile(Kernel.LANCE, VOID)
	if "_trail/" in tag:
		return _profile(Kernel.AFTERIMAGE, Color(1.0, 0.71, 0.20) if "gold" in tag else hue, false, true)
	if texture == "spikes":
		return _profile(Kernel.METAL_TRAP, Color(0.67, 0.62, 0.53), false, true)
	if texture == "judging_light_hit_basecolor":
		return _profile(Kernel.SPARK, GOLD, true)
	if texture == "judging_light_crystal_basecolor":
		return _profile(Kernel.SHARD, GOLD)
	if texture == "judging_light_basecolor":
		return _profile(Kernel.ORB, GOLD)
	if texture == "judgement":
		return _profile(Kernel.SHARD, VOID)
	if "confetti_canon_projectile" in tag and label == "blue_fire":
		return _profile(Kernel.FIREBALL, ICE)
	if texture == "thorns_explosion_basecolor":
		return _profile(Kernel.BURST, GREEN, true)
	if texture == "thorn" and "undergrowth" in tag:
		return _profile(Kernel.SHARD, GREEN, false, true)
	if texture == "decay_vines_basecolor" and "undergrowth" in tag:
		return _profile(Kernel.VINE, GREEN, false, true)
	if ("fireball" in tag or "frostball" in tag) and label == "fire":
		return _profile(Kernel.FIREBALL, hue)
	if "/explosion/" in tag or "/small_explosion_hit" in tag or "/blast/" in tag or "/blast_small/" in tag or "/wall_of_death_explo" in tag:
		return _profile(Kernel.BURST, hue, true)
	if "/fire/fire_column" in tag or "/fire/fireburst" in tag or "/lavaeruption.tscn" in tag:
		return _profile(Kernel.COLUMN, hue, true)
	if "/fire/flame_strike" in tag or "/blood/blood_strike" in tag or "/frost/frost_strike" in tag:
		return _profile(Kernel.SLASH, BLOOD if "blood" in tag else hue, true)
	if "/firepatch" in tag:
		return _profile(Kernel.GROUND_FIRE, hue)
	if "/lightning/lightning.tscn" in tag:
		return _profile(Kernel.STRIKE, hue, true)
	if "/lightning/lightning_hit" in tag or "/block/" in tag or "/hound/hound_attack" in tag:
		return _profile(Kernel.SPARK, ICE if "lightning" in tag else (BLOOD if "red" in tag else hue), true)
	if "/voidbullet.tscn" in tag or "/magicbolt_lich.tscn" in tag or "/cursebolt.tscn" in tag or texture == "magic_bolt":
		return _profile(Kernel.ORB, VOID)
	if "/arcanesplinter.tscn" in tag or texture == "arcane_splinters":
		return _profile(Kernel.SHARD, Color(0.37, 0.76, 1.0))
	if texture.begins_with("burning_skull_fire"):
		return _profile(Kernel.COLUMN, FIRE)
	# IceColumn needs the native partial-emission compensation in Materials.
	if "/icecolumn" in tag:
		return {}
	if "/icespikes_hailstorm" in tag or "/fallingcrystal.tscn" in tag or "/bloodspikes.tscn" in tag:
		return _profile(Kernel.SHARD, BLOOD if "blood" in tag else ICE, true, true)
	if "/lavabomb" in tag:
		return _profile(Kernel.ORB, FIRE, false, true)
	if texture.begins_with("puddle_") or texture == "shadow_cloud":
		var tint := Color(0.22, 0.12, 0.34) if texture == "shadow_cloud" else (
			ICE if "ice" in texture else (FIRE if "magma" in texture else GREEN))
		return _profile(Kernel.PATCH, tint, false, true)
	if "/arcanerift" in tag and texture == "arcane_rift":
		return _profile(Kernel.VORTEX, VOID if hue == FIRE and "fire" not in tag else hue)
	if "/pull_vortex" in tag:
		return _profile(Kernel.VORTEX, ICE, true)
	if "/wave/" in tag and node_class == "Polygon2D":
		return _profile(Kernel.WAVE, GOLD)
	if "/wave/" in tag or "/revive/" in tag or "/level_up/" in tag or "/ground_hit/" in tag:
		return _profile(Kernel.RING, VOID if "purple" in tag else Color(1.0, 0.87, 0.41), node_class != "Polygon2D")
	if "/twinkle_flash" in tag:
		return _profile(Kernel.FLASH, Color(1.0, 0.90, 0.57))
	if "/hit_splat/" in tag:
		return _profile(Kernel.BURST, VOID if "purple" in tag else Color(0.69, 0.064, 0.040), true, true)
	if "/rubbel/" in tag:
		return _profile(Kernel.BURST, Color(0.52, 0.38, 0.24), true, true)
	return {}


static func _accent(style: StringName, color: Color, power: float, reach: float) -> Dictionary:
	var result := _profile(Kernel.ORB, color)
	result.merge({"style": style, "power": power, "reach": reach})
	return result


static func _profile(kind: Kernel, color: Color, burst := false, contour := false) -> Dictionary:
	return {"id": kind, "color": color, "burst": burst, "contour": contour}


func track(item: CanvasItem, texture: Texture2D, frame_shader_for := Callable(), pixel := Vector4.ZERO, use_pixel := false) -> bool:
	if item.use_parent_material:
		return false
	if not (item is Sprite2D or item is AnimatedSprite2D or item is Line2D or item is Polygon2D):
		return false
	if texture == null and item is AnimatedSprite2D and item.sprite_frames != null:
		for animation: StringName in item.sprite_frames.get_animation_names():
			for index in item.sprite_frames.get_frame_count(animation):
				texture = item.sprite_frames.get_frame_texture(animation, index)
				if texture != null:
					break
			if texture != null:
				break
	while texture is AtlasTexture:
		texture = texture.atlas
	var id := item.get_instance_id()
	if _materials.has(id):
		var existing: Effect = _materials[id]
		var same_node := is_instance_valid(existing.node) and existing.node == item
		if same_node and (item.material == existing.material or item.material == existing.original):
			return true
		_forget(existing)
	var anchor: Node = item
	var scene := ""
	while anchor != null:
		var path := anchor.scene_file_path
		if not path.is_empty() and ("/FX/" in path or "/EnvironmentalEffects/" in path or "/AbilitiesSupportFiles/" in path
				or path in ["res://GameElements/ArcaneSplinter.tscn", "res://GameElements/VoidBullet.tscn", "res://GameElements/MagicBolt_Lich.tscn"]):
			scene = path
			break
		if anchor is Viewport:
			break
		anchor = anchor.get_parent()
	var profile := describe(scene, texture.resource_path if texture != null else "", str(item.name), item.get_class())
	if profile.is_empty():
		return false
	var effect := Effect.new()
	effect.node = item as Node2D
	effect.id = id
	effect.original = item.material
	effect.material = ShaderMaterial.new()
	effect.kernel = profile.id
	effect.hue = profile.color
	effect.burst = profile.burst
	# Short strokes share a mask for contact light and cascade emission.
	effect.local_light = scene == WEAPON_WAVE or effect.kernel in [Kernel.SLASH, Kernel.SPARK]
	effect.seed = float(id % 317) * 0.157
	effect.power = profile.power if profile.has("power") else emission_power(profile, scene, texture.resource_path if texture != null else "")
	effect.style = profile.get("style", &"")
	effect.reach = profile.get("reach", 0.0)
	if effect.style == &"needle" and item.material is ShaderMaterial:
		var tint: Variant = item.material.get_shader_parameter(&"modulate_color")
		if tint is Color and tint.b > tint.r:
			effect.hue = ICE
			effect.style = &"electric"
	if scene == "res://FX/blast/blast_arcane.tscn":
		effect.style = &"arcane"
		effect.power = 0.76
	elif scene in ["res://FX/explosion/explosion_1.tscn", "res://FX/explosion/explosion_1_ability.tscn"]:
		effect.style = &"explosion"
	elif scene.begins_with("res://FX/small_explosion_hit"):
		effect.style = &"hit"
	var lightning := scene.begins_with("res://FX/lightning/") and effect.kernel in [Kernel.ARC, Kernel.STRIKE, Kernel.SPARK]
	effect.uses_frames = item is Sprite2D or item is AnimatedSprite2D or lightning
	var material := effect.material
	if effect.uses_frames:
		if effect.power <= 0.0 or texture == null:
			return true
		material.shader = frame_shader_for.call(effect.original, false, true) if lightning else frame_shader_for.call(
			effect.original, use_pixel, false, effect.style)
		if pixel != Vector4.ZERO:
			material.set_shader_parameter(&"hot_pixel_layout", pixel)
		material.set_shader_parameter(&"hot_frame_boost", 0.0 if lightning else (0.13 if effect.kernel == Kernel.PATCH else 0.23))
		if not effect.style.is_empty():
			material.set_shader_parameter(&"hot_frame_boost", 0.045 if effect.burst else 0.08)
		if scene == "res://FX/explosion/explosion_grenade.tscn":
			material.set_shader_parameter(&"hot_frame_boost", 0.0)
			material.set_shader_parameter(&"hot_frame_gain", 0.65)
			material.set_shader_parameter(&"hot_grenade", true)
		if texture.resource_path.begins_with("res://FX/firewall/") and effect.style != &"frost":
			material.set_shader_parameter(&"hot_frame_fine_fire", true)
		if effect.hue == BLOOD:
			var spike := effect.kernel == Kernel.SHARD
			material.set_shader_parameter(&"hot_frame_ink", Vector3(1.0, 0.24, 0.085) if spike else Vector3(BLOOD.r, BLOOD.g, BLOOD.b))
			material.set_shader_parameter(&"hot_frame_mask_gain", 2.35 if spike else 0.82)
	else:
		material.shader = _shared_shader()
		material.set_shader_parameter(&"hot_effect_kind", effect.kernel)
		material.set_shader_parameter(&"hot_effect_color", Vector3(effect.hue.r, effect.hue.g, effect.hue.b))
		material.set_shader_parameter(&"hot_effect_burst", effect.burst)
		material.set_shader_parameter(&"hot_effect_contour", profile.contour)
	var native := effect.original as ShaderMaterial
	if native != null and native.shader != null:
		var parameters := NATIVE_PARAMETERS + WAVE_PARAMETERS if effect.kernel == Kernel.WAVE else NATIVE_PARAMETERS
		if effect.uses_frames:
			parameters = native.shader.get_shader_uniform_list().map(func(uniform: Dictionary) -> StringName: return StringName(uniform.name))
		for field: StringName in parameters:
			var value: Variant = native.get_shader_parameter(field)
			if value != null:
				effect.native_parameters[field] = value
				material.set_shader_parameter(field, value)
	_materials[id] = effect
	effect.slot = _effects.size()
	_effects.append(effect)
	if _active:
		item.material = material
		_stage(effect)
	return true


static func emission_power(profile: Dictionary, scene: String, asset: String) -> float:
	var path := scene.to_lower()
	if profile.id in [Kernel.AFTERIMAGE, Kernel.FLASH, Kernel.METAL_TRAP, Kernel.VINE] or "/block/" in path or "/hit_splat/" in path or "/rubbel/" in path:
		return 0.0
	if "undergrowth" in path:
		return 0.0
	if profile.id == Kernel.PATCH and not "magma" in asset:
		return 0.0
	if profile.id == Kernel.LANCE and asset.ends_with("lance_particles.png"):
		return 0.0
	if profile.id == Kernel.SHARD and profile.color == BLOOD:
		return 1.45
	return 0.53 if profile.id in [Kernel.SHARD, Kernel.PATCH] else 0.91


func _shared_shader() -> Shader:
	if _shader != null:
		return _shader
	var directory := TEMPLATE.resource_path.get_base_dir()
	var noise := FileAccess.get_file_as_string(directory.path_join("EffectNoise.gdshaderinc"))
	var source := TEMPLATE.code.replace('#include "EffectNoise.gdshaderinc"', noise)
	var shader := Shader.new()
	shader.code = source
	shader.set_meta(&"hot_effect_emission", "procedural")
	shader.set_meta(&"hot_procedural_fx", true)
	_shader = shader
	return shader


func set_active(enabled: bool) -> void:
	_active = enabled
	for effect: Effect in _effects:
		if not is_instance_valid(effect.node):
			continue
		if enabled:
			if effect.node.material == effect.original or effect.node.material == effect.material:
				effect.node.material = effect.material
		elif effect.node.material == effect.material:
			effect.node.material = effect.original


func clear() -> void:
	for effect: Effect in _effects:
		if is_instance_valid(effect.node) and effect.node.material == effect.material:
			effect.node.material = effect.original
		effect.slot = -1
	_materials.clear()
	_effects.clear()


func _forget(effect: Effect) -> void:
	if _materials.get(effect.id) == effect:
		_materials.erase(effect.id)
	var slot := effect.slot
	if slot >= 0 and slot < _effects.size() and _effects[slot] == effect:
		var last := _effects.size() - 1
		if slot != last:
			var moved: Effect = _effects[last]
			_effects[slot] = moved
			moved.slot = slot
		_effects.pop_back()
	effect.slot = -1


func _set_cached_parameter(material: ShaderMaterial, cache: Dictionary, name: StringName, value: Variant) -> void:
	if not cache.has(name) or cache[name] != value:
		cache[name] = value
		material.set_shader_parameter(name, value)


static func _is_second_aura_name(node_name: StringName) -> bool:
	var label := String(node_name).to_lower()
	return label == "aurarays_2" or label.contains("@aurarays_2")


static func _is_aura_sprite(node: Node) -> bool:
	var sprite := node as Sprite2D
	if sprite == null:
		return false
	if sprite.texture != null and sprite.texture.resource_path == "res://FX/rays/ray_aura.png":
		return true
	return String(sprite.name).to_lower().begins_with("aurarays_")


static func _aura_second_layer(item: Sprite2D) -> Sprite2D:
	var parent := item.get_parent()
	if parent == null:
		return null
	var layers := 0
	for child in parent.get_children():
		if child is Sprite2D and _is_aura_sprite(child):
			if layers == 1:
				return child
			layers += 1
	return null


static func _aura_layer_alpha(item: CanvasItem) -> float:
	var alpha := item.self_modulate.a
	var node: CanvasItem = item
	while node != null:
		alpha *= node.modulate.a
		node = node.get_parent_item()
	return alpha


static func _aura_layers(item: Sprite2D) -> Vector2i:
	# Identify the two authored layers by sibling order so renamed or
	# duplicated nodes keep their roles.
	var parent := item.get_parent()
	if parent == null:
		return Vector2i(1 if _is_second_aura_name(item.name) else 0, 1)
	var index := 0
	var count := 0
	for child in parent.get_children():
		if child == item:
			index = count
			count += 1
		elif child is Sprite2D and _is_aura_sprite(child):
			count += 1
	if count <= 1:
		return Vector2i(0, 1)
	return Vector2i(index, count)


func untrack(id: int) -> void:
	if _materials.has(id):
		var effect: Effect = _materials[id]
		if is_instance_valid(effect.node) and effect.node.material == effect.material:
			effect.node.material = effect.original
		_forget(effect)


func stage(time: float, effect_owner: Node = null) -> Dictionary:
	var emitters := {}
	if not _active:
		return emitters
	RenderingServer.global_shader_parameter_set(&"hot_procedural_clock", time)
	# Walk the tracked index backwards so stale nodes can be dropped in place.
	var index := _effects.size() - 1
	while index >= 0:
		var effect: Effect = _effects[index]
		index -= 1
		var item := effect.node
		if not is_instance_valid(item):
			_forget(effect)
			continue
		if effect_owner != null and item != effect_owner and not effect_owner.is_ancestor_of(item):
			continue
		if not item.is_visible_in_tree() or item.material != effect.material:
			continue
		_stage(effect)
		if effect.power > 0.0 and not effect.second and (not effect.burst or (effect.phase > 0.0 and effect.phase < 0.99)):
			# A paired aura registers one emitter carrying both native layers' energy.
			var entry: Dictionary = effect.emitter
			if entry.is_empty():
				entry = {"color": effect.hue, "power": 0.0, "reach": 0.0, "local_light": false}
				effect.emitter = entry
			var reach := effect.reach
			if reach <= 0.0:
				var extent := Vector2(effect.bounds.z, effect.bounds.w) * item.global_scale.abs()
				reach = maxf(70.0, extent.length() * 1.45)
			entry["color"] = effect.hue
			entry["power"] = effect.power * (2.0 if effect.paired else 1.0)
			entry["reach"] = reach
			entry["local_light"] = effect.local_light
			emitters[item] = entry
	return emitters


func _stage(effect: Effect) -> void:
	var item := effect.node
	var material := effect.material
	var native := effect.original as ShaderMaterial
	if effect.style == &"aura" and item is Sprite2D:
		var layers := _aura_layers(item as Sprite2D)
		effect.second = layers.x > 0
		effect.paired = layers.y > 1
		# Both the visible sprite and its light proxy use the original world pose.
		var area: Rect2 = item.get_rect()
		var pose := item.global_transform
		# The authored rays are smaller than the locator query. Expand only
		# the rendered quad, leaving both the skill and its transforms intact.
		var owner := item.get_parent()
		var radius := pose.x.length() * area.size.x * 0.5
		if owner != null and owner.has_method("sizeWasUpdated") and owner.get("Radius") != null:
			radius = maxf(0.0, float(owner.get("Radius")) * owner.global_transform.x.length())
		var extent := Vector2(pose.x.length(), pose.y.length()) * area.size
		var fit := Vector2.ONE * (2.0 * radius) / extent.max(Vector2(0.001, 0.001))
		# Read the skill's timer, including casts that find no targets.
		# The native material is tweened by emit(), so use its saved rest color.
		var second := effect.second
		var rest: Variant = owner.get("_col2" if second else "_col1") if owner != null else null
		if not (rest is Color) and native != null:
			rest = native.get_shader_parameter(&"modulate_color")
		if not (rest is Color):
			rest = Color.WHITE
		if effect.paired and not second and owner != null:
			# The pair registers one combined GI mask; fold the second layer's
			# resting tint and opacity into the first layer's light-pass color.
			var other: Variant = owner.get("_col2")
			if other is Color and item is Sprite2D:
				var first_color := rest as Color
				var other_color := other as Color
				var first_linear := first_color.srgb_to_linear()
				var second_linear := other_color.srgb_to_linear()
				var first_weight := first_color.a * _aura_layer_alpha(item as Sprite2D)
				var other_sprite := _aura_second_layer(item as Sprite2D)
				var second_alpha := _aura_layer_alpha(other_sprite) if other_sprite != null else 1.0
				var second_weight := other_color.a * second_alpha
				var total := maxf(2.0 * first_weight, 0.00001)
				rest = Color(
					(first_linear.r * first_weight + second_linear.r * second_weight) / total,
					(first_linear.g * first_weight + second_linear.g * second_weight) / total,
					(first_linear.b * first_weight + second_linear.b * second_weight) / total,
					first_color.a).linear_to_srgb()
		var elapsed: Variant = owner.get("_timeSinceLastEmit") if owner != null else null
		var age := float(elapsed) if elapsed != null else 9999.0
		var pulse := smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.10, 0.42, age))
		var cached := effect.cached_parameters
		_set_cached_parameter(material, cached, &"aura_base", rest)
		_set_cached_parameter(material, cached, &"aura_draw", not second)
		_set_cached_parameter(material, cached, &"aura_pulse", pulse)
		_set_cached_parameter(material, cached, &"aura_fit", fit)
		_set_cached_parameter(material, cached, &"aura_origin", pose * area.get_center())
		_set_cached_parameter(material, cached, &"aura_x", pose.x * area.size.x * fit.x)
		_set_cached_parameter(material, cached, &"aura_y", pose.y * area.size.y * fit.y)
		_set_cached_parameter(material, cached, &"aura_pivot", area.get_center())
	for field: StringName in effect.native_parameters:
		var value: Variant = native.get_shader_parameter(field)
		if value != effect.native_parameters[field]:
			effect.native_parameters[field] = value
			material.set_shader_parameter(field, value)
	var phase := 0.0
	var region := Rect2(-32.0, -32.0, 64.0, 64.0)
	# Frame shaders already know their geometry. Only automatic reach needs it here.
	var needs_region := not effect.uses_frames or (effect.power > 0.0 and effect.reach <= 0.0)
	if item is AnimatedSprite2D and item.sprite_frames != null and item.sprite_frames.has_animation(item.animation):
		var frames: int = item.sprite_frames.get_frame_count(item.animation)
		phase = (float(item.frame) + item.frame_progress) / maxf(1.0, frames - 1)
		if needs_region and item.frame < frames:
			var frame: Texture2D = item.sprite_frames.get_frame_texture(item.animation, item.frame)
			if frame != null:
				var dimensions := frame.get_size()
				var offset: Vector2 = item.offset
				region = Rect2(offset - (dimensions * 0.5 if item.centered else Vector2.ZERO), dimensions)
	elif needs_region and item is Sprite2D:
		region = item.get_rect()
	elif item is Polygon2D and item.polygon.size() > 0:
		region = Rect2(item.polygon[0], Vector2.ZERO)
		for point: Vector2 in item.polygon:
			region = region.expand(point)
	var center := region.get_center()
	var shape := Vector4(center.x, center.y, region.size.x * 0.5, region.size.y * 0.5)
	# Advance inside the original atlas without changing playback or frame signals.
	if effect.style == &"frost" and item is Sprite2D and item.hframes == 13 and item.vframes == 2 and item.get_script() != null and item.get_script().resource_path == "res://FX/CycledAnimationSprite.gd":
		var duration: Variant = item.get("_frame_duration")
		if duration is float and duration > 0.0:
			var col: int = item.frame % 13
			var next := Vector2(1.0 / 13.0, 0.0) if col < 12 else Vector2(-12.0 / 13.0, 0.5 if item.frame == 12 else -0.5)
			var t := clampf(1.0 - float(item.get("_frame_time_counter")) / duration, 0.0, 1.0)
			material.set_shader_parameter(&"hot_next_frame", Vector3(next.x, next.y, t))
	elif effect.style == &"arcane" and item is AnimatedSprite2D:
		var count: int = item.sprite_frames.get_frame_count(item.animation)
		var t: float = item.frame_progress if count == 18 and item.frame + 1 < count else 0.0
		material.set_shader_parameter(&"hot_next_frame", Vector3(1.0 / 18.0, 0.0, t))
	if needs_region and shape != effect.bounds:
		if not effect.uses_frames:
			material.set_shader_parameter(&"hot_effect_rect", shape)
		effect.bounds = shape
	if effect.uses_frames:
		effect.phase = clampf(phase, 0.0, 1.0)
		return
	phase = clampf(phase, 0.0, 1.0)
	if phase != effect.phase:
		effect.phase = phase
		material.set_shader_parameter(&"hot_effect_motion", Vector2(phase, effect.seed))
	if effect.kernel == Kernel.FIREBALL or effect.kernel == Kernel.SHARD:
		var mover := item.get_parent()
		while mover != null and mover is Node2D:
			if mover.has_method("get_velocity"):
				var speed: Variant = mover.call("get_velocity")
				if speed is Vector2 and not speed.is_zero_approx():
					var heading := item.to_local(item.global_position + speed).normalized()
					if heading != effect.heading:
						effect.heading = heading
						material.set_shader_parameter(&"hot_effect_heading", heading)
				break
			mover = mover.get_parent()
