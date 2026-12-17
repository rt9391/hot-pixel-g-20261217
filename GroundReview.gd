extends "FireReview.gd"
const STAGE := "res://world2.tscn"
func _enter_viaduct() -> Node2D:
	var camp: Node
	for attempt in 480:
		camp = root.get_node_or_null("Overworld")
		if camp != null:
			break
		await process_frame
	if camp == null:
		return null
	await create_timer(0.85).timeout
	var selected := camp.get_node_or_null(CAMP_HERO)
	camp.switch_player_character(selected)
	var pool := root.find_child("WorldPool", true, false)
	var state := (load(STAGE) as PackedScene).get_state()
	for index in state.get_node_property_count(0):
		if state.get_node_property_name(0, index) == &"WorldIdentifier":
			pool.call("enterWorld", state.get_node_property_value(0, index), false)
			break
	for attempt in 150:
		await create_timer(0.1).timeout
		if is_instance_valid(_active) and _active.get_parent().scene_file_path == STAGE:
			await create_timer(0.8).timeout
			return _active.get_parent() as Node2D
	return null



func _verify_launch() -> void:
	var world := await _enter_viaduct()
	var view := world.get_viewport()
	var folder := str(OS.get_cmdline_user_args()[0])
	paused = true
	var camera:=view.get_camera_2d()
	camera.position_smoothing_enabled=false
	var index:=0
	var pillars:=0
	for c in _active._casters.values():
		if c.node is Sprite2D and "slatepillar" in str(c.node.name).to_lower():
			if pillars==0:print("HOT_FIRE_FOOT ",c.node.global_position," ",c.node.to_global(c.offset)," ",c.size)
			pillars+=1
	print("HOT_FIRE_PILLARS ",pillars)
	if pillars==0:
		_fail("missing slate casters")
		return
	_active.set_process(false)
	var sites := [Vector2(-215,38),Vector2(-156,574),Vector2(173,-206),Vector2(-544,-257),Vector2(-279,633)]
	if STAGE=="res://world.tscn":
		sites.clear()
		var tags:={}
		for node in world.find_children("*","Sprite2D",true,false):
			if node.texture==null or "/floor_patch_NW/" not in str(node.get_path()): continue
			var asset:String = node.texture.resource_path
			if tags.has(asset) or not ("/floorpanels/" in asset or "/walls/" in asset or "/rocks/" in asset or "/ground/" in asset):continue
			tags[asset]=true
			print("HOT_FIRE_SITE ",asset," ",node.global_position)
			sites.append(node.to_global(node.get_rect().get_center()))
			if sites.size()>=7:break
		if sites.is_empty():sites.append(camera.global_position)

	for pt:Vector2 in sites:
		camera.global_position=pt
		camera.force_update_scroll()
		_active._update_field()
		await _settle_fire()
		var lights:Array[Dictionary]=[{"position":pt+Vector2(32,0),"color":Color(1,.71,.44),"power":3.7,"radius":170.0}]
		var solids:Array[Dictionary] = _active._draw_height_mask()
		for pass_id in 2:
			if pass_id==1: solids.clear()
			_active._rc.stage_world(_active._bounds,lights,solids)
			await _settle_fire()
			var img:=view.get_texture().get_image()
			img.get_region(Rect2i(360,270,480,360)).save_png(folder.path_join("floor-%s-%d-%d.png"%[STAGE.get_file().get_basename(),index,pass_id]))
		index+=1
	var vase := _fixture(world,"res://GameElements/Breakables/VaseB.tscn",camera.global_position+Vector2(35,10))
	await process_frame
	var shape:=vase.get_node("StaticBody2D/CollisionShape2D") as CollisionShape2D
	for state in [false,true,false]:
		shape.disabled=state
		var found:=false
		for entry in _active._draw_height_mask():
			if entry.caster.node==shape:found=true
		print("HOT_FIRE_COLLIDER disabled=",state," stamps=",found)
		if state==found:
			_fail("stale collision mask")
			return
	print("HOT_FIRE_GROUND_PASS")
	quit()
