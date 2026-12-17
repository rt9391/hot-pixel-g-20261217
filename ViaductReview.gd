extends "runtime/GlobalPlay.gd"

const STAGE := "res://world3.tscn"
var _hits := 0
var _emits := 0
var _draws := {}
var _peaks := {}


func _verify_launch() -> void:
	var world := await _enter_viaduct()
	if world == null:
		_fail("Could not start Forgotten Viaduct with the original Swordsman.")
		return
	var hero := world.get("Player") as Node2D
	var emitter := hero.get_node("MeleeEmitter")
	var top := hero.find_child("Swordsman_Top", true, false) as AnimatedSprite2D
	var legs := hero.find_child("Swordsman_Legs", true, false) as AnimatedSprite2D
	if "--export-live-atlas" in OS.get_cmdline_user_args():
		quit(0 if await _export_actor([top, legs]) else 4)
		return
	if "--measure-moving-rim" in OS.get_cmdline_user_args():
		await _measure_rim(world, top)
		quit()
		return
	var camera := world.get_viewport().get_camera_2d()
	emitter.Emitted.connect(func(_a: Vector2, _b: Vector2) -> void: _emits += 1)
	emitter.OnHit.connect(func(_a: Variant, _b: Variant) -> void: _hits += 1)
	node_added.connect(_watch.bind(world))
	var poses := {}
	var start := Time.get_ticks_msec()
	var world_anchor := camera.get_screen_center_position()
	var far_values: Array[float] = []
	var local_peak := 0.0
	var local_far := 0.0
	var attack_timer := Timer.new()
	attack_timer.one_shot = true
	world.add_child(attack_timer)
	for tick in range(195):
		_drive(tick)
		if tick in [14, 54, 94]:
			emitter.call("emit_with_delay_timer", attack_timer)
		await RenderingServer.frame_post_draw
		for layer in [top, legs]:
			_note_pose(layer, poses)
		if tick % 3 == 0 and tick < 115:
			var rc: Node = _active._rc
			var field: Image = rc.output.get_image()
			var local: Image
			if rc.get("local_view") != null and int(rc.get("local_mask_count")) > 0:
				local = rc.get("local_view").get_texture().get_image()
				for y in range(0, local.get_height(), 3):
					for x in range(0, local.get_width(), 3):
						local_peak = maxf(local_peak, local.get_pixel(x, y).get_luminance())
			var sum := 0.0
			for i in 8:
				var point := world_anchor + Vector2.from_angle(float(i) * TAU / 8.0) * 180.0
				var uv: Vector2 = (point - rc.bounds.position) / rc.bounds.size
				var pixel := Vector2i(uv * Vector2(field.get_size())).clamp(Vector2i.ZERO, field.get_size() - Vector2i.ONE)
				sum += field.get_pixelv(pixel).get_luminance()
				if local != null:
					local_far = maxf(local_far, local.get_pixelv(pixel).get_luminance())
			far_values.append(sum / 8.0)
			for source: Dictionary in _active._gather_lights():
				_note_light(source)
	_drive(-1)
	print("HOT_SWORD_AUDIT ", JSON.stringify({"stage": world.scene_file_path, "swings": _emits, "hits": _hits,
		"seconds": (Time.get_ticks_msec() - start) / 1000.0, "lights": _peaks, "draws": _draws,
		"far_min": far_values.min(), "far_max": far_values.max(), "wave_peak": local_peak, "wave_far_peak": local_far,
		"poses": poses}))
	if _emits < 1:
		_fail("No real sword attack was emitted.")
		return
	quit()


func _enter_viaduct() -> Node2D:
	var camp: Node
	for attempt in 480:
		camp = root.get_node_or_null("Overworld")
		if camp != null:
			break
		await process_frame
	if camp == null:
		return null
	await create_timer(0.85).timeout
	var selected := camp.get_node_or_null(CAMP_HERO)
	camp.switch_player_character(selected)
	var pool := root.find_child("WorldPool", true, false)
	var state := (load(STAGE) as PackedScene).get_state()
	for index in state.get_node_property_count(0):
		if state.get_node_property_name(0, index) == &"WorldIdentifier":
			pool.call("enterWorld", state.get_node_property_value(0, index), false)
			break
	for attempt in 150:
		await create_timer(0.1).timeout
		if is_instance_valid(_active) and _active.get_parent().scene_file_path == STAGE:
			await create_timer(0.8).timeout
			return _active.get_parent() as Node2D
	return null


func _drive(tick: int) -> void:
	Input.action_release(&"fire_right")
	Input.action_release(&"right")
	Input.action_release(&"left")
	if tick >= 18 and tick < 112:
		Input.action_press(&"fire_right")
	if tick >= 112 and tick < 156:
		Input.action_press(&"right")
	if tick >= 156:
		Input.action_press(&"left")


func _note_pose(sprite: AnimatedSprite2D, poses: Dictionary) -> void:
	var track := sprite.get_node_or_null("BakedActorDisplay")
	var kind := str(sprite.name) + "/" + String(sprite.animation).get_slice("_", 0)
	if not poses.has(kind):
		poses[kind] = {"frames_drawn": 0, "new_poses": 0, "interpolated": 0, "last": "",
			"track": false, "live": false, "playing": false, "max_progress": 0.0, "source": ""}
	var record: Dictionary = poses[kind]
	record.track = track != null
	record.live = track != null and track.presentation == sprite.sprite_frames
	record.playing = sprite.is_playing()
	record.max_progress = maxf(record.max_progress, sprite.frame_progress)
	record.source = sprite.sprite_frames.resource_path
	var phase := 0
	if track != null and track.current_cell != null and track.current_index >= 0:
		phase = track.current_index % 2
		if phase > 0:
			record.interpolated += 1
	var key := "%s/%d/%d" % [sprite.animation, sprite.frame, phase]
	if key != record.last:
		record.new_poses += 1
		record.last = key
	record.frames_drawn += 1


func _note_light(source: Dictionary) -> void:
	var mask := source.get("mask") as CanvasItem
	var key := "<point>"
	if mask != null:
		key = _owner_path(mask)
		if key.is_empty():
			key = str(mask.name)
		if key == "res://FX/wave/wave_effect_ability.tscn" and mask is Polygon2D and mask.texture != null:
			key += "|" + mask.texture.resource_path
	var count := int(_peaks.get(key, 0))
	_peaks[key] = maxi(count, roundi(float(source.get("radius", 0.0))))


func _watch(node: Node, world: Node2D) -> void:
	if node is CanvasItem and world.is_ancestor_of(node) and not _active.is_ancestor_of(node):
		var key := _owner_path(node)
		if not key.is_empty():
			_draws[key] = int(_draws.get(key, 0)) + 1


func _owner_path(node: Node) -> String:
	var cursor := node
	while cursor != null and not cursor is Viewport:
		if not cursor.scene_file_path.is_empty():
			return cursor.scene_file_path
		cursor = cursor.get_parent()
	return ""


func _export_actor(layers: Array) -> bool:
	var output := str(OS.get_cmdline_user_args()[0])
	var records: Array[Dictionary] = []
	for sprite: AnimatedSprite2D in layers:
		var source := sprite.sprite_frames
		var original := sprite.get_meta(&"hot_unbaked_frames", source) as SpriteFrames
		var normal := (sprite.material as ShaderMaterial).get_shader_parameter(&"normal_map") as Texture2D
		var frames := {}
		var color: Texture2D
		for animation in original.get_animation_names():
			if not animation.begins_with("run_") and not animation.begins_with("attack_"):
				continue
			var boxes: Array = []
			for i in original.get_frame_count(animation):
				var tile := original.get_frame_texture(animation, i) as AtlasTexture
				if tile == null or (color != null and tile.atlas != color):
					_fail("The sword skin uses an unsupported atlas layout.")
					return false
				color = tile.atlas
				var rect := Rect2i(tile.region)
				boxes.append([rect.position.x, rect.position.y, rect.size.x, rect.size.y])
			frames[animation] = boxes
		var filenames: Array[String] = []
		for texture: Texture2D in [color, normal]:
			if texture == null:
				_fail("Missing one of the live sword skin maps.")
				return false
			var filename := texture.resource_path.get_file().get_basename() + ".png"
			var image: Image = texture.get_image()
			if image == null or (image.is_compressed() and image.decompress() != OK):
				image = await _sample_atlas(texture)
			if image == null or image.is_empty():
				_fail("Cannot sample the live sword skin texture " + filename)
				return false
			image.clear_mipmaps()
			image.convert(Image.FORMAT_RGBA8)
			image.save_png(output.path_join(filename))
			filenames.append(filename)
		records.append({"source": color.resource_path, "normal": normal.resource_path, "asset": filenames[0].get_basename(),
			"color_png": filenames[0], "normal_png": filenames[1], "animations": frames})
	FileAccess.open(output.path_join("inputs.json"), FileAccess.WRITE).store_string(JSON.stringify(records))
	print("HOT_SWORD_EXPORTED ", records.size())
	return true


func _sample_atlas(texture: Texture2D) -> Image:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(texture.get_size())
	viewport.world_2d = World2D.new()
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var shader := Shader.new()
	shader.code = "shader_type canvas_item; render_mode unshaded, blend_disabled; void fragment() { COLOR = texture(TEXTURE, UV); }"
	var material := ShaderMaterial.new()
	material.shader = shader
	var sprite := Sprite2D.new()
	sprite.centered = false
	sprite.texture = texture
	sprite.material = material
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	viewport.add_child(sprite)
	for frame in 2:
		await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	return image


func _measure_rim(world: Node2D, sprite: AnimatedSprite2D) -> void:
	world.process_mode = Node.PROCESS_MODE_DISABLED
	var material := sprite.material as ShaderMaterial
	var view := sprite.get_viewport()
	var origin := sprite.position
	var strength := float(material.get_shader_parameter(&"hot_rim_strength"))
	var sectors := Image.create_empty(16, 16, false, Image.FORMAT_RGBAF)
	sectors.fill(Color(0.0, 0.0, 0.0, 0.0))
	sectors.fill_rect(Rect2i(8, 8, 8, 8), Color(2.0, 1.1, 0.4, 0.0))
	RenderingServer.global_shader_parameter_set(&"hot_rc_directions", ImageTexture.create_from_image(sectors))
	var energy: Array[float] = []
	for step_index in 12:
		sprite.position = origin + Vector2(float(step_index) * 0.115, float(step_index) * 0.085)
		material.set_shader_parameter(&"hot_rim_strength", 0.0)
		for frame in 3:
			await RenderingServer.frame_post_draw
		var pixels := view.get_texture().get_image()
		var view_rect := view.get_visible_rect()
		var logical_origin := sprite.get_global_transform_with_canvas().origin - view_rect.position
		var center := Vector2i(logical_origin * Vector2(pixels.get_size()) / view_rect.size)
		var region := Rect2i(center - Vector2i(48, 52), Vector2i(96, 104))
		var unlit := pixels.get_region(region)
		material.set_shader_parameter(&"hot_rim_strength", strength)
		for frame in 3:
			await RenderingServer.frame_post_draw
		var lit := view.get_texture().get_image().get_region(region)
		if step_index == 0:
			var folder := str(OS.get_cmdline_user_args()[0])
			pixels.save_png(folder.path_join("rim-world.png"))
			unlit.save_png(folder.path_join("rim-off.png"))
			lit.save_png(folder.path_join("rim-on.png"))
			print("HOT_SWORD_RIM_COORD world=", sprite.global_position, " logical=", logical_origin, " rect=", view_rect,
				" center=", center, " pixels=", pixels.get_size())
		var sum := 0.0
		for y in region.size.y:
			for x in region.size.x:
				sum += maxf(0.0, lit.get_pixel(x, y).get_luminance() - unlit.get_pixel(x, y).get_luminance())
		energy.append(sum)
	print("HOT_SWORD_RIM min=", energy.min(), " max=", energy.max(), " strength=", strength, " samples=", energy)
