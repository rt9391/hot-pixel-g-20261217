extends "FireReview.gd"
func _verify_launch():
 var level=OS.get_cmdline_user_args()[-1].trim_prefix("--map=")
 for i in 500:
  if is_instance_valid(_active):break
  await process_frame
 await create_timer(0.9).timeout
 var camp=root.get_node("Overworld")
 report(camp)
 if level=="":
  for layout in ["dlc_archives/floor_archives","dlc_bogsnbooks/floor_bog","dlc_supporter/training_grounds/Floor_training"]:
   var layout_path="res://dlcs/"+layout+".tscn"
   if not ResourceLoader.exists(layout_path):continue
   var scene=load(layout_path).instantiate()
   for tile in scene.find_children("*","TileMap",true,false):
    _active._materials.apply(tile,false,null)
    print("GROUND_DLC ",layout," ",tile.name," ",tile.material.get_shader_parameter("hot_ground_wet"))
   scene.free()
 var path="res://world"+level+".tscn"
 camp.switch_player_character(camp.get_node(CAMP_HERO))
 var state=load(path).get_state()
 for k in state.get_node_property_count(0):
  if state.get_node_property_name(0,k)==&"WorldIdentifier":
   root.find_child("WorldPool",true,false).call("enterWorld",state.get_node_property_value(0,k),false)
   break
 for i in 120:
  if is_instance_valid(_active) and _active.get_parent().scene_file_path==path:break
  await create_timer(.1).timeout
 var world=_active.get_parent()
 var view=world.get_viewport()
 var center=view.get_camera_2d().get_screen_center_position()
 var barrel=_fixture(world,"res://GameElements/Breakables/Barrel.tscn",center+Vector2(45,26))
 await create_timer(1.).timeout
 report(world)
 var base=OS.get_cmdline_user_args()[0]+"/scene"+level
 view.get_texture().get_image().save_png(base+".png")
 _active._ground.get_texture().get_image().save_png(base+"-mask.png")
 var count=_active._ground_batch.visible_instance_count
 var mat=barrel.get_node("StaticBody2D/CollectableSprite").material
 print("BARREL_BIND ",mat.get_shader_parameter("hot_ground_wet"))
 paused=true
 _active.set_process(false)
 print("KEYS ",_active._rc._moments.visible_instance_count," ",_active._sky_profile())
 RenderingServer.global_shader_parameter_set(&"hot_sky",Vector4.ZERO)
 for frame in 4:await RenderingServer.frame_post_draw
 view.get_texture().get_image().save_png(base+"-off.png")
 if level=="":
  var lamps:Array[Dictionary]=[{"position":center+Vector2(26,-46),"color":Color(1,.59,.24),"power":3.2,"radius":155.}]
  var blockers=_active._draw_height_mask()
  _active._rc.stage_world(_active._bounds,lamps,blockers)
  for i in 8:await RenderingServer.frame_post_draw
  view.get_texture().get_image().save_png(base+"-lamp-old.png")
  RenderingServer.global_shader_parameter_set(&"hot_sky",_active._sky_profile())
  for i in 6:await RenderingServer.frame_post_draw
  view.get_texture().get_image().save_png(base+"-lamp.png")
  var field=_active._rc.moment_view.get_texture().get_image()
  var direct=_active._rc.direct.get_image()
  for offset in [Vector2(0,40),Vector2(35,0),Vector2(-35,0),Vector2(0,-40)]:
   var rc=_active._rc.bounds
   var at=Vector2i((lamps[0].position+offset-rc.position)/rc.size*Vector2(field.get_size()))
   var v=field.get_pixelv(at)
   print("KEY_OFFSET ",offset," ",128*Vector2(v.r,v.g)/max(.001,v.b)," ",direct.get_pixelv(at))
  RenderingServer.global_shader_parameter_set(&"hot_key_bounds",Vector4.ZERO)
  for i in 5:await RenderingServer.frame_post_draw
  view.get_texture().get_image().save_png(base+"-skyonly.png")
 print("GROUND_DONE ",path)
 quit()
func report(world):
 var stats={}
 for node in world.find_children("*","CanvasItem",true,false):
  var m=node.material as ShaderMaterial
  if not m:continue
  var v=m.get_shader_parameter("hot_ground_wet")
  if v!=null:stats[v]=stats.get(v,0)+1
  if node is TileMap or node.name==&"CollectableSprite":print("GROUND_NODE ",node.get_path()," ",v)
 print("GROUND_RESULT ",world.scene_file_path," ",stats," instances ",_active._ground_batch.visible_instance_count)
