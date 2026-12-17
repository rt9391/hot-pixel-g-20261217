extends "FireReview.gd"

func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(0.6).timeout
	var view := world.get_viewport()
	var camera := view.get_camera_2d()
	var start := camera.get_screen_center_position()
	var lamp := _fixture(world, "res://GameElements/Breakables/Brazier.tscn", start + Vector2(49, 18))
	var light := lamp.get_node("torch6_pointlight") as PointLight2D
	await create_timer(0.3).timeout
	var hero := world.get("Player") as Node2D
	var mover := hero.get_node("KinematicMover") as Node2D
	paused = true
	_active.set_process(false)
	var pose := camera.global_transform
	camera.top_level = true
	camera.global_transform = pose
	camera.position_smoothing_enabled = false
	var rc: Node = _active._rc
	var pos := light.to_global(light.offset)
	var solo: Array[Dictionary] = []
	for entry: Dictionary in _active._gather_lights():
		if entry.position.is_equal_approx(pos): solo.append(entry)
	var solids: Array[Dictionary] = _active._draw_height_mask().filter(func(item): return lamp.is_ancestor_of(item.caster.node))
	var names: Array[String] = []
	var mats: Array[ShaderMaterial] = []
	var originals: Array[Shader] = []
	var variants: Array[Dictionary] = []
	for node in hero.find_children("*", "CanvasItem", true, false):
		var mat := (node as CanvasItem).material as ShaderMaterial
		if mat == null or mat.shader == null or not "uniform float hot_rim_strength" in mat.shader.code or mats.has(mat): continue
		names.append(str(node.name))
		mats.append(mat)
		originals.append(mat.shader)
		var options := {}
		var code := mat.shader.code
		var anchored := "#define HOT_PIXEL_RIM_ANCHOR" in code
		print("HOT_RIM_BOUND ", node.name, " ", anchored)
		if str(node.name) in ["Swordsman_Top", "Swordsman_Legs"] and not anchored:
			_fail("Actor rim anchor was not installed: " + str(node.name)); return
		var shader := mat.shader.duplicate() as Shader
		shader.code = code.replace("#define HOT_PIXEL_RIM_ANCHOR\n", "")
		options["baseline"] = shader
		variants.append(options)
	if mats.is_empty() or solo.size() != 1:
		_fail("No rim materials or incorrect light count"); return
	var cases: Array[String] = []
	for direction in ["x", "y", "xy"]:
		for option in ["off", "original", "anchor_off", "anchor"]: cases.append(option + ":" + direction)
	var out := FileAccess.open(str(OS.get_cmdline_user_args()[0]).path_join("rim-ab.rgba"), FileAccess.WRITE)
	print("HOT_RIM_AB_NAMES ", JSON.stringify(names), " CASES ", JSON.stringify(cases))
	for label in cases:
		var parts := label.split(":")
		var option := parts[0]
		var axis := Vector2(0.12, 0.0) if parts[1] == "x" else (Vector2(0.0, 0.12) if parts[1] == "y" else Vector2(0.12, 0.12))
		for i in range(mats.size()):
			mats[i].shader = originals[i] if option.begins_with("anchor") else variants[i]["baseline"]
			mats[i].set_shader_parameter("hot_rim_strength", 0.0 if option.ends_with("off") else 0.48)
		for k in range(-5, 15):
			camera.global_position = pose.origin + axis * maxi(0, k)
			camera.force_update_scroll()
			_active._update_bounds()
			rc.stage_world(_active._bounds, solo, solids)
			await RenderingServer.frame_post_draw
			if k >= 0:
				var img := view.get_texture().get_image()
				var pt := Vector2i((mover.get_global_transform_with_canvas().origin * Vector2(img.get_size()) / view.get_visible_rect().size).round())
				var region := img.get_region(Rect2i(pt - Vector2i(55, 90), Vector2i(110, 100)))
				region.convert(Image.FORMAT_RGBA8)
				out.store_buffer(region.get_data())
		print("HOT_RIM_AB_CASE ", label)
	out.close()
	camera.top_level = false
	camera.global_transform = pose
	paused = false
	_active.set_process(true)
	var run_start := mover.global_position
	Input.action_press(&"right")
	for i in range(90): await RenderingServer.frame_post_draw
	Input.action_release(&"right")
	var distance := mover.global_position.distance_to(run_start)
	print("HOT_RIM_RUN distance=", distance)
	if distance < 1.0:
		_fail("Character did not move during the run check"); return
	print("HOT_RIM_AB_PASS")
	quit()
