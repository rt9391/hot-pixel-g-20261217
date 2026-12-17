extends "PixelReview.gd"

const PROJECTILES := {
	"res://FX/fireball/fireball_small_purple.tscn": 156,
	"res://FX/fireball/fireball_small_purple_basilisk.tscn": 156,
	"res://FX/frostball_small.tscn": 78,
}


func _verify_launch() -> void:
	var world := await _enter_hall()
	if world == null or not is_instance_valid(_active):
		_fail("Could not enter a hall for the projectile review.")
		return
	await _draw_pair()
	var position := world.get_viewport().get_camera_2d().get_screen_center_position() + Vector2(48.0, 16.0)
	_active.set_process(false)
	for path: String in PROJECTILES:
		var fixture := _fixture(world, path, position)
		fixture.process_mode = Node.PROCESS_MODE_DISABLED
		await _draw_pair()
		if not await _verify_element(fixture, PROJECTILES[path]):
			_fail("Elemental projectile review failed for " + path)
			return
		fixture.queue_free()
		await process_frame
	print("HOT_FIRE_ELEMENTS_PASS")
	quit()


func _verify_element(fixture: Node2D, count: int) -> bool:
	var fire := fixture.find_child("fire", true, false) as AnimatedSprite2D
	if fire == null:
		print("HOT_FIRE_FAIL 34 ",fire)
		return false
	var track := fire.get_node_or_null("ElementalPlayback")
	var original := fire.get_meta(&"hot_unbaked_frames", null) as SpriteFrames
	var material := fire.material as ShaderMaterial
	if track == null or original == null or material == null or track.clip.count != count:
		print("HOT_FIRE_FAIL 39 ",fire)
		return false
	# The basilisk mover starts hidden until launched. Expose its full branch in the fixture.
	var branch: Node = fire
	while branch != fixture:
		if branch is CanvasItem:
			branch.show()
		branch = branch.get_parent()
	fixture.show()
	fire.show()
	track.refresh()
	if not material.get_shader_parameter(&"hot_elemental_enabled"):
		print("HOT_FIRE_FAIL 41 ",fire)
		return false
	var mask := material.get_shader_parameter(&"hot_elemental_emission") as Texture2D
	if mask == null or mask != track.clip.emission or mask.get_size() != track.clip.color.get_size():
		print("HOT_FIRE_FAIL 44 ",fire)
		return false
	var frames := fire.sprite_frames
	var animation := &"default"
	if frames.get_frame_count(animation) != 26:
		print("HOT_FIRE_FAIL 48 ",fire)
		return false
	if (frames.get_animation_speed(animation) != original.get_animation_speed(animation)
			or frames.get_animation_loop(animation) != original.get_animation_loop(animation)):
		print("HOT_FIRE_FAIL 51 ",fire)
		return false
	for key in 26:
		if frames.get_frame_duration(animation, key) != original.get_frame_duration(animation, key):
			print("HOT_FIRE_FAIL 54 ",fire)
			return false

	var samples := {}
	for phase: float in [0.03, 0.35, 0.70, 0.99]:
		fire.set_frame_and_progress(1, phase)
		track.refresh()
		if fire.frame != 1 or not is_equal_approx(fire.frame_progress, phase):
			print("HOT_FIRE_FAIL 61 ",fire)
			return false
		samples[track.current_sample] = true
	var layout: Variant = material.get_shader_parameter(&"hot_pixel_layout")
	if samples.size() < 3 or not layout is Vector4 or layout.z <= 0.0 or layout.w <= 0.0:
		print("HOT_FIRE_FAIL 65 ",fire)
		return false
	fire.set_frame_and_progress(25, 0.9999)
	track.refresh()
	if track.current_sample != count - 1:
		print("HOT_FIRE_FAIL 69 ",fire)
		return false
	fire.set_frame_and_progress(0, 0.0)
	track.refresh()
	if track.current_sample != 0:
		print("HOT_FIRE_FAIL 73 ",fire)
		return false

	fire.process_mode = Node.PROCESS_MODE_ALWAYS
	fire.play(animation)
	var live_samples := {}
	for tick in 16:
		await RenderingServer.frame_post_draw
		live_samples[track.current_sample] = true
	fire.pause()
	fire.process_mode = Node.PROCESS_MODE_INHERIT
	if live_samples.size() < 2:
		print("HOT_FIRE_FAIL 84 ",fire)
		return false

	var lights: Array[Dictionary] = []
	for light: Dictionary in _active._gather_lights(fixture):
		if light.get("mask") == fire and light.get("mask_shader") != null:
			lights.append(light)
	if lights.is_empty():
		print("HOT_FIRE_FAIL 91 ",fire)
		return false
	var solids: Array[Dictionary] = []
	var rc: Node = _active._rc
	rc.stage_world(_active._bounds, lights, solids)
	await _draw_pair()
	var painted := _energy(rc.emission_view.get_texture().get_image())
	var radiance := _energy(rc.output.get_image())
	print("HOT_FIRE_ELEMENT ", fixture.scene_file_path, " samples=", count, " native_rate=",
		original.get_animation_speed(animation), " observed=", live_samples.size(),
		" emission=", painted, " radiance=", radiance)
	return rc.mask_count > 0 and painted > 0.001 and radiance > 0.001
