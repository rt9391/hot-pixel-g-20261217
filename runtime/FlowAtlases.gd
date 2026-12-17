extends RefCounted
static var cache := {}
static func page(key: String) -> Texture2D:
	if not cache.has(key):
		var script := new().get_script() as Script
		var path := script.resource_path.get_base_dir().path_join("flow/" + key + ".png")
		cache[key] = ImageTexture.create_from_image(Image.load_from_file(path))
	return cache[key]

static func torch(sprite: AnimatedSprite2D) -> void:
	var original := sprite.sprite_frames
	if original == null or not original.has_animation(&"torchfire") or original.get_frame_count(&"torchfire") != 51:
		return
	var first := original.get_frame_texture(&"torchfire",0) as AtlasTexture
	if first == null or first.atlas == null or first.atlas.resource_path != "res://Environments/OverWorld/torch_fire.png":
		return
	var key := str(first.get_size()) + "@torch"
	if not cache.has(key):
		var frames := original.duplicate() as SpriteFrames
		var sheet := Image.load_from_file((new().get_script() as Script).resource_path.get_base_dir().path_join("flow/torch.png"))
		for i in 51:
			var j := roundi(float(i)*78.0/51.0)
			var tex := ImageTexture.create_from_image(sheet.get_region(Rect2i((j%13)*128,(j/13)*128,128,128)))
			tex.set_size_override(original.get_frame_texture(&"torchfire",i).get_size())
			frames.set_frame(&"torchfire",i,tex,original.get_frame_duration(&"torchfire",i))
		cache[key] = frames
	var index := sprite.frame
	var progress := sprite.frame_progress
	var playing := sprite.is_playing()
	sprite.sprite_frames = cache[key]
	if playing:
		sprite.play(&"torchfire")
	sprite.set_frame_and_progress(index,progress)
	sprite.set_meta(&"flow_torch",true)
