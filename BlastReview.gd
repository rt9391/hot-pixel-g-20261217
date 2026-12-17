extends "FireReview.gd"

func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(0.5).timeout
	var view := world.get_viewport()
	var cam := view.get_camera_2d()
	var focus := cam.get_screen_center_position()
	var folder := str(OS.get_cmdline_user_args()[0])
	paused = true
	_active.set_process(false)
	var rc: Node = _active._rc
	var fixtures := []
	for i in 5:
		var obj := _fixture(world,"res://FX/explosion/explosion_1_ability.tscn",focus+Vector2.from_angle(i*TAU/5.0)*92)
		await process_frame
		var sp := obj as AnimatedSprite2D if obj is AnimatedSprite2D else obj.find_child("Animation",true,false) as AnimatedSprite2D
		sp.play("explode_S")
		fixtures.append(sp)
	var solids: Array[Dictionary] = _active._draw_height_mask()
	var fixed: Array[Dictionary] = []
	var lamp := focus+Vector2(-232,-140)
	_active._add_light(fixed,lamp,35,Color(1,.4,.15),2.2,80)
	var file := FileAccess.open(folder.path_join("blast.csv"),FileAccess.WRITE)
	file.store_line("mode,key,gridx,width,count,masks,local,energy,far,near,peakx,peaky,corner")
	var pose := cam.global_transform
	cam.top_level=true
	cam.global_transform=pose
	cam.position_smoothing_enabled=false
	var norm := {}
	for mode in ["off","one","five","fixed","normalized","scroll"]:
		for k in range(0,49,2):
			cam.global_position=pose.origin+Vector2((k-24)*3 if mode=="scroll" else 0,0)
			cam.force_update_scroll()
			_active._update_bounds()
			for sp in fixtures:
				sp.set_frame_and_progress(8 if mode=="fixed" else k/2,0.0)
				sp.get_node("BakedVfxDisplay").refresh()
			var inputs: Array[Dictionary] = fixed.duplicate()
			for src in _active._gather_lights():
				var index := fixtures.find(src.mask)
				if index<0 or mode=="off" or (mode=="one" and index>0):continue
				if mode=="normalized":src.power *= norm.get(k,1.0)
				inputs.append(src)
			rc.stage_world(_active._bounds,inputs,solids)
			for wait in 3:await RenderingServer.frame_post_draw
			var field: Image = rc.output.get_image()
			var energy := _total_energy(rc.emission_view.get_texture().get_image())
			if mode=="off":norm[-1]=energy
			if mode=="five":norm[k]=1000.0/maxf(energy-norm[-1],0.01)
			var far := 0.0
			var near := 0.0
			for j in 24:
				var axis := Vector2.from_angle(j*TAU/24.0)
				far+=_at_world(rc,field,focus+axis*Vector2(300,220)).get_luminance()/24
				near+=_at_world(rc,field,focus+Vector2(92,0)+axis*50).get_luminance()/24
			var peak := -1.0
			var pt := Vector2.ZERO
			for x in range(-20,21,4):
				for y in range(-20,21,4):
					var v := _at_world(rc,field,lamp+Vector2(x,y)).get_luminance()
					if v>peak:
						peak=v
						pt=Vector2(x,y)
			var image := view.get_texture().get_image()
			if mode=="five" and k==16:
				print("HOT_FIRE_CONTACT ",rc.local_mask_count," ",_total_energy(rc.local_view.get_texture().get_image())," ",fixtures[0].scene_file_path)
			var corner := image.get_region(Rect2i(1010,730,155,140))
			file.store_csv_line([mode,str(k),str(rc.bounds.position.x),str(rc.bounds.size.x),str(inputs.size()),str(rc.mask_count),str(rc.local_mask_count),str(energy),str(far),str(near),str(pt.x),str(pt.y),str(_energy(corner)/(155*140))])
			if k in [0,4,16,28] and mode in ["five","off"]:image.save_png(folder.path_join("blast-%s-%s.png"%[mode,k]))
		file.flush()
		print("HOT_FIRE_BLAST ",mode," ",rc.mask_count)
	if norm[16]>0.0 and norm[16]<10000:print("HOT_FIRE_BLAST_PASS")
	quit()
