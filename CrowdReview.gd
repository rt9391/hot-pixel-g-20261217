extends "FireReview.gd"

func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(.5).timeout
	var center := world.get_viewport().get_camera_2d().get_screen_center_position()
	paused=true
	_active.set_process(false)
	var actors := []
	var tracks := []
	var base: Array[Dictionary] = _active._gather_lights()
	var rc: Node = _active._rc
	for count in [0,100,300,500]:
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
		for variant in (["moving","fixed","points"] if count==500 else ["moving"]):
			var inputs: Array[Dictionary] = base.duplicate()
			if variant=="points":
				for actor in actors:_active._add_light(inputs,actor.global_position,28,Color(.9,.5,.1),.4,55)
			var frames := []
			var costs := []
			var last := Time.get_ticks_usec()
			for tick in range(-15,75):
				var start := Time.get_ticks_usec()
				if variant=="moving":
					for actor in actors:actor.position.x+=.3 if tick%20<10 else -.3
					for track in tracks:track.refresh(.016)
				if variant!="fixed":rc.stage_world(_active._bounds,inputs,_active._draw_height_mask())
				var cost := Time.get_ticks_usec()-start
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				if tick>=0:
					frames.append((now-last)*.001)
					costs.append(cost*.001)
				last=now
			frames.sort()
			costs.sort()
			print("HOT_FIRE_CROWD ",count," ",variant," median=",frames[37]," p95=",frames[71]," cpu_stage=",costs[37]," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," casters=",rc.character_blocker_count," tracks=",tracks.size()," inputs=",rc.emitter_count)
	if rc.character_blocker_count>=490: print("HOT_FIRE_CROWD_PASS")
	quit()
