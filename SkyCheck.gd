extends SceneTree
const LightRig=preload("runtime/WorldLights.gd")
func _initialize():run.call_deferred()
func run():
 for suffix in ["","_Green","_Lord_of_Greed","_Orbit_Lord","_Orbit_Lord_of_Greed","_Orbit_Purple","_Purple","_Purple_quick"]:
  var ball=load("res://GameElements/Kugelblitz"+suffix+".tscn").instantiate()
  for s in ball.find_children("*","CanvasItem",true,false):
   if s is AnimatedSprite2D or s is Sprite2D:
    var t=s.texture if s is Sprite2D else s.sprite_frames.get_frame_texture(s.animation,0)
    if t is AtlasTexture:t=t.atlas
    print("BALL ",suffix," ",ball.get_path_to(s)," ",s.get_class()," ",t.resource_path if t else "none"," ",s.material," ",s.modulate)
  var count=0
  for layer in ball.find_children("*","AnimatedSprite2D",true,false):
   var src=preload("runtime/Emission.gd").for_node(layer)
   if src!=null:count+=1
  print("ORB_COUNT ",suffix," ",count)
  ball.free()
 var vp=SubViewport.new()
 vp.size=Vector2i(360,240)
 vp.world_2d=World2D.new()
 vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
 root.add_child(vp)
 var w=Node2D.new()
 vp.add_child(w)
 var b=load("res://GameElements/Breakables/Barrel.tscn").instantiate()
 b.process_mode=Node.PROCESS_MODE_DISABLED
 b.position=Vector2(160,120)
 w.add_child(b)
 var ball=load("res://GameElements/Kugelblitz.tscn").instantiate()
 var core=ball.get_node("RayMover/Sprite2D")
 core.get_parent().remove_child(core)
 ball.free()
 core.process_mode=Node.PROCESS_MODE_DISABLED
 core.position=Vector2(260,120)
 w.add_child(core)
 var rig=LightRig.new()
 w.add_child(rig)
 rig.install(w,3)
 rig.set_process(false)
 rig._update_bounds()
 print("CORE ",core.global_position," ",core.material.shader.resource_path," ",core.material.shader.has_meta("hot_effect_emission")," ",core.material.get_shader_parameter("hot_fx_gain"))
 var ss=rig._draw_height_mask()
 rig._stage_ground(ss)
 var s=b.get_node("StaticBody2D/CollectableSprite")
 print("BAR ",s.global_position," ",s.offset," ",s.material.shader.get_meta("hot_actor_normal_bound",false)," ",root.get_visible_rect()," ",vp.get_texture().get_size())
 for e in ss:print("MASK ",e.center," ",e.size)
 for y in [55,-55,0]:
  var lights:Array[Dictionary]=[{"position":b.position+Vector2(0,y),"color":Color(1,.8,.55),"height":32.0 if y>0 else 49.0,"power":4.0,"radius":160.0}]
  if y==0:
   lights[0].position+=Vector2(0,55)
   lights.append(lights[0].duplicate())
   lights[1].height=32.
  for state in ["full","noao","clear"]:
   if state=="noao":RenderingServer.global_shader_parameter_set(&"hot_ground_bounds",Vector4.ZERO)
   var blocks:Array[Dictionary]=[]
   if state!="clear":blocks=ss
   rig._rc.stage_world(rig._bounds,lights,blocks)
   for i in 7:await RenderingServer.frame_post_draw
   if state=="full":
    var field=rig._rc.moment_view.get_texture().get_image()
    var rect=rig._rc.bounds
    var at=Vector2i((b.position-rect.position)/rect.size*Vector2(field.get_size()))
    var v=field.get_pixelv(at)
    var target=40.5 if y==0 else lights[0].height
    if abs(8192*v.a/max(v.b,.001)-target)>.12:
     print("HEIGHT_ERROR ",target," ",v)
    print("MOMENT ",y," ",v," lamp height ",8192*v.a/max(v.b,.001)," delta y ",128*v.g/max(.001,v.b))
   vp.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0]+"/"+str(y)+state+".png")
  rig._ground_rect=Rect2()
  rig._stage_ground(ss)
 var sources=rig._gather_lights()
 for src in sources:print("SOURCE ",src.position," ",src.power," ",src.get("mask"))
 rig._rc.stage_world(rig._bounds,sources,ss)
 for i in 8:await RenderingServer.frame_post_draw
 vp.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0]+"/ball.png")
 rig._rc.direct.get_image().save_png(OS.get_cmdline_user_args()[0]+"/direct.png")
 print("FRONT_OK")
 quit()
