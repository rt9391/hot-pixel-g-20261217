extends "FireReview.gd"

func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(.5).timeout
	var center := world.get_viewport().get_camera_2d().get_screen_center_position()
	paused=true
	_active.set_process(false)
	var actors := []
	var tracks := []
	var rc: Node = _active._rc
	var views := [world.get_viewport(),rc.emission_view,rc.wall_view,rc.local_view,_active._bloom_view,_active._air.field]
	for v in views:RenderingServer.viewport_set_measure_render_time(v.get_viewport_rid(),true)
	rc.profile_gpu=true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps=0
	var blasts: Array=[]
	for count in [500]:
		while actors.size()<count:
			var j := actors.size()
			var node := _fixture(world,SKELETON,center+Vector2((j*173)%640-320,(j*71)%460-230))
			var mover := node.get_node("Skeleton2DMover") as RigidBody2D
			mover.freeze=true
			actors.append(mover)
			if j%20==19:await process_frame
		await process_frame
		tracks.clear()
		for actor in actors:
			tracks.append_array(actor.get_parent().find_children("*","",true,false).filter(func(n):return n.name==&"BakedActorDisplay"))
		for j in 12:
			var b := _fixture(world,"res://FX/explosion/explosion_1_ability.tscn",center+Vector2(j%4*146-219,j/4*120-120)) as AnimatedSprite2D
			blasts.append(b)
		await process_frame
		await process_frame
		for b in blasts:
			b.play("explode_S")
			b.set_frame_and_progress(3,.1)
			b.get_node("BakedVfxDisplay").refresh()
		var origins:=actors.map(func(a):return a.position)
		for variant in ["plain","fx","air","air","fx","plain"]:
			for i in actors.size():actors[i].position=origins[i]
			for b in blasts:b.visible=variant!="plain"
			_active._air.enabled=variant=="air"
			_active._update_field()
			var samples := [[],[],[],[],[],[],[],[]]
			var frames := []
			var costs := []
			var last := Time.get_ticks_usec()
			for tick in range(-15,75):
				var start := Time.get_ticks_usec()
				for actor in actors:actor.position.x+=.3 if tick%20<10 else -.3
				for track in tracks:track.refresh(.016)
				_active._update_field()
				var cost := Time.get_ticks_usec()-start
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				if tick>=0:
					frames.append((now-last)*.001)
					costs.append(cost*.001)
					for j in views.size():samples[j].append(RenderingServer.viewport_get_measured_render_time_gpu(views[j].get_viewport_rid()))
					samples[6].append(_compute_ms(rc._rd))
					samples[7].append(RenderingServer.viewport_get_measured_render_time_cpu(views[0].get_viewport_rid()))
				last=now
			var medians: Array=[]
			for group in samples:
				group.sort()
				medians.append(group[37])
			print("HOT_FIRE_GPU ",_active._air.waves," waves ",count," ",variant," world emit wall local bloom air solve world_cpu ",medians)
			frames.sort()
			costs.sort()
			print("HOT_FIRE_CROWD ",count," ",variant," median=",frames[37]," p95=",frames[71]," cpu_stage=",costs[37]," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," casters=",rc.character_blocker_count," tracks=",tracks.size()," inputs=",rc.emitter_count)
	if rc.character_blocker_count>=490: print("HOT_FIRE_CROWD_PASS")
	quit()


func _compute_ms(device: RenderingDevice) -> float:
	var start := -1
	var finish := -1
	for index in device.get_captured_timestamps_count():
		var label := device.get_captured_timestamp_name(index)
		if label == "HOT_RC_seed_begin":
			start = device.get_captured_timestamp_gpu_time(index)
		elif label == "HOT_RC_solve_end":
			finish = device.get_captured_timestamp_gpu_time(index)
	return (finish - start) / 1000000.0 if start >= 0 and finish >= start else 0.0
