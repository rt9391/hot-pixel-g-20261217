extends SceneTree

const GRID := preload("runtime/PixelGrid.gd")
const SCALES := [1.0, 0.5, 0.33, 0.25, 0.14]
const LEGACY_HEADER := "../hot_pixel_full_mod/runtime/PixelGrid.gdshaderinc"


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var output := OS.get_cmdline_user_args()[0]
	var script: Script = get_script()
	var here := script.resource_path.get_base_dir()
	var legacy := FileAccess.get_file_as_string(here.path_join(LEGACY_HEADER))
	var updated := FileAccess.get_file_as_string(here.path_join("runtime/PixelGrid.gdshaderinc"))
	var target := SubViewport.new()
	target.size = Vector2i(1160, 656)
	target.size_2d_override = Vector2i(580, 328)
	target.size_2d_override_stretch = true
	target.transparent_bg = false
	target.disable_3d = true
	target.world_2d = World2D.new()
	target.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(target)
	var background := ColorRect.new()
	background.size = Vector2(580, 328)
	background.color = Color("#25231f")
	target.add_child(background)
	var checker := _checker_texture()
	var wall := load("res://FX/firewall/firewall.png") as Texture2D
	var arrow := load("res://Sprites/objects/arrow.png") as Texture2D
	var y_centers := [40.0, 122.0, 202.0, 284.0]
	for row in y_centers.size():
		var old := row % 2 == 0
		for i in SCALES.size():
			var center := Vector2(62.0 + 113.0 * i, y_centers[row])
			var item := Sprite2D.new()
			item.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			item.position = center
			item.scale = Vector2.ONE * SCALES[i]
			if row < 2:
				item.texture = checker
			else:
				item.texture = wall
				item.hframes = 13
				item.vframes = 2
				item.frame = 5
				item.scale *= 0.73
				item.rotation = -0.22
			item.material = _material(legacy if old else updated, old, Vector2(item.hframes, item.vframes))
			target.add_child(item)
			if row >= 2:
				var projectile := Sprite2D.new()
				projectile.texture = arrow
				projectile.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				projectile.rotation = 0.35
				projectile.position = center + Vector2(36.0, 16.0)
				projectile.scale = Vector2.ONE * SCALES[i]
				projectile.material = _material(legacy if old else updated, old, Vector2.ONE)
				target.add_child(projectile)
	for i in range(3):
		await process_frame
		await RenderingServer.frame_post_draw
	var image := target.get_texture().get_image()
	var ratios := []
	for i in SCALES.size():
		var x := roundi((62.0 + 113.0 * i) * 2.0)
		var radius := maxi(2, floori(41.0 * SCALES[i]))
		var before := _contrast(image, Vector2i(x, 80), radius)
		var after := _contrast(image, Vector2i(x, 244), radius)
		ratios.append(after / maxf(before, 0.0001))
	if absf(ratios[0] - 1.0) > 0.025 or absf(ratios[1] - 1.0) > 0.025 or ratios[3] >= 0.65 or ratios[4] >= 0.65:
		push_error("The reduced material detail does not meet the sampled contrast limits: %s" % [ratios])
		quit(2)
		return
	if image.save_png(output.path_join("minify-raw.png")) != OK:
		quit(3)
		return
	print("HOT_MINIFY_PASS scales=", SCALES, " contrast_ratio=", ratios)
	quit()


func _material(code: String, old: bool, frames: Vector2) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	var shader := Shader.new()
	var sample := ("COLOR = hot_pixel_tint * texture(TEXTURE, hot_pixel_sample(TEXTURE, UV));" if old
		else "COLOR = hot_pixel_tint * hot_pixel_color(TEXTURE, hot_pixel_footprint(TEXTURE, UV));")
	shader.code = ("shader_type canvas_item;\nrender_mode unshaded;\n" + code
		+ "\nvoid vertex() {\n" + GRID.BODY + "\n}\nvoid fragment() { " + sample + " }")
	material.shader = shader
	material.set_shader_parameter(&"hot_pixel_layout", Vector4(0.0, 0.0, 1.0 / frames.x, 1.0 / frames.y))
	return material


func _checker_texture() -> Texture2D:
	var pixels := Image.create_empty(56, 56, false, Image.FORMAT_RGBA8)
	for y in range(56):
		for x in range(56):
			pixels.set_pixel(x, y, Color("#ebc884") if (x + y) % 2 == 0 else Color("#55412b"))
	return ImageTexture.create_from_image(pixels)


func _contrast(image: Image, center: Vector2i, radius: int) -> float:
	var mean := 0.5 * (Color("#ebc884").get_luminance() + Color("#55412b").get_luminance())
	var squared := 0.0
	var count := 0
	for y in range(center.y - radius, center.y + radius + 1):
		for x in range(center.x - radius, center.x + radius + 1):
			var value := image.get_pixel(x, y).get_luminance()
			squared += (value - mean) * (value - mean)
			count += 1
	return sqrt(squared / float(count))
