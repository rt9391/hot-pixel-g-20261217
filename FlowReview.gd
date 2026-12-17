extends "FireReview.gd"
func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(0.55).timeout
	var folder := str(OS.get_cmdline_user_args()[0])
	var view := world.get_viewport()
	var focus := view.get_camera_2d().get_screen_center_position()
	var hero := world.get_node("Swordsman") as Node2D
	var jet := _fixture(world,"res://GameElements/Abilities/AbilitiesSupportFiles/ab_DragonsBreath_StreamOfFire_Mover.tscn",focus)
	jet.call("attachToGameObject",hero,Vector2(9,-3),Vector2.RIGHT)
	jet.call("set_targetDirection",Vector2.RIGHT)
	await create_timer(.5).timeout
	var wall := _fixture(world,FIRE_WALL,focus+Vector2(-49,-7))
	var bolt := _fixture(world,"res://GameElements/ExterminatorFire.tscn",focus+Vector2(45,60))
	var sprite := bolt.get_node("RayMover/Sprite2D") as AnimatedSprite2D
	sprite.play("bolt_E")
	sprite.set_frame_and_progress(12,.5)
	await process_frame
	paused = true
	wall.get_node("WallMover").scale = Vector2(1.5,2.5)
	_sample_wall(wall.get_node("WallMover/Sprite2D"),1,5)
	await _settle_fire()
	var cell := sprite.sprite_frames.get_frame_texture(sprite.animation,sprite.frame) as AtlasTexture
	var mapped := cell != null and cell.has_meta(&"hot_baked_frame_cell")
	var clusters := 0
	for pair: Array in _active._streams.values():
		clusters += pair[1].light_clusters().size()
		var material:ShaderMaterial=pair[1].get_child(1).material
		print("HOT_FIRE_JET_GRID ",material.get_shader_parameter("hot_pixel_layout")," ",material.shader.code.contains("hot_pixel_footprint(hot_jet"))
	print("HOT_FIRE_FLOW mapped=",mapped," clusters=",clusters," sprite=",sprite.animation," frame=",sprite.frame," boltPos=",sprite.global_position-focus)
	view.get_texture().get_image().save_png(folder.path_join("field.png"))
	paused = false
	for n in [jet,bolt,wall]:
		n.queue_free()
	await create_timer(.3).timeout
	await _burn_review(world,folder)
	if mapped and clusters>0:
		print("HOT_FIRE_FLOW_PASS")
	quit()
