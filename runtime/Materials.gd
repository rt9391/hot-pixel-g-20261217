extends RefCounted

const SURFACE := "Surface.gdshaderinc"
const CONTACT_SHADOW := "ContactShadow.gdshaderinc"
const ACTOR_SURFACE := "ActorSurface.gdshaderinc"
const RIM_LIGHT := "RimLight.gdshaderinc"
const EFFECT_NOISE := "EffectNoise.gdshaderinc"
const FRAME_EMISSION := "FrameEmission.gdshaderinc"
const PBR_MASKS := preload("PbrMasks.gd")
const EMISSION := preload("Emission.gd")
const PROCEDURAL_EFFECTS := preload("ProceduralEffects.gd")
const FLAME_PARTICLE := preload("FlameParticle.gdshader")
const PIXEL_GRID := preload("PixelGrid.gd")
const BAKED_FRAMES := preload("BakedFrames.gd")
const NATIVE_PARTIAL_EMISSION := "res://Shaders/PartiallyUnlitSpriteShader.gdshader"
const NATIVE_EMISSION_LAYER := "res://Shaders/UnlitWithAdditive.gdshader"
const SWORDSMAN_SCENE := "res://GameElements/PlayerCharacters/Swordsman.tscn"
const VERTEX := "\n\thot_world_fragment = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;\n\thot_world_foot = MODEL_MATRIX[3].xy;\n"
const FRAGMENT_START := "\n\tfloat hot_indirect_share = 1.0; vec3 hot_material_albedo = COLOR.rgb;\n"
const FRAGMENT := "\n\tif (COLOR.a > 0.0) { COLOR.rgb = hot_surface_color(COLOR.rgb, hot_material_albedo, hot_indirect_share); }\n"
const ACTOR_VERTEX := "\thot_actor_axes = vec4(normalize(MODEL_MATRIX[0].xy), normalize(MODEL_MATRIX[1].xy));\n\thot_actor_pixel_y = MODEL_MATRIX[1].y;\n"
const ACTOR_FRAGMENT := "\n\tif (COLOR.a > 0.0001) {\n\t\tCOLOR.rgb = hot_actor_color(COLOR.rgb, hot_material_albedo, NORMAL, hot_surface_properties, TEXTURE, hot_height_uv, TEXTURE_PIXEL_SIZE, hot_height_low, hot_height_high, hot_indirect_share);\n\t}\n"
const BAKED_NORMAL_FRAGMENT := """
	if (COLOR.a > 0.0001) {
		vec3 stone_normal = normalize(texture(hot_baked_normal, UV).rgb * 2.0 - 1.0);
		COLOR.rgb = hot_actor_color(COLOR.rgb, hot_material_albedo, stone_normal, hot_surface_properties, TEXTURE, hot_height_uv, TEXTURE_PIXEL_SIZE, hot_height_low, hot_height_high, hot_indirect_share);
	}
"""
const MOD_FIELD := "global uniform sampler2D hot_scene_light :"
const SHADOW_BLOB := "res://Sprites/sphere_gradient.png"
const BLOB_PROFILE := Vector2(0.23, 0.0)
const ANIMATED_SHADOW_PROFILE := Vector2(0.29, 1.15)
const RIM_STRENGTH := 0.48

var floor_sources := {}
var _snippet: String
var _ground_snippet: String
var _contact_snippet: String
var _actor_snippet: String
var _rim_snippet: String
var _effect_noise: String
var _frame_emission: String
var _pixel_snippet: String
var _pixel_grid := PIXEL_GRID.new()
var _pixel_uv := RegEx.create_from_string("\\bUV\\b")
var _pixel_reads := RegEx.create_from_string("\\btexture\\s*\\(\\s*(TEXTURE|normal_map|hot_baked_normal|hot_material_mask|emissive_texture)\\s*,\\s*UV\\s*\\)")
var _material_masks := PBR_MASKS.new()
var _reported_swordsman_surfaces := {}
var procedural_effects := PROCEDURAL_EFFECTS.new()
var _scenery_normals := PBR_MASKS.new("scenery_normals")
var _variants: Dictionary = {}
var _shaders: Dictionary = {}
var _particle_materials: Dictionary = {}
var _particles: Dictionary = {}
var _particle_emission := false
var _unparented_normals: Dictionary = {}
var _local_normal_fallbacks := false
var _render_mode := RegEx.new()
var _entry := RegEx.new()
var _relative_include := RegEx.new()
var applied := 0
var camp_sky := false


func _init() -> void:
	var directory: String = get_script().resource_path.get_base_dir()
	_snippet = FileAccess.get_file_as_string(directory.path_join(SURFACE))
	_ground_snippet = FileAccess.get_file_as_string(directory.path_join("GroundWetness.gdshaderinc"))
	_ground_snippet += "\n" + FileAccess.get_file_as_string(directory.path_join("GroundSurface.gdshaderinc"))
	_contact_snippet = FileAccess.get_file_as_string(directory.path_join(CONTACT_SHADOW))
	_actor_snippet = FileAccess.get_file_as_string(directory.path_join(ACTOR_SURFACE))
	_rim_snippet = FileAccess.get_file_as_string(directory.path_join(RIM_LIGHT))
	_effect_noise = FileAccess.get_file_as_string(directory.path_join(EFFECT_NOISE))
	_frame_emission = FileAccess.get_file_as_string(directory.path_join(FRAME_EMISSION))
	_pixel_snippet = FileAccess.get_file_as_string(directory.path_join("PixelGrid.gdshaderinc"))
	_render_mode.compile("(?m)^\\s*render_mode\\s+([^;]+);")
	_relative_include.compile("(?m)^\\s*#include\\s+\"(?!res://|user://|[A-Za-z]:)([^\"]+)\"")


# -2 bypass, -1 upright, 0 absorbent, (0,1] wet stone, >1 dry specular finishes.
const POLISHED_STONE := 2.0
const FROSTED_ICE := 3.0
const WORN_STONE := 4.0
func _ground_profile(item: CanvasItem, texture: Texture2D, upright: bool) -> float:
	if item is TileMap or item is TileMapLayer:
		if item.tile_set == null:return -2.0
		var path: String = item.tile_set.resource_path.to_lower()
		if "floor_bog" in path:return 0.83
		if "floor_archives" in path:return POLISHED_STONE
		if "floor_training" in path:return WORN_STONE
		if "level2/" in path:return 0.0
		if "level3/" in path:return 0.67
		if "floorice" in path:return 0.0
		if "floorpalace" in path:return POLISHED_STONE
		if "floorvault" in path:return WORN_STONE
		if "floor.tscn" in path:return 0.75
		return -2.0
	if texture == null:return -2.0
	var asset := texture.resource_path.to_lower()
	if item.has_meta(&"hot_ground_prop"):return -1.0
	if upright and (item.name == &"CollectableSprite" or "/boxes/" in asset or asset.ends_with("/barrel.png") or "/pillars/" in asset or item.name in [&"rock_foregroundright", &"deadtree", &"ItemStash"]):
		return -1.0
	if "/icefloor/" in asset:return FROSTED_ICE
	if "/floorpanels/" in asset:return 0.0 if "slate" in asset else 0.67
	if "carpet" in asset:return 0.0
	if "bog_ground_" in asset:return 0.0
	if "archives_lowerfloor" in asset or "cellar_floorplate" in asset:return WORN_STONE
	if "coinfloor_" in asset:return 0.0
	if "dirt_ground" in asset or "moss_ground" in asset:return 0.0
	if asset.ends_with("/overworld.png") or asset.ends_with("/overworld_sidearea.png"):return 0.0
	return -2.0


# The sprite is rotated -90 degrees under HitArea. Local +Y follows aim.
# Keep the gameplay circle, including range and radius modifiers, untouched.
var _gazes := {}
var _gaze_active := false

func set_gaze_active(active: bool) -> void:
	_gaze_active = active
	for entry: Array in _gazes.values():
		var sprite := entry[0] as Sprite2D
		if is_instance_valid(sprite):
			sprite.z_index = 4 if active else entry[1]
	update_gazes()


func update_gazes() -> void:
	if not _gaze_active or _gazes.is_empty():
		return
	for entry: Array in _gazes.values():
		var sprite := entry[0] as Sprite2D
		if not is_instance_valid(sprite) or not sprite.is_visible_in_tree():
			continue
		var area := sprite.get_parent() as Node2D
		if area == null or area.name != &"HitArea" or absf(area.scale.x) < 0.0001:
			continue
		# Project the approximate face height into the rotating sprite's local axes.
		var owner := area.get_parent() as Node2D
		if owner == null or absf(sprite.global_transform.determinant()) < 0.0001:
			continue
		var local := sprite.to_local(owner.global_position + Vector2(0, -22))
		var origin := Vector2(local.y, -local.x) * 2.0 / sprite.texture.get_size()
		if not origin.is_equal_approx(entry[3]):
			entry[2].set_shader_parameter(&"hot_gaze_eye", origin)
			entry[3] = origin


# One equipped head slot. Project from the caster footprint, not the raised artwork.
func gaze_light() -> Dictionary:
	if _gaze_active:
		for entry: Array in _gazes.values():
			var sprite := entry[0] as Sprite2D
			if not is_instance_valid(sprite) or not sprite.is_visible_in_tree():
				continue
			var area := sprite.get_parent() as Node2D
			if area == null or area.name != &"HitArea":
				continue
			var owner := area.get_parent() as Node2D
			if owner == null:
				continue
			var strength := sprite.modulate.a * sprite.self_modulate.a
			var opacity: Variant = entry[2].get_shader_parameter(&"opacity")
			if opacity is float:
				strength *= opacity
			var weight: Variant = entry[2].get_shader_parameter(&"ability_alpha_weight")
			if weight is float and weight > 0.0:
				var settings: Dictionary = sprite.get_node("/root/Global").get("CurrentSettings")
				strength *= lerpf(1.0, settings.get("ability_alpha", 1.0), weight)
			return {"position": owner.global_position, "center": sprite.global_position,
				"radius": sprite.global_transform.y.length() * sprite.texture.get_height() * 0.42,
				"power": strength}
	return {}


func _bind_gaze(item: CanvasItem, texture: Texture2D, native: ShaderMaterial) -> bool:
	if not item is Sprite2D or native == null or native.shader == null or native.shader.resource_path != "res://Environments/AdditiveScrollMod.gdshader":
		return false
	var shader: Shader = _shaders.get("gorgon_area")
	if shader == null:
		var source := _native_source(native.shader)
		source = source.insert(source.find(";") + 1, "\nglobal uniform vec4 hot_scene_light_settings;\nglobal uniform sampler2D hot_rc_direct : filter_linear, repeat_disable;\nglobal uniform vec4 hot_rc_bounds;\nvarying vec2 gaze_world;\nuniform vec2 hot_gaze_eye = vec2(-0.84375, 0.34);\n")
		# Downward aim can put the face outside the disk. Expand the visual quad
		# only; the fragment shader keeps the original radius in world space.
		source = _append_processor(source, "vertex", """
	if (hot_scene_light_settings.x > 2.5) {
		VERTEX.y -= max(0.0, -hot_gaze_eye.x - 0.9) * (1.0 - UV.y) * 128.0;
	}
	gaze_world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
""")
		source = _append_processor(source, "fragment", """
	if (hot_scene_light_settings.x > 2.5) {
		vec2 p = (UV.yx - 0.5) * vec2(2.0, -2.0);
		p.x -= max(0.0, -hot_gaze_eye.x - 0.9) * (1.0 - UV.y);
		float r = length(p);
		vec2 forward = normalize(vec2(max(0.24, -hot_gaze_eye.x), -hot_gaze_eye.y));
		vec2 rel = p - hot_gaze_eye;
		float x = dot(rel, forward);
		float lateral = dot(rel, vec2(-forward.y, forward.x));
		float travel = max(x, 0.0);
		float width = 0.043 + travel * 0.30;
		float side = abs(lateral) / width;
		float haze = max(COLOR.r, max(COLOR.g, COLOR.b));
		float grain = 0.78 + 0.22 * clamp(haze, 0.0, 1.0);
		float fan = exp(-side * side * 0.76);
		float angle = lateral / (0.16 + travel);
		float strand = 0.5 + 0.5 * cos(32.0 * angle + 0.34 * sin(5.0 * x - TIME * 2.4));
		float sweep = 0.84 + 0.16 * cos(11.0 * travel - TIME * 4.2);
		float falloff = 0.17 + 0.83 * exp(-1.42 * travel);
		float beam = smoothstep(0.04, 0.14, x) * falloff * sweep;
		float core = exp(-abs(lateral) / (0.018 + 0.027 * travel));
		float circle = 1.0 - smoothstep(0.72, 0.88, r);
		float bed = (0.018 + 0.022 * grain) * (1.0 - 0.46 * r);
		vec3 fog = vec3(0.08, 0.84, 0.50) * (bed + beam * fan * (0.12 + 0.14 * strand) * grain);
		vec3 shaft = vec3(0.49, 1.0, 0.70) * (beam * core * 0.38);
		float bridge = 1.0 - smoothstep(0.0, 0.16, p.x);
		// Direct alpha holds caster visibility. Only the thin volume remains above receivers.
		vec2 floor_pos = gaze_world + vec2(0.0, 22.0 * (1.0 - smoothstep(0.0, length(hot_gaze_eye), travel)));
		vec2 field_uv = (floor_pos - hot_rc_bounds.xy) / max(hot_rc_bounds.zw, vec2(1.0));
		float visibility = texture(hot_rc_direct, field_uv).a;
		// Preserve the affected disk behind cover, without extending the bright shaft.
		float cue = (1.0 - visibility) * (1.0 - smoothstep(0.79, 0.845, r));
		COLOR.rgb = visibility * (fog * circle * 0.11 + shaft * max(circle, bridge) * 0.48)
			+ cue * (fog * 0.045 + shaft * 0.085 + vec3(0.001, 0.009, 0.005) * grain * (1.0 - 0.45 * r));
		COLOR.a = opacity * mix(1.0, ABILITY_ALPHA, ability_alpha_weight) * hot_pixel_tint.a;
	}
""")
		shader = Shader.new()
		shader.code = _with_pixel_grid(source)
		shader.set_meta(&"hot_pixel_bound", true)
		_copy_texture_defaults(native.shader, shader)
		_shaders["gorgon_area"] = shader
	var variant := ShaderMaterial.new()
	variant.shader = shader
	_copy_parameters(native, variant)
	variant.set_shader_parameter(&"hot_pixel_layout", _pixel_grid.layout(item, texture))
	_gazes[item.get_instance_id()] = [item, item.z_index, variant, Vector2(999, 999), native]
	item.material = variant
	if _gaze_active:
		item.z_index = 4
		update_gazes()
	return true


func apply(item: CanvasItem, elevated: bool, actor: Node, rim_receiver := false, face := Vector2.ZERO) -> void:
	var missing_parent_material := item.use_parent_material
	if missing_parent_material and item.get_parent_item() != null:
		return
	# Pooled additive sprites can re-enter with the pixel-only material intact.
	# Do not use that generated Shader as a new source or create a new variant.
	var installed := item.material as ShaderMaterial
	if installed != null and installed.shader != null and installed.shader.get_meta(&"hot_pixel_bound", false):
		return
	var texture := _sprite_texture(item)
	if texture != null and texture.resource_path == "res://FX/gorgon_mask_area.png" and item.name == &"AreaIndicator":
		if _bind_gaze(item, texture, installed):
			return
	var actor_stride := (actor != null or BAKED_FRAMES.low_frame_target(item)) and BAKED_FRAMES.is_actor_target(item)
	var baked_vfx := BAKED_FRAMES.is_pixel_vfx_target(item)
	var pixel := _pixel_grid.layout(item, texture) if actor_stride or baked_vfx or not BAKED_FRAMES.has_dynamic_atlas(item) else Vector4.ZERO
	# FlowAtlases replaces the 9x6 torch atlas with individual frame textures.
	if item is AnimatedSprite2D and texture != null and texture.resource_path == "res://Environments/OverWorld/torch_fire.png" and item.sprite_frames.has_animation(&"torchfire") and item.sprite_frames.get_frame_count(&"torchfire") == 51:
		pixel = Vector4(0,0,1,1)
	var use_pixel := actor_stride or baked_vfx or pixel != Vector4.ZERO
	if procedural_effects.track(item, texture, _frame_shader_for, pixel, use_pixel):
		return
	var liquid := texture != null and texture.resource_path.begins_with(EMISSION.FLASK_TEXTURES)
	if apply_effect(item, EMISSION.visual_gain(item, texture), liquid, pixel, use_pixel):
		return
	var material := item.material
	var old_shader: Shader
	if material is ShaderMaterial:
		old_shader = material.shader
		if old_shader == null:
			return
		if old_shader.has_meta(&"hot_field_bound") or MOD_FIELD in old_shader.code:
			applied += 1
			return
	elif material is CanvasItemMaterial and (material.blend_mode != CanvasItemMaterial.BLEND_MODE_MIX
			or material.light_mode != CanvasItemMaterial.LIGHT_MODE_NORMAL or material.particles_animation):
		return
	var ground := _ground_profile(item, texture, rim_receiver) if actor == null else -2.0
	if ground >= 0.0:floor_sources[item.get_instance_id()] = item
	var material_id := material.get_instance_id() if material != null else 0
	var shadow := _contact_profile(item, actor, texture)
	var native_normal := old_shader != null and _uses_native_normal(material)
	if missing_parent_material and not native_normal:
		return
	var mask := _material_masks.for_texture(texture) if native_normal else null
	var baked_normal := _scenery_normals.for_texture(texture) if not native_normal and item is Sprite2D else null
	var normal_mapped := native_normal or baked_normal != null
	var floor_tile := _floor_normal_tile(item, material) if native_normal and ground >= 0.0 else Vector2i.ZERO
	var scenery_receiver := normal_mapped and actor == null
	var rim := (rim_receiver and shadow == Vector2.ZERO and texture != null
		and not "shadow" in String(item.name).to_lower())
	var rim_foot := INF
	if rim and actor != null and item is Node2D:
		var anchor: Node = item
		while anchor != actor:
			if anchor is Node2D and (anchor is CharacterBody2D or anchor.name == &"KinematicMover" or "2DMover" in String(anchor.name)):
				rim_foot = anchor.global_position.y - item.global_position.y
				break
			anchor = anchor.get_parent()
	var pixel_rim_anchor := rim and actor != null and use_pixel
	var upright_scenery := rim and elevated and actor == null
	var wall_face := upright_scenery and ("/walls/wall" in texture.resource_path.to_lower() or item.name == &"HouseSidearea")
	var swordsman_receiver := normal_mapped and actor != null and actor.scene_file_path == SWORDSMAN_SCENE
	var mask_id := mask.get_instance_id() if mask != null else 0
	var normal_id := baked_normal.get_instance_id() if baked_normal != null else 0
	var key := "%d/%d/%s/%d/%d/%d/%d/%d/%d/%d/%s/%d" % [material_id, int(elevated), shadow, int(normal_mapped), mask_id,
		int(swordsman_receiver), int(scenery_receiver), int(rim), int(upright_scenery), normal_id, pixel, int(pixel_rim_anchor)]
	if floor_tile != Vector2i.ZERO:key += "/tile" + str(floor_tile)
	if is_finite(rim_foot):key += "/foot" + str(rim_foot)
	if wall_face:key += "/wall"
	if face.y > 0.0:key += "/front" + str(face)
	if ground > -2.0:key += "/ground" + str(ground)
	var dynamic := actor_stride or baked_vfx
	var variant: ShaderMaterial = _variants.get(key) if not dynamic else null
	if variant == null:
		var shader := _make_shader(old_shader, shadow.x > 0.0, normal_mapped, mask != null, rim, baked_normal != null,
			use_pixel, pixel_rim_anchor, wall_face, ground > -2.0, floor_tile)
		if shader == null:
			return
		variant = ShaderMaterial.new()
		variant.shader = shader
		if old_shader != null:
			_copy_parameters(material, variant)
		if pixel != Vector4.ZERO:
			variant.set_shader_parameter(&"hot_pixel_layout", pixel)
		variant.set_shader_parameter("hot_receiver_height", 1.0 if elevated else 0.0)
		if face.y > 0.0:variant.set_shader_parameter("hot_front_edge", face)
		if swordsman_receiver:
			variant.set_shader_parameter("hot_swordsman_receiver", true)
		if ground > -2.0:
			variant.set_shader_parameter("hot_ground_wet", ground)
		if scenery_receiver:
			variant.set_shader_parameter("hot_scenery_receiver", true)
		if shadow.x > 0.0:
			variant.set_shader_parameter("hot_contact", shadow)
		if rim:
			variant.set_shader_parameter("hot_rim_strength", RIM_STRENGTH)
			if is_finite(rim_foot):variant.set_shader_parameter("hot_rim_foot", Vector2(rim_foot,1.))
		if upright_scenery:
			variant.set_shader_parameter("hot_upright_scenery", true)
		if mask != null:
			variant.set_shader_parameter("hot_material_mask", mask)
		if baked_normal != null:
			variant.set_shader_parameter("hot_baked_normal", baked_normal)
		if not dynamic:
			_variants[key] = variant
	item.material = variant
	if actor != null and (native_normal or item is AnimatedSprite2D) and (
			actor.scene_file_path == SWORDSMAN_SCENE or actor.name == &"Swordman_OverworldChar"):
		var path := texture.resource_path if texture != null else "<no frame>"
		var bound := variant.get_shader_parameter(&"hot_material_mask") as Texture2D
		var report := [item.name, path, native_normal, variant.shader.code.contains("#define HOT_ACTOR_MATERIAL"),
			bound.get_size() if bound != null else Vector2.ZERO, actor_stride]
		if not _reported_swordsman_surfaces.has(report):
			_reported_swordsman_surfaces[report] = true
			print("HOT_SWORDSMAN_SURFACE node/atlas/normal/define/mask_size/stride ", report)
	if missing_parent_material:
		# Some native wall sprites request inheritance under a plain Node.
		_unparented_normals[item.get_instance_id()] = [item, material, variant]
		item.material = variant if _local_normal_fallbacks else material
		item.use_parent_material = not _local_normal_fallbacks
	applied += 1


func apply_effect(item: CanvasItem, gain: float, procedural_liquid := false, pixel := Vector4.ZERO, use_pixel := false) -> bool:
	if gain <= 0.0 or item.use_parent_material:
		return false
	var material := item.material as ShaderMaterial
	if material == null or material.shader == null:
		return false
	var original := material.shader
	if original.has_meta(&"hot_effect_emission"):
		return true
	if original.has_meta(&"hot_field_bound") or MOD_FIELD in original.code:
		return false
	var shader_key := "effect/%d/%d/%d" % [original.get_instance_id(), int(procedural_liquid), int(use_pixel)]
	var shader: Shader = _shaders.get(shader_key)
	if shader == null:
		var source := _native_source(original)
		var modes := _render_mode.search(source)
		var offset := modes.get_end() if modes != null else source.find(";") + 1
		source = source.insert(offset, "\nglobal uniform vec4 hot_scene_light_settings;\nuniform float hot_fx_gain;\n")
		var channel := "COLOR.rgb"
		var liquid := ""
		if original.resource_path == NATIVE_EMISSION_LAYER:
			channel = "texture(emissive_texture, UV).rgb"
		if procedural_liquid:
			source = source.insert(offset, "\nglobal uniform float hot_procedural_clock;\n" + _effect_noise + "\n")
			liquid = "emitted *= 0.79 + 0.42 * fx_noise(UV * 61.0 + vec2(hot_procedural_clock * 2.1, -hot_procedural_clock * 3.7));"
		var fragment := """
	if (hot_scene_light_settings.x > 0.5 && COLOR.a > 0.001) {
		vec3 emitted = max(%s, vec3(0.0));
		%s
		float value = max(emitted.r, max(emitted.g, emitted.b));
		float hot_core = smoothstep(0.38, 0.98, value);
		COLOR.rgb += (emitted * (0.74 + hot_core * 0.32) + vec3(hot_core * 0.12)) * hot_fx_gain;
	}
""" % [channel, liquid]
		shader = Shader.new()
		source = _append_processor(source, "fragment", fragment)
		shader.code = _with_pixel_grid(source) if use_pixel else source
		shader.set_meta(&"hot_pixel_bound", use_pixel)
		shader.set_meta(&"hot_effect_emission", original.resource_path)
		if not liquid.is_empty():
			shader.set_meta(&"hot_procedural_liquid", true)
		_copy_texture_defaults(original, shader)
		_shaders[shader_key] = shader
	var material_key := "effect/%d/%s/%d/%s" % [material.get_instance_id(), gain, int(procedural_liquid), pixel]
	var shared := not material.resource_local_to_scene and not material.resource_path.is_empty()
	var variant: ShaderMaterial = _variants.get(material_key) if shared else null
	if variant == null:
		variant = ShaderMaterial.new()
		variant.shader = shader
		_copy_parameters(material, variant)
		variant.set_shader_parameter("hot_fx_gain", gain)
		if pixel != Vector4.ZERO:
			variant.set_shader_parameter(&"hot_pixel_layout", pixel)
		if shared:
			_variants[material_key] = variant
	item.material = variant
	return true


func radiance_shader_for(material: ShaderMaterial, stroke := false) -> Shader:
	if material == null or material.shader == null or not material.shader.has_meta(&"hot_effect_emission"):
		return null
	var original := material.shader
	var key := "radiance/%d/%d" % [original.get_instance_id(), int(stroke)]
	var shader: Shader = _shaders.get(key)
	if shader != null:
		return shader
	var source := _native_source(original)
	var modes := _render_mode.search(source)
	var declarations := "\nrender_mode unshaded, blend_premul_alpha;\nuniform float hot_material_radiance;\n"
	if modes != null:
		source = source.substr(0, modes.get_start()) + declarations + source.substr(modes.get_end())
	else:
		source = source.insert(source.find(";") + 1, declarations)
	shader = Shader.new()
	var emission := "max(COLOR.rgb, vec3(0.0)) * clamp(COLOR.a, 0.0, 1.0)"
	if original.has_meta(&"hot_procedural_fx"):
		emission = "hot_effect_radiance"
	elif original.has_meta(&"hot_authored_frame") and not original.has_meta(&"hot_area_emitter"):
		emission = "hot_authored_radiance"
	if original.has_meta(&"hot_area_emitter"):
		shader.set_meta(&"hot_area_emitter", true)
	if stroke:
		shader.set_meta(&"hot_clipped_stroke", true)
		source = source.insert(source.find("void fragment"), preload("RadianceMasks.gd").STROKE)
		emission = "(" + emission + ") * hot_stroke_visibility(SCREEN_UV)"
	shader.code = _append_processor(source, "fragment", """
	// The HDR emission viewport accumulates radiance in RGB. Its alpha remains clear.
	COLOR = vec4(%s * hot_material_radiance, 0.0);
""" % emission)
	_copy_texture_defaults(original, shader)
	_shaders[key] = shader
	return shader


func _frame_style(style: StringName) -> String:
	match style:
		&"explosion":
			return "COLOR.rgb *= vec3(1.0, 0.84, 0.72) / (1.0 + 0.32 * max(peak - 0.4, 0.0));"
		&"hit":
			return "COLOR.rgb /= 1.0 + 0.36 * peak;"
		&"arcane":
			return "COLOR.rgb *= vec3(0.83, 0.91, 1.08) / (1.0 + 0.16 * peak);"
		&"frost":
			return "COLOR.rgb *= vec3(0.76, 1.05, 1.28);"
		&"star":
			return "COLOR.rgb *= 1.35 / (1.0 + 0.55 * peak);"
		&"needle":
			return "COLOR.rgb *= vec3(1.42, 1.1, 0.7);"
		&"electric":
			return "COLOR.rgb *= vec3(0.81, 1.2, 1.58);"
		&"aura":
			return """
		float radial = length(UV - vec2(0.5)) * 2.0;
		// Spatial ease-in, independent of the cast timer. Preserve the native range.
		float u = clamp(radial / 0.90, 0.0, 1.0);
		float outward = u * u * u * (1.0 - smoothstep(0.90, 1.0, radial));
		// Both native layers illuminate the scene, with their resting tints.
		// The native flash tween must not multiply the pulse a second time.
		float pulse = aura_pulse * clamp(FLASH_INTENSITY, 0.0, 1.0);
		float opacity_scale = hot_pixel_tint.a * mix(1.0, ABILITY_ALPHA, ability_alpha_weight);
		if (hot_pixel_light_pass) {
			float extent = max(length(aura_x), length(aura_y));
			float density = 21.0 * clamp(252.0 / max(extent, 1.0), 0.4, 1.6);
			vec2 ray_offset = aura_x * (UV.x - 0.5) + aura_y * (UV.y - 0.5);
			vec3 beam = vec3(0.0);
			if (outward > 0.0) {
				beam = aura_rays(ray_offset, radial, hot_procedural_clock, true);
			}
			COLOR.rgb = aura_base.rgb * brighten * vec3(1.10, 1.06, 0.92) * beam * density * mix(0.075, 0.52, pulse);
			COLOR.a = aura_base.a * opacity_scale * aura_visibility(UV) * outward;
		} else {
			// Draw the combined palette once. Keep the hero clear in world
			// space even as the two original sprite quads counter-rotate.
			vec2 offset = aura_x * (UV.x - 0.5) + aura_y * (UV.y - 0.5);
			float radius = max(1.0, 0.5 * min(length(aura_x), length(aura_y)));
			float hole = min(32.0, 0.36 * radius);
			float dist = length((offset + vec2(0.0, 11.0)) * vec2(1.0, 0.84));
			float envelope = smoothstep(hole, hole + min(21.0, 0.24 * radius), dist)
				* outward;
			COLOR = vec4(0.0);
			if (aura_draw && envelope > 0.0 && radial > 0.0) {
				float visible = aura_visibility(UV);
				vec3 ink = aura_rays(offset, radial, hot_procedural_clock, false);
				COLOR = vec4(ink, opacity_scale * envelope * mix(0.40, 1.0, pulse) * mix(0.20, 1.0, visible));
			}
		}
"""
	return ""


func _frame_shader_for(material: Material, pixel := false, lightning := false, style := &"") -> Shader:
	var native := material as ShaderMaterial
	var original: Shader = native.shader if native != null else null
	var native_id := original.get_instance_id() if original != null else 0
	var canvas := material as CanvasItemMaterial
	var blend := canvas.blend_mode if canvas != null else CanvasItemMaterial.BLEND_MODE_MIX
	var light := canvas.light_mode if canvas != null else CanvasItemMaterial.LIGHT_MODE_NORMAL
	var key := "frame/%d/%d/%d/%d/%d/%s" % [native_id, blend, light, int(pixel), int(lightning), style]
	var shader: Shader = _shaders.get(key)
	if shader != null:
		return shader
	var source := _native_source(original)
	if original == null and canvas != null:
		var flags := ["blend_mix", "blend_add", "blend_sub", "blend_mul", "blend_premul_alpha"]
		var states := ["", ", unshaded", ", light_only"]
		source += "\nrender_mode %s%s;\n" % [flags[blend], states[light]]
	var modes := _render_mode.search(source)
	var offset := modes.get_end() if modes != null else source.find(";") + 1
	source = source.insert(offset, "\n" + _frame_emission + "\n")
	if style == &"aura":
		source = source.insert(offset, """
""" + preload("RadianceMasks.gd").TRANSMISSION + """
global uniform vec4 hot_key_bounds;
uniform vec2 aura_fit = vec2(1.0);
uniform vec2 aura_pivot;
uniform vec2 aura_origin;
uniform vec2 aura_x;
uniform vec2 aura_y;
uniform vec4 aura_base : source_color = vec4(1.0);
uniform float aura_pulse = 0.0;
uniform bool aura_draw = true;

vec3 aura_rays(vec2 offset, float radial, float clock_s, bool emitting) {
	const vec3 hues[8] = vec3[8](
		vec3(1.0,0.70,0.15),vec3(1.0,0.36,0.17),vec3(0.84,0.19,0.65),vec3(1.0,0.56,0.25),
		vec3(0.99,0.74,0.21),vec3(0.94,0.32,0.41),vec3(0.71,0.20,0.74),vec3(1.0,0.48,0.19));
	float sector = atan(offset.y, offset.x) * (32.0 / TAU);
	float nearest = floor(sector + 0.5);
	vec3 ink = vec3(0.0);
	for (int j = -1; j <= 1; j++) {
		float k = mod(nearest + float(j), 32.0);
		float skew = 0.052 * sin(k * 2.399) + 0.026 * sin(clock_s * 0.73 + k * 1.57);
		float delta = sector - nearest - float(j) - skew;
		if (emitting) {
			// Narrow emission cores share the soft visible rays' world directions.
			// Widen angularly near the hero to keep the light strips continuous.
			float width = 0.12 + 0.056 / max(radial, 0.35);
			float across = delta / width;
			vec3 tint = mix(vec3(1.0), hues[int(k) % 8] / vec3(0.94, 0.44, 0.35), 0.55);
			ink += tint * (0.35 / width) * exp(-0.5 * across * across);
			continue;
		}
		float phase = 1.52 * sin(k * 2.399) + 0.55 * cos(k * 1.57);
		float wave = 0.5 + 0.5 * cos(radial * 8.946 - clock_s * 4.25 - phase);
		ink += hues[int(k) % 8] * exp(-2.835 * delta * delta) * (0.056 + 0.136 * wave * wave);
	}
	return ink;
}

float aura_visibility(vec2 uv) {
	if (hot_key_bounds.z <= 0.0) { return 1.0; }
	vec2 cell_scale = vec2(textureSize(hot_rc_walls, 0)) / hot_key_bounds.zw;
	vec2 start = (aura_origin - hot_key_bounds.xy) * cell_scale;
	vec2 ray = (aura_x * (uv.x - 0.5) + aura_y * (uv.y - 0.5)) * cell_scale;
	return hot_transmission(start, ray, true);
}
""")
		source = _append_processor(source, "vertex", """
	if (hot_scene_light_settings.x > 2.5) { VERTEX = aura_pivot + (VERTEX - aura_pivot) * aura_fit; }
""")
	if lightning:
		var arc := source.contains("modulate_map")
		var body := FileAccess.get_file_as_string(get_script().resource_path.get_base_dir().path_join("LightningCore.gdshaderinc"))
		source = _append_processor(source, "fragment", body.replace("LIGHTNING_TINT", "modulate_color.rgb" if arc else "vec3(0.0,0.27,0.78)").replace("LIGHTNING_FADE", "opacity" if arc else "1.0"))
	shader = Shader.new()
	source = _append_processor(source, "fragment", """
	if (hot_frame_fine_fire && !hot_pixel_light_pass) {
		vec2 tile = floor(hot_pixel_world * 2.0) * 0.5;
		float wave = sin(tile.x * 0.92 + tile.y * 1.14 + hot_procedural_clock * 14.0)
			* sin(tile.y * 0.65 - tile.x * 0.37 - hot_procedural_clock * 9.0);
		COLOR.rgb *= 0.99 + 0.11 * wave;
	}
""" if pixel else "")
	if not style.is_empty():
		source = _append_processor(source, "fragment", """
	if (hot_scene_light_settings.x > 2.5) {
		float peak = max(COLOR.r, max(COLOR.g, COLOR.b));
		%s
	}
""" % _frame_style(style))
	source = _append_processor(source, "fragment", """
	if (hot_grenade && hot_scene_light_settings.x > 2.5) {
		// Preserve the animated dark gaps and soften only the hottest values.
		float crest = max(COLOR.r, max(COLOR.g, COLOR.b));
		COLOR.rgb *= vec3(1.0, 0.77, 0.58) / (1.0 + 0.42 * max(crest - 0.35, 0.0));
	}
	vec3 highlights = hot_frame_highlights(COLOR.rgb);
	vec3 light_ink = highlights;
	if (hot_frame_mask_gain > 0.0) {
		vec3 frame = texture(TEXTURE, UV).rgb;
		float mask = smoothstep(0.075, 0.46, max(frame.r, max(frame.g, frame.b)));
		light_ink = max(light_ink, hot_frame_ink * mask * hot_frame_mask_gain);
	}
	vec3 hot_authored_radiance = light_ink * clamp(COLOR.a, 0.0, 1.0) * hot_frame_gain;
	if (hot_elemental_enabled) {
		float visibility = clamp(COLOR.a / max(texture(TEXTURE, UV).a, 0.001), 0.0, 1.0);
		hot_authored_radiance = texture(hot_elemental_emission, UV).rgb * visibility;
	}
	if (hot_scene_light_settings.x > 2.5) {
		float peak = max(COLOR.r, max(COLOR.g, COLOR.b));
		float shoulder = 1.0 - 0.74 * smoothstep(0.76, 1.28, peak);
		COLOR.rgb += highlights * hot_frame_boost * shoulder;
	}
""")
	if pixel:
		source = _with_pixel_grid(source)
		if style in [&"frost", &"arcane"]:
			# Blend premultiplied samples to keep transparent pixels from darkening the edge.
			source = source.insert(source.find(";") + 1, "\nuniform vec3 hot_next_frame = vec3(0.0);\n")
			source = source.replace("COLOR = hot_pixel_tint * hot_pixel_albedo;", """
	if (hot_next_frame.z > 0.0) {
		vec2 pos = clamp(hot_pixel.uv, hot_pixel.low, hot_pixel.high) + hot_next_frame.xy;
		vec4 adjacent = textureLod(TEXTURE, pos, 0.0);
		float t = smoothstep(0.0, 1.0, hot_next_frame.z);
		float coverage = mix(hot_pixel_albedo.a, adjacent.a, t);
		vec3 ink = mix(hot_pixel_albedo.rgb * hot_pixel_albedo.a, adjacent.rgb * adjacent.a, t);
		hot_pixel_albedo = vec4(ink / max(coverage, 0.00001), coverage);
	}
	COLOR = hot_pixel_tint * hot_pixel_albedo;
""")
	shader.code = source
	shader.set_meta(&"hot_pixel_bound", pixel)
	shader.set_meta(&"hot_effect_emission", original.resource_path if original != null else "authored_frame")
	shader.set_meta(&"hot_authored_frame", true)
	if style == &"aura":
		shader.set_meta(&"hot_area_emitter", true)
	if original != null:
		_copy_texture_defaults(original, shader)
	_shaders[key] = shader
	return shader


func track_particle(item: GPUParticles2D) -> void:
	if item.use_parent_material or item.material is ShaderMaterial:
		return
	if item.texture == null:
		# Untextured projectile trails use Godot's opaque white unit quad.
		if item.material != null or not item.process_material is ParticleProcessMaterial or item.process_material.color_ramp == null:
			return
		var dot_material: ShaderMaterial = _particle_materials.get("soft_dot")
		if dot_material == null:
			dot_material = ShaderMaterial.new()
			dot_material.shader = Shader.new()
			dot_material.shader.code = """
shader_type canvas_item;
render_mode blend_mix, unshaded;
void vertex() { VERTEX *= 1.22; }
void fragment() {
	vec2 local = UV * 2.0 - 1.0;
	float coverage = 1.0 - smoothstep(0.32, 1.0, dot(local,local));
	COLOR.a *= coverage;
}
"""
			_particle_materials["soft_dot"] = dot_material
		_particles[item.get_instance_id()] = [item, null, dot_material]
		if _particle_emission:
			item.material = dot_material
		return
	var fire_or_decay := EMISSION.uses_flame_atlas(item) or item.texture.resource_path == "res://FX/decay_particles.png"
	if not fire_or_decay and EMISSION.particle_shape(item.texture.resource_path) != EMISSION.ParticleShape.ICE:
		return
	var native := item.material as CanvasItemMaterial
	var frames := Vector2.ONE
	var loop := false
	var burn := EMISSION.is_burn_indicator(item)
	var fade_dark := fire_or_decay and not burn and native != null and native.blend_mode == CanvasItemMaterial.BLEND_MODE_MIX
	var blend := (CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA if burn else
		(native.blend_mode if native != null else CanvasItemMaterial.BLEND_MODE_MIX))
	if native != null and native.particles_animation:
		frames = Vector2(native.particles_anim_h_frames, native.particles_anim_v_frames)
		loop = native.particles_anim_loop
	var key := [frames, loop, blend, burn, fade_dark]
	var material: ShaderMaterial = _particle_materials.get(key)
	if material == null:
		var shader_key := "particle_frame/%d/%d" % [blend,int(burn)]
		var shader: Shader = _shaders.get(shader_key)
		if shader == null:
			var flags := ["blend_mix", "blend_add", "blend_sub", "blend_mul", "blend_premul_alpha"]
			shader = Shader.new()
			var source := FLAME_PARTICLE.code.replace("blend_add", flags[blend])
			var modes := _render_mode.search(source)
			source = source.insert(modes.get_end(), "\n" + _pixel_snippet + "\n")
			source = _append_processor(source, "vertex", PIXEL_GRID.BODY)
			# Godot 4.3 does not allow TEXTURE and a custom sampler in the same helper.
			if burn:
				source = source.replace("texture(hot_burn,burn_uv)", "hot_pixel_color(hot_burn,hot_pixel_footprint(hot_burn,burn_uv))")
			else:
				source = source.replace("vec4 frame = texture(TEXTURE, uv)", "vec4 frame = hot_pixel_color(TEXTURE, hot_pixel_footprint(TEXTURE, uv))")
			shader.code = source
			shader.set_meta(&"hot_frame_particles", true)
			shader.set_meta(&"hot_pixel_bound",true)
			_shaders[shader_key] = shader
		material = ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter(&"frame_grid", frames)
		material.set_shader_parameter(&"loop_frames", loop)
		material.set_shader_parameter(&"burn_indicator", burn)
		material.set_shader_parameter(&"fade_dark", fade_dark)
		material.set_shader_parameter("hot_burn", preload("FlowAtlases.gd").page("burn"))
		material.set_shader_parameter(&"hot_pixel_layout", Vector4(0,0,1.0/13,1.0/6) if burn else Vector4(0.0, 0.0, 1.0 / frames.x, 1.0 / frames.y))
		_particle_materials[key] = material
	_particles[item.get_instance_id()] = [item, item.material, material]
	if _particle_emission:
		item.material = material


func set_particle_emission(enabled: bool) -> void:
	_particle_emission = enabled
	for entry: Array in _particles.values():
		var item: GPUParticles2D = entry[0]
		item.material = entry[2] if enabled else entry[1]


func set_local_normal_fallbacks(enabled: bool) -> void:
	_local_normal_fallbacks = enabled
	for entry: Array in _unparented_normals.values():
		var item: CanvasItem = entry[0]
		item.material = entry[2] if enabled else entry[1]
		item.use_parent_material = not enabled


func untrack(id: int) -> void:
	if _gazes.has(id):
		var gaze: Array = _gazes[id]
		if is_instance_valid(gaze[0]):
			gaze[0].z_index = gaze[1]
			if gaze[0].material == gaze[2]:
				gaze[0].material = gaze[4]
		_gazes.erase(id)
	floor_sources.erase(id)
	procedural_effects.untrack(id)
	if _unparented_normals.has(id):
		var entry: Array = _unparented_normals[id]
		var item: CanvasItem = entry[0]
		item.material = entry[1]
		item.use_parent_material = true
		_unparented_normals.erase(id)
	if _particles.has(id):
		var entry: Array = _particles[id]
		if entry[0].material == entry[2]:
			entry[0].material = entry[1]
		_particles.erase(id)


func _contact_profile(item: CanvasItem, actor: Node, texture: Texture2D) -> Vector2:
	if actor == null:
		return Vector2.ZERO
	if not "shadow" in str(item.name).to_lower():
		return Vector2.ZERO
	if texture == null:
		return Vector2.ZERO
	var path := texture.resource_path
	if path.get_file().get_basename().to_lower().ends_with("_shadow"):
		return ANIMATED_SHADOW_PROFILE
	if path == SHADOW_BLOB:
		var tint := item.modulate * item.self_modulate
		if maxf(tint.r, maxf(tint.g, tint.b)) <= 0.15:
			return BLOB_PROFILE
	return Vector2.ZERO


func _sprite_texture(item: CanvasItem) -> Texture2D:
	var texture: Texture2D
	if item is Sprite2D:
		texture = item.texture
	elif item is AnimatedSprite2D and item.sprite_frames != null and item.sprite_frames.has_animation(item.animation):
		var native_frames := item.get_meta(&"hot_unbaked_frames", item.sprite_frames) as SpriteFrames
		if item.frame < native_frames.get_frame_count(item.animation):
			texture = native_frames.get_frame_texture(item.animation, item.frame)
	while texture is AtlasTexture:
		texture = texture.atlas
	return texture


# Cavern and palace floors use unpadded normals, but Godot repacks each diffuse
# atlas cell with a one-texel gutter. Verify both the pair and runtime layout.
func _floor_normal_tile(item: CanvasItem, material: ShaderMaterial) -> Vector2i:
	if not (item is TileMap or item is TileMapLayer):
		return Vector2i.ZERO
	var tiles: TileSet = item.tile_set
	var normal := material.get_shader_parameter(&"normal_map") as Texture2D
	if tiles == null or normal == null:
		return Vector2i.ZERO
	var diffuse := ""
	match normal.resource_path:
		"res://Sprites/environments/gravel_tiles_norm.png": diffuse = "gravel_tiles.png"
		"res://Sprites/environments/debris_tiles_normal.png": diffuse = "debris_tiles.png"
		"res://Sprites/environments/palace/floor/palace_floortiles_normals.png": diffuse = "palace_floortiles.png"
		_: return Vector2i.ZERO
	for index in tiles.get_source_count():
		var atlas := tiles.get_source(tiles.get_source_id(index)) as TileSetAtlasSource
		if atlas == null or not atlas.use_texture_padding or atlas.texture == null:
			continue
		if atlas.texture.resource_path.get_file() != diffuse or atlas.texture.get_size() != normal.get_size():
			continue
		var tile := atlas.texture_region_size
		if atlas.margins != Vector2i.ZERO or atlas.separation != Vector2i.ZERO:
			continue
		var padded := atlas.get_atlas_grid_size() * (tile + Vector2i(2, 2))
		if Vector2i(atlas.get_runtime_texture().get_size()) == padded:
			return tile
	return Vector2i.ZERO


func _uses_native_normal(material: ShaderMaterial) -> bool:
	if not "NORMAL =" in material.shader.code:
		return false
	return (material.get_shader_parameter(&"normal_map") is Texture2D
		or material.shader.get_default_texture_parameter(&"normal_map") != null)


func _make_shader(original: Shader, contact: bool, normal_mapped: bool, material_mask: bool, rim: bool,
		baked_normal: bool, pixel: bool, pixel_rim_anchor: bool, wall_face: bool, ground: bool, floor_tile: Vector2i) -> Shader:
	var id := original.get_instance_id() if original != null else 0
	var key := "%d/%d/%d/%d/%d/%d/%d/%d" % [id, int(contact), int(normal_mapped), int(material_mask), int(rim),
		int(baked_normal), int(pixel), int(pixel_rim_anchor)]
	if wall_face:key += "/wall"
	if ground:key += "/ground"
	if floor_tile != Vector2i.ZERO:key += "/tile" + str(floor_tile)
	if _shaders.has(key):
		return _shaders[key]
	var source := _native_source(original)
	var modes := _render_mode.search(source)
	if modes != null:
		var flags := modes.get_string(1)
		if "blend_add" in flags or "blend_sub" in flags or "blend_mul" in flags or "light_only" in flags or "unshaded" in flags:
			if not pixel:
				_shaders[key] = null
				return null
			var pixel_only := Shader.new()
			pixel_only.code = _with_pixel_grid(source)
			pixel_only.set_meta(&"hot_pixel_bound", true)
			_copy_texture_defaults(original, pixel_only)
			_shaders[key] = pixel_only
			return pixel_only
	# Preserve the native vertex and fragment body, then sample the shared light at its final coordinates.
	var insert := modes.get_end() if modes != null else source.find(";") + 1
	var snippets := _snippet + ("\n" + _contact_snippet if contact else "")
	if camp_sky:snippets = "#define HOT_CAMP_GI\n" + snippets
	if ground:snippets += "\n" + _ground_snippet
	if floor_tile != Vector2i.ZERO:
		snippets += """
vec2 hot_tile_normal_uv(vec2 uv, vec2 atlas_size, vec2 plane_size) {
	vec2 tile = vec2(%d.0, %d.0);
	vec2 p = uv * atlas_size;
	vec2 cell = floor(p / (tile + 2.0));
	vec2 local = clamp(p - cell * (tile + 2.0) - 1.0, vec2(0.5), tile - 0.5);
	return (cell * tile + local) / plane_size;
}
""" % [floor_tile.x, floor_tile.y]
		source = source.replace("texture(normal_map, UV)", "texture(normal_map, hot_tile_normal_uv(UV, vec2(textureSize(TEXTURE, 0)), vec2(textureSize(normal_map, 0))))")
	if wall_face:snippets = "#define HOT_WALL_FACE\n" + snippets
	if normal_mapped:
		if material_mask:
			snippets += "\n#define HOT_ACTOR_MATERIAL\n"
		if baked_normal:
			snippets += "\nuniform sampler2D hot_baked_normal : filter_nearest, repeat_disable;\n"
		if floor_tile == Vector2i(256, 192):
			snippets = "#define HOT_PALACE_FLOOR\n" + snippets
		snippets += "\n" + _actor_snippet
	if rim:
		snippets += "\n" + _rim_snippet
	source = source.substr(0, insert) + "\n" + snippets + "\n" + source.substr(insert)
	source = _append_processor(source, "vertex", VERTEX + (ACTOR_VERTEX if normal_mapped else ""))
	var fragment := ACTOR_FRAGMENT if normal_mapped else FRAGMENT
	if baked_normal:
		fragment = BAKED_NORMAL_FRAGMENT
	if normal_mapped:
		var properties := "texture(hot_material_mask, UV).rgb" if material_mask else "vec3(0.0)"
		fragment = "\tvec3 hot_surface_properties = %s;\n" % properties + fragment
		fragment += "\n\tif (!hot_height_debug) {\n"
	if original != null and original.resource_path == NATIVE_PARTIAL_EMISSION:
		fragment += """
	if (hot_scene_light_settings.x > 0.5 && COLOR.a > 0.001) {
		vec3 ink = texture(TEXTURE, UV).rgb;
		COLOR.rgb += pow(max(ink, vec3(0.0)), vec3(gamma_coeff)) * unlit_factor;
	}
"""
	if contact:
		fragment += "\tCOLOR.a = hot_contact_alpha(TEXTURE, UV, TEXTURE_PIXEL_SIZE, COLOR.a);\n"
	if rim:
		if pixel:
			fragment += "\tCOLOR.rgb = mix(COLOR.rgb, hot_apply_rim(COLOR.rgb, COLOR.a, TEXTURE, hot_pixel_raw_uv, hot_pixel.low, hot_pixel.high), 1.0 - hot_pixel.blend * 0.5);\n"
		else:
			fragment += "\tCOLOR.rgb = hot_apply_rim(COLOR.rgb, COLOR.a, TEXTURE, UV, vec2(0.0), vec2(1.0));\n"
	if ground:
		var surface_normal := "texture(hot_baked_normal, UV).rgb * 2.0 - 1.0" if baked_normal else "NORMAL"
		fragment += "\tif (COLOR.a > 0.001) COLOR.rgb = hot_ground_finish(COLOR.rgb, hot_material_albedo, %s, TEXTURE, UV, TEXTURE_PIXEL_SIZE, hot_indirect_share);\n" % surface_normal
	if normal_mapped:
		fragment += "\n\t}\n"
	if wall_face:
		fragment = """
	// Sample just outside the visible front edge, even on a sloping wall.
	hot_wall_drop = 0.0;
	if (COLOR.a > 0.01 && hot_scene_light_settings.x > 2.5) {
		for (int i = 1; i <= 26; ++i) {
			float step_y = float(i) * 4.0;
			vec2 p = hot_height_uv + vec2(0.0, step_y * TEXTURE_PIXEL_SIZE.y);
			if (p.y > hot_height_high.y || textureLod(TEXTURE, p, 0.0).a < 0.32) break;
			hot_wall_drop = step_y;
		}
	}
""" + fragment
	if normal_mapped or wall_face:
		# Unknown frame layouts can still use the contact plane and normal relief.
		var height_uv := "hot_pixel_raw_uv" if pixel else "UV"
		var bounds := "hot_pixel_layout.z > 0.0 && hot_pixel_layout.w > 0.0"
		var height_low := "(%s) ? hot_pixel.low : hot_height_uv" % bounds if pixel else "hot_height_uv"
		var height_high := "(%s) ? hot_pixel.high : hot_height_uv" % bounds if pixel else ("vec2(1.0)" if wall_face else "hot_height_uv")
		fragment = ("\tvec2 hot_height_uv = %s;\n\tvec2 hot_height_low = %s;\n\tvec2 hot_height_high = %s;\n"
			% [height_uv, height_low, height_high]) + fragment
	# Keep the existing authored palette and normal response in display space.
	# Return linear RGB for HDR blending and a single resolve after bloom and air.
	fragment = "\n	if (hot_world_hdr && COLOR.a>0.0) { COLOR.rgb=hot_display_rgb(COLOR.rgb); hot_material_albedo=hot_display_rgb(hot_material_albedo); }\n" + fragment
	fragment += "\n	if (hot_world_hdr && COLOR.a>0.0) COLOR.rgb=hot_linear_rgb(COLOR.rgb);\n"
	source = _append_processor(source, "fragment", fragment, FRAGMENT_START)
	var shader := Shader.new()
	shader.code = _with_pixel_grid(source, pixel_rim_anchor) if pixel else source
	shader.set_meta(&"hot_pixel_bound", pixel)
	shader.set_meta(&"hot_field_bound", true)
	if normal_mapped:
		shader.set_meta(&"hot_actor_normal_bound", true)
	if baked_normal:
		shader.set_meta(&"hot_baked_normal_bound", true)
	if material_mask:
		shader.set_meta(&"hot_material_mask_bound", true)
	if original != null:
		_copy_texture_defaults(original, shader)
	_shaders[key] = shader
	return shader


func _with_pixel_grid(source: String, pixel_rim_anchor := false) -> String:
	# Duplicating a native resource may discard metadata. Keep the transform idempotent.
	if "uniform vec4 hot_pixel_layout" in source:
		return source
	var modes := _render_mode.search(source)
	var offset := modes.get_end() if modes != null else source.find(";") + 1
	var declarations := ("#define HOT_PIXEL_RIM_ANCHOR\n" if pixel_rim_anchor else "") + _pixel_snippet
	source = _append_processor(source, "vertex", PIXEL_GRID.BODY)
	_entry.compile("\\bvoid\\s+fragment\\s*\\(\\s*\\)\\s*\\{")
	var fragment := _entry.search(source)
	if fragment != null:
		var depth := 1
		for index in range(fragment.get_end(), source.length()):
			if source[index] == "{":
				depth += 1
			elif source[index] == "}":
				depth -= 1
				if depth == 0:
					var body := source.substr(fragment.get_end(), index - fragment.get_end())
					var reads := _pixel_reads.search_all(body)
					var planes := {}
					for read_index in range(reads.size() - 1, -1, -1):
						var read := reads[read_index]
						var plane := read.get_string(1)
						var sample := "hot_pixel_albedo"
						if plane != "TEXTURE":
							var method := "hot_pixel_data_" + plane
							if not planes.has(plane):
								planes[plane] = true
								declarations += PIXEL_GRID.DATA_SAMPLE.replace("hot_pixel_data", method)
							sample = "%s(%s, TEXTURE, hot_pixel)" % [method, plane]
							if plane != "emissive_texture":
								sample = "(hot_pixel_albedo.a > 0.0001 ? %s : vec4(0.5, 0.5, 1.0, 1.0))" % sample
						body = body.substr(0, read.get_start()) + sample + body.substr(read.get_end())
					source = source.substr(0, fragment.get_end()) + _pixel_uv.sub(body, "hot_pixel_uv", true) + source.substr(index)
					break
	source = source.insert(offset, "\n" + declarations + "\n")
	return _append_processor(source, "fragment", "", PIXEL_GRID.SAMPLE)


func _native_source(original: Shader) -> String:
	if original == null:
		return "shader_type canvas_item;\n"
	var source := original.code
	var includes := _relative_include.search_all(source)
	for index in range(includes.size() - 1, -1, -1):
		var found := includes[index]
		var path := original.resource_path.get_base_dir().path_join(found.get_string(1)).simplify_path()
		source = source.substr(0, found.get_start(1)) + path + source.substr(found.get_end(1))
	return source


func _copy_parameters(original: ShaderMaterial, target: ShaderMaterial) -> void:
	for entry: Dictionary in original.shader.get_shader_uniform_list():
		var name := StringName(entry["name"])
		var value: Variant = original.get_shader_parameter(name)
		if value != null:
			target.set_shader_parameter(name, value)


func _copy_texture_defaults(original: Shader, target: Shader) -> void:
	for entry: Dictionary in original.get_shader_uniform_list():
		var name := StringName(entry["name"])
		var texture := original.get_default_texture_parameter(name)
		if texture != null:
			target.set_default_texture_parameter(name, texture)


func _append_processor(source: String, processor: String, body: String, beginning: String = "") -> String:
	_entry.compile("\\bvoid\\s+" + processor + "\\s*\\(\\s*\\)\\s*\\{")
	var found := _entry.search(source)
	if found == null:
		return source + "\nvoid " + processor + "() {\n" + beginning + body + "}\n"
	var depth := 1
	for index in range(found.get_end(), source.length()):
		if source[index] == "{":
			depth += 1
		elif source[index] == "}":
			depth -= 1
			if depth == 0:
				return source.substr(0, found.get_end()) + beginning + source.substr(found.get_end(), index - found.get_end()) + body + source.substr(index)
	return source
