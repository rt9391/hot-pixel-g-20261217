extends "FireReview.gd"

func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(.7).timeout
	var view := world.get_viewport()
	var camera := view.get_camera_2d()
	var focus := camera.get_screen_center_position()
	var air: RefCounted = _active._air
	var output := str(OS.get_cmdline_user_args()[0])
	paused=true
	_active.set_process(false)
	var blast := _fixture(world,"res://FX/explosion/explosion_1_ability.tscn",focus+Vector2(-65,0)) as AnimatedSprite2D
	var pool := _fixture(world,"res://GameElements/EnvironmentalEffects/FirePatch.tscn",focus+Vector2(94,15))
	var lamp := _fixture(world,"res://GameElements/Breakables/Brazier.tscn",focus+Vector2(148,45))
	await process_frame
	await process_frame
	var fire := pool.get_node("FirePatch/Animation") as AnimatedSprite2D
	fire.play("idle")
	fire.set_frame_and_progress(5,0)
	blast.play("explode_S")
	var fps := blast.sprite_frames.get_animation_speed(blast.animation)*absf(blast.speed_scale)
	var firefps := fire.sprite_frames.get_animation_speed(fire.animation)*absf(fire.speed_scale)
	print("HOT_FIRE_PREVIEW ",fps," ",firefps)
	for i in 60:
		var t:=float(i)/30.0
		var k:=t*fps
		blast.visible=k<blast.sprite_frames.get_frame_count(blast.animation)
		blast.set_frame_and_progress(int(k),fmod(k,1.0))
		blast.get_node("BakedVfxDisplay").refresh()
		var f:=t*firefps
		fire.set_frame_and_progress(int(f)%fire.sprite_frames.get_frame_count(fire.animation),fmod(f,1.0))
		_active._time=1.0+t
		_active._update_field()
		for b in 2:
			air.enabled=b==1
			await _settle_fire()
			view.get_texture().get_image().get_region(Rect2i(310,270,640,320)).save_png(output.path_join("pair-%02d-%d.png"%[i,b]))
	print("HOT_FIRE_RIPPLE_PASS")
	quit()
