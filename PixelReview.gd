extends "runtime/GlobalPlay.gd"

const FIRE_WALL := "res://GameElements/FireWall.tscn"
const PURPLE_WALL := "res://GameElements/FireWall_Purple.tscn"
const ARROW := "res://GameElements/Arrow.tscn"
const SKELETON := "res://GameElements/Monsters/Stage01/Skeleton_basic.tscn"
const BARREL := "res://GameElements/Breakables/Barrel.tscn"
const FIREBALL := "res://FX/fireball/fireball_red.tscn"
const ARCHIVES_ARMOR := "res://dlcs/dlc_archives/GameElements/Monsters/Stage08/animate_armor_lost_shield.tscn"
const BOG_WRAITH := "res://dlcs/dlc_bogsnbooks/GameElements/Monsters/Stage07/bog_wraith_spear.tscn"
const ELITE := "res://GameElements/Monsters/Stage01/Skeleton_sturdy_elite.tscn"
const CONSTRUCT := "res://GameElements/Monsters/Stage04/Twisted_Construct_Boss.tscn"


func _verify_launch() -> void:
	var world := await _enter_hall()
	if world == null or not is_instance_valid(_active):
		_fail("The regular startup did not enter a hall.")
		return
	var output := String(OS.get_cmdline_user_args()[0])
	await create_timer(0.5).timeout
	var viewport := world.get_viewport()
	var logical := viewport.get_visible_rect().size
	var physical := viewport.get_texture().get_size()
	var window_scale := Vector2(root.size) / root.get_visible_rect().size
	var expected := (logical * clampf(minf(window_scale.x, window_scale.y), 1.0, 2.0)).round()
	if physical != expected:
		_fail("The paired world viewports did not match the display density: %s / %s, expected %s" % [logical, physical, expected])
		return
	var camera := viewport.get_camera_2d()
	var focus := camera.get_screen_center_position()
	var caster := _fixture(world, FIRE_WALL, focus + Vector2(30, -10))
	var purple := _fixture(world, PURPLE_WALL, focus + Vector2(38, 55))
	var arrow := _fixture(world, ARROW, focus + Vector2(30, -52))
	var skeleton := _fixture(world, SKELETON, focus + Vector2(-38, 29))
	var barrel := _fixture(world, BARREL, focus + Vector2(-24, -62))
	var orange_sprite := caster.get_node("WallMover/Sprite2D") as Sprite2D
	var purple_sprite := purple.get_node("WallMover/Sprite2D") as Sprite2D
	var arrow_mover := arrow.get_node("RayMover") as Node2D
	var arrow_sprite := arrow.get_node("RayMover/Sprite2D") as Sprite2D
	var bones := skeleton.get_node("Skeleton2DMover/SpriteAnimationControl") as AnimatedSprite2D
	var props := barrel.get_node("StaticBody2D/CollectableSprite") as AnimatedSprite2D
	var hero := world.find_child("Swordsman_Legs", true, false) as AnimatedSprite2D
	var torso := world.find_child("Swordsman_Top", true, false) as AnimatedSprite2D
	for owner in [caster, purple, arrow, skeleton, barrel]:
		owner.process_mode = Node.PROCESS_MODE_DISABLED
	await process_frame
	await process_frame
	for visual in [orange_sprite, purple_sprite, arrow_sprite, bones, props, hero]:
		if visual == null or not visual.material is ShaderMaterial or visual.material.get_shader_parameter(&"hot_pixel_layout") == null:
			_fail("Missing a world pixel layout on fixture " + str(visual))
			return
		print("HOT_PIXEL_BOUND ", visual.get_path(), " ", visual.material.get_shader_parameter(&"hot_pixel_layout"))
	if not await _test_actor(hero, &"run_SE") or not await _test_actor(torso, &"run_SE") or not await _test_actor(bones, &"walk_SE"):
		_fail("The actor stride display did not preserve its animation clock and linked texture coordinates.")
		return
	if not await _test_vfx_grid(world, focus + Vector2(88, -42)):
		_fail("A baked combat effect did not inherit its animated pixel-grid region.")
		return
	if "--full-actors" in OS.get_cmdline_user_args():
		var fixtures := [[ARCHIVES_ARMOR, ^"Skeleton2DMover/SpriteAnimationControl", &"walk_NE"],
			[BOG_WRAITH, ^"2DMover/SpriteAnimationControl", &"run_NE"],
			[ELITE, ^"Skeleton2DMover/SpriteAnimationControl", &"walk_NE"],
			[CONSTRUCT, ^"2DMover/SpriteAnimationControl", &"walk_NE"]]
		for fixture: Array in fixtures:
			var actor := _fixture(world, fixture[0], focus + Vector2(-74, 32))
			actor.process_mode = Node.PROCESS_MODE_DISABLED
			await process_frame
			await process_frame
			var visual := actor.get_node_or_null(fixture[1]) as AnimatedSprite2D
			if visual == null or not await _test_actor(visual, fixture[2]):
				_fail("Missing valid actor stride playback: " + String(fixture[0]))
				return
			print("HOT_ACTOR_STRIDE_PASS scene=", fixture[0])
			actor.queue_free()
			await process_frame
	for fixture in [caster, purple, arrow]:
		fixture.hide()
	if not await _pose_sheet(viewport, hero, torso, bones, output):
		_fail("Could not save the controlled character poses.")
		return
	for fixture in [caster, purple, arrow]:
		fixture.show()
	var phases := {}
	for sample in range(4):
		_sample_wall(orange_sprite, sample, 5)
		_sample_wall(purple_sprite, sample, 5)
		phases[orange_sprite.texture.get_instance_id()] = true
		if orange_sprite.frame != 5 or purple_sprite.frame != 5:
			_fail("The render track changed the native frame index.")
			return
	if phases.size() != 2:
		_fail("The flame did not use two different texture pages.")
		return
	if _wall_light(caster, orange_sprite).is_empty():
		_fail("The visible fire frame did not reach the GI emitter queue.")
		return
	var wall := caster.get_node("WallMover") as Node2D
	for i in range(4):
		wall.scale = [Vector2.ONE, Vector2(1.5, 2.5), Vector2(2.0, 4.0), Vector2(.5,.5)][i]
		wall.rotation = [0.0, PI / 8.0, PI / 6.0, PI / 4.0][i]
		arrow_mover.rotation = [0.0, PI / 6.0, PI / 3.0, PI / 4.0][i]
		_sample_wall(orange_sprite, (i + 1) % 4, 5 + i)
		for tick in range(5):
			await process_frame
			await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		if image.save_png(output.path_join("pixel-world-%d.png" % (i + 1))) != OK:
			_fail("Could not save stage capture.")
			return
	_active.set_process(false)
	var only_flame := _wall_light(caster, orange_sprite)
	var solids: Array[Dictionary] = []
	var rc: Node = _active._rc
	rc.stage(_active._bounds, only_flame, solids)
	await _draw_pair()
	var energy := _energy(rc.emission_view.get_texture().get_image())
	# The native additive shader reads the fade from its material tint.
	orange_sprite.material.set_shader_parameter(&"modulate_color", Color(0.0, 0.0, 0.0, 0.0))
	rc.stage(_active._bounds, only_flame, solids)
	await _draw_pair()
	var transparent_energy := _energy(rc.emission_view.get_texture().get_image())
	if energy < 0.01 or transparent_energy > 0.001:
		_fail("The painted GI mask did not follow the visible fire opacity: %f -> %f" % [energy, transparent_energy])
		return
	var behind := viewport.get_parent().get_parent().get_node("BehindWallsContainer/BehindWallsViewport") as SubViewport
	var settings: Node = root.get_node("Global")
	settings.get("CurrentSettings")["low_res"] = true
	settings.call("apply_settings", "low_res")
	await _draw_pair()
	if viewport.get_texture().get_size() != logical or behind.get_texture().get_size() != logical:
		_fail("Low-resolution mode did not restore the native target on both layers.")
		return
	settings.get("CurrentSettings")["low_res"] = false
	settings.call("apply_settings", "low_res")
	await _draw_pair()
	if viewport.get_texture().get_size() != physical or behind.get_texture().get_size() != physical:
		_fail("High-resolution mode did not restore the paired targets.")
		return
	print("HOT_PIXEL_PLAY_PASS phases=", phases.size(), " fire_gi=", energy, " transparent_gi=", transparent_energy,
		" logical=", logical, " rendered=", physical)
	quit()


func _fixture(world: Node2D, path: String, position: Vector2) -> Node2D:
	var node := (load(path) as PackedScene).instantiate() as Node2D
	node.position = world.to_local(position)
	world.add_child(node)
	return node


func _sample_wall(sprite: Sprite2D, sample: int, frame: int) -> void:
	sprite.frame = frame
	var duration: float = sprite.get("_frame_duration")
	sprite.set("_frame_time_counter", duration * (1.0 - (float(sample) + 0.3) / 4.0))
	sprite.get_node("PixelFireWallFrames")._process(0.0)


func _wall_light(owner: Node2D, sprite: Sprite2D) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for light: Dictionary in _active._gather_lights(owner):
		if light.get("mask") == sprite and light.get("mask_shader") != null:
			result.append(light)
	return result


func _test_actor(sprite: AnimatedSprite2D, animation: StringName) -> bool:
	var track := sprite.get_node_or_null("BakedActorDisplay")
	if track == null or not sprite.sprite_frames.has_animation(animation):
		return false
	var saved_animation := sprite.animation
	var process_mode := sprite.process_mode
	var source := track.original_frames as SpriteFrames
	var original_count := source.get_frame_count(animation)
	if sprite.sprite_frames.get_frame_count(animation) != original_count:
		return false
	sprite.process_mode = Node.PROCESS_MODE_DISABLED
	sprite.play(animation)
	for attempt in range(90):
		sprite.set_frame_and_progress(1, 0.12)
		track.refresh()
		if track.current_cell != null:
			break
		await process_frame
	var samples := {}
	for phase in [0.12, 0.37, 0.62, 0.87]:
		sprite.set_frame_and_progress(1, phase)
		track.refresh()
		var texture := sprite.sprite_frames.get_frame_texture(animation, 1) as AtlasTexture
		var normal := sprite.material.get_shader_parameter(&"normal_map") as Texture2D
		var mask := sprite.material.get_shader_parameter(&"hot_material_mask") as Texture2D
		if sprite.frame != 1 or not is_equal_approx(sprite.frame_progress, phase):
			return false
		if texture == null or (track.source_map != null and (normal == null or normal.get_size() != texture.atlas.get_size())):
			return false
		if mask != null and mask.get_size() != Vector2.ONE and mask.get_size() != texture.atlas.get_size():
			return false
		samples[texture.region] = true
	if samples.size() != 2:
		return false
	for native_animation: StringName in source.get_animation_names():
		if not track.clips.has(native_animation):
			sprite.play(native_animation)
			track.refresh()
			if sprite.material.get_shader_parameter(&"normal_map") != track.source_map:
				return false
			break
	sprite.play(saved_animation)
	track.refresh()
	sprite.process_mode = process_mode
	print("HOT_ACTOR_STRIDE_PASS ", sprite.name, " keys=", original_count, " subframes=", samples.size())
	return true


func _test_vfx_grid(world: Node2D, position: Vector2) -> bool:
	var owner := _fixture(world, FIREBALL, position)
	owner.process_mode = Node.PROCESS_MODE_DISABLED
	await process_frame
	await process_frame
	var got_sample := false
	for item: AnimatedSprite2D in owner.find_children("*", "AnimatedSprite2D", true, false):
		var track := item.get_node_or_null("BakedVfxDisplay")
		if track == null or not track.pixel_track or item.sprite_frames.get_frame_count(item.animation) < 2:
			continue
		item.set_frame_and_progress(1, 0.75)
		track.refresh()
		var grid: Variant = item.material.get_shader_parameter(&"hot_pixel_layout")
		got_sample = track.current_cell != null and grid is Vector4 and grid.z > 0.0
		if got_sample:
			break
	owner.queue_free()
	await process_frame
	if got_sample:
		print("HOT_PIXEL_VFX_ATLAS_PASS ", FIREBALL)
	return got_sample


func _pose_sheet(viewport: Viewport, hero: AnimatedSprite2D, torso: AnimatedSprite2D,
		bones: AnimatedSprite2D, output: String) -> bool:
	var subjects: Array[AnimatedSprite2D] = [hero, torso, bones]
	var previous_modes := []
	var previous_animations := []
	for sprite in subjects:
		previous_modes.append(sprite.process_mode)
		previous_animations.append(sprite.animation)
		sprite.process_mode = Node.PROCESS_MODE_DISABLED
		sprite.play(&"walk_SE" if sprite == bones else &"run_SE")
	var width := 216
	var height := 148
	var sheet := Image.create_empty(width * 4, height * 2, false, Image.FORMAT_RGBA8)
	for i in range(4):
		for sprite in subjects:
			sprite.set_frame_and_progress(1, 0.12 + i * 0.25)
			sprite.get_node("BakedActorDisplay").refresh()
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		image.convert(Image.FORMAT_RGBA8)
		for row in range(2):
			var node := hero if row == 0 else bones
			var center := Vector2i(node.get_global_transform_with_canvas().origin
				* Vector2(image.get_size()) / viewport.get_visible_rect().size)
			var box := Rect2i(center - Vector2i(width / 2, height - 55), Vector2i(width, height))
			sheet.blit_rect(image, box, Vector2i(i * width, row * height))
	for i in subjects.size():
		subjects[i].play(previous_animations[i])
		subjects[i].process_mode = previous_modes[i]
	return sheet.save_png(output.path_join("actor-strides-raw.png")) == OK


func _draw_pair() -> void:
	for i in range(2):
		await process_frame
		await RenderingServer.frame_post_draw


func _energy(image: Image) -> float:
	var result := 0.0
	for y in image.get_height():
		for x in image.get_width():
			result += image.get_pixel(x, y).get_luminance()
	return result
