extends SceneTree

var records := {}
var failed: Array[String] = []
var sources: Array[String] = []

func _initialize() -> void:
	_scan.call_deferred()

func _collect(path: String) -> void:
	for folder in DirAccess.get_directories_at(path):
		if not folder.begins_with("."):
			_collect(path.path_join(folder))
	for file in DirAccess.get_files_at(path):
		var resource := file.trim_suffix(".remap")
		if resource.get_extension() in ["tscn","tres","scn","res"]:
			sources.append(path.path_join(resource))

func _scan() -> void:
	for pack in ["archives","bogsnbooks","supporter"]:
		ProjectSettings.load_resource_pack("D:/Games/Halls of Torment/dlcs/dlc_%s.pck" % pack, false)
	_collect("res://")
	var folder := OS.get_cmdline_user_args()[0]
	var count := 0
	for path in sources:
		var resource := load(path)
		if resource == null:
			failed.append(path)
		if resource is SpriteFrames:
			_record(resource)
		elif resource is PackedScene:
			var state := (resource as PackedScene).get_state()
			for i in state.get_node_count():
				for j in state.get_node_property_count(i):
					if state.get_node_property_name(i,j) == &"sprite_frames":
						var frames := state.get_node_property_value(i,j) as SpriteFrames
						if frames != null:
							_record(frames)
		count += 1
		if count % 500 == 0:
			print("SCAN ",count,"/",sources.size())
	FileAccess.open(folder.path_join("animations.json"),FileAccess.WRITE).store_string(JSON.stringify({"resources":records,"failed":failed}))
	print("HOT_FIRE_SCAN_PASS ",sources.size()," resources, ",records.size()," frame banks, ",failed.size()," load failures")
	quit()

func _record(frames: SpriteFrames) -> void:
	if records.has(frames.resource_path):
		return
	var clips := {}
	for name in frames.get_animation_names():
		var n := frames.get_frame_count(name)
		if n < 2:
			continue
		var atlas := frames.get_frame_texture(name,0)
		while atlas is AtlasTexture:
			atlas = atlas.atlas
		clips[name] = [frames.get_animation_speed(name),n,atlas.resource_path if atlas else ""]
	if not clips.is_empty():
		records[frames.resource_path] = clips
