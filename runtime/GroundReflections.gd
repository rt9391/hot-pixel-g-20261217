extends RefCounted

const SHAPES := preload("RadianceMasks.gd")
const MIRROR := preload("GroundMirror.gdshader")
const FLOOR := preload("FloorAlbedo.gd")
const BOG := "res://dlcs/dlc_bogsnbooks/GameElements/Worlds/world_boglands.tscn"
const ARCHIVE := "res://dlcs/dlc_archives/GameElements/Worlds/world_lostarchive.tscn"
const SNOW := "res://world4.tscn"
const WORLDS := ["res://world.tscn","res://world3.tscn",SNOW,"res://world5.tscn",BOG,ARCHIVE]
const COMPRESS := 0.78
const UP_PROJECTION := sqrt(1.0 - 1.0 / (1.34 * 1.34))
const LIMIT := 192

var actors := {}
var floors := {}
var tiles := {}
var scene: String
var cover_shader := Shader.new()
var finishes := {}
var clock := 0.
var cover := SHAPES.new()
var mirrors := SHAPES.new()
var scenery := {}
var scenery_view: SubViewport
var scenery_sources := SHAPES.new()
var effect_shader := Shader.new()
var mask: SubViewport
var copy: BackBufferCopy
var draws: Node2D
var canvas: Transform2D
var screen: Rect2
var count := 0
var ponds := {}
var pond_view: SubViewport
var pond_material: ShaderMaterial
var pond_lights := {}
var pond_sprites := SHAPES.new()

func track_pond(item: Sprite2D) -> void:
	var id := item.get_instance_id()
	ponds[id]=item.material
	floors[id]=[item,5.]
	if pond_view != null and pond_view.render_target_update_mode!=SubViewport.UPDATE_DISABLED:
		item.material=pond_material

func set_pond_mode(enabled: bool) -> void:
	if pond_view == null:return
	pond_view.render_target_update_mode=SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED
	for id in ponds:
		floors[id][0].material=pond_material if enabled else ponds[id]

func stage_ponds(view: SubViewport,lights: Dictionary) -> void:
	pond_view.size=view.size
	pond_view.canvas_transform=view.get_final_transform()*view.canvas_transform
	var visible_rect := view.get_visible_rect()
	pond_sprites.begin([])
	for id in ponds:
		var item: Sprite2D=floors[id][0]
		if not item.is_visible_in_tree() or not visible_rect.intersects(item.get_global_transform_with_canvas()*item.get_rect()):continue
		var proxy:=pond_sprites.sync_shape(item,pond_view,item.global_transform)
		proxy.material=ponds[id]
		var ancestor: Node=item
		var tint:=Color.WHITE
		while ancestor is CanvasItem:
			tint*=ancestor.modulate
			ancestor=ancestor.get_parent()
		proxy.modulate=tint
		proxy.texture_filter=item.texture_filter
		proxy.self_modulate=item.self_modulate
		proxy.light_mask=item.light_mask
	pond_sprites.finish()
	for id in lights:
		var entry: Array=lights[id]
		var src: PointLight2D=entry[0]
		if not (entry[1]&1):continue
		var extent:=src.texture.get_size()*src.texture_scale*.5 if src.texture else Vector2.ZERO
		var onscreen:=visible_rect.intersects(src.get_global_transform_with_canvas()*Rect2(src.offset-extent,extent*2.))
		if not onscreen or not src.enabled or not src.is_visible_in_tree():
			if pond_lights.has(id):pond_lights[id].enabled=false
			continue
		if not pond_lights.has(id):
			var copy:=PointLight2D.new()
			pond_view.add_child(copy)
			pond_lights[id]=copy
		var lamp: PointLight2D=pond_lights[id]
		lamp.enabled=true
		lamp.global_transform=src.global_transform
		lamp.texture=src.texture
		lamp.texture_scale=src.texture_scale
		lamp.offset=src.offset
		lamp.height=src.height
		lamp.color=src.color
		lamp.energy=src.energy
		lamp.blend_mode=src.blend_mode

func _init(path: String) -> void:
	scene = path
	effect_shader.code = MIRROR.code.replace("render_mode unshaded;", "render_mode unshaded, blend_add;")
	var dir: String = get_script().resource_path.get_base_dir()
	cover_shader.code = "shader_type canvas_item;\nrender_mode unshaded;\n" + \
		FileAccess.get_file_as_string(dir.path_join("GroundWetness.gdshaderinc")) + "\n" + \
		FileAccess.get_file_as_string(dir.path_join("ReflectionCover.gdshaderinc"))

func track_prop(item: Node2D, offset: float) -> void:
	scenery[item.get_instance_id()] = [item,offset,false,0.]

func track_wall(item: Sprite2D, height: float) -> void:
	scenery[item.get_instance_id()] = [item,0.,true,height*UP_PROJECTION]

func track_actor(item: Node2D, actor: Node2D) -> void:
	var label := String(item.name).to_lower()
	if "shadow" in label or "indicator" in label or "mask" in label:return
	# The body moves locally under the spawn root.
	var foot := actor
	var parent: Node = item
	while parent != actor:
		if parent is Node2D and (parent.name == &"KinematicMover" or "2DMover" in String(parent.name)):
			foot = parent
			break
		parent = parent.get_parent()
	var entry := [item,foot]
	if item.name == &"AimLineSprite" and "/Stage04/Ice_Wisp" in actor.scene_file_path:
		var stream := item.get_node_or_null("../Fire_Stream_Effect") as Line2D
		if stream != null:
			entry.append(stream)
	actors[item.get_instance_id()] = entry

func track_floor(item: Node2D) -> void:
	if item is TileMapLayer and item.get_parent() is TileMap:return
	if not item.material is ShaderMaterial:return
	var finish: Variant = item.material.get_shader_parameter("hot_ground_wet")
	if finish == null or (scene == SNOW and finish != 3.):return
	floors[item.get_instance_id()] = [item,float(finish)]

func remove(id: int) -> void:
	ponds.erase(id)
	if pond_lights.has(id):
		pond_lights[id].queue_free()
		pond_lights.erase(id)
	actors.erase(id)
	scenery.erase(id)
	floors.erase(id)
	if tiles.has(id):
		tiles[id].queue_free()
		tiles.erase(id)

func install(owner: Node) -> void:
	if scene==BOG:
		# Native reflection and light shaders expect a non-HDR canvas.
		pond_view=owner._viewport(owner,Vector2i(720,540))
		pond_view.use_hdr_2d=false
		pond_material=ShaderMaterial.new()
		pond_material.shader=Shader.new()
		pond_material.shader.code="""
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D pond : filter_nearest,repeat_disable;
void fragment(){
 vec4 sample_color=texture(pond,SCREEN_UV);
 vec3 c=sample_color.rgb/max(sample_color.a,.001);
 vec3 linear=mix(c/12.92,pow((c+.055)/1.055,vec3(2.4)),step(vec3(.04045),c));
 COLOR=vec4(linear/1.12,sample_color.a*step(.001,COLOR.a));
}
"""
		pond_material.set_shader_parameter("pond",pond_view.get_texture())
	mask = owner._viewport(owner,Vector2i(720,540))
	mask.name = "ReflectionCover"
	scenery_view = owner._viewport(owner,Vector2i(720,540))
	scenery_view.name = "ReflectionScenery"
	copy = BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	var layer := (owner._bloom_overlay as ColorRect).get_parent()
	layer.add_child(copy)
	draws = Node2D.new()
	layer.add_child(draws)
	var numbers := CanvasLayer.new()
	numbers.name = "DamageNumbers"
	numbers.layer = layer.layer + 1
	numbers.follow_viewport_enabled = true
	owner.add_child(numbers)
	owner.get_viewport().set_meta(&"hot_damage_layer", numbers)
	hide()

func hide() -> void:
	copy.visible = false
	draws.visible = false
	mask.render_target_update_mode = SubViewport.UPDATE_DISABLED
	scenery_view.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _material(finish: float) -> ShaderMaterial:
	if not finishes.has(finish):
		var mat := ShaderMaterial.new()
		mat.shader = cover_shader
		mat.set_shader_parameter("finish",finish)
		mat.set_shader_parameter("polished_strength",.14 if scene == ARCHIVE else .215)
		finishes[finish] = mat
	return finishes[finish]

func _cover(item: Node2D, finish: float) -> void:
	var proxy := cover.sync_shape(item,mask,item.global_transform)
	if proxy == null:return
	proxy.material = _material(finish)
	proxy.z_index = 4096 if finish < 0. else item.z_index
	proxy.self_modulate.a = item.self_modulate.a * item.modulate.a

func _stage_floor() -> void:
	for entry: Array in floors.values():
		var item: Node2D = entry[0]
		if item is Sprite2D:
			if item.is_visible_in_tree() and screen.intersects(canvas * item.global_transform * item.get_rect()):
				_cover(item,entry[1])
			continue
		var id := item.get_instance_id()
		if not tiles.has(id):
			var proxy := FLOOR.new()
			proxy.setup(item)
			proxy.material = _material(entry[1])
			mask.add_child(proxy)
			tiles[id] = proxy
		tiles[id].sync()
		tiles[id].z_index = -1024 + item.z_index

func _stage_scenery(view: SubViewport) -> void:
	# Use the actual lit material without the foreground, numbers or weapon arc.
	scenery_view.size = view.size
	scenery_view.canvas_transform = view.get_final_transform()*canvas
	scenery_view.canvas_item_default_texture_filter = view.canvas_item_default_texture_filter
	scenery_sources.begin([])
	for entry: Array in scenery.values():
		var item: Node2D = entry[0]
		if not item.is_visible_in_tree():continue
		if item is Sprite2D:
			var bounds: Rect2 = canvas * item.global_transform * item.get_rect()
			if not screen.intersects(bounds):continue
		elif not screen.grow(96.).has_point(canvas*item.global_position):continue
		var source := scenery_sources.sync_shape(item,scenery_view,item.global_transform)
		if source == null:continue
		_cover(item,-1.)
		source.material = item.material
		source.texture_filter = item.texture_filter
		var tint := Color.WHITE
		var ancestor: Node = item
		while ancestor is CanvasItem:
			tint *= ancestor.modulate
			if ancestor.top_level:break
			ancestor = ancestor.get_parent()
		source.modulate = tint
		source.self_modulate = item.self_modulate
		source.z_index = item.z_index
		_mirror(item,item.global_position.y+entry[1],false,1.,entry)
	scenery_sources.finish()
	scenery_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if not scenery_sources._active.is_empty() else SubViewport.UPDATE_DISABLED

func _mirror(item: Node2D, foot: float, effect: bool, compression := COMPRESS, prop: Array = []) -> void:
	if (count >= LIMIT and prop.is_empty()) or not item.is_visible_in_tree():return
	var pose := canvas * item.global_transform
	var axis := canvas.origin.y + canvas.y.y * foot
	var flip := Transform2D(Vector2.RIGHT,Vector2(0,-compression),Vector2(0,axis*(1.+compression)))
	var reflected := flip * pose
	var wall: bool = not prop.is_empty() and prop[2]
	var wall_span := Vector2.ZERO
	if wall:
		var rect: Rect2 = pose * item.get_rect()
		wall_span = Vector2(rect.position.y,rect.size.y)/screen.size.y
		# Cover the sloping base plus the strip of floor in front of it.
		var stretch := 1.+(float(prop[3]) if prop[3]>0. else 76.)*canvas.y.y/rect.size.y
		reflected = Transform2D(Vector2.RIGHT,Vector2.DOWN*stretch,Vector2.DOWN*rect.position.y*(1.-stretch))*pose
	var proxy := mirrors.sync_shape(item,draws,reflected)
	if proxy == null:return
	var mat := proxy.material as ShaderMaterial
	var program := effect_shader if effect else MIRROR
	if mat.shader != program:
		mat.shader = program
		mat.set_shader_parameter("cover",mask.get_texture())
		mat.set_shader_parameter("snow",scene == SNOW)
		mat.set_shader_parameter("bog",scene == BOG)
		mat.set_shader_parameter("scenery",not prop.is_empty())
		if not prop.is_empty():
			mat.set_shader_parameter("lit_props",scenery_view.get_texture())
			proxy.z_index = -1
		if wall:
			mat.set_shader_parameter("lip",prop[3])
	if wall:mat.set_shader_parameter("wall_span",wall_span)
	mat.set_shader_parameter("compression",compression)
	if scene == BOG:
		mat.set_shader_parameter("origin",canvas.affine_inverse().origin)
		mat.set_shader_parameter("clock",clock)
	mat.set_shader_parameter("axis",axis/screen.size.y)
	mat.set_shader_parameter("world_size",screen.size/canvas.get_scale().abs())
	mat.set_shader_parameter("effect",effect)
	proxy.self_modulate.a = item.self_modulate.a * item.modulate.a
	count += 1

func stage(view: SubViewport, lights: Array[Dictionary], time: float) -> void:
	clock = time
	screen = view.get_visible_rect()
	canvas = view.get_canvas_transform()
	mask.size = Vector2i(screen.size.ceil())
	mask.canvas_transform = canvas
	cover.begin([])
	mirrors.begin([])
	count = 0
	_stage_floor()
	var near := screen.grow(96.)
	for pair: Array in actors.values():
		var actor: Node2D = pair[1]
		var item: Node2D = pair[0]
		if not is_instance_valid(actor) or not near.has_point(canvas * actor.global_position):continue
		# The wisp keeps the thin targeting sprite under the animated attack.
		# Use one silhouette, anchored at the same foot through both phases.
		if pair.size() == 3 and is_instance_valid(pair[2]):
			var beam: Line2D = pair[2]
			if beam.is_visible_in_tree() and beam.get_point_count() >= 2 and beam.width > 0. \
					and beam.modulate.a * beam.self_modulate.a >= .005:
				_mirror(beam,actor.global_position.y,true)
				continue
		if not item.is_visible_in_tree() or item.self_modulate.a * item.modulate.a < .005:continue
		_cover(item,-1.)
		_mirror(item,actor.global_position.y,false)
	for light in lights:
		var item := light.get("mask") as Node2D
		if not is_instance_valid(item) or actors.has(item.get_instance_id()):continue
		if not (item is Sprite2D or item is AnimatedSprite2D or item is Line2D or item is Polygon2D):continue
		var foot: float = light.position.y
		if light.get("airborne_fire",false):
			# The animation origin is the projectile, not its point on the floor.
			_mirror(item,foot+float(light.height)*UP_PROJECTION,true,1.)
			continue
		if "torchfire" in String(item.name).to_lower():
			foot = item.global_position.y + 44.
		elif item is Line2D and item.get_point_count() > 0:
			foot = maxf(item.to_global(item.points[0]).y,item.to_global(item.points[-1]).y)
		_mirror(item,foot,true)
	_stage_scenery(view)
	cover.finish()
	mirrors.finish()
	copy.visible = count > 0
	draws.visible = copy.visible
	mask.render_target_update_mode = SubViewport.UPDATE_ALWAYS if copy.visible else SubViewport.UPDATE_DISABLED
