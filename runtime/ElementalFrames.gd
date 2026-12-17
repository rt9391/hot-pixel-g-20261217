extends RefCounted

const ANIMATION := &"default"
const NATIVE_FRAMES := &"hot_unbaked_frames"
const GENERATION := &"hot_baked_frame_cell"
const SCENES := [
	"res://FX/fireball/fireball_small_purple.tscn",
	"res://FX/fireball/fireball_small_purple_basilisk.tscn",
	"res://FX/frostball_small.tscn",
]

static var _catalog: Dictionary = {}
static var _clips: Dictionary = {}


class Clip extends RefCounted:
	var color: ImageTexture
	var emission: ImageTexture
	var count: int
	var size: int
	var gutter: int
	var columns: int

	func region(index: int) -> Rect2:
		var stride := size + gutter * 2
		var offset := Vector2i(index % columns, index / columns) * stride + Vector2i.ONE * gutter
		return Rect2(Vector2(offset), Vector2.ONE * size)


class Playback extends Node:
	var sprite: AnimatedSprite2D
	var presentation: SpriteFrames
	var clip: Clip
	var key_offsets := PackedFloat32Array()
	var key_durations := PackedFloat32Array()
	var total_duration := 0.0
	var current_cell: AtlasTexture
	var current_sample := -1
	var current_material: ShaderMaterial

	func _process(_delta: float) -> void:
		refresh()

	func refresh() -> void:
		if sprite.sprite_frames != presentation or sprite.animation != ANIMATION or (current_material != null and not sprite.is_visible_in_tree()):
			return
		var material := sprite.material as ShaderMaterial
		var key := sprite.frame
		var elapsed := key_offsets[key] + key_durations[key] * sprite.frame_progress
		var sample := clampi(floori(clip.count * elapsed / total_duration), 0, clip.count - 1)
		var cell := presentation.get_frame_texture(ANIMATION, key) as AtlasTexture
		if sample == current_sample and cell == current_cell and material == current_material:
			return
		var region := clip.region(sample)
		if cell.region != region:
			cell.region = region
			cell.set_meta(GENERATION, int(cell.get_meta(GENERATION, 0)) + 1)
			sprite.queue_redraw()
		if material != null and material.shader != null and material.shader.has_meta(&"hot_authored_frame"):
			if material != current_material:
				material.set_shader_parameter(&"hot_elemental_emission", clip.emission)
				material.set_shader_parameter(&"hot_elemental_enabled", true)
			var texture_size := clip.color.get_size()
			var origin := region.position / texture_size
			var extent := region.size / texture_size
			material.set_shader_parameter(&"hot_pixel_layout", Vector4(origin.x, origin.y, extent.x, extent.y))
		current_cell = cell
		current_sample = sample
		current_material = material


static func is_target(sprite: AnimatedSprite2D) -> bool:
	return not _scene_for(sprite).is_empty()


static func apply(sprite: AnimatedSprite2D) -> bool:
	var scene := _scene_for(sprite)
	if scene.is_empty():
		return false
	if sprite.get_node_or_null(^"ElementalPlayback") != null:
		return true
	var source := sprite.sprite_frames
	var clip := _load_clip(scene)
	if clip == null:
		return false
	var keys := source.get_frame_count(ANIMATION)
	var first := source.get_frame_texture(ANIMATION, 0)
	if first == null or first.get_size() != Vector2.ONE * clip.size:
		return false

	var track := Playback.new()
	track.name = &"ElementalPlayback"
	track.process_priority = 20
	track.sprite = sprite
	track.clip = clip
	track.presentation = source.duplicate() as SpriteFrames
	for index in keys:
		var duration := source.get_frame_duration(ANIMATION, index)
		track.key_offsets.append(track.total_duration)
		track.key_durations.append(duration)
		track.total_duration += duration
	if track.total_duration <= 0.0:
		track.free()
		return false
	for index in keys:
		var cell := AtlasTexture.new()
		cell.atlas = clip.color
		cell.filter_clip = true
		var sample := floori(clip.count * track.key_offsets[index] / track.total_duration)
		cell.region = clip.region(sample)
		cell.set_meta(GENERATION, 0)
		track.presentation.set_frame(ANIMATION, index, cell, track.key_durations[index])

	var animation := sprite.animation
	var key := sprite.frame
	var progress := sprite.frame_progress
	var playing := sprite.is_playing()
	var playback_speed := sprite.get_playing_speed() / sprite.speed_scale if not is_zero_approx(sprite.speed_scale) else 1.0
	sprite.set_meta(NATIVE_FRAMES, source)
	sprite.sprite_frames = track.presentation
	sprite.animation = animation
	if playing:
		sprite.play(animation, playback_speed)
	sprite.set_frame_and_progress(key, progress)
	sprite.add_child(track)
	track.refresh()
	return true


static func _scene_for(sprite: AnimatedSprite2D) -> String:
	if (sprite == null or sprite.name != &"fire" or sprite.sprite_frames == null
			or not sprite.sprite_frames.has_animation(ANIMATION) or sprite.sprite_frames.get_frame_count(ANIMATION) != 26):
		return ""
	var owner := sprite.get_node_or_null(^"../../..")
	if owner != null and owner.scene_file_path in SCENES:
		return owner.scene_file_path
	return ""


static func _load_clip(scene: String) -> Clip:
	if _clips.has(scene):
		return _clips[scene]
	# The mod keeps generated textures outside the game's PCK.
	var script := new().get_script() as Script
	var directory := script.resource_path.get_base_dir().path_join("baked/elemental")
	if _catalog.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("catalog.json")))
		if not parsed is Dictionary:
			return null
		_catalog = parsed
	var entry: Dictionary = _catalog.clips.get(scene, {})
	if entry.is_empty():
		return null
	var color_image := Image.load_from_file(directory.path_join(entry.color))
	var emission_image := Image.load_from_file(directory.path_join(entry.emission))
	if color_image == null or emission_image == null or color_image.get_size() != emission_image.get_size():
		return null
	var clip := Clip.new()
	clip.size = int(_catalog.size)
	clip.gutter = int(_catalog.gutter)
	clip.columns = int(_catalog.columns)
	clip.count = int(entry.frames)
	clip.color = ImageTexture.create_from_image(color_image)
	clip.emission = ImageTexture.create_from_image(emission_image)
	var logical_size := color_image.get_size() / int(_catalog.upscale)
	clip.color.set_size_override(logical_size)
	clip.emission.set_size_override(logical_size)
	_clips[scene] = clip
	return clip
