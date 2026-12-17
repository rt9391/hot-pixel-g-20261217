extends SceneTree
func _initialize():
	var scene = load("res://FX/frostball_small.tscn")
	var state = scene.get_state()
	for i in state.get_node_count():
		print("FROST ",state.get_node_path(i)," ",state.get_node_type(i)," ",state.get_node_instance(i))
		for j in state.get_node_property_count(i):
			var v = state.get_node_property_value(i,j)
			print("PROP ",state.get_node_property_name(i,j)," ",str(v).left(140)," ",v.resource_path if v is Resource else "")
			if v is ShaderMaterial:
				print(v.shader.code.left(900))
			if v is Shape2D:
				print("SHAPE ",v.get_rect())
	quit()
