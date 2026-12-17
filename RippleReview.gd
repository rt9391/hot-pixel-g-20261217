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
	var guide := CanvasLayer.new()
	guide.layer=4
	_active.add_child(guide)
	var marker := ColorRect.new()
	marker.position=Vector2(321,248)
	marker.size=Vector2(32,5)
	marker.color=Color.CYAN
	guide.add_child(marker)
	var ok := true
	for k in [1,3,5,7,10,13,16,19]:
		blast.set_frame_and_progress(k,.1)
		blast.get_node("BakedVfxDisplay").refresh()
		_active._time=1.0+float(k)*.06
		_active._update_field()
		air.enabled=false
		await _settle_fire()
		var before := view.get_texture().get_image()
		before.save_png(output.path_join("off-%s.png"%k))
		air.enabled=true
		await _settle_fire()
		var after := view.get_texture().get_image()
		after.save_png(output.path_join("on-%s.png"%k))
		var lost := 0
		var changed := 0
		for y in range(0,before.get_height(),4):
			for x in range(0,before.get_width(),4):
				var old := before.get_pixel(x,y).get_luminance()
				var new := after.get_pixel(x,y).get_luminance()
				if old>.08 and new<.001:lost+=1
				if absf(old-new)>.016:changed+=1
		print("HOT_FIRE_AIR_CHECK ",k," black=",lost," changed=",changed)
		if lost>18 or changed<3:ok=false
		var vectors: Image=air.field.get_texture().get_image()
		var min_x := 0.0
		var max_x := 0.0
		var heat := 0.0
		for y in vectors.get_height():
			for x in vectors.get_width():
				var c := vectors.get_pixel(x,y)
				if x>210:heat=maxf(heat,absf(c.r))
				else:
					min_x=minf(min_x,c.r)
					max_x=maxf(max_x,c.r)
		var sx := float(before.get_width())/view.get_visible_rect().size.x
		var check := Rect2i(Vector2i(Vector2(322,249)*sx),Vector2i(Vector2(29,2)*sx))
		var hud := before.get_region(check).get_data()==after.get_region(check).get_data()
		print("HOT_FIRE_RIPPLE ",k," wave=",air.waves," count=",air.count," source=",blast.global_position," frame=",blast.frame," size=",vectors.get_size()," min=",min_x," max=",max_x," heat=",heat," hud=",hud," bounds=",air.region)
		if k in [1,3,5] and (air.waves!=1 or min_x>-.2 or max_x<.2 or heat<.05 or not hud):ok=false
		if k==19 and air.waves!=0:ok=false
	var original: Dictionary=air.emitters.duplicate()
	air.emitters.clear()
	await _settle_fire()
	if air.quad.visible or air.copy.visible or air.field.render_target_update_mode!=SubViewport.UPDATE_DISABLED:ok=false
	air.emitters=original
	blast.set_frame_and_progress(3,.1)
	blast.global_position=focus+Vector2(-350,0)
	await _settle_fire()
	print("HOT_FIRE_RIPPLE_EDGE ",air.region," ",air.copy.rect)
	view.get_texture().get_image().save_png(output.path_join("edge.png"))
	if air.waves!=1 or air.region.position.x<0:ok=false
	blast.global_position=focus+Vector2(1200,0)
	await _settle_fire()
	if air.waves!=0:ok=false
	blast.global_position=focus
	for i in 250:air.emitters[-1-i]=air.emitters[blast.get_instance_id()]
	await _settle_fire()
	print("HOT_FIRE_RIPPLE_OVERLAP ",air.count)
	if air.count>192:ok=false
	if ok: print("HOT_FIRE_RIPPLE_PASS")
	quit()
