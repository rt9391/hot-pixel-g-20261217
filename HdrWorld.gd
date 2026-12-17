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
 paused=true
 _active.set_process(false)
 print("VIEW ",view.name," ",view.use_hdr_2d," ",view.get_parent().material," ",view.get_parent().get_parent()," ",view.transparent_bg," root ",root.use_hdr_2d)
 for hdr in [false,true]:
  _active._set_world_hdr(hdr)
  for i in 7:await RenderingServer.frame_post_draw
  var img=view.get_texture().get_image()
  print("FORMAT ",img.get_format()," ",img.get_size()," ",img.get_pixel(480,360))
  root.get_texture().get_image().save_png(base+str(hdr)+".png")
  if hdr:
   var hi=0.
   var bright=0
   for y in range(0,img.get_height(),2):
    for x in range(0,img.get_width(),2):
     var c=img.get_pixel(x,y)
     hi=max(hi,c.r,c.g,c.b)
     if c.v>1.:bright+=1
   print("HDR_PEAK ",hi," pixels ",bright)
  img.convert(Image.FORMAT_RGBA8)
  img.save_png(base+str(hdr)+"-raw.png")
 var materials={}
 for node in world.find_children("*","CanvasItem",true,false):
  var mat=node.material as ShaderMaterial
  if mat and mat.shader and mat.shader.get_meta(&"hot_actor_normal_bound",false):
   materials[mat]=true
 for mat in materials:mat.set_shader_parameter("hot_height_debug",true)
 for i in 5:await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png(base+"-height.png")
 for mat in materials:mat.set_shader_parameter("hot_height_debug",false)
 for mode in [0,1,2,3]:
  _active.set_mode(mode)
  for i in 4:await RenderingServer.frame_post_draw
  print("SWITCH ",mode," ",view.use_hdr_2d," ",view.get_parent().material)
  if (mode==3)!=view.use_hdr_2d or (mode==3)!=(view.get_parent().material!=null):
   _fail("HDR mode state incorrect")
   return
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
