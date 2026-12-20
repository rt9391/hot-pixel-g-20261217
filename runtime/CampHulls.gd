extends RefCounted

const DIRECTIONS := ["S","SSW","SW","SWW","W","NWW","NW","NNW","N","NNE","NE","NEE","E","SEE","SE","SSE"]
var clips: Dictionary
var sky_override: Variant
var cast_sky := true
var cast_local := true
var count := 0

const MAX_BODIES := 512
const MAX_LAMPS := 64
const HEADER := 4+MAX_BODIES*2+2*MAX_LAMPS
const BIN_WORDS := 64
const BINS := 14*12
const BATTLE_BYTES := HEADER*16+BINS*BIN_WORDS*4
var battle: bool
var tracked := {}

class EnemyPose:
	var last_time := -1.0
	var yaw := 0.0
	var previous := -1
	var current := -1
	var changed := 0.0

	func update(time: float, facing: float, offset: int) -> float:
		var dt := time - last_time
		if current < 0 or dt > 0.15 or dt < 0.0:
			yaw = facing
			previous = offset
			current = offset
		else:
			yaw = rotate_toward(yaw, facing, TAU * 3.0 * dt)
			if current != offset:
				previous = current
				current = offset
				changed = last_time
		last_time = time
		return 1.0 if previous == current else smoothstep(0.0, 0.06, time - changed)

func _init(combat := false) -> void:
	battle = combat
	var path: String = get_script().resource_path.get_base_dir()
	var file := "BattleHulls.json" if battle else "CampHulls.json"
	clips = JSON.parse_string(FileAccess.get_file_as_string(path.path_join(file)))

func track(sprite: AnimatedSprite2D,actor: Node,bodies: Dictionary,ids: Dictionary) -> void:
	for name in ids:
		if clips.has(ids[name]):
			var player := "/playercharacters/" in actor.scene_file_path.to_lower()
			bodies[sprite.get_instance_id()] = [sprite,actor.get_instance_id(),ids,clips[ids[name]],
				null if player else EnemyPose.new()]
			return

func _combat(bodies: Dictionary,lights: Array[Dictionary],bounds: Rect2,data: PackedVector4Array,
		time: float) -> PackedByteArray:
	data.resize(HEADER)
	var bins := PackedInt32Array()
	bins.resize(BINS*BIN_WORDS)
	tracked.clear()
	var area := bounds.grow(96.)
	var cell := bounds.size.x/14.
	for entry: Array in bodies.values():
		var sprite: AnimatedSprite2D = entry[0]
		if tracked.has(entry[1]) or not sprite.is_visible_in_tree():continue
		var foot := sprite.get_parent().global_position as Vector2
		if not area.has_point(foot):continue
		var parts := String(sprite.animation).rsplit("_",true,1)
		var facing := DIRECTIONS.find(parts[-1])
		if facing<0:facing=0
		if sprite.flip_h:facing=-facing
		var key: String = entry[2].get(sprite.animation,"")
		var clip: Array = clips.get(key,entry[3])
		# An unbaked attack should not cycle through walking poses.
		var frame := sprite.frame % int(clip[1]) if clips.has(key) else 0
		var scale := maxf(.1,float(clip[2])*absf(sprite.global_scale.y))
		var yaw := facing*TAU/16.
		var offset := int(clip[0])+frame*1024
		var state: EnemyPose = entry[4]
		var shape := Vector4(scale,offset,1.,0.)
		if state:
			var blend := state.update(time,yaw,offset)
			yaw = state.yaw
			shape = Vector4(scale,state.previous,blend,1.)
		data[4+count] = Vector4(foot.x,foot.y,yaw,offset)
		data[4+MAX_BODIES+count] = shape
		var local := foot-bounds.position
		var reach := 46.*scale+96.
		var lo := Vector2i(((local-Vector2.ONE*reach)/cell).floor()).max(Vector2i.ZERO)
		var hi := Vector2i(((local+Vector2.ONE*reach)/cell).floor()).min(Vector2i(13,11))
		for y in range(lo.y,hi.y+1):
			for x in range(lo.x,hi.x+1):
				var start := (x+14*y)*BIN_WORDS
				if bins[start]>=BIN_WORDS-1:continue
				bins[start]+=1
				bins[start+bins[start]]=count
		tracked[entry[1]]=true
		count+=1
		if count==MAX_BODIES:break
	var n := 0
	var fire_bits := PackedInt32Array([0,0])
	for light in lights:
		if light.receivers.x<=.5 or light.get("local_light",false) or light.power<=.01:continue
		var p: Vector2 = light.position
		# The sign selects the RadianceSplat profile, magnitude is source power.
		var glow := bool(light.get("fire_glow",false)) or bool(light.get("player_fill",false))
		var power: float = -light.power if glow else light.power
		if light.get("floor_fire",false):
			fire_bits[n >> 5] |= 1 << (n & 31)
		data[4+2*MAX_BODIES+n]=Vector4(p.x,p.y,maxf(light.height,1.),power)
		var ink: Color = light.color
		# Positive: splat core radius; negative: sprite footprint estimate.
		var radius := .5*clampf(float(light.radius)*.115,10.,21.)
		if light.get("mask") != null:radius = -float(light.radius)
		data[4+2*MAX_BODIES+MAX_LAMPS+n] = Vector4(ink.r,ink.g,ink.b,radius)
		n+=1
		if n==MAX_LAMPS:break
	data[3]=Vector4(count,n,float(cast_sky),float(cast_local))
	var bytes := data.to_byte_array()
	bytes.encode_s32(32,fire_bits[0])
	bytes.encode_s32(36,fire_bits[1])
	bytes.append_array(bins.to_byte_array())
	return bytes

func stage(bodies: Dictionary, lights: Array[Dictionary], fire: AnimatedSprite2D,
		sky: Vector4, bounds: Rect2, time: float, reach: float, ledge_height := 0.) -> PackedByteArray:
	# Matches CampHulls.glslinc. Only poses and lights change per frame.
	var data := PackedVector4Array()
	data.resize(36)
	data[0] = sky if sky_override == null else sky_override
	data[1] = Vector4(bounds.position.x,bounds.position.y,bounds.size.x/224.,reach)
	count = 0
	if battle:
		data[2] = Vector4(0.,0.,ledge_height,0.)
		return _combat(bodies,lights,bounds,data,time)
	for sprite: AnimatedSprite2D in bodies.values():
		if not sprite.is_visible_in_tree():continue
		var body := sprite.get_parent() as CharacterBody2D
		var parts := String(sprite.animation).rsplit("_",true,1)
		var key := String(body.get_parent().name)+"/"+parts[0]
		if parts.size()!=2 or not clips.has(key):continue
		var facing := DIRECTIONS.find(parts[1])
		if facing < 0:continue
		var clip: Array = clips[key]
		var frame := sprite.frame
		var frames := sprite.sprite_frames.get_frame_count(sprite.animation)
		if frames != int(clip[1]):frame = floori(frame * float(clip[1])/frames)
		var foot := body.global_position
		data[4+count] = Vector4(foot.x,foot.y,facing*TAU/16.,int(clip[0])/4+frame*1024)
		count += 1
	var others := 0
	for light in lights:
		if light.receivers.x <= 0.5:continue
		var p: Vector2 = light.position
		var source := Vector4(p.x,p.y,light.height,light.power)
		if light.mask == fire:
			data[2] = source
		elif others < 16:
			data[20+others] = source
			others += 1
	data[3] = Vector4(count,others,float(cast_sky),float(cast_local))
	return data.to_byte_array()
