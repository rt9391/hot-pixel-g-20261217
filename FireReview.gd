extends "PixelReview.gd"

const BURN := "res://Modifiers/BurnEffect.tscn"


func _verify_launch() -> void:
	var world := await _enter_hall()
	if world == null:
		_fail("Could not enter Haunted Caverns")
		return
	await create_timer(0.45).timeout
	var torch := world.get_node_or_null(LIGHTS.CAVERN_KEY_TORCH) as AnimatedSprite2D
	if torch == null:
		_fail("Could not find the wall-mounted fire")
		return
	var folder := str(OS.get_cmdline_user_args()[0])
	await _torch_review(torch)
	await _burn_review(world, folder)
	quit()


func _torch_review(torch: AnimatedSprite2D) -> void:
	var rc: Node = _active._rc
	var solids: Array[Dictionary] = _active._draw_height_mask()
	var all: Array[Dictionary] = _active._gather_lights()
	var lights: Array[Dictionary] = []
	for source in all:
		if source.get("mask") == torch or source.get("stationary_source") == torch:
			source.power = 3.8
			lights.push_back(source)
	if lights.size() != 1:
		_fail("Expected one GI source from the test torch, found %d." % lights.size())
		return
	_active.set_process(false)
	torch.pause()
	var mask_series: Array[float] = []
	var light_series: Array[float] = []
	var bounds: Rect2 = _active._bounds
	var probes := [torch.global_position + Vector2(18, 8), torch.global_position + Vector2(32, 23)]
	for key in torch.sprite_frames.get_frame_count(torch.animation):
		torch.set_frame_and_progress(key, 0.0)
		rc.stage_world(bounds, lights, solids)
		await _settle_fire()
		mask_series.append(_total_energy(rc.emission_view.get_texture().get_image()))
		var field: Image = rc.output.get_image()
		light_series.append((_at_world(rc, field, probes[0]).get_luminance() + _at_world(rc, field, probes[1]).get_luminance()) * 0.5)
	var moving: Array[float] = []
	for step in range(-2, 3):
		rc.stage_world(Rect2(bounds.position + Vector2(6, 6) * step, bounds.size), lights, solids)
		await _settle_fire()
		var field: Image = rc.output.get_image()
		moving.append(_at_world(rc, field, probes[0]).get_luminance())
	print("HOT_FIRE_TORCH ", JSON.stringify({"name": str(torch.name), "path": str(torch.get_path()), "frames": mask_series.size(),
		"mask": _range(mask_series), "receiver": _range(light_series), "scroll": _range(moving)}))
	torch.play()
	_active.set_process(true)


func _burn_review(world: Node2D, folder: String) -> void:
	var view := world.get_viewport()
	var focus := view.get_camera_2d().get_screen_center_position()
	var monster := _fixture(world, SKELETON, focus + Vector2(47, 27))
	var mover := monster.get_node("Skeleton2DMover") as RigidBody2D
	mover.freeze = true
	var modifier := monster.call("add_effect", load(BURN), world.get("Player")) as Node
	if modifier == null:
		_fail("Native BurnEffect was not applied.")
		return
	modifier.set("_calculated_damage", 0)
	await create_timer(0.6).timeout
	var particle := mover.get_node_or_null("BurnIndicator") as GPUParticles2D
	if particle == null or not particle.emitting or not particle.material is ShaderMaterial:
		_fail("BurnIndicator is missing its installed material.")
		return
	var source = _active._emissions.get(particle.get_instance_id())
	if source == null:
		_fail("The native burn is missing its GI source.")
		return
	print("HOT_FIRE_BURN_GRID ",particle.material.get_shader_parameter("hot_pixel_layout")," ",particle.material.shader.code.contains("hot_pixel_footprint(hot_burn"))
	particle.speed_scale = 0.0
	paused = true
	_active.set_process(false)
	var rc: Node = _active._rc
	var solids: Array[Dictionary] = _active._draw_height_mask()
	var bounds: Rect2 = _active._bounds
	var lights: Array[Dictionary] = _active._gather_lights()
	var lit_ground: Image = rc.output.get_image()
	var probe := particle.global_position + Vector2(22, 12)
	var ambient := _at_world(rc, lit_ground, probe)
	var controlled_lights: Array[Dictionary] = []
	var burn_position: Vector2 = source.anchor.global_position
	for light in lights:
		if light.position != burn_position:
			controlled_lights.append(light)
	rc.stage_world(bounds, controlled_lights, solids)
	await _settle_fire()
	var burn_off := _at_world(rc, rc.output.get_image(), probe)
	rc.stage_world(bounds, lights, solids)
	await _settle_fire()
	var with_flame := view.get_texture().get_image()
	var visible_rect := view.get_visible_rect()
	var scale := Vector2(with_flame.get_size()) / visible_rect.size
	var center := Vector2i((particle.get_global_transform_with_canvas().origin - visible_rect.position) * scale)
	var area := Rect2i(center - Vector2i(31, 64), Vector2i(62, 92))
	var actual_flame := with_flame.get_region(area)
	_active._materials.set_particle_emission(false)
	var native := particle.material as CanvasItemMaterial
	await _settle_fire()
	var authored_flame := view.get_texture().get_image().get_region(area)
	particle.hide()
	await _settle_fire()
	var without_flame := view.get_texture().get_image().get_region(area)
	actual_flame.save_png(folder.path_join("burn-mod.png"))
	authored_flame.save_png(folder.path_join("burn-native-material.png"))
	without_flame.save_png(folder.path_join("burn-hidden.png"))
	print("HOT_FIRE_BURN ", JSON.stringify({"gi_gain": (ambient - burn_off).get_luminance(),
		"mod": _flame_pixels(actual_flame, without_flame), "native": _flame_pixels(authored_flame, without_flame),
		"texture": particle.texture.resource_path, "tint": str(particle.self_modulate),
		"process_color": str(particle.process_material.color), "native_blend": native.blend_mode if native != null else -1}))


func _settle_fire() -> void:
	for draw in 4:
		await RenderingServer.frame_post_draw


func _at_world(rc: Node, image: Image, position: Vector2) -> Color:
	var uv: Vector2 = (position - rc.bounds.position) / rc.bounds.size
	var coordinate := Vector2i(uv * Vector2(image.get_size())).clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE)
	return image.get_pixelv(coordinate)


func _total_energy(image: Image) -> float:
	var energy := 0.0
	for y in image.get_height():
		for x in image.get_width():
			energy += image.get_pixel(x, y).get_luminance()
	return energy


func _range(values: Array[float]) -> Array[float]:
	return [values.min(), values.max()]


func _flame_pixels(image: Image, background: Image) -> Dictionary:
	var highlights := 0
	var darkened := 0
	var peak := 0.0
	for y in image.get_height():
		for x in image.get_width():
			var pixel := image.get_pixel(x, y)
			var gain := pixel.get_luminance() - background.get_pixel(x, y).get_luminance()
			peak = maxf(peak, pixel.get_luminance()) if gain > 0.045 else peak
			highlights += int(gain > 0.045 and pixel.r > pixel.b + 0.12)
			darkened += int(gain < -0.045)
	return {"warm_pixels": highlights, "darkened_pixels": darkened, "peak": peak}
