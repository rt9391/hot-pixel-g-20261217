extends "PixelReview.gd"

func _search(path: String) -> Array[String]:
	var results: Array[String] = []
	for folder in DirAccess.get_directories_at(path):
		if not folder.begins_with("."):
			results.append_array(_search(path.path_join(folder)))
	for file in DirAccess.get_files_at(path):
		var name := file.trim_suffix(".remap")
		if "raven" in name.to_lower() and name.ends_with(".tscn"):
			results.append(path.path_join(name))
	return results

func _verify_launch() -> void:
	var world := await _enter_hall()
	var focus := world.get_viewport().get_camera_2d().get_screen_center_position()
	var paths := _search("res://GameElements")
	print("HOT_FIRE_PATHS ",paths)
	for path in paths:
		var node := _fixture(world,path,focus)
		node.process_mode = Node.PROCESS_MODE_DISABLED
		await _draw_pair()
		for sprite: AnimatedSprite2D in node.find_children("*","AnimatedSprite2D",true,false):
			var track := sprite.get_node_or_null("BakedVfxDisplay")
			print("HOT_FIRE_RAVEN ",sprite,track,sprite.sprite_frames.resource_path, sprite.is_playing())
			if track == null or not track.clips.has("idle_E"):
				continue
			sprite.play("idle_E")
			var samples := {}
			for phase in [0.1,0.35,0.6,0.9]:
				sprite.set_frame_and_progress(0,phase)
				track.refresh()
				samples[track.current_index] = true
			print("HOT_FIRE_RAVEN_SAMPLES ",samples)
			if samples.size() == 2 and sprite.sprite_frames.get_animation_speed("idle_E") == 2:
				sprite.pause()
				for key in [6,0]:
					sprite.set_frame_and_progress(key,0.0)
					track.refresh(0.01)
				var start: int = track.current_index
				for tick in 16:
					track.refresh(1.0 / 60.0)
				if track.current_index == start or sprite.frame != 0:
					_fail("Controller did not display raven midpoint")
					return
				print("HOT_FIRE_RAVEN_PASS")
				quit()
				return
		node.queue_free()
	_fail("No validated raven idle")
