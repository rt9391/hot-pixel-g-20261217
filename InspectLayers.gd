extends SceneTree
func _initialize():
	var output = {}
	for pack in ["archives","bogsnbooks","supporter"]:
		ProjectSettings.load_resource_pack("D:/Games/Halls of Torment/dlcs/dlc_%s.pck" % pack, false)
	_collect("res://")
	for source in sources:
		for dep in ResourceLoader.get_dependencies(source):
			if "frostball_small.tscn" in dep or "fireball_small_purple" in dep:
				print("USES ",source," ",dep)
				var caller=load(source).get_state()
				for m in caller.get_node_count():
					var info={}
					var linked=false
					if caller.get_node_instance(m)!=null and caller.get_node_instance(m).resource_path in dep:
						linked=true
					for k in caller.get_node_property_count(m):
						var val=caller.get_node_property_value(m,k)
						var strval=val.resource_path if val is Resource else str(val)
						if val is Array:
							for element in val:
								if element is PackedScene and element.resource_path in dep: linked=true
						if val is PackedScene and strval in dep: linked=true
						info[str(caller.get_node_property_name(m,k))]=strval.left(80)
					if linked or "Basilisk" in source and ("fireball" in str(caller.get_node_path(m)).to_lower() or "Bullet" in str(caller.get_node_path(m))):
						print("LINK ",caller.get_node_path(m)," ",JSON.stringify(info).left(650))


	for name in ["fireball/fireball_small_purple","fireball/fireball_small_purple_basilisk","frostball_small"]:
		var path = "res://FX/"+name+".tscn"
		var state = load(path).get_state()
		var nodes = {}
		for i in state.get_node_count():
			var rec = {"type":str(state.get_node_type(i))}
			for j in state.get_node_property_count(i):
				var v = state.get_node_property_value(i,j)
				var key = str(state.get_node_property_name(i,j))
				rec[key] = v.resource_path if v is Resource else str(v)
				if key=="SpawnedObjects":
					rec[key]=[]
					for target in v:
						rec[key].append(target.resource_path)
						var sub=target.get_state()
						print("LAND ",target.resource_path)
						for m in sub.get_node_count():
							print("NODE ",sub.get_node_path(m))
							for j2 in sub.get_node_property_count(m):
								var pv=sub.get_node_property_value(m,j2)
								if true:
									print("SUB ",sub.get_node_property_name(m,j2)," ",pv.resource_path if pv is Resource else pv)
									rec["impact_"+str(sub.get_node_property_name(m,j2))]=pv.resource_path if pv is Resource else str(pv)
				if v is SpriteFrames:
					var tex = v.get_frame_texture("default",0)
					rec["speed"] = v.get_animation_speed("default")
					rec["dimensions"] = str(tex.get_size())
					rec["frames"] = v.get_frame_count("default")
					while tex is AtlasTexture: tex=tex.atlas
					rec["atlas"] = tex.resource_path
				if v is ShaderMaterial:
					rec["blend_add"] = "blend_add" in v.shader.code
					for u in v.shader.get_shader_uniform_list():
						rec[str(u.name)]=str(v.get_shader_parameter(u.name))
			nodes[str(state.get_node_path(i))]=rec
		output[path]=nodes
	FileAccess.open(get_script().resource_path.get_base_dir()+"/volume5/layers.json",FileAccess.WRITE).store_string(JSON.stringify(output,"  "))
	quit()

var sources: Array[String] = []
func _collect(path: String) -> void:
	for folder in DirAccess.get_directories_at(path):
		if not folder.begins_with("."):
			_collect(path.path_join(folder))
	for file in DirAccess.get_files_at(path):
		var resource := file.trim_suffix(".remap")
		if resource.get_extension() in ["tscn","tres","scn","res"]:
			sources.append(path.path_join(resource))

