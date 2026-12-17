extends RefCounted

const BRAZIER := preload("BrazierFlame.gd")
const LIMIT := 192
# Peak radius, displacement, and fraction of the authored animation.
const IMPACTS := {
	"res://FX/explosion/explosion_1_ability.tscn": Vector3(142.0,2.65,0.57),
	"res://FX/explosion/explosion_1.tscn": Vector3(98.0,1.85,0.49),
	"res://FX/explosion/explosion_grenade.tscn": Vector3(54.0,1.05,0.38),
	"res://FX/blast/blast_arcane.tscn": Vector3(96.0,1.65,0.62),
}
enum Kind { WAVE, HEARTH, TORCH, POOL, COLUMN }
var emitters := {}
var jets := PackedVector3Array()
var field: SubViewport
var batch: MultiMesh
var ink: ShaderMaterial
var resolve: ShaderMaterial
var copy: BackBufferCopy
var quad: ColorRect
var enabled := true
var count := 0
var waves := 0
var region := Rect2()
var screen := Rect2()
var scale := Vector2.ONE
var bias := Vector2.ZERO

func install(owner: Node) -> void:
	field = owner._viewport(owner,Vector2i(480,270))
	field.name = "AirVectors"
	batch = MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_custom_data = true
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	batch.mesh = mesh
	batch.instance_count = LIMIT
	ink = ShaderMaterial.new()
	ink.shader = preload("AirStamp.gdshader")
	var draw := MultiMeshInstance2D.new()
	draw.multimesh = batch
	draw.material = ink
	field.add_child(draw)
	var layer := CanvasLayer.new()
	layer.name = "AirComposite"
	layer.layer = 2
	owner.add_child(layer)
	copy = BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	layer.add_child(copy)
	quad = ColorRect.new()
	quad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	resolve = ShaderMaterial.new()
	resolve.shader = preload("AirResolve.gdshader")
	resolve.set_shader_parameter("shifts",field.get_texture())
	quad.material = resolve
	layer.add_child(quad)
	hide()

func track(node: Node) -> void:
	var path := node.scene_file_path
	var kind := -1
	if node is BRAZIER:
		kind = Kind.HEARTH
	elif node is AnimatedSprite2D:
		if path in IMPACTS:
			kind = Kind.WAVE
		elif "torchfire" in str(node.name).to_lower():
			kind = Kind.TORCH
		elif path in ["res://FX/fire/fire_column.tscn","res://FX/fire/fireburst.tscn","res://FX/fire/flame_strike.tscn"]:
			kind = Kind.COLUMN
	elif path.begins_with("res://GameElements/EnvironmentalEffects/FirePatch"):
		var animation := node.get_node_or_null("FirePatch/Animation")
		if animation is AnimatedSprite2D:
			node = animation
			kind = Kind.POOL
	if kind>=0:
		var id := node.get_instance_id()
		emitters[id] = [node,kind,float(id%199)*0.17,IMPACTS.get(path,Vector3.ZERO)]

func hide() -> void:
	count=0
	waves=0
	if not is_instance_valid(field):return
	copy.visible = false
	quad.visible = false
	field.render_target_update_mode = SubViewport.UPDATE_DISABLED
	batch.visible_instance_count = 0

func stage(view: SubViewport, clock_s: float) -> void:
	if not enabled:
		hide()
		return
	screen = view.get_visible_rect()
	var size := Vector2i((screen.size*0.5).ceil()).max(Vector2i.ONE)
	var padded := size+Vector2i(2,2)
	if field.size != padded:field.size=padded
	scale = Vector2(size)/screen.size.max(Vector2.ONE)
	count=0
	waves=0
	region=Rect2()
	var canvas := view.get_canvas_transform()
	var zoom := canvas.get_scale().abs()
	# Stabilize the half-resolution grid in world space. The guard texels
	# keep bilinear reads valid when the nearest grid phase wraps.
	var phase_px := canvas.origin*scale
	bias = Vector2.ONE+(phase_px.round()-phase_px)
	var records := emitters.values()
	for record: Array in records:
		if count>=LIMIT:break
		if record[1]!=Kind.WAVE:continue
		var profile:Vector3=record[3]
		if profile.z<=0.0:continue
		var sp := record[0] as AnimatedSprite2D
		if not is_instance_valid(sp) or not sp.is_visible_in_tree() or not sp.is_playing():continue
		if sp.sprite_frames==null or not sp.sprite_frames.has_animation(sp.animation):continue
		var phase := (sp.frame+sp.frame_progress)/maxf(1.0,sp.sprite_frames.get_frame_count(sp.animation))
		var t := clampf(phase/profile.z,0.0,1.0)
		if t>=1.0:continue
		var amplitude := profile.y*smoothstep(0.0,0.105,t)*(1.0-smoothstep(0.32,1.0,t))
		var reach := profile.x*clampf(sp.global_scale.abs().x,0.75,1.25)
		var radius := reach*(0.075+0.925*t*(1.38-0.38*t))
		var width := maxf(6.0,reach*0.061)*(1.0+0.58*t)
		# Only rasterize the area reached by the front, including its soft edge.
		var extent := radius+width*2.8
		_stamp(canvas*sp.global_position,zoom*extent,Color(radius/extent,amplitude,width/extent,0.0))
	waves=count
	for record: Array in records:
		if count>=LIMIT:break
		if record[1]==Kind.WAVE:continue
		var item := record[0] as Node2D
		if not is_instance_valid(item) or not item.is_visible_in_tree():continue
		var at := canvas*item.global_position
		var opacity := clampf(item.modulate.a*item.self_modulate.a,0.0,1.0)
		var seed: float = record[2]
		match record[1]:
			Kind.HEARTH:_stamp(at-Vector2(0,12)*zoom,zoom*Vector2(14,23),Color(0,.62*opacity,1.15,seed))
			Kind.TORCH:
				var torch := item as AnimatedSprite2D
				_stamp(canvas*torch.to_global(torch.offset)-Vector2(0,10)*zoom,zoom*Vector2(10,19),Color(0,.48*opacity,1.0,seed))
			Kind.POOL,Kind.COLUMN:
				var flame := item as AnimatedSprite2D
				var column: bool = record[1]==Kind.COLUMN
				if flame.sprite_frames==null or not flame.sprite_frames.has_animation(flame.animation):continue
				var phase := (flame.frame+flame.frame_progress)/maxf(1.0,flame.sprite_frames.get_frame_count(flame.animation))
				if column or flame.animation==&"end":opacity*=1.0-smoothstep(.45,1.0,phase)
				if column or flame.animation==&"start":opacity*=smoothstep(0,.35,phase)
				var half := (Vector2(22,42) if column else Vector2(26,22))*zoom
				_stamp(at-Vector2(0,half.y*.73),half,Color(0,.72*opacity,1.4,seed))
	for jet in jets:
		if count>=LIMIT:break
		_stamp(canvas*Vector2(jet.x,jet.y)-zoom*Vector2(0,8),zoom*Vector2(19,21),Color(0,jet.z,1.0,0))
	if count==0:
		hide()
		return
	ink.set_shader_parameter("clock_s",clock_s)
	batch.visible_instance_count=count
	field.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	resolve.set_shader_parameter("logical_size",screen.size)
	resolve.set_shader_parameter("field_map",Vector4(size.x,size.y,bias.x,bias.y))
	region=region.grow(6.0).intersection(screen)
	quad.position=region.position
	quad.size=region.size
	copy.visible=true
	quad.visible=true

func _stamp(at: Vector2, half_size: Vector2, value: Color) -> void:
	if count>=LIMIT or value.g<0.02:return
	var area := Rect2(at-half_size,half_size*2.0)
	if not area.intersects(screen):return
	region=area if count==0 else region.merge(area)
	batch.set_instance_transform_2d(count,Transform2D(0.0,area.size*scale,0.0,at*scale+bias))
	batch.set_instance_custom_data(count,value)
	count+=1
