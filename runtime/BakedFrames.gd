extends RefCounted

const ELEMENTAL := preload("ElementalFrames.gd")
const NATIVE_FRAMES := &"hot_unbaked_frames"
const BAKED_CELL := &"hot_baked_frame_cell"
const BOLT_SCENE := "res://GameElements/ExterminatorFire.tscn::"
const LINKED_MATERIAL := &"hot_unbaked_linked_material"
const VFX_CACHE_BYTES := 64 * 1024 * 1024
const MAX_ACTOR_CACHE_BYTES := 128 * 1024 * 1024
const MAX_ACTOR_READS := 32

static var _prepared := false
static var _library_directory: String
static var _resources: Dictionary = {}
static var _clips: Dictionary = {}
static var _actor_resources: Dictionary = {}
static var _low_frame_sets: Dictionary = {}
static var _actor_clips: Dictionary = {}
static var _pages: Dictionary = {}
static var _resident: Dictionary = {}
static var _page_bytes := 0
static var _page_cost: Dictionary = {}
static var page_misses := 0
static var load_usec := 0
static var _actor_pages: Dictionary = {}
static var _actor_cache_bytes := 0
static var _actor_reads: Dictionary = {}
static var _actor_failed_reads: Dictionary = {}
static var _actor_read_lock := Mutex.new()
static var _actor_images: Dictionary = {}


class DisplayTrack extends Node:
	var sprite: AnimatedSprite2D
	var presentation: SpriteFrames
	var clips: Dictionary = {}
	var current_cell: AtlasTexture
	var current_index := -1
	var last_key := -1
	var last_animation := &""
	var page_for: Callable
	var native_material: ShaderMaterial
	var map_uniform: StringName
	var source_map: Texture2D
	var current_map: Texture2D
	var source_surface: Texture2D
	var current_surface: Texture2D
	var source_layout := Vector4.ZERO
	var actor_track := false
	var controller_driven := false
	var bolt := false
	var cooling := false
	var pixel_track := false
	var original_frames: SpriteFrames
	var previous_frame: Texture2D
	var current_visible: ShaderMaterial
	var pose_animation: StringName
	var pose_frame := -1
	var pose_seconds := 0.0
	var pose_advancing := false
	var requested_clip := ""

	func _process(delta: float) -> void:
		refresh(delta)

	func refresh(delta := 0.0) -> void:
		if sprite.sprite_frames != presentation or not sprite.is_visible_in_tree() or not presentation.has_animation(sprite.animation):
			return
		if actor_track and not sprite.get_viewport().get_visible_rect().grow(96.0).has_point(sprite.get_global_transform_with_canvas().origin):
			_restore_bindings()
			return
		# A controller can hold the same key for many display frames.
		# Once the last interpolated sample is bound no later tick can advance it.
		if actor_track and current_cell != null and last_key == sprite.frame and last_animation == sprite.animation and current_visible == sprite.material and not sprite.is_playing() and pose_advancing and pose_seconds>0.0:
			return
		var clip: Dictionary = clips.get(str(sprite.animation), {})
		if clip.is_empty():
			pose_animation = &""
			pose_advancing = false
			_bind_map(source_map)
			if (actor_track or pixel_track) and current_cell != null:
				_restore_bindings()
			return
		if sprite.frame >= clip.indices.size():
			return
		var indices: Array = clip.indices[sprite.frame]
		var progress := sprite.frame_progress
		if bolt:
			# The projectile controller wraps its 31 integer keys before despawn.
			# Keep native timing and hit detection; only the displayed atlas continues.
			if pose_animation != sprite.animation:
				cooling = false
			elif pose_frame >= 27 and sprite.frame < 9:
				cooling = true
			if pose_animation != sprite.animation or pose_frame != sprite.frame:
				pose_seconds = 0.0
				pose_animation = sprite.animation
				pose_frame = sprite.frame
			else:
				pose_seconds += delta
			progress = maxf(progress,pose_seconds * original_frames.get_animation_speed(sprite.animation))
		elif controller_driven and not sprite.is_playing() and delta > 0.0:
			# Halls of Torment's actor controller sets integer keys directly.
			if pose_animation != sprite.animation or pose_frame != sprite.frame:
				pose_advancing = pose_animation == sprite.animation and pose_frame != sprite.frame
				pose_animation = sprite.animation
				pose_frame = sprite.frame
				pose_seconds = 0.0
			elif pose_advancing:
				pose_seconds += delta
				var key_speed := original_frames.get_animation_speed(pose_animation)
				var key_duration := original_frames.get_frame_duration(pose_animation, pose_frame)
				progress = maxf(progress, clampf(pose_seconds * key_speed / maxf(key_duration, 0.001), 0.0, 1.0))
		var sample := mini(floori(progress * indices.size()), indices.size() - 1)
		last_key = -1
		var index := int(indices[sample])
		if bolt and cooling:index = mini(61 + sprite.frame * 2 + sample,74)
		# Compact actor atlases only contain generated samples. The native
		# sprite, normal and material mask share the original atlas UVs.
		if actor_track and index == -1:
			_restore_bindings()
			if requested_clip != clip.pages[0]:
				requested_clip = clip.pages[0]
				for field in ["pages", "auxiliary_pages", "material_pages"]:
					if clip.has(field):
						page_for.call(clip[field][0], int(clip.upscale))
			return
		var cell := presentation.get_frame_texture(sprite.animation, sprite.frame) as AtlasTexture
		# A null frame is an authored pause and keeps its original timing.
		if cell == null:
			_restore_bindings()
			return
		var visible := sprite.material as ShaderMaterial
		if cell == current_cell and index == current_index and visible == current_visible:
			return
		var capacity := int(clip.capacity)
		var page_index := index / capacity
		var upscale := int(clip.upscale)
		var page := page_for.call(clip.pages[page_index], upscale) as ImageTexture
		var paired: Array = clip.get("auxiliary_pages", clip.get("emission_pages", []))
		var surfaces: Array = clip.get("material_pages", [])
		var auxiliary := page_for.call(paired[page_index], upscale) as Texture2D if not paired.is_empty() else null
		var surface := page_for.call(surfaces[page_index], upscale) as Texture2D if not surfaces.is_empty() else null
		if (page == null or (not paired.is_empty() and auxiliary == null)
				or (not surfaces.is_empty() and surface == null)):
			if current_cell != null and current_cell != cell:
				_restore_bindings()
			return
		var slot := index % capacity
		var columns := int(clip.columns)
		var size := Vector2i(clip.size[0], clip.size[1])
		var gutter := Vector2i.ONE * int(clip.gutter)
		if (actor_track or pixel_track) and cell != current_cell:
			_restore_previous()
			previous_frame = original_frames.get_frame_texture(sprite.animation, sprite.frame)
		cell.atlas = page
		cell.region = Rect2i(Vector2i(slot % columns, slot / columns) * (size + gutter * 2) + gutter, size)
		cell.set_meta(BAKED_CELL, int(cell.get_meta(BAKED_CELL, 0)) + 1)
		if actor_track:
			last_key = sprite.frame if sample == indices.size()-1 and not sprite.is_playing() else -1
			last_animation = sprite.animation
		current_index = index
		current_cell = cell
		if visible != current_visible:
			current_visible = visible
			current_map = null
			current_surface = null
		if native_material != null and auxiliary != null:
			_bind_map(auxiliary)
		if pixel_track:
			if surface != null:
				_bind_surface(surface)
			var atlas_size := page.get_size()
			var origin := cell.region.position / atlas_size
			var extent := cell.region.size / atlas_size
			_bind_layout(Vector4(origin.x, origin.y, extent.x, extent.y))
		sprite.queue_redraw()

	func _restore_bindings() -> void:
		if current_cell == null:
			return
		_restore_previous()
		_bind_map(source_map)
		_bind_surface(source_surface)
		_bind_layout(source_layout)

	func _restore_previous() -> void:
		if current_cell != null and previous_frame != null:
			if previous_frame is AtlasTexture:
				var original := previous_frame as AtlasTexture
				current_cell.atlas = original.atlas
				current_cell.region = original.region
			else:
				current_cell.atlas = previous_frame
				current_cell.region = Rect2(Vector2.ZERO, previous_frame.get_size())
			current_cell.set_meta(BAKED_CELL, int(current_cell.get_meta(BAKED_CELL, 0)) + 1)
			sprite.queue_redraw()
		current_cell = null
		current_index = -1

	func _bind_layout(layout: Vector4) -> void:
		var visible := sprite.material as ShaderMaterial
		if visible != null and visible.shader != null and visible.shader.get_meta(&"hot_pixel_bound", false):
			visible.set_shader_parameter(&"hot_pixel_layout", layout)

	func _bind_surface(texture: Texture2D) -> void:
		if texture == null or texture == current_surface:
			return
		current_surface = texture
		var visible := sprite.material as ShaderMaterial
		if visible != null:
			visible.set_shader_parameter(&"hot_material_mask", texture)

	func _bind_map(texture: Texture2D) -> void:
		if native_material == null or texture == null or texture == current_map:
			return
		current_map = texture
		native_material.set_shader_parameter(map_uniform, texture)
		var visible := sprite.material as ShaderMaterial
		if visible != null and visible != native_material:
			visible.set_shader_parameter(map_uniform, texture)


static func prepare(directory: String) -> bool:
	if _prepared:
		return true
	_library_directory = directory.path_join("baked/library")
	var library: Variant = JSON.parse_string(FileAccess.get_file_as_string(_library_directory.path_join("catalog.json")))
	if not library is Dictionary or library.get("resources", {}).is_empty() or library.get("clips", {}).is_empty():
		push_error("The batch VFX catalog is missing or invalid.")
		return false
	_resources = library.resources
	for key: String in _resources.keys():
		if key.begins_with("res://FX/lightning/"):
			_resources.erase(key)
	_clips = library.clips
	var actor_path := directory.path_join("actor_strides/catalog.json")
	if FileAccess.file_exists(actor_path):
		var actors: Variant = JSON.parse_string(FileAccess.get_file_as_string(actor_path))
		if not actors is Dictionary or actors.get("resources", {}).is_empty() or actors.get("clips", {}).is_empty():
			push_error("The actor stride catalog is invalid.")
			return false
		_actor_resources = actors.resources
		_low_frame_sets = actors.get("low_frame_sets", {})
		for id: String in actors.clips:
			var clip: Dictionary = actors.clips[id]
			for field: String in ["pages", "auxiliary_pages", "material_pages"]:
				var pages: Array = clip.get(field, [])
				for index in pages.size():
					pages[index] = directory.path_join("actor_strides").path_join(pages[index])
			_actor_clips[id] = clip
	# Decode the new large paired atlases before combat. Keep them outside the
	# streaming cache so rotating projectile directions cannot evict them.
	var start := Time.get_ticks_usec()
	for path: String in _resources:
		for animation: String in _resources[path]:
			var id: String = _resources[path][animation]
			var clip: Dictionary = _clips[id]
			if path.begins_with(BOLT_SCENE):
				clip.pages = ["exterminator/"+animation+".png"]
				clip.capacity = 75
			if not clip.get("flow_replacement",false) and not "ExterminatorFire.tscn" in path:
				continue
			for field in ["pages","auxiliary_pages","emission_pages","material_pages"]:
				for filename: String in clip.get(field,[]):
					if _resident.has(filename):
						continue
					var texture := _page(filename,int(clip.upscale))
					if texture == null:
						push_error("Could not load VFX texture " + filename)
						return false
					_resident[filename] = texture
					_pages.erase(filename)
					_page_bytes -= int(_page_cost.get(filename,0))
					_page_cost.erase(filename)
	print("HOT_VFX_READY pages=",_resident.size()," load_ms=",(Time.get_ticks_usec()-start)/1000.0)
	page_misses = 0
	load_usec = 0
	_prepared = true
	return true


static func low_frame_target(item: CanvasItem) -> bool:
	return item is AnimatedSprite2D and item.sprite_frames != null and _low_frame_sets.has(item.sprite_frames.resource_path)


static func apply(item: CanvasItem, actor := false) -> void:
	var sprite := item as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null or sprite.has_meta(NATIVE_FRAMES):
		return
	if not ELEMENTAL.apply(sprite):
		var record := _actor_record(sprite) if actor or low_frame_target(sprite) else {}
		_apply_batch(sprite, record)


static func has_dynamic_atlas(item: CanvasItem) -> bool:
	var sprite := item as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null:
		return false
	if _resources.has(sprite.sprite_frames.resource_path):
		return true
	return ELEMENTAL.is_target(sprite)


static func is_pixel_vfx_target(item: CanvasItem) -> bool:
	var sprite := item as AnimatedSprite2D
	return (sprite != null and sprite.sprite_frames != null and (ELEMENTAL.is_target(sprite)
		or (sprite.material is ShaderMaterial and _resources.has(sprite.sprite_frames.resource_path))))


static func isolate_linked_material(item: CanvasItem, actor := false) -> void:
	var sprite := item as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null or not sprite.material is ShaderMaterial or sprite.has_meta(LINKED_MATERIAL):
		return
	var record := _actor_record(sprite) if actor or low_frame_target(sprite) else {}
	var is_actor := not record.is_empty()
	var tracks: Dictionary = record.animations if is_actor else _resources.get(sprite.sprite_frames.resource_path, {})
	var library := _actor_clips if is_actor else _clips
	for id: String in tracks.values():
		var clip: Dictionary = library[id]
		if not clip.get("auxiliary_pages", clip.get("emission_pages", [])).is_empty():
			var uniform := StringName(clip.get("auxiliary_uniform", "emissive_texture"))
			var original := sprite.material as ShaderMaterial
			var map := original.get_shader_parameter(uniform) as Texture2D
			if map == null and original.shader != null:
				map = original.shader.get_default_texture_parameter(uniform)
			if map == null:
				continue
			var material := sprite.material.duplicate() as ShaderMaterial
			sprite.material = material
			sprite.set_meta(LINKED_MATERIAL, [material, uniform, map])
			return
	if is_actor or is_pixel_vfx_target(sprite):
		sprite.material = (sprite.material as ShaderMaterial).duplicate()


static func is_actor_target(item: CanvasItem) -> bool:
	return item is AnimatedSprite2D and not _actor_record(item).is_empty()


static func _actor_record(sprite: AnimatedSprite2D) -> Dictionary:
	if _actor_resources.is_empty() or sprite.sprite_frames == null or "shadow" in String(sprite.name).to_lower():
		return {}
	var native := sprite.get_meta(NATIVE_FRAMES, sprite.sprite_frames) as SpriteFrames
	var actual := ""
	if sprite.has_meta(NATIVE_FRAMES) and sprite.has_meta(LINKED_MATERIAL):
		var binding: Array = sprite.get_meta(LINKED_MATERIAL)
		if binding[1] == &"normal_map":
			actual = String(binding[2].resource_path)
	else:
		var material := sprite.material as ShaderMaterial
		if material != null and material.shader != null:
			var normal := material.get_shader_parameter(&"normal_map") as Texture2D
			if normal == null:
				normal = material.shader.get_default_texture_parameter(&"normal_map")
			if normal != null:
				actual = normal.resource_path
	if native.has_animation(sprite.animation) and sprite.frame < native.get_frame_count(sprite.animation):
		var record := _actor_atlas(native.get_frame_texture(sprite.animation, sprite.frame), actual)
		if not record.is_empty():
			return record
	for name: StringName in native.get_animation_names():
		if native.get_frame_count(name) > 0:
			var record := _actor_atlas(native.get_frame_texture(name, 0), actual)
			if not record.is_empty() and record.animations.has(name):
				return record
	return {}


static func stride_ids(sprite: AnimatedSprite2D) -> Dictionary:
	if sprite.has_meta(&"hot_stride_ids"):return sprite.get_meta(&"hot_stride_ids")
	if "shadow" in sprite.name.to_lower():return {}
	var native := sprite.get_meta(NATIVE_FRAMES,sprite.sprite_frames) as SpriteFrames
	if native == null:return {}
	if "/character_skins/" in native.resource_path:
		var skin := native.resource_path.get_file().get_basename().replace("_support","").replace("_basecolor","")
		for path: String in _actor_resources:
			if path.get_file().get_basename().replace("_basecolor","")==skin:
				return _actor_resources[path].animations
	for animation in native.get_animation_names():
		if native.get_frame_count(animation)==0:continue
		var frame := native.get_frame_texture(animation,0)
		while frame is AtlasTexture:frame = frame.atlas
		if frame != null and _actor_resources.has(frame.resource_path):
			return _actor_resources[frame.resource_path].animations
	return {}


static func _actor_atlas(frame: Texture2D, normal: String) -> Dictionary:
	while frame is AtlasTexture:
		frame = (frame as AtlasTexture).atlas
	if frame == null:
		return {}
	var primary: Dictionary = _actor_resources.get(frame.resource_path, {})
	if not primary.is_empty() and normal == String(primary.get("normal", "")):
		return primary
	return _actor_resources.get(frame.resource_path + "|" + normal, {})


static func _apply_batch(sprite: AnimatedSprite2D, record := {}) -> void:
	var source := sprite.sprite_frames
	var is_actor := not record.is_empty()
	var tracks: Dictionary = record.animations if is_actor else _resources.get(source.resource_path, {})
	if is_actor:sprite.set_meta(&"hot_stride_ids",tracks)
	var library := _actor_clips if is_actor else _clips
	if tracks.is_empty():
		return
	var presentation := source.duplicate() as SpriteFrames
	var playback := DisplayTrack.new()
	playback.name = &"BakedActorDisplay" if is_actor else &"BakedVfxDisplay"
	playback.actor_track = is_actor
	playback.bolt = source.resource_path.begins_with(BOLT_SCENE)
	playback.controller_driven = is_actor or source.resource_path == "res://Sprites/monster/raven/raven_basecolor.tres"
	if sprite.has_meta(LINKED_MATERIAL):
		var binding: Array = sprite.get_meta(LINKED_MATERIAL)
		playback.native_material = binding[0]
		playback.map_uniform = binding[1]
		playback.source_map = binding[2]
	var shaded := sprite.material as ShaderMaterial
	playback.pixel_track = shaded != null and shaded.shader != null and shaded.shader.get_meta(&"hot_pixel_bound", false)
	playback.original_frames = source if playback.controller_driven or playback.pixel_track or playback.bolt else null
	var packed_mask := shaded.get_shader_parameter(&"hot_material_mask") as Texture2D if shaded != null else null
	if playback.pixel_track:
		playback.source_surface = packed_mask
		var layout: Variant = shaded.get_shader_parameter(&"hot_pixel_layout")
		if layout is Vector4:
			playback.source_layout = layout
	for animation: String in tracks:
		if not source.has_animation(animation):
			continue
		var clip: Dictionary = library[tracks[animation]]
		if source.get_animation_speed(animation) >= 30.0 and not clip.get("flow_replacement",false):
			continue
		if source.get_frame_count(animation) != clip.indices.size():
			continue
		if not clip.get("auxiliary_pages", clip.get("emission_pages", [])).is_empty():
			if playback.native_material == null or playback.map_uniform != StringName(clip.get("auxiliary_uniform", "emissive_texture")):
				continue
			if packed_mask != null and packed_mask.get_size() != Vector2.ONE and clip.get("material_pages", []).is_empty():
				continue
		playback.clips[animation] = clip
		for frame_index in clip.indices.size():
			var frame := source.get_frame_texture(animation, frame_index)
			if frame == null:
				continue
			var slot := AtlasTexture.new()
			if frame is AtlasTexture:
				slot.atlas = frame.atlas
				slot.region = frame.region
				slot.margin = frame.margin
			else:
				slot.atlas = frame
				slot.region = Rect2(Vector2.ZERO, frame.get_size())
			slot.filter_clip = true
			presentation.set_frame(animation, frame_index, slot, source.get_frame_duration(animation, frame_index))
	if playback.clips.is_empty():
		playback.free()
		return
	var animation := sprite.animation
	var frame_index := sprite.frame
	var progress := sprite.frame_progress
	var playing := sprite.is_playing()
	var speed := sprite.get_playing_speed() / sprite.speed_scale if not is_zero_approx(sprite.speed_scale) else 1.0
	sprite.set_meta(NATIVE_FRAMES, source)
	sprite.sprite_frames = presentation
	sprite.animation = animation
	if playing:
		sprite.play(animation, speed)
	sprite.set_frame_and_progress(frame_index, progress)
	playback.sprite = sprite
	playback.presentation = presentation
	playback.page_for = _page
	playback.process_priority = 10 if playback.controller_driven else -20
	sprite.add_child(playback)
	if not is_actor:
		# Bind UV, colour and emission in the same frame as the native frame change,
		# even when playback advances after this node or the display runs above 60 Hz.
		sprite.frame_changed.connect(playback.refresh)
		sprite.animation_changed.connect(playback.refresh)
		sprite.visibility_changed.connect(playback.refresh)
	playback.refresh()


static func _page(filename: String, upscale: int) -> ImageTexture:
	if filename.is_absolute_path():
		return _actor_page(filename)
	if _resident.has(filename):
		return _resident[filename]
	var cached: ImageTexture = _pages.get(filename)
	if cached != null:
		_pages.erase(filename)
		_pages[filename] = cached
		return cached
	page_misses += 1
	var started := Time.get_ticks_usec()
	var image := Image.load_from_file(_library_directory.path_join(filename))
	if image == null:
		return null
	var page := ImageTexture.create_from_image(image)
	load_usec += Time.get_ticks_usec()-started
	if upscale > 1:
		page.set_size_override(image.get_size() / upscale)
	# Most VFX pages are small. Count physical bytes, not logical size overrides.
	var cost := image.get_data_size()
	while _page_bytes + cost > VFX_CACHE_BYTES and not _pages.is_empty():
		var oldest: String = _pages.keys()[0]
		_page_bytes -= int(_page_cost[oldest])
		_page_cost.erase(oldest)
		_pages.erase(oldest)
	if cost <= VFX_CACHE_BYTES:
		_page_cost[filename] = cost
		_page_bytes += cost
		_pages[filename] = page
	return page


static func _actor_page(path: String) -> ImageTexture:
	var cached: ImageTexture = _actor_pages.get(path)
	if cached != null:
		_actor_pages.erase(path)
		_actor_pages[path] = cached
		return cached
	_actor_read_lock.lock()
	var decoded := _actor_images.has(path)
	var image := _actor_images.get(path) as Image
	if decoded:
		_actor_images.erase(path)
	_actor_read_lock.unlock()
	if decoded:
		var task := int(_actor_reads.get(path, -1))
		if task >= 0:
			WorkerThreadPool.wait_for_task_completion(task)
		_actor_reads.erase(path)
		if image == null:
			_actor_failed_reads[path] = true
			return null
		var bytes := image.get_width() * image.get_height() * 4
		while _actor_cache_bytes + bytes > MAX_ACTOR_CACHE_BYTES and not _actor_pages.is_empty():
			var first: String = _actor_pages.keys()[0]
			var evicted: Texture2D = _actor_pages[first]
			_actor_cache_bytes -= evicted.get_width() * evicted.get_height() * 4
			_actor_pages.erase(first)
		var texture := ImageTexture.create_from_image(image)
		_actor_pages[path] = texture
		_actor_cache_bytes += bytes
		return texture
	if _actor_reads.size() >= MAX_ACTOR_READS:
		_actor_read_lock.lock()
		var completed := _actor_images.keys()
		_actor_read_lock.unlock()
		for stale: String in completed:
			if stale != path and _actor_reads.has(stale):
				WorkerThreadPool.wait_for_task_completion(_actor_reads[stale])
				_actor_reads.erase(stale)
				_actor_read_lock.lock()
				_actor_images.erase(stale)
				_actor_read_lock.unlock()
				break
	if not _actor_reads.has(path) and not _actor_failed_reads.has(path) and _actor_reads.size() < MAX_ACTOR_READS:
		_actor_reads[path] = WorkerThreadPool.add_task(_read_actor_image.bind(path))
	return null


static func _read_actor_image(path: String) -> void:
	var image := Image.load_from_file(path)
	_actor_read_lock.lock()
	_actor_images[path] = image
	_actor_read_lock.unlock()
