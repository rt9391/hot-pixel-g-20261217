extends "FireReview.gd"
# Pooled shader registration plus frame/atlas consistency under a fixed workload.
var errors := 0
var samples := 0

func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(.6).timeout
	var view := world.get_viewport()
	var focus := view.get_camera_2d().get_screen_center_position()
	var folder := str(OS.get_cmdline_user_args()[0])
	paused = true
	var probe := Sprite2D.new()
	probe.name = "RepeatProbe"
	var tex := Image.create(8,8,false,Image.FORMAT_RGBA8)
	tex.fill(Color.ORANGE)
	probe.texture = ImageTexture.create_from_image(tex)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = "shader_type canvas_item;\nrender_mode blend_add;\nvoid fragment(){COLOR=texture(TEXTURE,UV);}"
	probe.material = mat
	probe.position = world.to_local(focus+Vector2(-30,0))
	world.add_child(probe)
	await process_frame
	var shader := (probe.material as ShaderMaterial).shader
	var marker := "uniform vec4 hot_pixel_layout"
	if shader.code.count(marker)!=1 or _active._materials._with_pixel_grid(shader.code)!=shader.code:
		_fail("Missing pixel-only shader or source guard")
		return
	for i in 500:
		_active._materials.apply(probe,false,null)
		if probe.material.shader != shader:
			_fail("Generated shader wrapped again")
			return
	print("HOT_FIRE_REPEAT applications=500 declarations=",shader.code.count(marker))
	var fx := []
	for i in 12:
		var blast := i%2==0
		var path := "res://FX/explosion/explosion_1_ability.tscn" if blast else "res://GameElements/EnvironmentalEffects/FirePatch.tscn"
		if i==8: path = "res://FX/explosion/explosion_1.tscn"
		if i==9: path = "res://GameElements/EnvironmentalEffects/FirePatch_MeteorStrike_BurningCraters.tscn"
		if i==11: path = "res://GameElements/EnvironmentalEffects/FirePatch_Purple.tscn"
		var owner := _fixture(world,path,focus+Vector2((i%4-1.5)*110,(i/4-1.)*116))
		var sprite := owner as AnimatedSprite2D if blast else owner.get_node_or_null("Animation") as AnimatedSprite2D
		if sprite == null: sprite = owner.find_children("*","AnimatedSprite2D",true,false)[0]
		fx.append(sprite)
	await process_frame
	await _settle_fire()
	var before := BAKED_FRAMES.page_misses
	var times := []
	var peak_draws := 0
	var worst := 0.0
	var wrapped: int = _active._materials._shaders.size()
	for i in 720:
		var start := Time.get_ticks_usec()
		world.remove_child(probe)
		world.add_child(probe)
		if i%30==1:
			var pooled := fx[0] as AnimatedSprite2D
			var host := pooled.get_parent()
			host.remove_child(pooled)
			host.add_child(pooled)
		for j in fx.size():
			var sp := fx[j] as AnimatedSprite2D
			var track := sp.get_node("BakedVfxDisplay")
			var phase := (i+7*j)%60
			var anim := "explode_S" if j%2==0 else ("start" if phase<16 else ("idle" if phase<52 else "end"))
			if sp.animation != StringName(anim): sp.play(anim)
			var n := sp.sprite_frames.get_frame_count(anim)
			var key := (i+3*j)%n
			sp.set_frame_and_progress(key,.25 if i%2==0 else .75)
			var cell := sp.sprite_frames.get_frame_texture(anim,key) as AtlasTexture
			if cell == null: continue
			samples+=1
			var clip: Dictionary = track.clips[anim]
			var expected: Texture2D = BAKED_FRAMES._resident[clip.pages[0]]
			if cell.atlas!=expected or track.current_cell!=cell:
				errors+=1
			if j%2==0:
				var emission: Texture2D = BAKED_FRAMES._resident[clip.emission_pages[0]]
				if sp.material.get_shader_parameter("emissive_texture")!=emission: errors+=1
		await process_frame
		await RenderingServer.frame_post_draw
		times.append((Time.get_ticks_usec()-start)/1000.0)
		if times[-1]>worst:
			worst=times[-1]
			if worst>35: print("HOT_FIRE_PEAK tick=",i," ms=",worst," calls=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		peak_draws=maxi(peak_draws,int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		if probe.material.shader!=shader: errors+=1
		if "--capture-hitch" in OS.get_cmdline_user_args() and i in [4,12,20,35,55,88,110]:
			view.get_texture().get_image().save_png(folder.path_join("hitch-%d.png"%i))
	times.sort()
	print("HOT_FIRE_SEQUENCE samples=",samples," errors=",errors," misses=",BAKED_FRAMES.page_misses-before," peak_draws=",peak_draws," p50=",times[360]," p95=",times[684]," max=",times[-1])
	print("HOT_FIRE_POOL cycles=720 shader_variants=",wrapped,"->",_active._materials._shaders.size())
	if errors==0 and samples>8000 and _active._materials._shaders.size()<=wrapped+2 and before==BAKED_FRAMES.page_misses:
		print("HOT_FIRE_HITCH_PASS")
	quit()
