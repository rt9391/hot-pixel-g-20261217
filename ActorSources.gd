extends SceneTree

var _movement := RegEx.create_from_string("^(walk|run|move|fly|gallop|stride|swim|crawl)(_|$)")

func _initialize() -> void:
	inspect.call_deferred()

func inspect() -> void:
	var args := OS.get_cmdline_user_args()
	for pack in ["archives", "bogsnbooks", "supporter"]:
		ProjectSettings.load_resource_pack("D:/Games/Halls of Torment/dlcs/dlc_%s.pck" % pack, false)
	var requests: Array = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var records := {}
	var rejected := {}
	for path: String in requests:
		var scene := load(path) as PackedScene
		if scene == null:
			rejected[path] = "scene load failed"
			continue
		var actor := scene.instantiate()
		var nodes := actor.find_children("*", "AnimatedSprite2D", true, false)
		for sprite: AnimatedSprite2D in nodes:
			if sprite.sprite_frames == null or "shadow" in String(sprite.name).to_lower():
				continue
			var result := _record(sprite)
			if result.is_empty():
				continue
			var key := path + "::" + str(actor.get_path_to(sprite))
			if result.has("reject"):
				rejected[key] = result.reject
				continue
			result["scene"] = path
			result["node"] = str(actor.get_path_to(sprite))
			var source := String(result.source)
			if not records.has(source):
				records[source] = result
				continue
			var known: Dictionary = records[source]
			if known.normal != result.normal:
				var variant := source + "|" + String(result.normal)
				result["resource_key"] = variant
				if not records.has(variant):
					records[variant] = result
				continue
			for animation: String in result.animations:
				if not known.animations.has(animation):
					known.animations[animation] = result.animations[animation]
				elif known.animations[animation] != result.animations[animation]:
					rejected[key] = "same atlas and animation name mapped to different frames"
		actor.free()
	var out := FileAccess.open(args[1], FileAccess.WRITE)
	out.store_string(JSON.stringify({"actors": records, "rejected": rejected, "scenes": requests.size()}))
	out.close()
	print("HOT_ACTOR_CATALOG scenes=", requests.size(), " atlases=", records.size(), " rejected=", rejected.size())
	quit()

func _record(sprite: AnimatedSprite2D) -> Dictionary:
	var frames := sprite.sprite_frames
	var source: Texture2D
	var selected := {}
	for animation: StringName in frames.get_animation_names():
		if _movement.search(String(animation).to_lower()) == null or not frames.get_animation_loop(animation):
			continue
		var count := frames.get_frame_count(animation)
		if count < 2:
			continue
		var rects: Array = []
		for index in count:
			var tile := frames.get_frame_texture(animation, index) as AtlasTexture
			if tile == null or tile.atlas == null or tile.atlas is AtlasTexture or tile.margin != Rect2():
				return {"reject": "non-grid atlas or trimmed frames"}
			if source != null and source != tile.atlas:
				return {"reject": "multiple source atlases"}
			source = tile.atlas
			var box := Rect2i(tile.region)
			rects.append([box.position.x, box.position.y, box.size.x, box.size.y])
		selected[String(animation)] = rects
	if selected.is_empty() or source == null or source.resource_path.is_empty():
		return {}
	var material := sprite.material as ShaderMaterial
	var normal_path := ""
	if material != null and material.shader != null:
		for data: Dictionary in material.shader.get_shader_uniform_list():
			if int(data.get("type", TYPE_NIL)) != TYPE_OBJECT:
				continue
			var name := StringName(data.name)
			var texture := material.get_shader_parameter(name) as Texture2D
			if texture == null:
				texture = material.shader.get_default_texture_parameter(name)
			if texture == null:
				continue
			if name != &"normal_map":
				return {"reject": "additional linked texture " + String(name)}
			if texture.resource_path.is_empty():
				return {"reject": "normal texture is a runtime resource"}
			if texture.get_size() != source.get_size():
				var direct := RegEx.create_from_string("texture\\s*\\(\\s*normal_map\\s*,\\s*UV\\s*\\)")
				if direct.search(material.shader.code) == null:
					return {"reject": "normal atlas uses custom coordinates at another resolution"}
			normal_path = texture.resource_path
	return {"source": source.resource_path, "normal": normal_path, "frames": frames.resource_path, "animations": selected}
