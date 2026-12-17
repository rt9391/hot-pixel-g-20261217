extends "GroundReview.gd"
var seen := {}
var effects := []
func _event(n: Node) -> void:
	var path := n.scene_file_path
	if path.is_empty():return
	if "FirePatch" in path or "explosion" in path or "fireball" in path or "Brazier" in path:
		seen[path]=seen.get(path,0)+1
		effects.append(weakref(n))
		print("HOT_FIRE_SPAWN ",path)
func _verify_launch() -> void:
	var world := await _enter_viaduct()
	await create_timer(.5).timeout
	var view := world.get_viewport()
	var focus := view.get_camera_2d().get_screen_center_position()
	var hero := world.get("Player") as Node2D
	var folder := str(OS.get_cmdline_user_args()[0])
	node_added.connect(_event)
	var lamp := _fixture(world,"res://GameElements/Breakables/Brazier.tscn",focus+Vector2(65,35))
	await process_frame
	var health := lamp.find_child("Health2",true,false)
	health.emit_signal("Killed",hero)
	var m := (load("res://GameElements/Abilities/AbilityModScenes/ab_Meteor_Strike_MeteorEmitter.tscn") as PackedScene).instantiate()
	hero.add_child(m)
	await process_frame
	m.call("initialize")
	m.call("set_active",false)
	for i in 5: m.call("fire_projectile",float(i),5.0,0.0)
	var valid := 0
	var bad := 0
	var kinds:={}
	var max_impacts := 0
	var active_frames := 0
	var pause_frames := 0
	var alignment := {"worst":0.0}
	var hp := hero.call("getChildNodeWithMethod", "get_health") as Node
	var initial := int(hp.call("get_health"))
	var hp_key := ""
	for prop in hp.get_property_list():
		if str(prop.name).to_lower() in ["health","_health","currenthealth","_currenthealth","_current_health","current_health"] and hp.get(prop.name)==initial:
			hp_key = str(prop.name)
	print("HOT_FIRE_TEST_HP ",hp_key," ",initial)
	var prev_size := Vector2.ZERO
	var last_bounds := Rect2()
	var max_delta := 0.0
	view.size_changed.connect(func():print("HOT_FIRE_SIZE_EVENT ",view.size," ",view.size_2d_override," root=",root.size," logical=",root.get_visible_rect()," frame=",Engine.get_process_frames()))
	print("HOT_FIRE_ROOT ",root.size," ",root.get_visible_rect()," start=",Engine.get_process_frames())
	var peak_contact := 0
	var peak_waves := 0
	var sizes := {}
	Input.action_press(&"right")
	for t in 760:
		if not is_instance_valid(hp) or not is_instance_valid(hero) or not is_instance_valid(m):
			_fail("impact test lost its player")
			return
		if not hp_key.is_empty() and hp.call("get_health")>0:hp.set(hp_key,initial)
		if t==95:Input.action_release(&"right")
		if t in [160,330,400,470,540] and not paused:
			for i in 5:m.call("fire_projectile",float(i),5.0,0.0)
		await process_frame
		await RenderingServer.frame_post_draw
		var center := view.get_canvas_transform().affine_inverse()*view.get_visible_rect().get_center()
		alignment.worst=maxf(alignment.worst,center.distance_to(view.get_camera_2d().get_screen_center_position()))
		if not paused:active_frames+=1
		else:
			pause_frames+=1
			if pause_frames%25==0:
				_select_trait()
		max_impacts=maxi(max_impacts,_active._blast_count)
		peak_waves=maxi(peak_waves,_active._air.waves)
		peak_contact=maxi(peak_contact,_active._rc.local_mask_count)
		if prev_size!=_active._rc.bounds.size:
			print("HOT_FIRE_RESIZE ",t," ",paused," ",_active._rc.bounds," ",_active._bounds," view=",view.size," logical=",view.get_visible_rect()," camera=",view.get_camera_2d().zoom," transform=",view.get_canvas_transform()," blasts=",_active._blast_count," center=",view.get_camera_2d().get_screen_center_position())
			prev_size=_active._rc.bounds.size
		sizes[_active._rc.bounds.size]=true
		if last_bounds.has_area():
			var delta_grid := last_bounds.position.distance_to(_active._rc.bounds.position)
			if delta_grid>40:
				print("HOT_FIRE_JUMP ",t," ",delta_grid," grid=",_active._rc.bounds.position," view=",view.get_visible_rect().size," cam=",view.get_camera_2d().get_screen_center_position()," xform=",view.get_canvas_transform().origin," hero=",hero.get_node("KinematicMover").global_position," blast=",_active._blast_count," pause=",paused)
			max_delta=maxf(max_delta, delta_grid)
		last_bounds=_active._rc.bounds
		for ref in effects:
			var obj: Node = ref.get_ref()
			if obj==null or not obj.is_inside_tree():continue
			var label:=obj.scene_file_path
			if not ("FirePatch" in label or "explosion" in label):continue
			var sp:=obj as AnimatedSprite2D if obj is AnimatedSprite2D else obj.find_child("Animation",true,false) as AnimatedSprite2D
			if sp==null or not sp.is_visible_in_tree():continue
			var track:=sp.get_node_or_null("BakedVfxDisplay")
			var cell:=sp.sprite_frames.get_frame_texture(sp.animation,sp.frame) as AtlasTexture
			if cell==null:continue
			if track==null or track.current_cell!=cell:
				bad+=1
				continue
			var clip: Dictionary=track.clips[sp.animation]
			if cell.atlas!=BAKED_FRAMES._resident[clip.pages[0]]:bad+=1
			if "explosion" in label and sp.material.get_shader_parameter("emissive_texture")!=BAKED_FRAMES._resident[clip.emission_pages[0]]:bad+=1
			valid+=1
			var group:=str(sp.animation)
			kinds[group]=kinds.get(group,0)+1
		if t in [5,20,35,50,65,85,108,145,180]:
			view.get_texture().get_image().save_png(folder.path_join("impact-%d.png"%t))
	print("HOT_FIRE_RESULT ",seen," valid=",valid," bad=",bad," kinds=",kinds)
	print("HOT_FIRE_HEALTH_END ",hp.call("get_health"))
	print("HOT_FIRE_IMPACTS max=",max_impacts," local=",peak_contact," waves=",peak_waves," active=",active_frames," worst_camera=",alignment.worst," max_delta=",max_delta," grids=",sizes)
	if peak_waves>0 and max_impacts>=5 and peak_contact>=max_impacts and sizes.size()==1 and alignment.worst<2 and max_delta<40 and bad==0 and valid>150 and kinds.has("explode_S") and kinds.has("start") and kinds.has("idle") and kinds.has("end"):print("HOT_FIRE_IMPACT_PASS")
	quit()

var _selections := []
func _select_trait() -> bool:
	for item in root.find_children("*", "Button", true, false):
		if not item.is_visible_in_tree() or item.disabled:
			continue
		var script := item.get_script() as Script
		if script != null and script.resource_path == "res://UI/TraitSelectionBtn.gd":
			var selected_trait: Resource = item.get("Trait")
			if selected_trait == null:
				continue
			print("HOT_FIRE_TRAIT ",selected_trait.get("Name"))
			_selections.append(str(selected_trait.get("Name")))
			item.pressed.emit()
			return true
	return false


