extends "FireReview.gd"
func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(.5).timeout
	var torch := world.get_node(LIGHTS.CAVERN_KEY_TORCH) as AnimatedSprite2D
	print("HOT_FIRE_TORCH_GRID ",torch.material.get_shader_parameter("hot_pixel_layout")," ",torch.material.shader.get_meta("hot_pixel_bound",false))
	var folder := str(OS.get_cmdline_user_args()[0])
	var view := world.get_viewport()
	var focus := view.get_camera_2d().get_screen_center_position()
	print("HOT_FIRE_TORCH_BOUND ",torch.has_meta("flow_torch")," ",torch.sprite_frames.get_frame_texture(torch.animation,0).get_size())
	var fixtures := [
		["res://GameElements/EnvironmentalEffects/FirePatch.tscn",Vector2(-145,35),"idle",6],
		["res://GameElements/EnvironmentalEffects/FirePatch_Purple.tscn",Vector2(-73,35),"idle",5],
		["res://FX/explosion/explosion_1_ability.tscn",Vector2(72,20),"explode_S",7],
		["res://FX/fire/fire_column.tscn",Vector2(157,40),"burst",14],
		["res://GameElements/Breakables/Brazier.tscn",Vector2(0,72),"idle",0]]
	paused = true
	var count := 0
	var brazier: Sprite2D
	for row in fixtures:
		var owner := _fixture(world,row[0],focus+row[1])
		await process_frame
		var sprites := owner.find_children("*","AnimatedSprite2D",true,false)
		if owner is AnimatedSprite2D:
			sprites.append(owner)
		for sp in sprites:
			var sprite := sp as AnimatedSprite2D
			if sprite.sprite_frames == null: continue
			var track := sprite.get_node_or_null("BakedVfxDisplay")
			print("HOT_FIRE_FX ",row[0]," ",sprite.name," ",sprite.animation," ",track)
			if sprite.has_node("BrazierEmbers"):
				var flame := sprite.get_node("BrazierEmbers") as Sprite2D
				flame.call("_process",.2)
				brazier = flame
				print("HOT_FIRE_LOC ",flame.get_global_transform_with_canvas()," ",sprite.offset," ",sprite.modulate," ",flame.is_visible_in_tree()," ",flame.visibility_layer)
				print("HOT_FIRE_BRAZIER_GRID ",flame.material.get_shader_parameter("hot_pixel_layout"))
				print("HOT_FIRE_BRAZIER ",flame.visible," ",flame.texture.get_size())
				if flame.visible: count+=1
			if track != null and sprite.sprite_frames.has_animation(row[2]):
				sprite.play(row[2])
				sprite.set_frame_and_progress(row[3],.5)
				track.call("refresh")
				var cell := sprite.sprite_frames.get_frame_texture(sprite.animation,sprite.frame)
				if cell!=null and cell.has_meta("hot_baked_frame_cell"):count+=1
	await _settle_fire()
	view.get_texture().get_image().save_png(folder.path_join("second.png"))
	print("HOT_FIRE_COUNT ",count)
	brazier.hide()
	await _settle_fire()
	view.get_texture().get_image().save_png(folder.path_join("no-brazier.png"))
	var grenade := _fixture(world,"res://FX/explosion/explosion_grenade.tscn",focus+Vector2(0,-50))
	await process_frame
	var extra := grenade.find_children("*","AnimatedSprite2D",true,false)
	if grenade is AnimatedSprite2D: extra.append(grenade)
	for g in extra:
		print("HOT_FIRE_GRENADE ",g.name," ",g.has_node("BakedVfxDisplay"))
	var camera := view.get_camera_2d()
	camera.global_position = torch.global_position
	camera.reset_smoothing()
	camera.force_update_scroll()
	await _settle_fire()
	view.get_texture().get_image().save_png(folder.path_join("torch.png"))
	camera.global_position = focus
	camera.force_update_scroll()
	paused = false
	await _torch_review(torch)
	if count==5 and torch.has_meta("flow_torch") and torch.material.get_shader_parameter("hot_pixel_layout")==Vector4(0,0,1,1): print("HOT_FIRE_SECOND_PASS")
	quit()
