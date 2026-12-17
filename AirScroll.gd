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
	blast.set_frame_and_progress(3,.1)
	var pose := camera.global_transform
	camera.top_level=true
	camera.global_transform=pose
	camera.position_smoothing_enabled=false
	_active._time=1.0
	_active._update_field()
	var baseline: Array[Vector2]=[]
	var peak:=0.0
	var changing:=0
	for k in 21:
		camera.global_position=pose.origin+Vector2(k*.25,k*.125)
		camera.force_update_scroll()
		await _settle_fire()
		var img:Image=air.field.get_texture().get_image()
		var origin:=view.get_canvas_transform()*focus
		var bias:=Vector2.ZERO
		if "bias" in air:bias=air.bias
		var idx:=0
		for y in range(-60,60,2):
			for x in range(-140,180,2):
				var uv:Vector2=(origin+Vector2(x,y))*air.scale+bias-Vector2(.5,.5)
				var ix:=int(uv.x)
				var iy:=int(uv.y)
				var top:=img.get_pixel(ix,iy).lerp(img.get_pixel(ix+1,iy),uv.x-ix)
				var bottom:=img.get_pixel(ix,iy+1).lerp(img.get_pixel(ix+1,iy+1),uv.x-ix)
				var c:=top.lerp(bottom,uv.y-iy)
				var d:=Vector2(c.r,c.g)
				if k==0:baseline.append(d)
				else:
					var delta:=d.distance_to(baseline[idx])
					peak=maxf(peak,delta)
					if delta>.03:changing+=1
				idx+=1
		if k in [0,20]:print("HOT_FIRE_TRACK ",origin," ",bias," ",air.count)
	print("HOT_FIRE_DRIFT ",peak," changing=",changing)
	if air.waves==1 and air.count>=3 and peak<.005:print("HOT_FIRE_RIPPLE_PASS")
	quit()
