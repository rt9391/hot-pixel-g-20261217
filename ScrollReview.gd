extends "FireReview.gd"

func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(0.6).timeout
	var view := world.get_viewport()
	var camera := view.get_camera_2d()
	var start := camera.get_screen_center_position()
	var lamp := _fixture(world,"res://GameElements/Breakables/Brazier.tscn",start + Vector2(49,18))
	var light := lamp.get_node("torch6_pointlight") as PointLight2D
	await create_timer(0.3).timeout
	var hero := world.get("Player") as Node2D
	var mover := hero.get_node("KinematicMover") as Node2D
	var initial := mover.global_position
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
		if entry.position.is_equal_approx(pos):
			solo.append(entry)
	var solids: Array[Dictionary] = _active._draw_height_mask().filter(func(item): return lamp.is_ancestor_of(item.caster.node))
	var folder := str(OS.get_cmdline_user_args()[0])
	var output := FileAccess.open(folder.path_join("track.csv"),FileAccess.WRITE)
	output.store_line("mode,tick,camera,hero,grid,scale,core,floor,gi,peak,y,px,py")
	var rims := {}
	for node in hero.find_children("*","CanvasItem",true,false):
		var mat := (node as CanvasItem).material as ShaderMaterial
		if mat != null and mat.shader != null and "uniform float hot_rim_strength" in mat.shader.code:
			rims[mat] = mat.get_shader_parameter("hot_rim_strength")
			print("HOT_RIM ",node.name," ",rims[mat]," ",mat.get_shader_parameter("hot_pixel_layout"))
	for test in [true,false]:
		for mat in rims:mat.set_shader_parameter("hot_rim_strength",rims[mat] if test else 0.0)
		for k in range(-5,30):
			camera.global_position = pose.origin + Vector2(maxi(0,k)*0.12,0)
			camera.force_update_scroll()
			_active._update_bounds()
			rc.stage_world(_active._bounds,solo,solids)
			await RenderingServer.frame_post_draw
			if k>=0:
				var img := view.get_texture().get_image()
				var pt := Vector2i((mover.get_global_transform_with_canvas().origin * Vector2(img.get_size()) / view.get_visible_rect().size).round())
				img.get_region(Rect2i(pt-Vector2i(55,90),Vector2i(110,100))).save_png(folder.path_join("rim-%s-%02d.png"%[str(test),k]))
	for mat in rims:mat.set_shader_parameter("hot_rim_strength",rims[mat])
	for mode in ["still","camera_solo","camera_no_bloom","camera_locked","camera_all","hero_only","run"]:
		_active._bloom_overlay.visible = mode != "camera_no_bloom"
		camera.global_transform = pose
		mover.global_position = initial
		camera.force_update_scroll()
		if mode == "run":
			camera.top_level = false
			camera.global_transform = pose
			paused = false
			_active.set_process(true)
			Input.action_press(&"right")
		for i in range(-8,52):
			var offset := Vector2(maxi(0,i)*3,0)
			if mode.begins_with("camera"):
				camera.global_position = pose.origin + offset
				camera.force_update_scroll()
			if mode == "hero_only":
				mover.global_position = initial + offset
			if mode not in ["camera_all","hero_only","run"]:
				if mode != "camera_locked" or i < 0:
					_active._update_bounds()
				rc.stage_world(_active._bounds,solo,solids)
			elif mode != "run":
				_active._update_field()
			await RenderingServer.frame_post_draw
			if i < 0:
				continue
			var image := view.get_texture().get_image()
			var point := Vector2i((light.get_global_transform_with_canvas().origin * Vector2(image.get_size()) / view.get_visible_rect().size).round())
			var core := image.get_region(Rect2i(point-Vector2i(30,30),Vector2i(60,60)))
			var floor_patch := image.get_region(Rect2i(point+Vector2i(30,12),Vector2i(24,24)))
			var field: Image = rc.output.get_image()
			if mode in ["camera_solo","camera_locked","still","hero_only","camera_all","run"]:
				var stem := folder.path_join("%s-%03d"%[mode,i])
				image.get_region(Rect2i(point-Vector2i(90,105),Vector2i(180,200))).save_png(stem+".png")
				if mode in ["camera_solo","camera_locked","camera_all"]:
					rc.wall_view.get_texture().get_image().save_png(stem+"-walls.png")
					rc.emission_view.get_texture().get_image().save_png(stem+"-lights.png")
			var value := _at_world(rc,field,pos+Vector2(24,14)).get_luminance()
			output.store_csv_line([mode,str(i),str(camera.get_screen_center_position().x),str(mover.global_position.x),str(rc.bounds.position.x),str(rc.bounds.size.x),str(_energy(core)),str(_energy(floor_patch)),str(value),str(rc.emitter_count),str(rc.bounds.position.y),str(point.x),str(point.y)])
			if i in [5,6,7,8]:
				image.get_region(Rect2i(point-Vector2i(70,85),Vector2i(140,160))).save_png(folder.path_join("%s%d.png"%[mode,i]))
		output.flush()
	Input.action_release(&"right")
	print("HOT_FIRE_SCROLL_PASS ",solo.size()," ",solids.size())
	quit()
