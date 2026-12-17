extends RefCounted

const BODY := """
	vec2 hot_pixel_pose = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	hot_pixel_world = mat2(hot_pixel_space_axes.xy, hot_pixel_space_axes.zw) * hot_pixel_pose + hot_pixel_space_origin;
#ifdef HOT_PIXEL_RIM_ANCHOR
	hot_pixel_foot = mat2(hot_pixel_space_axes.xy, hot_pixel_space_axes.zw) * MODEL_MATRIX[3].xy + hot_pixel_space_origin;
#endif
	hot_pixel_tint = COLOR;
"""
const SAMPLE := """
	vec2 hot_pixel_raw_uv = UV;
	HotPixelFootprint hot_pixel = hot_pixel_footprint(TEXTURE, UV);
	vec2 hot_pixel_uv = hot_pixel.uv;
	vec4 hot_pixel_albedo = hot_pixel_color(TEXTURE, hot_pixel);
	COLOR = hot_pixel_tint * hot_pixel_albedo;
"""
# Godot 4.3 requires a separate sampler function when texture hints differ.
const DATA_SAMPLE := """
vec4 hot_pixel_data(sampler2D plane, sampler2D coverage, HotPixelFootprint footprint) {
	vec4 result = texture(plane, footprint.uv);
	if (footprint.blend > 0.0 && any(greaterThan(textureSize(plane, 0), ivec2(1)))) {
		vec4 sum = vec4(0.0);
		float alpha = 0.0;
		ivec2 taps = ivec2(greaterThan(footprint.spread, vec2(0.0)));
		for (int y = -taps.y; y <= taps.y; y++) {
			for (int x = -taps.x; x <= taps.x; x++) {
				vec2 uv = clamp(footprint.probe + vec2(float(x), float(y)) * footprint.spread, footprint.low, footprint.high);
				float weight = textureLod(coverage, uv, 0.0).a;
				sum += textureLod(plane, uv, 0.0) * weight;
				alpha += weight;
			}
		}
		if (alpha > 0.00001) {
			result = mix(result, sum / alpha, footprint.blend);
		}
	}
	return result;
}
"""
const SAFE_PROFILE := Vector4(0.0, 0.0, 1.0, 1.0)

var _frame_layouts: Dictionary = {}


func layout(item: CanvasItem, base: Texture2D) -> Vector4:
	if base == null or "shadow" in String(item.name).to_lower() or base is ViewportTexture:
		return Vector4.ZERO
	var texture_name := base.resource_path.to_lower()
	if "sphere_gradient" in texture_name or "shadow" in texture_name or "additive" in texture_name:
		return Vector4.ZERO
	if item is Sprite2D:
		var source := item.texture as Texture2D
		if source == null:
			return Vector4.ZERO
		if source is AtlasTexture:
			if source.atlas == null or source.atlas is AtlasTexture or item.region_enabled:
				return Vector4.ZERO
			return _profile(source.region, source.atlas.get_size(), Vector2(item.hframes, item.vframes))
		var region: Rect2 = item.region_rect if item.region_enabled else Rect2(Vector2.ZERO, source.get_size())
		return _profile(region, source.get_size(), Vector2(item.hframes, item.vframes))
	if item is AnimatedSprite2D and item.sprite_frames != null:
		var frames: SpriteFrames = item.sprite_frames
		if not _frame_layouts.has(frames):
			_frame_layouts[frames] = _animation_layout(frames)
		return _frame_layouts[frames]
	return Vector4.ZERO


func _animation_layout(frames: SpriteFrames) -> Vector4:
	var profile := Vector4.ZERO
	for animation: StringName in frames.get_animation_names():
		for frame_index in frames.get_frame_count(animation):
			var frame: Texture2D = frames.get_frame_texture(animation, frame_index)
			if frame == null:
				continue
			var current := SAFE_PROFILE
			if frame is AtlasTexture:
				var tile := frame as AtlasTexture
				if tile.atlas == null or tile.atlas is AtlasTexture or tile.region.size == Vector2.ZERO:
					return Vector4.ZERO
				var whole: Vector2 = tile.atlas.get_size()
				var cell_offset: Vector2 = tile.region.position.posmodv(tile.region.size)
				current = _profile(Rect2(cell_offset, tile.region.size), whole, Vector2.ONE)
			if profile != Vector4.ZERO and not profile.is_equal_approx(current):
				return Vector4.ZERO
			profile = current
	return profile


func _profile(region: Rect2, whole: Vector2, frames: Vector2) -> Vector4:
	if region.size.x < frames.x or region.size.y < frames.y or whole.x < 1.0 or whole.y < 1.0:
		return Vector4.ZERO
	var origin := region.position / whole
	var cell := region.size / whole / frames
	return Vector4(origin.x, origin.y, cell.x, cell.y)

# One world-space sampling policy for off-line fluid atlases and scene sprites.
static func flow_shader(code: String) -> Shader:
	var marker := code.find(";",code.find("render_mode")) + 1
	var directory := (new().get_script() as Script).resource_path.get_base_dir()
	var grid := FileAccess.get_file_as_string(directory.path_join("PixelGrid.gdshaderinc"))
	var shader := Shader.new()
	shader.code = code.insert(marker,"\n"+grid+"\n").replace("// FLOW_VERTEX",BODY).replace("// FLOW_SAMPLE", "gas = hot_pixel_color(TEXTURE,hot_pixel_footprint(TEXTURE,UV));")
	shader.set_meta(&"hot_pixel_bound",true)
	return shader
