extends Sprite2D

static var atlas: ImageTexture
static var shared_shader: Shader
var clock := 0.0
var source: AnimatedSprite2D

static func attach(item: AnimatedSprite2D, directory: String) -> void:
	if item.name != &"CollectableSprite" or item.has_node("BrazierEmbers"):
		return
	var holder := item.get_node_or_null("../..")
	if holder == null or holder.scene_file_path != "res://GameElements/Breakables/Brazier.tscn":
		return
	if atlas == null:
		var image := Image.load_from_file(directory.path_join("baked/elemental/brazier.png"))
		if image == null:
			return
		atlas = ImageTexture.create_from_image(image)

	var flame := new()
	flame.name = &"BrazierEmbers"
	flame.source = item
	flame.texture = atlas
	flame.hframes = 20
	flame.visibility_layer = item.visibility_layer
	flame.z_index = 2
	flame.position = Vector2(0, -19)
	flame.scale = Vector2.ONE * (1.0 / 3.0)
	flame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var blend := ShaderMaterial.new()
	if shared_shader == null:
		shared_shader = preload("PixelGrid.gd").flow_shader("""
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;
global uniform bool hot_world_hdr;
void vertex(){
	// FLOW_VERTEX
}
void fragment(){
	vec4 gas;
	// FLOW_SAMPLE
	COLOR = vec4(gas.rgb*gas.a*(hot_world_hdr ? vec3(3.15,2.15,1.32) : vec3(1.32,1.02,.82)),0.);
}
""")
	blend.shader = shared_shader
	blend.set_shader_parameter("hot_pixel_layout",Vector4(0,0,.05,1))
	flame.material = blend
	item.add_child(flame)
	flame._process(0.0)

func _process(delta: float) -> void:
	visible = String(source.animation).begins_with("idle") and source.sprite_frames.get_frame_count(source.animation) == 5
	if visible:
		# Breakables often hold an idle pose. Animate the embers independently.
		clock = fmod(clock + delta * 15.0, 20.0)
		frame = int(clock)
