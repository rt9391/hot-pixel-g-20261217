extends RefCounted

const MONSTERS := "res://GameElements/Monsters/"
const EFFECTS := "res://GameElements/EnvironmentalEffects/"
const MAGMA_ROCK := "res://Sprites/environments/rocks/slaterocks/slate_rocks_varA_glowFX.tga"
const BURN_TEXTURE := "res://FX/burn.png"
const BURN_SCRIPT := "res://Scripts/Effects/BurnEffect.gd"
const BURN_PARTICLE := &"hot_burn_indicator"
const BLOOD_RAY := "res://dlcs/dlc_archives/FX/blood_ray/blood_ray.tscn"
const EXTERMINATOR_FIRE := "res://GameElements/ExterminatorFire.tscn"
const EXTERMINATOR_FLAME := "res://Sprites/objects/fire_bolt_2.png"
const FLASK_SCENES := "res://dlcs/dlc_bogsnbooks/GameElements/PlayerCharacters/alchemist_flask_"
const FLASK_TEXTURES := "res://dlcs/dlc_bogsnbooks/sprites/characters/alchemist/flasks/"
const FLASK_LIGHT_COLORS := {
	"neutral": Color(0.88, 0.88, 1.0),
	"fire": Color(1.0, 0.52, 0.25),
	"ice": Color(0.52, 0.76, 1.0),
	"earth": Color(1.0, 0.76, 0.43),
	"lightning": Color(0.69, 0.80, 1.0)
}

enum Kind { SCENE, BURN, PROJECTILE, BURST, PARTICLE_AREA }
enum ParticleShape { NONE, ICE, ARROW, BUFF, HANDS, CONFETTI }

class Source:
	var anchor: Node2D
	var visual: Node2D
	var mask: CanvasItem
	var mask_gain := 1.0
	var color: Color
	var height: float
	var power: float
	var radius: float
	var flicker: float
	var bounce_offset := Vector2(10.0, 4.0)
	var kind := Kind.SCENE
	var phase_fade := false
	var use_material_emission := false
	var airborne_fire := false
	var _burn_alpha := 0.0
	var _last_sample := -1.0

	func energy(time: float, include_canvas_alpha := true, shader_envelope := false) -> float:
		if not is_instance_valid(visual) or not visual.is_visible_in_tree():
			return 0.0
		var activity := 1.0
		if kind == Kind.BURN or kind == Kind.PARTICLE_AREA:
			var particles := visual as GPUParticles2D
			var step := time - _last_sample if _last_sample >= 0.0 else 1.0 / 60.0
			_last_sample = time
			# The emitter can remain enabled while its spawn ratio drops to zero.
			var target := particles.amount_ratio if particles.emitting else 0.0
			var rate := 9.0 if target > _burn_alpha else 1.0 / maxf(0.12, particles.lifetime)
			_burn_alpha = move_toward(_burn_alpha, target, maxf(step, 0.0) * particles.speed_scale * rate)
			activity = _burn_alpha
		elif kind == Kind.BURST:
			var sprite := visual as AnimatedSprite2D
			if not sprite.is_playing() or sprite.sprite_frames == null:
				return 0.0
			var count := sprite.sprite_frames.get_frame_count(sprite.animation)
			var progress := (sprite.frame + sprite.frame_progress) / maxf(1.0, count)
			if shader_envelope:
				var shader_phase := (sprite.frame + sprite.frame_progress) / maxf(1.0, count - 1)
				activity = float(shader_phase < 0.99)
			else:
				activity = smoothstep(0.0, 0.09, progress) * (1.0 - smoothstep(0.18, 0.83, progress))
		elif visual is Line2D and visual.material is ShaderMaterial:
			var opacity: Variant = visual.material.get_shader_parameter(&"opacity")
			if opacity is float:
				activity = float(opacity > 0.0) if shader_envelope else opacity
			if phase_fade:
				var progress: Variant = visual.material.get_shader_parameter(&"phase_progress")
				if progress is float:
					activity *= float(progress < 1.0) if shader_envelope else (1.0 - smoothstep(0.60, 0.99, progress))
		var phase := float(visual.get_instance_id() % 101) * 0.37
		var pulse := 1.0 + flicker * (sin(time * 4.3 + phase) + 0.35 * sin(time * 9.3 - phase))
		var alpha := clampf(visual.modulate.a * visual.self_modulate.a, 0.0, 1.0) if include_canvas_alpha else 1.0
		return power * activity * pulse * alpha


const ORB_ATLAS := "res://FX/lightning/kugelblitz.png"
const ORB_PURPLE := "res://FX/lightning/kugelblitz_purple.png"


static func for_node(node: Node) -> Source:
	if node is AnimatedSprite2D and node.name == &"Sprite2D" and node.sprite_frames != null:
		var frames: SpriteFrames = node.sprite_frames
		if frames.has_animation(node.animation) and frames.get_frame_count(node.animation) > 0:
			var atlas := frames.get_frame_texture(node.animation, 0)
			if atlas is AtlasTexture:atlas = atlas.atlas
			if atlas != null and atlas.resource_path in [ORB_ATLAS, ORB_PURPLE]:
				var hue := Color(0.43,0.72,1.0) if atlas.resource_path == ORB_ATLAS else Color(0.72,0.38,1.0)
				var scene := node.get_parent().get_parent() if node.get_parent() != null else null
				if scene != null and "Kugelblitz_Green" in scene.scene_file_path:hue = Color(0.36,1.,0.55)
				return _combat_source(node,[hue,26.0,2.15,84.0,0.0],Kind.PROJECTILE)
	var path := node.scene_file_path
	if path.begins_with(FLASK_SCENES):
		var variant := path.trim_prefix(FLASK_SCENES).get_basename()
		var color: Color = FLASK_LIGHT_COLORS.get(variant, FLASK_LIGHT_COLORS["neutral"])
		var bottle := node.get_node_or_null("BallisticBullet/Sprite") as AnimatedSprite2D
		if bottle == null:
			return null
		var layer := flask_light_layer(bottle)
		var flask := _combat_source(layer, [color, 21.0, 1.18, 42.0, 0.0], Kind.PROJECTILE)
		flask.use_material_emission = true
		return flask
	if node is Line2D and path == BLOOD_RAY:
		var ray := _make(node, node, [Color(1.0, 0.24, 0.20), 33.0, 1.95, 95.0, 0.0])
		ray.mask = node
		ray.mask_gain = 1.8
		ray.phase_fade = true
		return ray
	if node is Line2D and path.begins_with("res://FX/lightning/lightning_arc"):
		var hue := Color(0.62, 0.42, 1.0) if "purple" in path else (
			Color(1.0, 0.84, 0.34) if "yellow" in path else Color(0.48, 0.78, 1.0))
		var arc := _make(node, node, [hue, 30.0, 2.20, 90.0, 0.05])
		arc.mask = node
		return arc
	if path == "res://FX/lightning/lightning.tscn":
		var bolt := node.find_child("Lighning_Sprite", true, false) as AnimatedSprite2D
		return _combat_source(bolt, [Color(0.52, 0.79, 1.0), 44.0, 4.0, 115.0, 0.02], Kind.BURST)
	if node is AnimatedSprite2D and path == "res://FX/lightning/lightning_hit.tscn":
		return _combat_source(node, [Color(0.52, 0.79, 1.0), 22.0, 2.0, 70.0, 0.04], Kind.BURST)
	if path == "res://GameElements/VoidBullet.tscn":
		var orb := node.get_node_or_null("RayMover/Sprite2D") as AnimatedSprite2D
		return _combat_source(orb, [Color(0.67, 0.30, 1.0), 27.0, 1.8, 76.0, 0.07], Kind.PROJECTILE)
	if path == "res://GameElements/MagicBolt_Lich.tscn":
		var bolt := node.get_node_or_null("RayMover/Sprite2D") as AnimatedSprite2D
		return _combat_source(bolt, [Color(0.94, 0.30, 0.96), 27.0, 1.26, 73.0, 0.02], Kind.PROJECTILE)
	if path == "res://GameElements/ArcaneSplinter.tscn":
		var splinter := node.get_node_or_null("RayMover/AnimatedSprite") as AnimatedSprite2D
		return _combat_source(splinter, [Color(0.36, 0.78, 1.0), 25.0, 1.05, 66.0, 0.0], Kind.PROJECTILE)
	if path == "res://GameElements/WarlockSummon.tscn":
		var summon := node.get_node_or_null("RayMover/SpriteAnimationControl") as AnimatedSprite2D
		return _combat_source(summon, [Color(0.40, 1.0, 0.48), 29.0, 1.22, 77.0, 0.035], Kind.PROJECTILE)
	if node is Sprite2D and node.texture != null and node.texture.resource_path == "res://FX/lance_attack/lance_attack.png":
		var lance := _make(node, node, [Color(0.59, 0.46, 1.0), 33.0, 2.8, 112.0, 0.0])
		lance.mask = node
		return lance
	if is_burn_indicator(node):
		if not node.get_parent() is Node2D:
			return null
		var burn := _make(node, node, [Color(1.0, 0.58, 0.26), 34.0, 3.1, 105.0, 0.08])
		burn.kind = Kind.BURN
		burn.bounce_offset = Vector2(27.0, 10.0)
		return burn
	if node is GPUParticles2D and node.texture != null and node.texture.resource_path.get_file().get_basename().to_lower() == "iceshardrain":
		var rain := _make(node, node, [Color(0.43, 0.73, 1.0), 35.0, 1.45, 86.0, 0.0])
		rain.kind = Kind.PARTICLE_AREA
		return rain
	if path.begins_with("res://FX/fireball/fireball_") or path == "res://FX/frostball_small.tscn":
		var flame := node.get_node_or_null("BallisticBullet/Sprite/fire") as AnimatedSprite2D
		if flame == null:
			flame = node.get_node_or_null("RayMover/Sprite/fire") as AnimatedSprite2D
		var hue := Color(0.72, 0.42, 1.0) if "purple" in path else (
			Color(0.45, 0.75, 1.0) if "frostball" in path else Color(1.0, 0.55, 0.21))
		return _combat_source(flame, [hue, 27.0, 1.58, 76.0, 0.04], Kind.PROJECTILE)
	if path == EXTERMINATOR_FIRE:
		var bolt := node.get_node_or_null("RayMover/Sprite2D") as AnimatedSprite2D
		var flame := _combat_source(bolt, [Color(1.0, 0.58, 0.22), 29.0, 1.08, 65.0, 0.0], Kind.PROJECTILE)
		if flame != null:
			flame.airborne_fire = true
			flame.use_material_emission = true
			flame.mask_gain = 0.82
		return flame
	if node is AnimatedSprite2D and (path.begins_with("res://FX/explosion/") or path.begins_with("res://FX/small_explosion_hit")):
		var hue := Color(1.0, 0.62, 0.27)
		if "_blue" in path:
			hue = Color(0.44, 0.72, 1.0)
		elif "_green" in path:
			hue = Color(0.62, 1.0, 0.36)
		if path == "res://FX/explosion/explosion_grenade.tscn":
			var grenade := _combat_source(node, [Color(1.0, 0.53, 0.21), 18.0, 2.4, 84.0, 0.0], Kind.BURST)
			grenade.mask_gain = 0.31
			return grenade
		var small := path.begins_with("res://FX/small_explosion_hit")
		return _combat_source(node, [hue, 26.0, 1.22 if small else 3.55, 51.0 if small else 114.0, 0.0], Kind.BURST)
	if node is AnimatedSprite2D and path in ["res://FX/fire/fire_column.tscn", "res://FX/fire/fireburst.tscn", "res://FX/fire/flame_strike.tscn"]:
		return _combat_source(node, [Color(1.0, 0.55, 0.19), 43.0, 3.55, 110.0, 0.04], Kind.BURST)
	var profile: Array
	var visual_path: NodePath
	if path.begins_with(MONSTERS + "Stage02/Skull_burning"):
		visual_path = ^"2DMover/SpriteAnimationControl"
		profile = [Color(1.0, 0.55, 0.22), 36.0, 2.55, 114.0, 0.11]
	elif path.begins_with(MONSTERS + "Stage02/Slime_magma"):
		visual_path = ^"Slime2DMover/SpriteAnimationControl"
		profile = [Color(1.0, 0.40, 0.15), 28.0, 1.55, 94.0, 0.07]
	elif path.begins_with(MONSTERS + "Stage03/Marching_Ghost"):
		visual_path = ^"2DMover/SpriteAnimation"
		profile = [Color(0.66, 0.54, 1.0), 48.0, 2.65, 128.0, 0.04]
	elif path.begins_with(MONSTERS + "Stage04/Ice_Wisp"):
		visual_path = ^"Skeleton2DMover/SpriteAnimationControl"
		profile = [Color(0.44, 0.78, 1.0), 30.0, 2.25, 110.0, 0.04]
	elif path == MONSTERS + "Chasing_Ghost.tscn":
		visual_path = ^"Monster2DMover/SpriteAnimationControl"
		profile = [Color(0.62, 0.75, 1.0), 34.0, 2.2, 110.0, 0.04]
	elif path.begins_with(EFFECTS + "FirePatch"):
		visual_path = ^"FirePatch/Animation"
		var color := Color(0.68, 0.36, 1.0) if "Purple" in path else Color(1.0, 0.51, 0.21)
		profile = [color, 17.0, 1.7, 100.0, 0.10]
	elif node is Sprite2D and node.texture != null and node.texture.resource_path == MAGMA_ROCK:
		var magma := _make(node, node, [Color(1.0, 0.38, 0.12), 22.0, 1.2, 90.0, 0.06])
		magma.mask = node
		return magma
	else:
		return null
	var sprite := node.get_node_or_null(visual_path) as Node2D
	if sprite == null or not sprite.get_parent() is Node2D:
		return null
	# An authored point light on the same actor already reaches the shared field.
	if not node.find_children("*", "PointLight2D", true, false).is_empty():
		return null
	var source := _make(sprite.get_parent(), sprite, profile)
	if path.begins_with(EFFECTS + "FirePatch"):
		source.mask = sprite
		source.mask_gain = 0.82
	elif path.begins_with(MONSTERS + "Stage02/Skull_burning"):
		source.mask = sprite.get_node_or_null("shadow") as AnimatedSprite2D
	if path.begins_with(MONSTERS):
		# Sample the floor beyond the monster's own height mask.
		source.bounce_offset = Vector2(30.0, 11.0)
	return source


static func uses_flame_atlas(node: Node) -> bool:
	return node is GPUParticles2D and node.texture != null and node.texture.resource_path == BURN_TEXTURE


static func is_burn_indicator(node: Node) -> bool:
	return uses_flame_atlas(node) and (node.has_meta(BURN_PARTICLE) or node.name == &"BurnIndicator")


static func particle_shape(asset: String) -> ParticleShape:
	match asset.get_file().get_basename().to_lower():
		"iceshardrain", "frost_particle": return ParticleShape.ICE
		"arrow": return ParticleShape.ARROW
		"arrow_particle": return ParticleShape.BUFF
		"ghostly_hands_1", "ghostly_hands_3", "ghostly_hands_4": return ParticleShape.HANDS
		"confetti_particles": return ParticleShape.CONFETTI
	return ParticleShape.NONE


static func mark_burn_indicator(node: Node) -> void:
	if not uses_flame_atlas(node) or node.get_parent() == null:
		return
	var script := node.get_parent().get_script() as Script
	if script != null and script.resource_path == BURN_SCRIPT:
		node.set_meta(BURN_PARTICLE, true)


static func visual_gain(item: CanvasItem, texture: Texture2D) -> float:
	var scene := item.scene_file_path
	if item is Line2D and scene.begins_with("res://FX/lightning/lightning_arc"):
		return 0.55
	if scene.begins_with("res://FX/explosion/") or scene.begins_with("res://FX/small_explosion_hit") or scene.begins_with("res://FX/fire/"):
		return 0.82
	if texture == null:
		return 0.0
	var path := texture.resource_path
	if item.name == &"Sprite2D" and path in [ORB_ATLAS, ORB_PURPLE]:return 0.65
	if path.begins_with(FLASK_TEXTURES) and path.ends_with("_basecolor.png"):
		return 0.48 if item is AnimatedSprite2D and flask_light_layer(item) == item else 0.0
	if path == "res://FX/fireball/fireball_solid.png":
		return 0.0
	if path.begins_with("res://FX/fireball/") or path.begins_with("res://FX/fire/") or path == "res://FX/fire_column.png":
		return 0.85
	if path == EXTERMINATOR_FLAME:
		return 1.1
	if path.begins_with("res://Sprites/monster/burning_skull/burning_skull_fire"):
		return 0.72
	if item is AnimatedSprite2D and "torchfire" in str(item.name).to_lower():
		return 0.57
	return 0.0


static func flask_light_layer(bottle: AnimatedSprite2D) -> AnimatedSprite2D:
	var additive := bottle.get_node_or_null("flask_additive") as AnimatedSprite2D
	return additive if additive != null and additive.is_visible_in_tree() else bottle


static func _combat_source(sprite: AnimatedSprite2D, profile: Array, kind: Kind) -> Source:
	if sprite == null:
		return null
	var source := _make(sprite, sprite, profile)
	source.kind = kind
	source.mask = sprite
	if kind == Kind.BURST:
		source.mask_gain = 0.55
	return source


static func _make(origin: Node2D, sprite: Node2D, profile: Array) -> Source:
	var source := Source.new()
	source.anchor = origin
	source.visual = sprite
	source.color = profile[0]
	source.height = profile[1]
	source.power = profile[2]
	source.radius = profile[3]
	source.flicker = profile[4]
	return source
