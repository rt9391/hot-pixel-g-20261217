extends Node

const SPLAT := preload("RadianceSplat.gdshader")
const MASKS := preload("RadianceMasks.gd")
const MASK_RESOLVE := preload("RadianceMaskResolve.gdshader")
const LOCAL_LIGHT := preload("RadianceLocalLight.gdshader")
const SIZE := Vector2i(224, 192)
const SHAPE_SAMPLING := 8
const CASCADE_ATLAS := SIZE
const BOUNCE_ATLAS := SIZE / 2
const LEVELS := 4
const DEFAULT_REACH := 3.0
const DISTANCE_FALLOFF := 0.027
const PLAYER_FILL_LAYER := 2
const WAVE_LIGHT_DISTANCE := 38.0

# Child viewports rasterize first. Run the compute list here, before the
# world canvases sample it, without asking the main device to sync.
class WorldSolve extends CompositorEffect:
	var pending: Callable

	func _init() -> void:
		effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_OPAQUE

	func stage(job: Callable) -> void:
		pending = job

	func _render_callback(_kind: int, _data: RenderData) -> void:
		if pending.is_valid():
			pending.call()
			pending = Callable()

var _solve_view: SubViewport
var _world_solve: WorldSolve
var output := Texture2DRD.new()
var floor_sources := {}
var floor_proxies := {}
var floor_view: SubViewport
var floor_output := Texture2DRD.new()
var _floor := RID()
var floor_enabled := true
var direct := Texture2DRD.new()
var directional := Texture2DRD.new()
var key_moments := Texture2DRD.new()
var fire_reflection := Texture2DRD.new()
var _fire_reflection := RID()
var ledge_view: SubViewport
var ledge_height := 0.
var active := false
var bounce_enabled := true
var wall_emission_projection := true
var profile_gpu := false
var publish_world_field := true
var light_reach := DEFAULT_REACH
var gaze: Dictionary = {}
var emitter_count := 0
var shadow_sources: Array[Dictionary] = []
var mask_count := 0
var blocker_count := 0
var character_blocker_count := 0
var raster_cpu_ms := 0.0
var emission_view: SubViewport
var _area_view: SubViewport
var _area_resolve: TextureRect
var _shape_view: SubViewport
var bloom_source_view: SubViewport
var wall_view: SubViewport
var local_view: SubViewport
var local_mask_view: SubViewport
var local_mask_count := 0
var _stroke_resolve: TextureRect
var _local_material: ShaderMaterial
var bounds := Rect2()
var moment_view: SubViewport
var _moments: MultiMesh
var _emitter_batch: MultiMesh
var _player_fill_batch: MultiMesh
var _fire_glow_batch: MultiMesh
var _character_batch: MultiMesh
var _wall_batch: MultiMesh
var _masks := MASKS.new()
var _prepared := false
var _has_reflectors := false
var _grid_origin := Vector2i.ZERO
var _code: String

var _rd: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _sampler := RID()
var _textures: Array[RID] = []
var _sets: Dictionary = {}
var _seed: Array[RID] = []
var _cascades: Array[RID] = []
var _bounce_cascades: Array[RID] = []
var _bounce_current := RID()
var _bounce_history: Array[RID] = []
var _history_slot := 0
var _history_epoch := 0
var _last_history_epoch := -1
var _last_history_grid := Vector2i.ZERO
var _last_history_size := Vector2.ZERO
var _last_history_usec := 0
var _last_history_falloff := 0.0
var _last_history_projection := false
var _direct := RID()
var _direct_tiles := RID()
var _key_moments := RID()
var _projected_emission := RID()
var _reflected := RID()
var _output := RID()
var _empty := RID()
var _bound_inputs: Array[RID] = []
var _solve_emission := RID()
var _push_constants := PackedByteArray()
var camp := false
var battle := false
var _before_gaze := RID()
var hull_frame := PackedByteArray()
var _hull_buffer := RID()
var _fire_tiles := RID()
var _other_tiles := RID()
var _lamp_owners := RID()
var _lamp_parent := RID()


func _ready() -> void:
	# Match RadianceCascades.comp's 425-cell fifth interval and the 128-cell JFA start.
	assert((Vector2(SIZE) + Vector2(15.0, 15.0)).length() < 425.0)
	assert(SIZE.x % 16 == 0 and SIZE.y % 16 == 0 and maxi(SIZE.x, SIZE.y) <= 256)
	assert(BOUNCE_ATLAS.x % 16 == 0 and BOUNCE_ATLAS.y % 16 == 0)
	var path: String = get_script().resource_path.get_base_dir().path_join("RadianceCascades.comp")
	_code = FileAccess.get_file_as_string(path)
	if camp:
		var hull_code := FileAccess.get_file_as_string(path.get_base_dir().path_join("CampHulls.glslinc"))
		if battle:hull_code = "#define BATTLE_VOLUME\n"+hull_code
		_code = _code.replace("// CAMP_HULLS",hull_code)
	var inputs: Node = self
	if publish_world_field:
		_world_solve = WorldSolve.new()
		_solve_view = SubViewport.new()
		_solve_view.name = "RadianceSolve"
		_solve_view.size = Vector2i(16,16)
		_solve_view.world_2d = World2D.new()
		_solve_view.own_world_3d = true
		_solve_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var camera := Camera3D.new()
		camera.compositor = Compositor.new()
		camera.compositor.compositor_effects = [_world_solve]
		_solve_view.add_child(camera)
		add_child(_solve_view)
		camera.make_current()
		inputs = _solve_view
	else:
		RenderingServer.frame_post_draw.connect(_submit_frame)
	emission_view = _viewport("RadianceEmission", inputs)
	_shape_view = _viewport("RadianceShapeSamples", emission_view)
	_shape_view.size = SIZE * SHAPE_SAMPLING
	_shape_view.size_2d_override = SIZE
	_shape_view.size_2d_override_stretch = true
	var resolve := TextureRect.new()
	resolve.texture = _shape_view.get_texture()
	resolve.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	resolve.size = Vector2(SIZE)
	resolve.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	resolve.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var resolve_material := ShaderMaterial.new()
	resolve_material.shader = MASK_RESOLVE
	resolve_material.set_shader_parameter(&"sample_pairs", SHAPE_SAMPLING / 2)
	resolve.material = resolve_material
	emission_view.add_child(resolve)
	wall_view = _viewport("RadianceWalls", emission_view)
	if battle:
		ledge_view = _viewport("LowStone", inputs)
	# Rasterize the occluded aura once. The cascade gets the diffuse share,
	# while the direct resolve samples its original narrow cores.
	_area_view = _viewport("RadianceArea", emission_view)
	_area_resolve = TextureRect.new()
	_area_resolve.texture = _area_view.get_texture()
	_area_resolve.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_area_resolve.size = Vector2(SIZE)
	_area_resolve.visibility_layer = PLAYER_FILL_LAYER
	_area_resolve.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var area_material := ShaderMaterial.new()
	area_material.shader = MASK_RESOLVE
	area_material.set_shader_parameter(&"sample_pairs", 1)
	area_material.set_shader_parameter(&"energy_scale", 0.36)
	_area_resolve.material = area_material
	_area_resolve.hide()
	emission_view.add_child(_area_resolve)
	local_view = _viewport("RadianceWeaponLight", inputs)
	local_mask_view = _viewport("RadianceWeaponMasks", emission_view)
	local_mask_view.size = SIZE * 4
	local_mask_view.size_2d_override = SIZE
	local_mask_view.size_2d_override_stretch = true
	# Resolve the same animated mask once for the whole batch, before the
	# cascade solve. Retain high-frequency contact light at reduced gain.
	_stroke_resolve = TextureRect.new()
	_stroke_resolve.texture = local_mask_view.get_texture()
	_stroke_resolve.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_stroke_resolve.size = Vector2(SIZE)
	_stroke_resolve.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_stroke_resolve.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stroke_material := ShaderMaterial.new()
	stroke_material.shader = MASK_RESOLVE
	stroke_material.set_shader_parameter(&"sample_pairs", 2)
	stroke_material.set_shader_parameter(&"energy_scale", 0.036)
	_stroke_resolve.material = stroke_material
	_stroke_resolve.hide()
	emission_view.add_child(_stroke_resolve)
	var spread := TextureRect.new()
	spread.texture = local_mask_view.get_texture()
	spread.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	spread.size = Vector2(SIZE)
	spread.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_local_material = ShaderMaterial.new()
	_local_material.shader = LOCAL_LIGHT
	_local_material.set_shader_parameter(&"walls", wall_view.get_texture())
	spread.material = _local_material
	local_view.add_child(spread)
	if publish_world_field:
		floor_view = _viewport("FloorAlbedo", inputs)
		moment_view = _viewport("LightMoments", inputs)
		moment_view.size = SIZE * Vector2i(2,4 if battle else 2)
		_moments = _new_batch(moment_view, null, 1, preload("LightMoment.gdshader"))
	_emitter_batch = _new_batch(emission_view, wall_view.get_texture())
	_player_fill_batch = _new_batch(emission_view, wall_view.get_texture(), PLAYER_FILL_LAYER)
	_fire_glow_batch = _new_batch(emission_view, wall_view.get_texture(), 1, SPLAT, true)
	_character_batch = _new_batch(wall_view)
	_wall_batch = _new_batch(wall_view)
	RenderingServer.call_on_render_thread(_initialize)


func add_bloom_source() -> ViewportTexture:
	bloom_source_view = _viewport("RadianceVisibleEmission", _solve_view)
	# Use the GI draw list with the player fill layer culled.
	bloom_source_view.world_2d = emission_view.world_2d
	bloom_source_view.canvas_cull_mask = 1
	return bloom_source_view.get_texture()


func set_active(enabled: bool) -> void:
	if enabled != active:
		_history_epoch += 1
	active = enabled
	_prepared = false
	var update := SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if publish_world_field:_solve_view.render_target_update_mode = update
	if floor_view != null:floor_view.render_target_update_mode = update
	if moment_view != null:moment_view.render_target_update_mode = update
	emission_view.render_target_update_mode = update
	_shape_view.render_target_update_mode = update
	wall_view.render_target_update_mode = update
	if battle:ledge_view.render_target_update_mode = update
	if bloom_source_view != null:
		bloom_source_view.render_target_update_mode = update
	if not active:
		_area_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_area_resolve.hide()
	if not active and publish_world_field:
		RenderingServer.global_shader_parameter_set(&"hot_rc_bounds", Vector4.ZERO)
		RenderingServer.global_shader_parameter_set(&"hot_rc_has_local_light", false)
		local_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		local_mask_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		local_mask_count = 0
		_stroke_resolve.hide()


func _sync_floor(to_field: Transform2D) -> void:
	floor_view.canvas_transform = to_field
	for id in floor_proxies.keys():
		if not floor_sources.has(id):
			floor_proxies[id].queue_free()
			floor_proxies.erase(id)
	for id in floor_sources:
		var item = floor_sources[id]
		if not is_instance_valid(item) or not (item is Sprite2D or item is TileMap or item is TileMapLayer):continue
		if not floor_proxies.has(id):
			var proxy := preload("FloorAlbedo.gd").new()
			proxy.setup(item)
			floor_view.add_child(proxy)
			floor_proxies[id] = proxy
		floor_proxies[id].sync()


func stage_world(world_rect: Rect2, emitters: Array[Dictionary], solids: Array[Dictionary]) -> void:
	var silhouettes: Array[Dictionary] = []
	stage(world_rect, emitters, solids, silhouettes, Transform2D.IDENTITY, true)


func splat_radius(radius: float) -> float:
	return 0.5 * clampf(radius * 0.115, 10.0, 21.0) * light_reach


func stage(world_rect: Rect2, emitters: Array[Dictionary], solids: Array[Dictionary],
		silhouettes: Array[Dictionary] = [], canvas_to_space := Transform2D.IDENTITY, world_probes := false) -> void:
	if not active:
		return
	var start := Time.get_ticks_usec()
	var cell := maxf(world_rect.size.x / SIZE.x, world_rect.size.y / SIZE.y)
	# A fixed cell scale prevents subpixel zoom noise in the distance field.
	cell = ceilf(cell * 4.0) * 0.25
	var grid_origin := Vector2i((world_rect.position / cell).floor())
	var origin := Vector2(grid_origin) * cell
	_grid_origin = grid_origin if world_probes else Vector2i.ZERO
	bounds = Rect2(origin, Vector2(SIZE) * cell)
	var to_field := Transform2D(Vector2.RIGHT / cell, Vector2.DOWN / cell, -origin / cell)
	if floor_view != null:_sync_floor(to_field)
	var mask_to_field := to_field * canvas_to_space
	_masks.begin(emitters)
	var keys := 0
	if moment_view != null:
		_reserve(_moments,emitters.size()*(8 if battle else 4))
		RenderingServer.global_shader_parameter_set(&"hot_key_bounds",Vector4(origin.x,origin.y,bounds.size.x,bounds.size.y))
	_reserve(_emitter_batch, emitters.size())
	emitter_count = 0
	shadow_sources.clear()
	mask_count = 0
	var area_active := false
	var previous_local := local_mask_count > 0
	local_mask_count = 0
	var points := 0
	var player_fills := 0
	var fire_glows := 0
	for light in emitters:
		var receivers: Vector2 = light.get("receivers", Vector2.ONE)
		var position: Vector2 = light.position
		var source: CanvasItem = light.get("mask")
		if receivers.x <= 0.5:
			continue
		var color: Color = light.color
		var gain: float = light.power * 3.8
		var ink := Color(color.r * gain, color.g * gain, color.b * gain)
		var mask_gain: float = light.get("mask_gain", 1.0)
		if source != null:
			var local := publish_world_field and bool(light.get("local_light", false))
			# The expanding weapon arc is an extended source. Resolve its
			# silhouette directly with the other area masks, without the
			# contact blur used for small impact sparks.
			if local and source is Polygon2D:
				local = false
				mask_gain *= 0.14
			var target := local_mask_view if local else _shape_view
			# Analytic disks need no sprite resolve. Draw directly into GI
			# so the visible-emission viewport can exclude them from bloom.
			if light.get("area_emitter", false):
				target = _area_view
			if not _paint_mask(mask_to_field, source, target, ink * mask_gain, false,
					light.get("mask_texture"), light.get("mask_shader"), gain * mask_gain, light.get("mask_frame")):
				continue
			if target == _area_view:
				area_active = true
			if local:
				local_mask_count += 1
			mask_count += 1
			if local and light.get("impact",0.0)>0.0:
				var energy: float = gain * light.impact * 0.042
				var diameter := Vector2.ONE * (42.0 / cell)
				_stamp(_emitter_batch,points,(position-origin)/cell,diameter,0.0,
					Color(color.r*energy,color.g*energy,color.b*energy,-16.0))
				points += 1
		else:
			var extent := splat_radius(light.radius)
			# Overlapping splats continue into the atlas while their centers are off its edge.
			if not bounds.grow(extent).has_point(position):
				continue
			var footprint := Vector2.ONE * (2.0 * extent / cell)
			var stamp := Color(ink.r, ink.g, ink.b, -light_reach)
			if light.get("player_fill", false):
				_reserve(_player_fill_batch, player_fills + 1)
				_stamp(_player_fill_batch, player_fills, (position - origin) / cell, footprint, 0.0, stamp)
				player_fills += 1
			elif light.get("fire_glow", false):
				_reserve(_fire_glow_batch, fire_glows + 1)
				_stamp(_fire_glow_batch, fire_glows, (position - origin) / cell, footprint, 0.0, stamp)
				fire_glows += 1
			else:
				# Integrating through a wider core takes more samples. Match the
				# isolated lamp's energy with a skirt plus inverse-width core gain.
				var core_cells := footprint.x / light_reach
				var density := 0.18 + 0.63 / maxf(core_cells,1.)
				var volume := Color(ink.r*density,ink.g*density,ink.b*density,-light_reach)
				_stamp(_emitter_batch, points, (position - origin) / cell, footprint, 0.0, volume)
				points += 1
		# Lines and large transient masks have no single stable optical centre.
		if moment_view != null and not light.get("player_fill",false) and not light.get("local_light",false) and not (source is Line2D or source is Polygon2D) and not light.get("area_emitter", false):
			var radius := clampf(float(light.radius)*1.12,42.0,168.0)
			var strength := minf(5.0,ink.get_luminance()*mask_gain)
			if strength > 0.012:
				var center := (position-origin)/cell
				var sectors := 8 if battle and not light.get("floor_fire",false) else 4
				for quadrant in sectors:
					var tile := Vector2(quadrant%2,quadrant/2)
					_stamp(_moments,keys,center+tile*Vector2(SIZE),Vector2.ONE*(2.0*radius/cell),
						0.0,Color(radius,strength,float(light.get("height",53.0)),quadrant))
					keys += 1
		# Rejected masks and off-grid splats contributed no light to shadow.
		if camp:shadow_sources.append(light)
		emitter_count += 1
	if moment_view != null:_moments.visible_instance_count = keys
	_emitter_batch.visible_instance_count = points
	_player_fill_batch.visible_instance_count = player_fills
	_fire_glow_batch.visible_instance_count = fire_glows
	_reserve(_wall_batch, solids.size())
	_reserve(_character_batch, solids.size())
	blocker_count = 0
	character_blocker_count = 0
	var wall_masks := 0
	ledge_height = 0.
	for item in solids:
		var caster = item.caster
		if battle and item.get("ledge",false):
			_paint_mask(mask_to_field,caster.node,ledge_view,Color.WHITE,true)
			ledge_height = caster.height
			continue
		if item.get("wall_sprite", false) and _paint_mask(mask_to_field, caster.node, wall_view, caster.reflectance.srgb_to_linear(), true):
			# The sprite proxy is separate from the rectangular MultiMesh slots.
			wall_masks += 1
			continue
		var center: Vector2 = item.center
		var dimensions: Vector2 = item.size
		var angle: float = item.rotation if item.has("rotation") else caster.node.global_rotation
		if caster.radiance_opacity < 1.0:
			if camp:continue
			var footprint := dimensions * (1.65 / cell)
			_stamp(_character_batch, character_blocker_count, (center - origin) / cell, footprint * 1.30, angle,
				Color(0.0, 0.0, 0.0, caster.radiance_opacity))
			character_blocker_count += 1
		else:
			var albedo: Color = caster.reflectance.srgb_to_linear()
			# Encode round solid footprints separately from translucent actors.
			var padding := 1.3 if caster.rounded else 1.0
			_stamp(_wall_batch, blocker_count, (center - origin) / cell, dimensions / cell * padding, angle,
				Color(albedo.r, albedo.g, albedo.b, 2.0 if caster.rounded else 1.0))
			blocker_count += 1
	_wall_batch.visible_instance_count = blocker_count
	_character_batch.visible_instance_count = character_blocker_count
	# Character footprints have zero reflectance. Their shadows still enter the direct solve.
	blocker_count += wall_masks
	_has_reflectors = blocker_count > 0
	blocker_count += character_blocker_count
	for surface in silhouettes:
		if _paint_mask(mask_to_field, surface.item, wall_view, surface.reflectance.srgb_to_linear(), true):
			blocker_count += 1
			_has_reflectors = _has_reflectors or surface.reflectance != Color.BLACK
	_masks.finish()
	_area_resolve.visible = area_active
	_area_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if area_active else SubViewport.UPDATE_DISABLED
	var local_active := local_mask_count > 0
	if local_active:
		_local_material.set_shader_parameter(&"reach_uv", Vector2.ONE * WAVE_LIGHT_DISTANCE / bounds.size)
	_stroke_resolve.visible = local_active
	if local_active != previous_local:
		var update := SubViewport.UPDATE_ALWAYS if local_active else SubViewport.UPDATE_ONCE
		local_view.render_target_update_mode = update
		local_mask_view.render_target_update_mode = update
		if publish_world_field:
			RenderingServer.global_shader_parameter_set(&"hot_rc_has_local_light", local_active)
	raster_cpu_ms = (Time.get_ticks_usec() - start) * 0.001
	_prepared = true


func _paint_mask(to_field: Transform2D, source: CanvasItem, target: SubViewport, color: Color,
		blocker: bool, authored_texture: Texture2D = null, mask_shader: Shader = null, material_gain := 1.0,
		frame: Texture2D = null) -> bool:
	if not is_instance_valid(source):
		return false
	var pose := source.get_global_transform() if publish_world_field else source.get_global_transform_with_canvas()
	return _masks.paint(source, target, to_field * pose, color, blocker, authored_texture, mask_shader, material_gain, frame,
		target == local_mask_view or (mask_shader != null and mask_shader.has_meta(&"hot_clipped_stroke")))


func _viewport(label: String, parent: Node) -> SubViewport:
	var view := SubViewport.new()
	view.name = label
	view.world_2d = World2D.new()
	view.disable_3d = true
	view.transparent_bg = true
	view.use_hdr_2d = true
	view.size = SIZE
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	parent.add_child(view)
	return view


func _new_batch(view: SubViewport, occluders: Texture2D = null, layer := 1,
		program: Shader = SPLAT, fire_glow := false) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	batch.mesh = quad
	batch.instance_count = 32
	batch.visible_instance_count = 0
	var draw := MultiMeshInstance2D.new()
	draw.visibility_layer = layer
	draw.multimesh = batch
	var material := ShaderMaterial.new()
	material.shader = program
	if layer == PLAYER_FILL_LAYER and program == SPLAT:
		material.set_shader_parameter("player_fill",true)
	if fire_glow:
		material.set_shader_parameter("fire_glow", true)
	if occluders != null:
		material.set_shader_parameter("walls", occluders)
	draw.material = material
	view.add_child(draw)
	return batch


func _reserve(batch: MultiMesh, wanted: int) -> void:
	if wanted > batch.instance_count:
		batch.instance_count = nearest_po2(wanted)


func _stamp(batch: MultiMesh, index: int, center: Vector2, dimensions: Vector2, angle: float, ink: Color) -> void:
	batch.set_instance_transform_2d(index, Transform2D(angle, dimensions, 0.0, center))
	batch.set_instance_custom_data(index, ink)


func _submit_frame() -> void:
	if active and _prepared:
		var falloff := DISTANCE_FALLOFF / (1.0 + 0.9 * (light_reach - 1.0))
		var job := _solve.bind(emission_view.get_texture().get_rid(),
			wall_view.get_texture().get_rid(), bounds, bounce_enabled and _has_reflectors, falloff, _grid_origin,
			wall_emission_projection and blocker_count > character_blocker_count, _history_epoch,
			floor_view.get_texture().get_rid() if floor_view != null else RID(), floor_enabled and bounce_enabled, gaze,
			_area_view.get_texture().get_rid() if _area_resolve.visible else RID(),hull_frame,
			moment_view.get_texture().get_rid() if publish_world_field else RID(),
			ledge_view.get_texture().get_rid() if battle else RID())
		if publish_world_field:
			var phase := Vector2.ZERO if camp else Vector2(_grid_origin.x & 1, _grid_origin.y & 1) / Vector2(SIZE)
			RenderingServer.global_shader_parameter_set(&"hot_rc_probe_phase", phase)
			RenderingServer.global_shader_parameter_set(&"hot_rc_bounds",
				Vector4(bounds.position.x,bounds.position.y,bounds.size.x,bounds.size.y))
			RenderingServer.call_on_render_thread(_world_solve.stage.bind(job))
		else:
			RenderingServer.call_on_render_thread(job)


func _initialize() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		push_error("Radiance Cascades needs the main RenderingDevice")
		return
	var source := RDShaderSource.new()
	source.source_compute = _code
	var spirv := _rd.shader_compile_spirv_from_source(source)
	var error := spirv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE)
	if not error.is_empty():
		push_error("Radiance Cascades compute compilation failed: " + error)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	_pipeline = _rd.compute_pipeline_create(_shader)
	var sampler_state := RDSamplerState.new()
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_sampler = _rd.sampler_create(sampler_state)
	_push_constants.resize(64)
	if camp:
		var packed := PackedByteArray()
		packed.resize(preload("CampHulls.gd").BATTLE_BYTES if battle else 36*16)
		var filename := "BattleHulls.bin" if battle else "CampHulls.bin"
		packed.append_array(FileAccess.get_file_as_bytes(get_script().resource_path.get_base_dir().path_join(filename)))
		_hull_buffer = _rd.storage_buffer_create(packed.size(),packed)
		_before_gaze = _texture(SIZE*2)
		# Battle uses the campfire sampler for the sky and per-lamp visibility atlas.
		_fire_tiles = _texture(SIZE*Vector2i(8,9) if battle else CASCADE_ATLAS)
		# Slot 0 holds RGB and angular moment. Four scalar contributions
		# per subsequent tile share its ray march and probe lattice.
		if battle:
			var atlas := CASCADE_ATLAS * Vector2i(6,3)
			# Three 2x2 sector sets: reflected fire, incident fire, other lamp moments.
			_fire_reflection = _texture(SIZE*Vector2i(2,6))
			fire_reflection.texture_rd_rid = _fire_reflection
			_other_tiles = _texture(atlas)
			_lamp_parent = _texture(atlas)
			_lamp_owners = _texture(atlas)
		else:
			_other_tiles = _texture(CASCADE_ATLAS)
	_seed = [_texture(SIZE), _texture(SIZE)]
	_cascades = [_texture(CASCADE_ATLAS), _texture(CASCADE_ATLAS)]
	_bounce_cascades = [_texture(BOUNCE_ATLAS), _texture(BOUNCE_ATLAS)]
	_bounce_current = _texture(BOUNCE_ATLAS)
	_bounce_history = [_texture(BOUNCE_ATLAS), _texture(BOUNCE_ATLAS)]
	if publish_world_field:
		_floor = _texture(SIZE)
		_key_moments = _texture(SIZE*2)
		key_moments.texture_rd_rid = _key_moments
	_direct = _texture(SIZE)
	_direct_tiles = _texture(CASCADE_ATLAS * 2 if camp else CASCADE_ATLAS)
	_projected_emission = _texture(SIZE)
	_reflected = _texture(SIZE)
	_output = _texture(SIZE)
	_empty = _texture(Vector2i.ONE)
	if publish_world_field:floor_output.texture_rd_rid = _floor
	direct.texture_rd_rid = _direct
	directional.texture_rd_rid = _direct_tiles
	output.texture_rd_rid = _output


func _texture(size: Vector2i) -> RID:
	var format := RDTextureFormat.new()
	format.width = size.x
	format.height = size.y
	format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var texture := _rd.texture_create(format, RDTextureView.new())
	_textures.append(texture)
	return texture


func _solve(emission: RID, walls: RID, world_rect: Rect2, bounce: bool, falloff: float, grid_origin: Vector2i,
		project_emission: bool, epoch: int, terrain: RID, use_floor: bool, beam: Dictionary, area: RID,
		poses: PackedByteArray, moments: RID, ledges: RID) -> void:
	if not _pipeline.is_valid() or not active or epoch != _history_epoch:
		return
	var emission_rd := RenderingServer.texture_get_rd_texture(emission)
	var wall_rd := RenderingServer.texture_get_rd_texture(walls)
	if not emission_rd.is_valid() or not wall_rd.is_valid():
		return
	var ground_rd := RenderingServer.texture_get_rd_texture(terrain) if terrain.is_valid() else RID()
	var moment_rd := RenderingServer.texture_get_rd_texture(moments) if moments.is_valid() else RID()
	var ledge_rd := RenderingServer.texture_get_rd_texture(ledges) if battle else _empty
	if _bound_inputs != [emission_rd, wall_rd, ground_rd, moment_rd, ledge_rd]:
		_free_sets()
		_bound_inputs.assign([emission_rd, wall_rd, ground_rd, moment_rd, ledge_rd])
		_last_history_epoch = -1
	_push_constants.encode_s32(20, grid_origin.x)
	_push_constants.encode_s32(24, grid_origin.y)
	# Snapshot passed from the main thread together with the matching world rect.
	var enabled: bool = not beam.is_empty() and beam.power > 0.0 and beam.radius > 0.01
	_push_constants.encode_float(40, beam.power if enabled else 0.0)
	if enabled:
		var cell := world_rect.size.x / SIZE.x
		var eye: Vector2 = (beam.position - world_rect.position) / cell
		var center: Vector2 = (beam.center - world_rect.position) / cell
		_push_constants.encode_float(44, beam.radius / cell)
		_push_constants.encode_float(48, eye.x)
		_push_constants.encode_float(52, eye.y)
		_push_constants.encode_float(56, center.x)
		_push_constants.encode_float(60, center.y)
	_solve_emission = _projected_emission if project_emission else emission_rd
	if camp:
		_rd.buffer_update(_hull_buffer,0,poses.size(),poses)

	if profile_gpu:
		_rd.capture_timestamp("HOT_RC_seed_begin")
	var commands := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(commands, _pipeline)
	# Publish the exact lamp directions used by this solve to both world cameras.
	if publish_world_field:
		_dispatch(commands,14,0,0,false,_empty,moment_rd,_empty,_key_moments,SIZE*2)
	if project_emission:
		_dispatch(commands, 7, 0, 0, false, _empty, _empty, _empty, _projected_emission, SIZE)
	_dispatch(commands, 0, 0, 0, false, _empty, _empty, _empty, _seed[0], SIZE)
	var front := 0
	for jump in [128, 64, 32, 16, 8, 4, 2, 1]:
		var back := 1 - front
		_dispatch(commands, 1, 0, jump, false, _seed[front], _empty, _empty, _seed[back], SIZE)
		front = back
	_rd.compute_list_end()
	if profile_gpu:
		_rd.capture_timestamp("HOT_RC_seed_end")

	commands = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(commands, _pipeline)
	var tiles: RID = _cascades[0] if enabled else _direct_tiles
	if camp:
		if battle:
			var layers := 1 + int(poses.decode_float(52)) # counts.y plus sky
			var tiles_used := Vector2i(mini(layers,8),ceili(layers/8.0))
			_dispatch(commands,13,0,0,false,_empty,ledge_rd,_empty,_fire_tiles,SIZE*tiles_used)
			var occluded := (poses.decode_float(48)>0. or poses.decode_float(40)>0.) and poses.decode_float(60)>0.
			if layers>2 and (occluded or poses.decode_u64(32)!=0):
				_dispatch(commands,15,0,0,false,_empty,_empty,_empty,_lamp_owners,SIZE)
		else:
			_solve_levels(commands, _seed[front], false, falloff, false, 1)
		_solve_levels(commands, _seed[front], false, falloff, false, 2)
		if enabled:tiles = _before_gaze
		_dispatch(commands,12,0,0,false,_empty,_other_tiles,_empty,tiles,SIZE*2,0.,_fire_tiles)
	else:
		_solve_levels(commands, _seed[front], false, falloff, enabled)
	var area_rd := RenderingServer.texture_get_rd_texture(area) if area.is_valid() else RID()
	_dispatch(commands, 3, 0, int(area_rd.is_valid()), false, _empty, tiles, _empty, _direct, SIZE, 0.0, area_rd)
	if enabled:
		_dispatch(commands, 11, 0, 0, false, tiles, _empty, _direct, _direct_tiles, SIZE*2 if camp else SIZE)
	if _floor.is_valid():
		_dispatch(commands, 10, 0, 0, use_floor and ground_rd.is_valid(), _direct,
			ground_rd if ground_rd.is_valid() else _empty, _empty, _floor, SIZE)
	if bounce:
		_dispatch(commands, 4, 0, 0, false, _direct, _empty, _empty, _reflected, SIZE)
		_solve_levels(commands, _seed[front], true, falloff)
		_dispatch(commands, 8, 0, 0, true, _seed[front], _cascades[0], _empty, _bounce_current, BOUNCE_ATLAS)
		_update_history_constants(world_rect, grid_origin, epoch, falloff, project_emission)
		var next_history := 1 - _history_slot
		_dispatch(commands, 9, 0, 0, true, _bounce_current, _bounce_history[_history_slot], _empty,
			_bounce_history[next_history], BOUNCE_ATLAS)
		_history_slot = next_history
		_dispatch(commands, 5, 0, 0, true, _direct, _bounce_history[_history_slot], _reflected, _output, SIZE)
	else:
		_last_history_epoch = -1
		_dispatch(commands, 6, 0, 0, false, _direct, _empty, _empty, _output, SIZE)
	_rd.compute_list_end()
	if profile_gpu:
		_rd.capture_timestamp("HOT_RC_solve_end")


func _update_history_constants(world_rect: Rect2, grid_origin: Vector2i, epoch: int, falloff: float,
		project_emission: bool) -> void:
	# Arithmetic shift keeps negative world cells on the same half-resolution lattice.
	var grid := Vector2i(grid_origin.x >> 1, grid_origin.y >> 1)
	var shift := grid - _last_history_grid
	var now := Time.get_ticks_usec()
	var seconds := float(now - _last_history_usec) * 0.000001
	var weight := 0.0
	if (publish_world_field and _last_history_epoch == epoch and world_rect.size.is_equal_approx(_last_history_size)
			and is_equal_approx(falloff, _last_history_falloff) and project_emission == _last_history_projection
			and seconds < 0.2):
		weight = minf(0.80, exp(-seconds / 0.075))
	_push_constants.encode_s32(28, shift.x)
	_push_constants.encode_s32(32, shift.y)
	_push_constants.encode_float(36, weight)
	_last_history_grid = grid
	_last_history_size = world_rect.size
	_last_history_epoch = epoch
	_last_history_usec = now
	_last_history_falloff = falloff
	_last_history_projection = project_emission


func _solve_levels(commands: int, distance_field: RID, bounce: bool, falloff: float, defer_tiles := false, group := 0) -> void:
	var upper := _empty
	for level in range(LEVELS - 1, -1, -1):
		# Keep near-wall probes on the original lattice to avoid over-sampling
		# bright masonry. Distant bounce intervals tolerate coarser spacing.
		var coarse := bounce and level >= 2
		var atlas := BOUNCE_ATLAS if coarse else CASCADE_ATLAS
		var cascades := _bounce_cascades if coarse else _cascades
		var target := level % 2
		var result := _direct_tiles if not bounce and not defer_tiles and level == 0 else cascades[target]
		if level == 0 and group != 0:result = _fire_tiles if group == 1 else _other_tiles
		var auxiliary := _reflected if bounce else _empty
		if battle and not bounce:
			result = _other_tiles if target==0 else _lamp_parent
			auxiliary = _lamp_owners
		_dispatch(commands, 2, level, group, bounce, distance_field, upper,
			auxiliary, result, atlas, falloff)
		upper = result


func _dispatch(commands: int, pass_index: int, level: int, jump: int, bounce: bool,
		source: RID, upper: RID, reflection: RID, target: RID, size: Vector2i, falloff := 0.0, area_rd := RID()) -> void:
	_push_constants.encode_s32(0, pass_index)
	_push_constants.encode_s32(4, level)
	_push_constants.encode_s32(8, jump)
	_push_constants.encode_s32(12, int(bounce))
	_push_constants.encode_float(16, falloff)
	var emission := _bound_inputs[0] if pass_index == 7 else _solve_emission
	if area_rd.is_valid():
		emission = area_rd
	_rd.compute_list_bind_uniform_set(commands, _set_for(source, upper, reflection, target, emission), 0)
	_rd.compute_list_set_push_constant(commands, _push_constants, _push_constants.size())
	_rd.compute_list_dispatch(commands, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	_rd.compute_list_add_barrier(commands)


func _set_for(source: RID, upper: RID, reflection: RID, target: RID, emission: RID) -> RID:
	var key := [source, upper, reflection, target, emission]
	if _sets.has(key):
		return _sets[key]
	var uniforms: Array[RDUniform] = []
	for index in 6:
		var uniform := RDUniform.new()
		uniform.binding = index
		if index < 2 or index == 3:
			uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
			uniform.add_id(_sampler)
			uniform.add_id(upper if index == 3 else (_bound_inputs[1] if index == 1 else emission))
		else:
			uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
			uniform.add_id([source, upper, reflection, target][index - 2])
		uniforms.append(uniform)
	if camp:
		var hulls := RDUniform.new()
		hulls.binding = 6
		hulls.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		hulls.add_id(_hull_buffer)
		uniforms.append(hulls)
	if battle:
		var spec := RDUniform.new()
		spec.binding = 7
		spec.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		spec.add_id(_fire_reflection)
		uniforms.append(spec)
	var uniform_set := _rd.uniform_set_create(uniforms, _shader, 0)
	_sets[key] = uniform_set
	return uniform_set


func _free_sets() -> void:
	for uniform_set: RID in _sets.values():
		if _rd.uniform_set_is_valid(uniform_set):
			_rd.free_rid(uniform_set)
	_sets.clear()


func _exit_tree() -> void:
	active = false
	floor_output.texture_rd_rid = RID()
	direct.texture_rd_rid = RID()
	output.texture_rd_rid = RID()
	directional.texture_rd_rid = RID()
	key_moments.texture_rd_rid = RID()
	fire_reflection.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_release)


func _release() -> void:
	if _rd == null:
		return
	_free_sets()
	for item: RID in [_pipeline, _shader, _sampler, _hull_buffer] + _textures:
		if item.is_valid():
			_rd.free_rid(item)
