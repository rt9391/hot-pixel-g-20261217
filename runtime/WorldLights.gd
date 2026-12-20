extends Node2D

const SHOT_LIGHT := preload("ShotLight.gd")
const BRAZIER := preload("BrazierFlame.gd")
const MATERIALS := preload("Materials.gd")
const EMISSION := preload("Emission.gd")
const FIRE := preload("FireSimulation.gd")
const BAKED_FRAMES := preload("BakedFrames.gd")
const FIRE_WALL_FRAMES := preload("FireWallFrames.gd")
const FIELD := preload("Field.gdshader")
const REFLECT := preload("Reflect.gdshader")
const HEIGHT := preload("Height.gdshader")
const SOFT_HEIGHT := preload("SoftHeight.gdshader")
const FRAME_BLOOM := preload("FrameBloom.gdshader")
const FRAME_BLOOM_COMPOSITE := preload("FrameBloomComposite.gdshader")
const RADIANCE_CASCADES := preload("RadianceCascades.gd")
const RADIANCE_MODE := 3
const MAX_LIGHTS := 16
const MAX_BURN_LIGHTS := 4
const LIGHT_TRANSPORT_BANDS := ceili(MAX_LIGHTS / 3.0)
const FIELD_BANDS := 4 + LIGHT_TRANSPORT_BANDS * 2
const ACTOR_HEIGHT := 31.0
const CHARACTER_LIGHT_HEIGHT := 42.0
const CHARACTER_SELF_GAIN := 0.20
const SWORDSMAN_FILL_HEIGHT := 60.0
const SWORDSMAN_FILL_GAIN := 0.24
const SWORDSMAN_FILL_OFFSET := Vector2(-32.0, 42.0)
const TORCH_COLOR := Color(1.0, 0.50, 0.20)
const SWORDSMAN_SHADOW_OPACITY := 0.44
const ACTOR_RC_SHADOW_OPACITY := 0.85
const SWORDSMAN_RC_SHADOW_OPACITY := 0.81
const MAX_REFLECTORS := 20
const MAX_CASTERS := 640
const HEIGHT_CELL := 3.0
const LIGHT_CELL := 6.0
const MARGIN := 84.0
const BOUNCE_GAIN := 2.1
const EMITTER_SHADER := "res://Shaders/FireStream.gdshader"
const NATIVE_SCENE_LIGHT_MASK := 1
const NATIVE_SWORDSMAN_LIGHT_MASK := 2
const CAMP_SCENE := "res://Environments/OverWorld/Overworld.tscn"
const CAVERN_SCENE := "res://world.tscn"
const CAMP_HULLS := preload("CampHulls.gd")
const CAVERN_KEY_TORCH := NodePath("floor/floor_patch_NW/deco/pillars/PillarTorchB4/torchfire5")
const CAVERN_KEY_COLUMN := NodePath("floor/floor_patch_NW/deco/pillars/PillarVarAA5")
static var _globals_registered := false

class Caster:
	var node: Node2D
	var offset: Vector2
	var size: Vector2
	var height: float
	var rounded: bool
	var reflectance: Color
	var opacity := 1.0
	var radiance_opacity := 1.0

var mode := 0
const GroundReflections := preload("GroundReflections.gd")
var _world: Node2D
var _reflections: GroundReflections
var _view: Viewport
var _resolve: ShaderMaterial
var _native_hdr := false
var _behind_view: SubViewport
var _behind_native: ShaderMaterial
var _behind_resolve: ShaderMaterial
var _behind_hdr := false
var _camp_fire: AnimatedSprite2D
var _camp_bodies := {}
var _hulls: CAMP_HULLS
var _cavern_key := Vector4.ZERO
var _cavern_torch: AnimatedSprite2D
var _cavern_column_surface: ShaderMaterial
var _cavern_column_reach := 0.0
var _field: SubViewport
var _bounce: SubViewport
var _ground: SubViewport
var _ground_batch: MultiMesh
var _ground_rect := Rect2()
var _ground_props := {}
var _ground_free_slots: Array[int] = []
var _ground_slots := 0
var _ground_generation := 0
var _heights: SubViewport
var _height_batch: MultiMesh
var _soft_height_batch: MultiMesh
var _field_shader: ShaderMaterial
var _bounce_shader: ShaderMaterial
var _emitter_data: Image
var _reflector_data: Image
var _emitter_texture: ImageTexture
var _reflector_texture: ImageTexture
var _materials = MATERIALS.new()
var _lights: Dictionary = {}
var _emissions: Dictionary = {}
var _torches: Dictionary = {}
var _casters: Dictionary = {}
var _streams: Dictionary = {}
var _seen: Dictionary = {}
var _bounds := Rect2()
var _legacy_bounds := Rect2()
var _shot: SHOT_LIGHT
var _time := 0.0
var _torch_levels: Dictionary = {}
var _torch_centers: Dictionary = {}
var _settings_set := false
var _dynamic_light_count := 0
var _burn_light_count := 0
var _light_count := 0
var _reflector_count := 0
var _visible_cast_count := 0
var _rc: Node
var _air := preload("AirField.gd").new()
var _bloom_view: SubViewport
var _bloom_overlay: ColorRect
var _bloom_material: ShaderMaterial


func install(world: Node2D, initial_mode := 2) -> void:
	_world = world
	if world.scene_file_path in GroundReflections.WORLDS:
		_reflections = GroundReflections.new(world.scene_file_path)
	_view = world.get_viewport()
	if _view is SubViewport and _view.name == &"NormalWorldViewport" and _view.get_parent() is SubViewportContainer and _view.get_parent().material == null:
		_native_hdr = _view.use_hdr_2d
		_resolve = ShaderMaterial.new()
		_resolve.shader = preload("WorldResolve.gdshader")
		# Both cameras draw the player. Match their HDR and tone mapping so
		# the native checker only reveals silhouettes behind real occluders.
		var behind := _view.get_parent().get_parent().get_node_or_null("BehindWallsContainer/BehindWallsViewport") as SubViewport
		if behind != null and behind.get_parent() is SubViewportContainer:
			var native := behind.get_parent().material as ShaderMaterial
			if native != null and native.shader != null and native.shader.resource_path == "res://UI/dither_transparency.gdshader":
				_behind_view = behind
				_behind_hdr = behind.use_hdr_2d
				_behind_native = native
				_behind_resolve = ShaderMaterial.new()
				_behind_resolve.shader = _resolve.shader
				_behind_resolve.set_shader_parameter("behind_walls", true)
	if world.scene_file_path == CAMP_SCENE:
		_camp_fire = world.get_node_or_null("Bonfire/Wood/Fire") as AnimatedSprite2D
	_materials.camp_sky = true
	_hulls = CAMP_HULLS.new(_camp_fire == null)
	if world.scene_file_path == CAVERN_SCENE:
		_cavern_torch = world.get_node_or_null(CAVERN_KEY_TORCH) as AnimatedSprite2D
		if _cavern_torch != null:
			var origin := _cavern_torch.to_global(Vector2(9.0, 28.0))
			var direction := origin.direction_to(world.to_global(Vector2(48.0, 29.0)))
			_cavern_key = Vector4(origin.x, origin.y, direction.x, direction.y)
	_field = _viewport(self, Vector2i(180, 600))
	_bounce = _viewport(_field, Vector2i(MAX_REFLECTORS, 1))
	_heights = _viewport(_bounce, Vector2i(256, 256))
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_ground = _viewport(self, Vector2i(256,256))
	_ground_batch = _new_height_batch(quad, preload("GroundStamp.gdshader"), 0, _ground)
	_height_batch = _new_height_batch(quad, HEIGHT, 0)
	_soft_height_batch = _new_height_batch(quad, SOFT_HEIGHT, 1)
	_emitter_data = Image.create_empty(MAX_LIGHTS, 3, false, Image.FORMAT_RGBAF)
	_reflector_data = Image.create_empty(MAX_REFLECTORS, 3, false, Image.FORMAT_RGBAF)
	_emitter_texture = ImageTexture.create_from_image(_emitter_data)
	_reflector_texture = ImageTexture.create_from_image(_reflector_data)
	_bounce_shader = _pass(_bounce, REFLECT)
	_field_shader = _pass(_field, FIELD)
	for material: ShaderMaterial in [_bounce_shader, _field_shader]:
		material.set_shader_parameter("height_map", _heights.get_texture())
		material.set_shader_parameter("emitters", _emitter_texture)
		material.set_shader_parameter("reflectors", _reflector_texture)
		material.set_shader_parameter("cell_size", HEIGHT_CELL)
	_field_shader.set_shader_parameter("reflected_energy", _bounce.get_texture())
	_field_shader.set_shader_parameter("field_band_count", FIELD_BANDS)
	_field_shader.set_shader_parameter("actor_height", ACTOR_HEIGHT)
	_setup_parameters()
	for node in world.find_children("*", "", true, false):
		_register(node)
	if _cavern_torch != null:
		# The wall-mounted torch is a separate sprite from the stone column behind it.
		var column := world.get_node_or_null(CAVERN_KEY_COLUMN) as Sprite2D
		if column != null and column.material is ShaderMaterial:
			_cavern_column_surface = column.material.duplicate() as ShaderMaterial
			_cavern_column_reach = column.get_rect().size.y * column.global_scale.abs().y * 0.43
			column.material = _cavern_column_surface
	get_tree().node_added.connect(_on_node_added)
	get_tree().node_removed.connect(_on_node_removed)
	process_priority = 120
	set_mode(initial_mode)
	print("HOT_GI_WORLD path=", world.scene_file_path, " receivers=", _materials.applied,
		" native_lights=", _lights.size(), " flame_sprites=", _torches.size(), " caster_shapes=", _casters.size())


# RGB is the directional fill in the linear lighting model. Alpha selects its azimuth.
func _sky_profile() -> Vector4:
	var scene := _world.scene_file_path.to_lower()
	if "world2.tscn" in scene:return Vector4(0.36,0.18,0.29,-2.20)
	if "world3.tscn" in scene:return Vector4(0.105,0.29,0.32,-1.00)
	if "world4.tscn" in scene:return Vector4(0.20,0.32,0.49,-2.15)
	if "world5.tscn" in scene:return Vector4(0.32,0.18,0.28,-0.85)
	if "world6.tscn" in scene:return Vector4(0.21,0.26,0.33,-2.32)
	if "boglands" in scene:return Vector4(0.10,0.265,0.19,-1.28)
	if "lostarchive" in scene:return Vector4(0.21,0.29,0.45,-2.21)
	if "training" in scene:return Vector4(0.19,0.16,0.13,-1.10)
	# Calibrated against the outer camp floor with no independent ambient term.
	if _world.scene_file_path == CAMP_SCENE:return Vector4(0.24,0.285,0.39,-1.18)
	return Vector4(0.15,0.28,0.46,-0.82)


func set_mode(value: int) -> void:
	mode = clampi(value, 0, RADIANCE_MODE)
	var active := mode != 0
	if mode == RADIANCE_MODE and _rc == null:
		_rc = RADIANCE_CASCADES.new()
		_rc.camp = _hulls != null
		_rc.battle = _hulls.battle
		_rc.floor_sources = _materials.floor_sources
		add_child(_rc)
		RenderingServer.global_shader_parameter_set(&"hot_key_map", _rc.key_moments)
		if _rc.battle:
			RenderingServer.global_shader_parameter_set(&"hot_fire_reflection", _rc.fire_reflection)
		RenderingServer.global_shader_parameter_set(&"hot_rc_texture", _rc.output)
		RenderingServer.global_shader_parameter_set(&"hot_rc_direct", _rc.direct)
		RenderingServer.global_shader_parameter_set(&"hot_rc_walls", _rc.wall_view.get_texture())
		RenderingServer.global_shader_parameter_set(&"hot_floor_bounce", _rc.floor_output)
		RenderingServer.global_shader_parameter_set(&"hot_rc_directions", _rc.directional)
		RenderingServer.global_shader_parameter_set(&"hot_rc_local_light", _rc.local_view.get_texture())
		_install_bloom()
		if _reflections != null:_reflections.install(self)
		if _camp_fire == null:_air.install(self)
	if _rc != null:
		_rc.set_active(mode == RADIANCE_MODE)
		if mode != RADIANCE_MODE:_air.hide()
		if mode != RADIANCE_MODE and _reflections != null:_reflections.hide()
		_bloom_overlay.visible = mode == RADIANCE_MODE
		_bloom_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if mode == RADIANCE_MODE else SubViewport.UPDATE_DISABLED
	_set_world_hdr(mode == RADIANCE_MODE)
	if mode != RADIANCE_MODE and is_instance_valid(_shot):
		_shot.reset()
	_materials.set_gaze_active(mode == RADIANCE_MODE)
	_materials.set_particle_emission(active)
	_materials.procedural_effects.set_active(mode == RADIANCE_MODE)
	_materials.set_local_normal_fallbacks(active)
	if _reflections != null:_reflections.set_pond_mode(mode==RADIANCE_MODE)
	for entry: Array in _lights.values():
		var light: PointLight2D = entry[0]
		if is_instance_valid(light):
			light.range_item_cull_mask = 0 if active else entry[1]
	_ground.render_target_update_mode = SubViewport.UPDATE_ALWAYS if mode == RADIANCE_MODE else SubViewport.UPDATE_DISABLED
	for target: SubViewport in [_field, _bounce, _heights]:
		target.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active and mode != RADIANCE_MODE else SubViewport.UPDATE_DISABLED
	_field_shader.set_shader_parameter("enable_indirect", mode >= 2)
	RenderingServer.global_shader_parameter_set(&"hot_scene_light_settings", Vector4(mode, 0.0, BOUNCE_GAIN, FIELD_BANDS))
	RenderingServer.global_shader_parameter_set(&"hot_sky", _sky_profile() if mode == RADIANCE_MODE else Vector4.ZERO)
	RenderingServer.global_shader_parameter_set(&"hot_cavern_key", _cavern_key if mode == RADIANCE_MODE else Vector4.ZERO)
	if mode == RADIANCE_MODE:
		RenderingServer.global_shader_parameter_set(&"hot_scene_emitter_count", 0)
	for entry: Array in _streams.values():
		var stream = entry[1]
		if is_instance_valid(stream):
			stream.set_global_light_rendering(active)
	if active:
		_update_field()


# Aggregate stalls locally. No frame readback, per-frame log writes or retained samples.
var _frame_tick := 0
var _interval_tick := 0
var _worst_usec := 0
var _worst_draws := 0
var _large_frames := 0
var _last_load := 0
var _worst_load := 0
var _last_misses := 0
var _samples := 0
var _active_usec := 0
var _slow_samples := 0
var _frame_bins := PackedInt32Array()
var _stage_usec := 0
var _peak_actors := 0
var _peak_sources := 0
var _peak_blasts := 0
var _blast_count := 0
var _grid_changes := 0
var _grid_shift := 0.0
var _alignment_error := 0.0
var _tracked_camera := Vector2.ZERO
var _tracked_bounds := Rect2()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_UNPAUSED:
		_frame_tick = 0

func _monitor_frames() -> void:
	if _camp_fire != null or get_tree().paused or not _world.is_visible_in_tree():
		_frame_tick = 0
		return
	var now := Time.get_ticks_usec()
	if _frame_tick != 0:
		var elapsed := now - _frame_tick
		if _frame_bins.is_empty():_frame_bins.resize(101)
		_samples += 1
		_active_usec += elapsed
		_frame_bins[mini(100,roundi(elapsed*0.001))] += 1
		if elapsed>20000:_slow_samples+=1
		if elapsed > 50000:
			_large_frames += 1
		if elapsed > _worst_usec:
			_worst_usec = elapsed
			_worst_draws = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			_worst_load = BAKED_FRAMES.load_usec - _last_load
	else:
		if _interval_tick == 0:
			_interval_tick = now
			_last_misses = BAKED_FRAMES.page_misses
	_frame_tick = now
	_last_load = BAKED_FRAMES.load_usec
	if now-_interval_tick >= 10000000:
		if _samples>0 and mode==RADIANCE_MODE:
			var n := 0
			var p95 := 0
			for i in _frame_bins.size():
				n += _frame_bins[i]
				p95 = i
				if n >= _samples*0.95:break
			print("HOT_GI_WINDOW s=",int(_time)," fps=",snappedf(_samples*1e6/maxi(_active_usec,1),0.1),
				" p95_ms_cap100=",p95," over20=",_slow_samples,"/",_samples," cpu_stage_ms=",snappedf(_stage_usec*0.001/_samples,0.01),
				" peak_actors=",_peak_actors," peak_sources=",_peak_sources," peak_impacts=",_peak_blasts,
				" grid_resizes=",_grid_changes," max_shift=",_grid_shift," relative_shift=",snappedf(_alignment_error,0.1))
		_samples=0
		_active_usec=0
		_frame_bins.fill(0)
		_slow_samples=0
		_stage_usec=0
		_peak_actors=0
		_peak_sources=0
		_peak_blasts=0
		_grid_changes=0
		_grid_shift=0.0
		_alignment_error=0.0
		if _large_frames > 0:
			print("HOT_FRAME_WINDOW game_s=",int(_time)," over50ms=",_large_frames," worst_ms=",_worst_usec/1000.0,
				" draws_near_peak=",_worst_draws," vfx_load_ms_at_peak=",_worst_load/1000.0,
				" vfx_misses=",BAKED_FRAMES.page_misses-_last_misses," shaders=",_materials._shaders.size())
		_interval_tick = now
		_last_misses = BAKED_FRAMES.page_misses
		_worst_usec = 0
		_large_frames = 0

func _process(delta: float) -> void:
	_monitor_frames()
	_materials.update_gazes()
	if mode != 0 and _world.is_visible_in_tree():
		if not get_tree().paused:
			_time += delta
			_step_torch_levels(delta)
			if mode == RADIANCE_MODE and is_instance_valid(_shot):
				_shot.sample(delta)
		var started := Time.get_ticks_usec()
		_update_field()
		if mode==RADIANCE_MODE and _frame_tick!=0:
			_stage_usec += Time.get_ticks_usec()-started
			_peak_actors=maxi(_peak_actors,_hulls.count)
			_peak_sources=maxi(_peak_sources,_rc.emitter_count)
			_peak_blasts=maxi(_peak_blasts,_blast_count)
			var rect: Rect2 = _rc.bounds
			var camera := _view.get_canvas_transform().affine_inverse() * _view.get_visible_rect().get_center()
			if _tracked_bounds.has_area():
				if rect.size!=_tracked_bounds.size:_grid_changes+=1
				var shift := rect.position-_tracked_bounds.position
				_grid_shift=maxf(_grid_shift,shift.length())
				_alignment_error=maxf(_alignment_error,(shift-(camera-_tracked_camera)).length())
			_tracked_bounds=rect
			_tracked_camera=camera


func _set_world_hdr(enabled: bool) -> void:
	var hdr := enabled and _resolve != null
	RenderingServer.global_shader_parameter_set(&"hot_world_hdr",hdr)
	if _resolve == null or not is_instance_valid(_view):return
	var container := _view.get_parent() as SubViewportContainer
	if container == null:return
	if hdr or container.material == _resolve:
		container.material = _resolve if hdr else null
		_view.use_hdr_2d = hdr or _native_hdr
	if is_instance_valid(_behind_view):
		var overlay := _behind_view.get_parent() as SubViewportContainer
		if overlay != null and (overlay.material == _behind_native or overlay.material == _behind_resolve):
			_behind_view.use_hdr_2d = hdr or _behind_hdr
			overlay.material = _behind_resolve if hdr else _behind_native
	if _bloom_material != null:
		_bloom_material.set_shader_parameter("bloom_strength",0.132 if hdr else 0.28)


func _exit_tree() -> void:
	_materials.procedural_effects.clear()
	if _settings_set:
		_set_world_hdr(false)
		RenderingServer.global_shader_parameter_set(&"hot_scene_light_settings", Vector4.ZERO)
		RenderingServer.global_shader_parameter_set(&"hot_cavern_key", Vector4.ZERO)


func _viewport(parent: Node, dimensions: Vector2i) -> SubViewport:
	var target := SubViewport.new()
	target.world_2d = World2D.new()
	target.disable_3d = true
	target.use_hdr_2d = true
	target.transparent_bg = true
	target.size = dimensions
	target.render_target_update_mode = SubViewport.UPDATE_DISABLED
	parent.add_child(target)
	return target


func _new_height_batch(quad: Mesh, program: Shader, draw_order: int, target: SubViewport = null) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_custom_data = true
	batch.mesh = quad
	batch.instance_count = MAX_CASTERS
	batch.visible_instance_count = 0
	var geometry := MultiMeshInstance2D.new()
	var shader := ShaderMaterial.new()
	shader.shader = program
	geometry.multimesh = batch
	geometry.material = shader
	geometry.z_index = draw_order
	(target if target != null else _heights).add_child(geometry)
	return batch


func _pass(target: SubViewport, program: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = program
	var surface := ColorRect.new()
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.material = material
	target.add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return material


func _install_bloom() -> void:
	_bloom_view = _viewport(self, _rc.emission_view.size)
	var blur := _pass(_bloom_view, FRAME_BLOOM)
	blur.set_shader_parameter(&"emitters", _rc.add_bloom_source())
	blur.set_shader_parameter(&"local_emitters", _rc.local_mask_view.get_texture())
	var layer := CanvasLayer.new()
	layer.name = "EmissionBloom"
	layer.layer = 1
	add_child(layer)
	_bloom_overlay = ColorRect.new()
	_bloom_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bloom_material = ShaderMaterial.new()
	_bloom_material.shader = FRAME_BLOOM_COMPOSITE
	_bloom_material.set_shader_parameter(&"bloom_atlas", _bloom_view.get_texture())
	_bloom_overlay.material = _bloom_material
	layer.add_child(_bloom_overlay)
	_bloom_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	RenderingServer.frame_pre_draw.connect(_prepare_world_draw)


func _prepare_world_draw() -> void:
	if mode != RADIANCE_MODE or not is_instance_valid(_rc) or not _rc.bounds.has_area():
		return
	# A deferred viewport resize can finish after _process. If the camera
	# moved beyond half our guard band, do not submit an intermediate field.
	if is_processing() and not get_tree().paused and _world.is_visible_in_tree():
		var center := _view.get_canvas_transform().affine_inverse() * _view.get_visible_rect().get_center()
		if center.distance_squared_to(_bounds.get_center()) > MARGIN * MARGIN * 0.25:
			_update_field()
	_rc._submit_frame()
	_align_bloom(_rc.bounds)
	if _air.field != null:
		if _world.is_visible_in_tree():_air.stage(_view,_time)
		else:_air.hide()


func _align_bloom(bounds: Rect2) -> void:
	var inverse := _view.get_canvas_transform().affine_inverse()
	var screen := _view.get_visible_rect().size
	_bloom_material.set_shader_parameter(&"bloom_origin", (inverse.origin - bounds.position) / bounds.size)
	_bloom_material.set_shader_parameter(&"bloom_x", inverse.x * screen.x / bounds.size)
	_bloom_material.set_shader_parameter(&"bloom_y", inverse.y * screen.y / bounds.size)


func _setup_parameters() -> void:
	if not _globals_registered:
		RenderingServer.global_shader_parameter_add(&"hot_scene_light_settings", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
		RenderingServer.global_shader_parameter_add(&"hot_scene_light_bounds", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(0, 0, 1, 1))
		RenderingServer.global_shader_parameter_add(&"hot_scene_light", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _field.get_texture())
		RenderingServer.global_shader_parameter_add(&"hot_scene_emitters", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _emitter_texture)
		RenderingServer.global_shader_parameter_add(&"hot_scene_emitter_count", RenderingServer.GLOBAL_VAR_TYPE_INT, 0)
		RenderingServer.global_shader_parameter_add(&"hot_actor_height", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, ACTOR_HEIGHT)
		RenderingServer.global_shader_parameter_add(&"hot_rc_texture", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _field.get_texture())
		RenderingServer.global_shader_parameter_add(&"hot_rc_direct", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _field.get_texture())
		RenderingServer.global_shader_parameter_add(&"hot_rc_walls", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _field.get_texture())
		RenderingServer.global_shader_parameter_add(&"hot_floor_bounce", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _field.get_texture())
		RenderingServer.global_shader_parameter_add(&"hot_rc_directions", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _field.get_texture())
		RenderingServer.global_shader_parameter_add(&"hot_rc_local_light", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _field.get_texture())
		RenderingServer.global_shader_parameter_add(&"hot_rc_has_local_light", RenderingServer.GLOBAL_VAR_TYPE_BOOL, false)
		RenderingServer.global_shader_parameter_add(&"hot_rc_bounds", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
		RenderingServer.global_shader_parameter_add(&"hot_rc_probe_phase", RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2.ZERO)
		RenderingServer.global_shader_parameter_add(&"hot_rc_surface_detail", RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2.ONE)
		RenderingServer.global_shader_parameter_add(&"hot_rc_shadow_contrast", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0)
		RenderingServer.global_shader_parameter_add(&"hot_cavern_key", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
		RenderingServer.global_shader_parameter_add(&"hot_procedural_clock", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
		RenderingServer.global_shader_parameter_add(&"hot_ground_bounds", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
		RenderingServer.global_shader_parameter_add(&"hot_ground_mask", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _ground.get_texture())
		RenderingServer.global_shader_parameter_add(&"hot_key_map",RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,_field.get_texture())
		RenderingServer.global_shader_parameter_add(&"hot_fire_reflection",RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,_field.get_texture())
		RenderingServer.global_shader_parameter_add(&"hot_has_floor_fire",RenderingServer.GLOBAL_VAR_TYPE_BOOL,false)
		RenderingServer.global_shader_parameter_add(&"hot_key_bounds",RenderingServer.GLOBAL_VAR_TYPE_VEC4,Vector4.ZERO)
		RenderingServer.global_shader_parameter_add(&"hot_sky",RenderingServer.GLOBAL_VAR_TYPE_VEC4,Vector4.ZERO)
		RenderingServer.global_shader_parameter_add(&"hot_world_hdr",RenderingServer.GLOBAL_VAR_TYPE_BOOL,false)
		_globals_registered = true
	else:
		RenderingServer.global_shader_parameter_set(&"hot_key_bounds",Vector4.ZERO)
		RenderingServer.global_shader_parameter_set(&"hot_ground_mask", _ground.get_texture())
		RenderingServer.global_shader_parameter_set(&"hot_ground_bounds", Vector4.ZERO)
		RenderingServer.global_shader_parameter_set(&"hot_scene_light", _field.get_texture())
		RenderingServer.global_shader_parameter_set(&"hot_scene_emitters", _emitter_texture)
		RenderingServer.global_shader_parameter_set(&"hot_rc_texture", _field.get_texture())
		RenderingServer.global_shader_parameter_set(&"hot_rc_direct", _field.get_texture())
		RenderingServer.global_shader_parameter_set(&"hot_rc_walls", _field.get_texture())
		RenderingServer.global_shader_parameter_set(&"hot_floor_bounce", _field.get_texture())
		RenderingServer.global_shader_parameter_set(&"hot_rc_directions", _field.get_texture())
		RenderingServer.global_shader_parameter_set(&"hot_rc_has_local_light", false)
		RenderingServer.global_shader_parameter_set(&"hot_rc_bounds", Vector4.ZERO)
	RenderingServer.global_shader_parameter_set(&"hot_has_floor_fire",false)
	_settings_set = true


func _on_node_added(node: Node) -> void:
	if _world.is_ancestor_of(node) and not is_ancestor_of(node):
		EMISSION.mark_burn_indicator(node)
		_register.call_deferred(node)


func _on_node_removed(node: Node) -> void:
	var id := node.get_instance_id()
	_materials.untrack(id)
	_seen.erase(id)
	_lights.erase(id)
	_emissions.erase(id)
	_torches.erase(id)
	_camp_bodies.erase(id)
	if _reflections != null:_reflections.remove(id)
	_air.emitters.erase(id)
	if node == _cavern_torch and _cavern_column_surface != null:
		_cavern_column_surface.set_shader_parameter(&"hot_torch_ink", Vector3.ZERO)
		_cavern_torch = null
	_casters.erase(id)
	_stamp_records.erase(id)
	if _ground_props.has(id):
		var prop: Array = _ground_props[id]
		var slot: int = prop[3]
		_clear_ground(slot)
		_ground_free_slots.append(slot)
		_ground_props.erase(id)
	_torch_levels.erase(id)
	_torch_centers.erase(id)


func _register(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.get_viewport() != _view:
		return
	var id := node.get_instance_id()
	if _seen.has(id):
		return
	if _camp_fire == null:_air.track(node)
	if node is BRAZIER:return
	_seen[id] = true
	if _world.scene_file_path == GroundReflections.BOG and node is Sprite2D:
		# The clipping parent must not draw its own textured quad.
		if node.name == &"BogMask":return
		if node.texture and "/bog/puddles/" in node.texture.resource_path:
			_reflections.track_pond(node)
			return
	var source := EMISSION.for_node(node)
	if source != null:
		_emissions[id] = source
	if node is PointLight2D:
		var actor := _actor_for(node)
		var height := CHARACTER_LIGHT_HEIGHT if actor != null else 32.0
		var gain := 0.83
		var receivers := Vector2.ONE
		var offset := Vector2.ZERO
		var player_light := actor != null and "/playercharacters/" in actor.scene_file_path.to_lower()
		if player_light:
			gain = 0.36 if node.name == &"EnvironmentLight" else CHARACTER_SELF_GAIN
			if actor.scene_file_path == MATERIALS.SWORDSMAN_SCENE and node.name in [&"EnvironmentLight", &"SelfLight"]:
				receivers = Vector2(float((node.range_item_cull_mask & NATIVE_SCENE_LIGHT_MASK) != 0),
					float((node.range_item_cull_mask & NATIVE_SWORDSMAN_LIGHT_MASK) != 0))
				if node.name == &"SelfLight":
					height = SWORDSMAN_FILL_HEIGHT
					gain = SWORDSMAN_FILL_GAIN
					offset = SWORDSMAN_FILL_OFFSET
		var player_fill := player_light and node.name in [&"EnvironmentLight", &"SelfLight"]
		_lights[id] = [node, node.range_item_cull_mask, height, gain, receivers, offset, player_fill]
		var script := node.get_script() as Script
		if script != null and script.resource_path == "res://Scripts/FlickeringLight.gd" and "torch" in String(node.name).to_lower():
			var center := (float(node.get("_maxEnergy")) + float(node.get("_minEnergy"))) * 0.5
			_torch_centers[id] = center
			_torch_levels[id] = center
		if mode != 0:
			node.range_item_cull_mask = 0
	elif node is Line2D:
		if not _materials.procedural_effects.track(node, node.texture, _materials._frame_shader_for):
			_materials.apply_effect(node, EMISSION.visual_gain(node, null))
		_bind_stream(node)
	elif node is GPUParticles2D:
		_materials.track_particle(node)
	elif node is Sprite2D or node is AnimatedSprite2D or node is TileMap or node is TileMapLayer or node is Polygon2D:
		var actor := _actor_for(node)
		var elevated := actor != null
		if node is AnimatedSprite2D and node.name == &"Landsknecht_Top" and actor != null and actor.scene_file_path == "res://GameElements/PlayerCharacters/Landsknecht.tscn":
			if not is_instance_valid(_shot):
				_shot = SHOT_LIGHT.new()
				_shot.z_index = 2
				add_child(_shot)
			_shot.reset()
			_shot.actor = node
		var breakable := _breakable_for(node)
		var rim_receiver := elevated or breakable != null
		var face := Vector2.ZERO
		if breakable != null and node.name == &"CollectableSprite" and node is Node2D:
			var body := breakable.get_node_or_null("StaticBody2D") as Node2D
			if body != null:
				for hit in body.get_children():
					var rect := _contact_rect(hit)
					var pad := 0.65 if _round_contact(hit) else 0.5
					if rect.has_area():
						var center: Vector2 = hit.to_global(rect.get_center())
						face = Vector2(center.y - node.global_position.y, rect.size.y * hit.global_scale.abs().y * pad)
						if _reflections != null and (node is Sprite2D or node is AnimatedSprite2D):
							# The visible front touches the floor at the near edge, not the collider centre.
							_reflections.track_prop(node,face.x+rect.size.y*hit.global_scale.abs().y*.5)
						break
		if node is Sprite2D and node.texture != null:
			var scenery := _try_scenery(node)
			if _palace_pillar(node):
				for shape in node.find_children("*","CollisionShape2D",true,false):
					if shape.shape is CircleShape2D and shape.get_parent() is StaticBody2D:
						face = Vector2(shape.global_position.y-node.global_position.y,
							shape.shape.radius*absf(shape.global_scale.y))
						elevated = true
						rim_receiver = true
						break
			if not scenery and not rim_receiver:
				var asset := String(node.texture.resource_path.get_file()).to_lower()
				if asset.begins_with("vault_pillar_") or asset.begins_with("bog_pillars_") or asset.begins_with("bog_statue_") or asset.begins_with("archives_deco_statue") or asset.begins_with("archives_deco_coveredstatue") or asset.begins_with("palace_statue_lord") or asset.begins_with("palace_pillar_basic_big") or asset.begins_with("palace_pillar_twisted_big"):
					node.set_meta(&"hot_ground_prop", true)
					# Registered palace circles already contribute a ground stamp.
					if not _palace_pillar(node):
						var rect: Rect2 = node.get_rect()
						var footprint := Vector2(clampf(rect.size.x * 0.42, 10., 54.), clampf(rect.size.y * 0.14, 7., 22.))
						_ground_props[id] = [node, Vector2(rect.get_center().x, rect.end.y - footprint.y * 0.6), footprint,
							_take_ground_slot(), Transform2D.IDENTITY, false, Vector2.ZERO, Vector2.ZERO, -1]
			if scenery and not _stamp_records[id].has("wall_sprite"):
				var caster: Caster = _casters[id]
				face = Vector2(node.to_global(caster.offset).y - node.global_position.y, caster.size.y * node.global_scale.abs().y * (0.65 if caster.rounded else 0.5))
			if _reflections != null and actor == null:
				if scenery and _stamp_records[id].has("wall_sprite"):
					var lip: float = _casters[id].height if _stamp_records[id].get("ledge",false) else 0.
					_reflections.track_wall(node,lip)
				elif face.y > 0. and breakable == null:
					var front := face.x
					for shape in node.find_children("*","CollisionShape2D",true,false):
						if shape.shape is CircleShape2D and shape.get_parent() is StaticBody2D:
							front = shape.global_position.y-node.global_position.y+shape.shape.radius*absf(shape.global_scale.y)
							break
					_reflections.track_prop(node,front)
				elif _ground_props.has(id):
					_reflections.track_prop(node,node.to_global(_ground_props[id][1]).y-node.global_position.y)
			elevated = scenery or elevated
			rim_receiver = scenery or rim_receiver
		if node is AnimatedSprite2D and "torchfire" in str(node.name).to_lower():
			_torches[id] = node
		BAKED_FRAMES.isolate_linked_material(node, actor != null)
		_materials.apply(node, elevated, actor, rim_receiver, face)
		if _camp_fire != null and actor != null and node.name == &"CharacterSprite" and node.get_parent() is CharacterBody2D:
			_camp_bodies[id] = node
		if _reflections != null:
			if actor is Node2D and (node is Sprite2D or node is AnimatedSprite2D):
				_reflections.track_actor(node,actor)
			elif _materials.floor_sources.has(id):
				_reflections.track_floor(node)
		BAKED_FRAMES.apply(node, actor != null)
		if _camp_fire == null and actor != null and node is AnimatedSprite2D:
			_hulls.track(node,actor,_camp_bodies,BAKED_FRAMES.stride_ids(node))
		if node is AnimatedSprite2D:
			preload("FlowAtlases.gd").torch(node)
			BRAZIER.attach(node, get_script().resource_path.get_base_dir())
		FIRE_WALL_FRAMES.apply(node, get_script().resource_path.get_base_dir())
	if node is CollisionShape2D or node is CollisionPolygon2D:
		_try_collision(node)
	if node is Node2D and ("2DMover" in str(node.name) or node.name == &"KinematicMover"):
		var actor := _actor_for(node)
		if actor != null:
			_actor_caster(node, actor)
	elif node is Node2D and _camp_fire != null and String(node.name).ends_with("_OverworldChar"):
		_actor_caster(node, node)


func _actor_caster(mover: Node2D, actor: Node) -> void:
	var swordsman := actor.scene_file_path == MATERIALS.SWORDSMAN_SCENE or actor.name == &"Swordman_OverworldChar"
	var opacity := SWORDSMAN_SHADOW_OPACITY if swordsman else 1.0
	var radiance_opacity := SWORDSMAN_RC_SHADOW_OPACITY if swordsman else ACTOR_RC_SHADOW_OPACITY
	_caster(mover, Vector2.ZERO, Vector2(14, 10), 21.0, true, Color.BLACK, opacity, radiance_opacity)


func _actor_for(node: Node) -> Node:
	var current := node
	while current != null and current != _world:
		var path := current.scene_file_path.to_lower()
		if "/playercharacters/" in path or "/monsters/" in path or "/enemies/" in path or "skeleton_basic.tscn" in path:
			return current
		if _camp_fire != null and String(current.name).ends_with("_OverworldChar"):
			return current
		current = current.get_parent()
	return null


func _try_scenery(sprite: Sprite2D) -> bool:
	var texture := sprite.texture
	if texture is CanvasTexture:
		texture = texture.diffuse_texture
	if texture == null:
		return false
	var asset := texture.resource_path.to_lower()
	var wall := "/walls/wall" in asset
	var slate := "/pillars/blackpillar/blackpillar_var" in asset
	var stone := slate or "/pillars/pillar_var" in asset or "/pillars/pillar_bowl" in asset or "/pillars/pillar_broken" in asset
	if _camp_fire != null:
		wall = sprite.name == &"HouseSidearea"
		stone = sprite.name in [&"rock_foregroundright", &"deadtree", &"ItemStash"]
	if not wall and not stone:
		return false
	var rect := sprite.get_rect()
	if wall:
		# The long diagonal in a flat stone trim sprite is ground depth, not height.
		var trim := _world.scene_file_path == CAVERN_SCENE and sprite.scene_file_path.begins_with(
			"res://Environments/Level1/stonewalls/wall_flat_")
		var height := 6.0 if trim else clampf(rect.size.y * 0.75,20.0,110.0)
		_caster(sprite, rect.get_center(), rect.size, height, false, Color(0.69,0.66,0.62))
		var record: Dictionary = _stamp_records[sprite.get_instance_id()]
		record["wall_sprite"] = true
		if trim:record["ledge"] = true
		return true
	var width := rect.size.x * 0.45
	var depth := clampf(rect.size.y * 0.19, 8.0, 25.0)
	_caster(sprite, Vector2(rect.get_center().x, rect.end.y - depth * 0.65), Vector2(width, depth),
		clampf(rect.size.y * 0.70, 20.0, 110.0), stone, Color(0.69, 0.66, 0.62))
	return true


func _breakable_for(node: Node) -> Node:
	var ancestor := node
	while ancestor != null and ancestor != _world:
		if "/Breakables/" in ancestor.scene_file_path:
			return ancestor
		ancestor = ancestor.get_parent()
	return null


func _round_contact(node: Node) -> bool:
	return node is CollisionShape2D and (node.shape is CircleShape2D or node.shape is CapsuleShape2D)


func _contact_rect(node: Node) -> Rect2:
	if node is CollisionShape2D and node.shape != null:
		return node.shape.get_rect()
	if node is CollisionPolygon2D and node.polygon.size() >= 3:
		var rect := Rect2(node.polygon[0], Vector2.ZERO)
		for point in node.polygon:
			rect = rect.expand(point)
		return rect
	return Rect2()


func _palace_pillar(node: Node) -> bool:
	return node != null and node.scene_file_path.begins_with("res://Environments/Level5/walltiles/palace_pillar_")


func _try_collision(node: Node2D) -> void:
	var body := node.get_parent()
	if not body is StaticBody2D:
		return
	# Arches are walkable between posts. Only the native circle at the foot
	# blocks the world light field and the aura transmission rays.
	if node is CollisionShape2D and node.shape is CircleShape2D and _palace_pillar(body.get_parent()):
		var foot := _contact_rect(node)
		if foot.has_area():
			_caster(node, foot.get_center(), foot.size, 72.0, true, Color(0.69, 0.66, 0.62))
		return
	if _breakable_for(node) == null:
		return
	var rounded := _round_contact(node)
	var rect := _contact_rect(node)
	if rect.has_area():
		var tint := Color(0.70, 0.47, 0.31)
		_caster(node, rect.get_center(), rect.size, 20.0 if rounded else 16.0, rounded, tint)


func _caster(node: Node2D, offset: Vector2, size: Vector2, height: float, rounded: bool, reflectance: Color,
		opacity := 1.0, radiance_opacity := 1.0) -> void:
	var entry := Caster.new()
	entry.node = node
	entry.offset = offset
	entry.size = size
	entry.height = height
	entry.rounded = rounded
	entry.reflectance = reflectance
	entry.opacity = opacity
	entry.radiance_opacity = radiance_opacity
	_casters[node.get_instance_id()] = entry
	_stamp_records[node.get_instance_id()] = {"caster":entry,"center":Vector2.ZERO,"size":Vector2.ZERO,"rotation":0.0}


func _bind_stream(line: Line2D) -> void:
	var material := line.material as ShaderMaterial
	if material == null or material.shader == null or material.shader.resource_path != EMITTER_SHADER:
		return
	var actor := line.get_parent()
	while actor != null and actor != _world and not "DragonsBreath_StreamOfFire" in actor.scene_file_path:
		actor = actor.get_parent()
	if actor == null or actor == _world:
		return
	# Pooled Line2Ds can re-enter before the previous flame tail has expired.
	var id := line.get_instance_id()
	var existing: Array = _streams.get(id, [])
	if not existing.is_empty() and is_instance_valid(existing[1]) and not existing[1].is_queued_for_deletion():
		existing[1].set_global_light_rendering(mode != 0)
		return
	var fire = FIRE.new()
	fire.process_mode = Node.PROCESS_MODE_ALWAYS if process_mode == Node.PROCESS_MODE_ALWAYS else Node.PROCESS_MODE_INHERIT
	add_child(fire)
	fire.bind(line, false)
	fire.set_global_light_rendering(mode != 0)
	_streams[id] = [line, fire]
	fire.tree_exiting.connect(_forget_stream.bind(id, fire.get_instance_id()))


func _forget_stream(id: int, simulation_id: int) -> void:
	var entry: Array = _streams.get(id, [])
	if not entry.is_empty() and is_instance_valid(entry[1]) and entry[1].get_instance_id() == simulation_id:
		_streams.erase(id)


func _update_bounds() -> void:
	var inverse := _view.get_canvas_transform().affine_inverse()
	var visible := _view.get_visible_rect()
	# Compute the span from the basis only: subtracting translated corners
	# can cross a ceil boundary and change the entire RC cell scale.
	var scene := Transform2D(inverse.x,inverse.y,Vector2.ZERO) * visible
	scene.position += inverse.origin
	scene = scene.grow(MARGIN)
	# Both maps use a fixed world lattice. A scroll moves the window by whole light cells.
	var origin := (scene.position / LIGHT_CELL).floor() * LIGHT_CELL
	var light_grid := Vector2i((scene.size / LIGHT_CELL).ceil()) + Vector2i.ONE
	var bounds := Rect2(origin, Vector2(light_grid) * LIGHT_CELL)
	_bounds = bounds
	if mode == RADIANCE_MODE or _legacy_bounds == bounds:
		return
	_legacy_bounds = bounds
	var grids := Vector2i(_bounds.size / HEIGHT_CELL)
	var field_size := Vector2i(light_grid.x, light_grid.y * FIELD_BANDS)
	if _field.size != field_size:
		_field.size = field_size
	if _heights.size != grids:
		_heights.size = grids
	_heights.canvas_transform = Transform2D(Vector2.RIGHT / HEIGHT_CELL, Vector2.DOWN / HEIGHT_CELL, -origin / HEIGHT_CELL)
	var value := Vector4(origin.x, origin.y, _bounds.size.x, _bounds.size.y)
	for material: ShaderMaterial in [_field_shader, _bounce_shader]:
		material.set_shader_parameter("field_bounds", value)
	RenderingServer.global_shader_parameter_set(&"hot_scene_light_bounds", value)


func _take_ground_slot() -> int:
	if not _ground_free_slots.is_empty():
		return _ground_free_slots.pop_back()
	var slot := _ground_slots
	_ground_slots += 1
	return slot


func _clear_ground(slot: int) -> void:
	if _ground_batch == null or slot >= _ground_batch.instance_count:
		return
	_ground_batch.set_instance_transform_2d(slot, Transform2D.IDENTITY.scaled(Vector2.ZERO))
	_ground_batch.set_instance_custom_data(slot, Color(0, 0, 0, 0))


func _stage_ground(solids: Array[Dictionary]) -> void:
	if _ground_rect != _bounds:
		_ground_rect = _bounds
		var origin := _bounds.position
		_ground.size = Vector2i(_bounds.size / 2.0)
		_ground.canvas_transform = Transform2D(Vector2.RIGHT * 0.5, Vector2.DOWN * 0.5, -origin * 0.5)
		RenderingServer.global_shader_parameter_set(&"hot_ground_bounds", Vector4(origin.x, origin.y, _bounds.size.x, _bounds.size.y))
	# Ground props keep a fixed slot and are only re-stamped when their pose,
	# visibility or the batch allocation changes.
	var count := _ground_slots
	var needed := count + solids.size()
	if needed > _ground_batch.instance_count:
		_ground_batch.instance_count = maxi(needed * 2, _ground_batch.instance_count * 2)
		_ground_generation += 1
	var visible := _bounds.grow(64.0)
	for prop: Array in _ground_props.values():
		var sprite: Sprite2D = prop[0]
		var pose := sprite.global_transform
		var dirty: bool = int(prop[8]) != _ground_generation or prop[4] != pose
		if dirty:
			prop[8] = _ground_generation
			prop[4] = pose
			var center: Vector2 = pose * prop[1]
			prop[6] = center
			prop[7] = prop[2] * pose.get_scale().abs()
		var shown: bool = sprite.is_visible_in_tree() and visible.has_point(prop[6])
		if dirty or shown != bool(prop[5]):
			prop[5] = shown
			if shown:
				_stamp_ground(int(prop[3]), prop[6], prop[7], true)
			else:
				_clear_ground(int(prop[3]))
	for entry in solids:
		var node: Node = entry.caster.node
		if not (node is CollisionShape2D or node is CollisionPolygon2D or (node is Sprite2D and not entry.has("wall_sprite"))):
			continue
		var size: Vector2 = entry.size
		if size.x < 1.0 or size.y < 1.0:
			continue
		_stamp_ground(count, entry.center, size, entry.caster.rounded)
		count += 1
	_ground_batch.visible_instance_count = count


func _stamp_ground(slot: int, center: Vector2, size: Vector2, rounded: bool) -> void:
	if slot >= _ground_batch.instance_count:return
	var pose := Transform2D.IDENTITY.scaled(size + Vector2(40,40))
	pose.origin = center
	_ground_batch.set_instance_transform_2d(slot, pose)
	_ground_batch.set_instance_custom_data(slot, Color(size.x,size.y,float(rounded),0))


var _snapshot_sources: Array[Dictionary] = []
var snapshot_hook: Callable


func _update_field() -> void:
	_update_bounds()
	var sources := _gather_lights()
	_snapshot_sources = sources
	if snapshot_hook.is_valid():
		snapshot_hook.call(sources)
	if mode == RADIANCE_MODE:
		var solids := _draw_height_mask()
		_stage_ground(solids)
		_rc.gaze = _materials.gaze_light()
		_rc.stage_world(_bounds, sources, solids)
		if _hulls != null:
			_rc.hull_frame = _hulls.stage(_camp_bodies, _rc.shadow_sources, _camp_fire,
				_sky_profile(), _rc.bounds, _time, _rc.light_reach, _rc.ledge_height)
			if _rc.battle:
				RenderingServer.global_shader_parameter_set(&"hot_has_floor_fire",_rc.hull_frame.decode_u64(32)!=0)
		if _reflections != null:
			if _reflections.pond_view != null:_reflections.stage_ponds(_view,_lights)
			_reflections.stage(_view,sources,_time)
		_light_count = _rc.emitter_count
		_reflector_count = _rc.blocker_count
		_visible_cast_count = solids.size()
	else:
		_render_field(sources)


func _render_field(emitters: Array[Dictionary]) -> void:
	var solids := _draw_height_mask()
	var samples: Array[Dictionary] = []
	if mode >= 2:
		var scene_lights: Array[Dictionary] = []
		for emitter in emitters:
			var receivers: Vector2 = emitter.get("receivers", Vector2.ONE)
			if receivers.x > 0.5:
				scene_lights.append(emitter)
		samples = _choose_reflectors(solids, scene_lights)
	_light_count = emitters.size()
	RenderingServer.global_shader_parameter_set(&"hot_scene_emitter_count", _light_count)
	_reflector_count = samples.size()
	_visible_cast_count = solids.size()
	for i in emitters.size():
		var emitter: Dictionary = emitters[i]
		var p: Vector2 = emitter.position
		var ink: Color = emitter.color
		var receivers: Vector2 = emitter.get("receivers", Vector2.ONE)
		_emitter_data.set_pixel(i, 0, Color(p.x, p.y, emitter.height, emitter.power))
		_emitter_data.set_pixel(i, 1, Color(ink.r, ink.g, ink.b, emitter.radius))
		_emitter_data.set_pixel(i, 2, Color(receivers.x, receivers.y, 0.0, 1.0))
	for i in samples.size():
		var sample: Dictionary = samples[i]
		var p: Vector2 = sample.position
		var ink: Color = sample.color
		var normal: Vector3 = sample.normal
		_reflector_data.set_pixel(i, 0, Color(p.x, p.y, sample.height, sample.radius))
		_reflector_data.set_pixel(i, 1, Color(ink.r, ink.g, ink.b, sample.area))
		_reflector_data.set_pixel(i, 2, Color(normal.x, normal.y, normal.z, 0))
	_emitter_texture.update(_emitter_data)
	_reflector_texture.update(_reflector_data)
	for material: ShaderMaterial in [_field_shader, _bounce_shader]:
		material.set_shader_parameter("emitter_count", _light_count)
		material.set_shader_parameter("reflector_count", _reflector_count)


func _gather_lights(effect_owner: Node = null) -> Array[Dictionary]:
	var choices: Array[Dictionary] = []
	var burning: Array[Dictionary] = []
	_blast_count = 0
	var shapes: Dictionary = _materials.procedural_effects.stage(_time, effect_owner)
	var camp_fire_visible := mode == RADIANCE_MODE and is_instance_valid(_camp_fire) and _camp_fire.is_visible_in_tree()
	if camp_fire_visible:
		var power := 1.12 + 0.09 * sin(_time * 5.7)
		_add_light(choices, _camp_fire.global_position, 42.0, Color(1.0, 0.57, 0.25), power, 145.0,
			Vector2(10, 4), Vector2.ONE, _camp_fire, 0.48, _effect_radiance(_camp_fire))
		shapes.erase(_camp_fire)
	var native_light_bounds := _bounds.grow(190.0 * 0.32)
	for entry: Array in _lights.values():
		var light: PointLight2D = entry[0]
		if not is_instance_valid(light) or not light.enabled or not light.is_visible_in_tree() or light.texture == null:
			continue
		if camp_fire_visible and String(light.name).begins_with("Bonfire_light"):
			continue
		var position := light.to_global(light.offset) + Vector2(entry[5])
		if not native_light_bounds.has_point(position):
			continue
		var radius := clampf(light.texture.get_size().x * light.texture_scale * absf(light.global_scale.x) * 0.5, 24.0, 190.0)
		var power: float = _torch_levels.get(light.get_instance_id(), light.energy)
		_add_light(choices, position, entry[2], light.color, power * entry[3], radius,
			Vector2(10.0, 4.0), entry[4], null, 1.0, null, entry[6])
	var torch_bounds := _bounds.grow(134.0 * 0.32)
	for sprite: AnimatedSprite2D in _torches.values():
		if is_instance_valid(sprite):
			shapes.erase(sprite)
			var position := sprite.global_position + Vector2(0, 15)
			var visible := sprite.is_visible_in_tree() and torch_bounds.has_point(position)
			var lights_column := mode == RADIANCE_MODE and sprite == _cavern_torch and _cavern_column_surface != null
			if not visible:
				if lights_column:
					_cavern_column_surface.set_shader_parameter(&"hot_torch_ink", Vector3.ZERO)
				continue
			var seed := float(sprite.get_instance_id() % 101) * 0.37
			var flicker := 1.0 + 0.065 * sin(_time * 2.7 + seed) + 0.020 * sin(_time * 5.6 - seed)
			var power := 3.8 * flicker
			if lights_column:
				var center := sprite.to_global(sprite.offset + Vector2(0.0, 4.0))
				_cavern_column_surface.set_shader_parameter(&"hot_torch_source", Vector3(center.x, center.y, _cavern_column_reach))
				_cavern_column_surface.set_shader_parameter(&"hot_torch_ink", Vector3(TORCH_COLOR.r, TORCH_COLOR.g, TORCH_COLOR.b) * power)
			var torch_light := _add_light(choices, position, 49.0, TORCH_COLOR, power,
				134.0, Vector2(10.0, 4.0), Vector2.ONE, sprite, 1.0, _effect_radiance(sprite))
			if not torch_light.is_empty() and mode == RADIANCE_MODE:
				var frames := sprite.sprite_frames
				var count := frames.get_frame_count(sprite.animation) if frames != null else 0
				if count > 1:
					# Keep the authored flame moving while the receiver sees a steady footprint.
					torch_light["mask_frame"] = frames.get_frame_texture(sprite.animation, count / 2)
	var burn_bounds := _bounds.grow(maxf(105.0 * 0.32, _rc.splat_radius(105.0)) + LIGHT_CELL) if mode == RADIANCE_MODE else Rect2()
	for source: EMISSION.Source in _emissions.values():
		if is_instance_valid(source.anchor):
			var is_burn := source.kind == EMISSION.Kind.BURN
			if is_burn and mode == RADIANCE_MODE and source.mask == null and source.radius == 105.0:
				# Keep sampling the fade envelope even for an offscreen emitter.
				var power := source.energy(_time)
				if power >= 0.015:
					var position := source.anchor.global_position
					if burn_bounds.has_point(position):
						burning.append({"position": position, "height": source.height, "color": source.color.srgb_to_linear(),
							"power": power, "radius": source.radius, "bounce_offset": source.bounce_offset, "receivers": Vector2.ONE,
							"mask": null, "mask_texture": null, "mask_gain": source.mask_gain, "mask_shader": null,
							"player_fill": false, "local_light": false, "floor_fire": true})
				continue
			var target := burning if is_burn else choices
			var mask_shader: Shader
			var shader_envelope := false
			var blast := mode == RADIANCE_MODE and source.kind == EMISSION.Kind.BURST and source.anchor.scene_file_path == "res://FX/explosion/explosion_1_ability.tscn"
			var local_light := false
			if mode == RADIANCE_MODE and is_instance_valid(source.mask):
				var shape: Dictionary = shapes.get(source.mask, {})
				local_light = shape.get("local_light", false)
				var material := source.mask.material as ShaderMaterial
				if source.use_material_emission:
					mask_shader = _materials.radiance_shader_for(material, local_light or blast)
				else:
					mask_shader = _effect_radiance(source.mask, local_light or blast)
					shader_envelope = mask_shader != null
				shapes.erase(source.mask)
			var entry := _add_light(target, source.anchor.global_position, source.height, source.color,
				source.energy(_time, mask_shader == null, shader_envelope), source.radius, source.bounce_offset,
				Vector2.ONE, source.mask, source.mask_gain, mask_shader, false, local_light or blast)
			if not entry.is_empty() and source.airborne_fire:
				entry["floor_fire"] = true
				entry["airborne_fire"] = true
			if blast and not entry.is_empty():
				_blast_count+=1
				# Keep the animated HDR mask for contact lighting and bloom. A stable
				# core supplements the animated silhouette in the radiance field.
				var sprite := source.visual as AnimatedSprite2D
				var phase := (sprite.frame + sprite.frame_progress) / maxf(1.0, sprite.sprite_frames.get_frame_count(sprite.animation))
				var envelope := smoothstep(0.0,0.105,phase) * (1.0 - smoothstep(0.26,0.61,phase))
				entry["impact"] = envelope * clampf(sprite.self_modulate.a * sprite.modulate.a,0.0,1.0)
				entry.mask_gain *= smoothstep(0.0,0.09,phase)
	for effect: Node2D in shapes:
		var profile: Dictionary = shapes[effect]
		var shader := _effect_radiance(effect, profile.local_light)
		if shader != null:
			_add_light(choices, effect.global_position, 29.0, profile.color, profile.power, profile.reach,
				Vector2(10.0, 4.0), Vector2.ONE, effect, 1.0, shader, false, profile.local_light)
	_dynamic_light_count = 0
	_air.jets.clear()
	if mode == RADIANCE_MODE and is_instance_valid(_shot) and _shot.strength > 0.0:
		var pos := _shot.global_position
		_add_light(choices, pos, 22.0, Color(1.0, 0.72, 0.36), 2.85 * _shot.strength, 82.0)
		_air.jets.append(Vector3(pos.x, pos.y, 0.22 * _shot.strength))
	for id in _streams.keys():
		var item: Array = _streams[id]
		var fire = item[1]
		if not is_instance_valid(fire):
			_streams.erase(id)
			continue
		if not is_instance_valid(item[0]) and fire.particles.is_empty():
			fire.queue_free()
			_streams.erase(id)
			continue
		if mode != 0:
			for cluster: Dictionary in fire.light_clusters():
				_air.jets.append(Vector3(cluster.position.x,cluster.position.y,minf(.58,cluster.power*.21)))
				var glow := _add_light(choices, cluster.position, 26.0,
					cluster.color, cluster.power, cluster.radius)
				if not glow.is_empty():
					glow["fire_glow"] = true
					glow["floor_fire"] = true
					glow["airborne_fire"] = true
				_dynamic_light_count += 1
	if mode == RADIANCE_MODE:
		_burn_light_count = burning.size()
		choices.append_array(burning)
		return choices
	var burn_lights := _take_lights(burning, MAX_BURN_LIGHTS, 0.4)
	_burn_light_count = burn_lights.size()
	var lights := _take_lights(choices, MAX_LIGHTS - _burn_light_count)
	lights.append_array(burn_lights)
	return lights


func _effect_radiance(item: CanvasItem, stroke := false) -> Shader:
	var material := item.material as ShaderMaterial
	if mode != RADIANCE_MODE or material == null or material.shader == null:
		return null
	if not material.shader.has_meta(&"hot_procedural_fx") and not material.shader.has_meta(&"hot_authored_frame"):
		return null
	return _materials.radiance_shader_for(material, stroke)


func _take_lights(choices: Array[Dictionary], limit: int, minimum_gain := 0.0) -> Array[Dictionary]:
	var center := _bounds.get_center()
	choices.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _priority(a, center) > _priority(b, center))
	if choices.size() > limit:
		var cutoff := _priority(choices[limit], center)
		for index in limit:
			var entry := choices[index]
			var edge := smoothstep(cutoff, cutoff + maxf(0.15, cutoff * 0.52), _priority(entry, center))
			entry.power *= lerpf(minimum_gain, 1.0, edge)
	return choices.slice(0, limit)


func _step_torch_levels(delta: float) -> void:
	var response := 1.0 - exp(-delta / 0.082)
	for item: Array in _lights.values():
		var light: PointLight2D = item[0]
		if is_instance_valid(light) and "torch" in str(light.name).to_lower():
			var id := light.get_instance_id()
			var previous: float = _torch_levels.get(id, light.energy)
			var target := light.energy
			if _torch_centers.has(id) and mode == RADIANCE_MODE:
				# Preserve the native average while attenuating noise on the projected light.
				target = lerpf(_torch_centers[id], light.energy, 0.15)
			_torch_levels[id] = lerpf(previous, target, response)


func _priority(light: Dictionary, center: Vector2) -> float:
	return float(light.power) / (1.0 + light.position.distance_squared_to(center) / 32000.0)


func _add_light(entries: Array[Dictionary], position: Vector2, height: float, color: Color, power: float,
		radius: float, bounce_offset := Vector2(10.0, 4.0), receivers := Vector2.ONE, mask: CanvasItem = null,
		mask_gain := 1.0, mask_shader: Shader = null, player_fill := false, local_light := false) -> Dictionary:
	var margin := radius * 0.32
	if mode == RADIANCE_MODE:
		margin = maxf(margin, _rc.splat_radius(radius)) + LIGHT_CELL
		# Keep the whole disc on screen as the source moves past a field edge.
		if mask_shader != null and mask_shader.has_meta(&"hot_area_emitter") and mask != null and mask.material is ShaderMaterial:
			var axis: Variant = (mask.material as ShaderMaterial).get_shader_parameter(&"aura_x")
			if axis is Vector2:
				margin = maxf(margin, (axis as Vector2).length() * 0.5 + LIGHT_CELL)
	if power >= 0.015 and (_bounds.grow(margin).has_point(position) or (mode == RADIANCE_MODE and mask is Line2D)):
		var bitmap: Texture2D
		if mode == RADIANCE_MODE and mask_shader == null and mask is AnimatedSprite2D and mask.material is ShaderMaterial:
			var material := mask.material as ShaderMaterial
			if material.shader != null:
				bitmap = material.get_shader_parameter(&"emissive_texture") as Texture2D
				if bitmap == null:
					bitmap = material.shader.get_default_texture_parameter(&"emissive_texture")
		var entry := {"position": position, "height": height, "color": color.srgb_to_linear(),
			"power": power, "radius": radius, "bounce_offset": bounce_offset, "receivers": receivers,
			"mask": mask, "mask_texture": bitmap, "mask_gain": mask_gain, "mask_shader": mask_shader,
			"player_fill": player_fill, "local_light": local_light}
		if mask_shader != null and mask_shader.has_meta(&"hot_area_emitter"):
			# Use direction sectors from the luminous surface, not a point at its center.
			entry["area_emitter"] = true
		entries.append(entry)
		return entry
	return {}


var _stamp_records := {}

func _draw_height_mask() -> Array[Dictionary]:
	var solids: Array[Dictionary] = []
	var caster_bounds := _bounds.grow(48.0)
	for caster: Caster in _casters.values():
		if not is_instance_valid(caster.node):
			continue
		if (caster.node is CollisionShape2D or caster.node is CollisionPolygon2D) and caster.node.get("disabled"):
			continue
		var pose := caster.node.global_transform
		var center := pose * caster.offset
		if not caster_bounds.has_point(center):
			if caster.radiance_opacity < 1.0:
				continue
			var half_extent := (pose.x.abs() * caster.size.x + pose.y.abs() * caster.size.y) * 0.5
			if not caster_bounds.intersects(Rect2(center - half_extent, half_extent * 2.0)):
				continue
		if caster.node.is_visible_in_tree():
			var record: Dictionary = _stamp_records[caster.node.get_instance_id()]
			record.center = center
			record.size = caster.size * pose.get_scale().abs()
			record.rotation = pose.get_rotation()
			solids.append(record)
	if mode == RADIANCE_MODE:
		return solids
	solids.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.caster.height < b.caster.height)
	var count := mini(solids.size(), MAX_CASTERS)
	var opaque_count := 0
	var soft_count := 0
	for index in count:
		var entry := solids[index]
		var caster: Caster = entry.caster
		var batch := _height_batch
		var slot := opaque_count
		if caster.opacity < 1.0:
			batch = _soft_height_batch
			slot = soft_count
			soft_count += 1
		else:
			opaque_count += 1
		batch.set_instance_transform_2d(slot, Transform2D(entry.rotation, entry.size, 0.0, entry.center))
		batch.set_instance_custom_data(slot, Color(caster.height, 1.0 if caster.rounded else 0.0, caster.opacity, 0.0))
	_height_batch.visible_instance_count = opaque_count
	_soft_height_batch.visible_instance_count = soft_count
	return solids


func _choose_reflectors(solids: Array[Dictionary], emitters: Array[Dictionary]) -> Array[Dictionary]:
	var choices: Array[Dictionary] = []
	for solid in solids:
		var caster: Caster = solid.caster
		if caster.reflectance.r == 0:
			continue
		var center: Vector2 = solid.center
		var size: Vector2 = solid.size
		var angle: float = solid.rotation
		for local_normal in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var face_normal: Vector2 = local_normal.rotated(angle)
			var offset: Vector2 = (local_normal * size * 0.5).rotated(angle)
			var position := center + offset + face_normal * (HEIGHT_CELL * 1.5)
			var weight := 0.0
			for light in emitters:
				var ray: Vector2 = light.position - position
				var distance := ray.length()
				if distance > 2.0 and distance < light.radius:
					weight += float(light.power) * pow(1.0 - distance / float(light.radius), 2.0) * maxf(0, face_normal.dot(ray / distance))
			if weight > 0.025:
				choices.append({"position": position, "height": minf(caster.height * 0.60, 44.0),
					"normal": Vector3(face_normal.x, face_normal.y, 0.20).normalized(), "color": caster.reflectance,
					"area": clampf(size.x * 0.10, 1.1, 3.3) * smoothstep(0.025, 0.18, weight), "radius": 166.0, "weight": weight})
	for light in emitters:
		if float(light.power) > 0.025:
			var p: Vector2 = light.position
			choices.append({"position": p + Vector2(light.bounce_offset), "height": 2.0, "normal": Vector3(0, 0, 1),
				"color": Color(0.53, 0.45, 0.37), "area": 1.55, "radius": 102.0, "weight": float(light.power) * 0.15})
	choices.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.weight > b.weight)
	if choices.size() > MAX_REFLECTORS:
		var cutoff: float = choices[MAX_REFLECTORS].weight
		for index in MAX_REFLECTORS:
			var sample := choices[index]
			sample.area *= smoothstep(cutoff, cutoff + maxf(0.07, cutoff * 0.58), sample.weight)
	return choices.slice(0, MAX_REFLECTORS)


func diagnostics() -> Dictionary:
	return {"receivers": _materials.applied, "native": _lights.size(), "lights_in_field": _light_count,
		"emissive_objects": _emissions.size(), "fire_clusters": _dynamic_light_count, "burning_lights": _burn_light_count,
		"casters": _visible_cast_count, "reflectors": _reflector_count,
		"field": _field.size, "height": _heights.size,
		"bloom": is_instance_valid(_bloom_overlay) and _bloom_overlay.visible}


