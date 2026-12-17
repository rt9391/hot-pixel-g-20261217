extends "runtime/GlobalPlay.gd"

# Isolated smoke test only. Advance simulation and sustain the test character.
# Do not compare frame times in this accelerated run with real-time play.
const RUN_TIME := 615.0
const MOVEMENT_ACTIONS := [&"left", &"right", &"up", &"down"]
const ROUTE := [Vector2(65, 0), Vector2(65, 57), Vector2(-15, 57), Vector2(-62, 10),
	Vector2(-62, -48), Vector2(15, -48)]

var _world: Node2D
var _draws := {}
var _checkpoints: Array[Dictionary] = []
var _selections: Array[String] = []


func _verify_launch() -> void:
	_world = await _enter_hall()
	if _world == null or not is_instance_valid(_active) or _active.mode != LIGHTS.RADIANCE_MODE:
		_fail("Could not enter Haunted Caverns with the lighting mod enabled")
		return
	var hero: Node = _world.get("Player")
	var mover := hero.get_node_or_null("KinematicMover") as Node2D
	var driver := hero.find_child("PlayerInput", true, false)
	var health := hero.call("getChildNodeWithMethod", "get_health") as Node
	if mover == null or driver == null or health == null or driver.get("mouse_only_mode"):
		_fail("Could not exercise the native movement, attack and health paths")
		return
	node_added.connect(_observe_draw)
	if not driver.get("autoEmitToggle"):
		await _tap_action(&"AutoFire")
	if not driver.get("auto_aim"):
		await _tap_action(&"AutoAim")
	if not driver.get("autoEmitToggle") or not driver.get("auto_aim"):
		_fail("Native automatic attack and aim did not respond to input")
		return

	var output := OS.get_cmdline_user_args()[0]
	var start := float(_world.get("current_world_time"))
	var last_position := mover.global_position
	var origin := last_position
	var total_distance := 0.0
	var previous_health := int(health.call("get_health"))
	var initial_health := previous_health
	var lowest_health := previous_health
	var damage_frames := 0
	var route_index := 0
	var movement := Vector2.ZERO
	var progress := 0.0
	var waypoint_time := 0.0
	var next_capture := 30.0
	Engine.time_scale = 8.0
	var hp_key := ""
	for prop in health.get_property_list():
		if str(prop.name).to_lower() in ["health","_health","currenthealth","_currenthealth","_current_health","current_health"] and health.get(prop.name)==initial_health:
			hp_key = str(prop.name)
	print("HOT_FIRE_HEALTH ",hp_key, " hp=",initial_health)

	var last_game_time := start
	var frozen_time := 0.0
	while progress < RUN_TIME and is_instance_valid(health) and is_instance_valid(mover):
		await process_frame
		if not is_instance_valid(_world) or not is_instance_valid(mover) or not is_instance_valid(health):
			break
		if not paused:
			Engine.time_scale = 10.0
		var game_time := float(_world.get("current_world_time"))
		if game_time <= last_game_time:
			frozen_time += root.get_process_delta_time()
			if frozen_time >= 0.75 and _select_trait():
				frozen_time = 0.0
			if frozen_time >= 3.0 and paused:
				print("HOT_FIRE_TEST_RESUME time=",game_time)
				paused = false
				frozen_time=0.
			if frozen_time>=45.0: break
		else:
			frozen_time = 0.0
		last_game_time = game_time
		progress = game_time - start
		var pos := mover.global_position
		total_distance += pos.distance_to(last_position)
		last_position = pos
		var hp := int(health.call("get_health"))
		if hp>0 and hp<initial_health and not hp_key.is_empty():
			health.set(hp_key,initial_health)
		if hp < previous_health:
			damage_frames += 1
		lowest_health = mini(lowest_health, hp)
		previous_health = hp
		if hp <= 0:
			break
		var offset: Vector2 = origin + ROUTE[route_index] - pos
		if offset.length() < 12.0 or progress - waypoint_time > 2.1:
			route_index = (route_index + 1) % ROUTE.size()
			waypoint_time = progress
			offset = origin + ROUTE[route_index] - pos
		var direction := offset.normalized()
		if progress >= 12.0:
			direction = _steer_away_from_nearby_enemies(pos, direction)
		if progress>335.0: direction = Vector2.ZERO
		if not direction.is_equal_approx(movement):
			_set_movement(direction)
			movement = direction
		if progress >= next_capture:
			print("HOT_FIRE_LONG t=",int(progress)," hp=",hp," kills=",_world.get("KillCount")," shaders=",_active._materials._shaders.size()," misses=",BAKED_FRAMES.page_misses," bytes=",BAKED_FRAMES._page_bytes," load_ms=",BAKED_FRAMES.load_usec/1000.0)
			next_capture += 30.0
	_set_movement(Vector2.ZERO)
	var result := {"seconds": snappedf(progress, 0.1), "movement": snappedf(total_distance, 0.1),
		"kills": int(_world.get("KillCount")) if is_instance_valid(_world) else 0,
		"experience": int(_world.get("Experience")) if is_instance_valid(_world) else 0,
		"level": int(_world.get("Level")) if is_instance_valid(_world) else 0,
		"initial_health": initial_health, "lowest_health": lowest_health, "end_health": previous_health,
		"damage_frames": damage_frames, "selections": _selections, "draws": _draws,
		"captures": _checkpoints}
	var evidence := FileAccess.open(output.path_join("playthrough.json"), FileAccess.WRITE)
	evidence.store_string(JSON.stringify(result, "\t"))
	evidence.close()
	print("HOT_NATIVE_COMBAT ", JSON.stringify(result))
	if progress >= RUN_TIME - 0.1 and total_distance > 150.0 and result.kills > 0 and not _draws.is_empty():
		print("HOT_FIRE_LONG_PASS")
		quit()
	else:
		_fail("The playthrough ended before showing movement, a native kill and rendered effects")


func _tap_action(action: StringName) -> void:
	await process_frame
	Input.action_press(action)
	await process_frame
	Input.action_release(action)
	await process_frame


func _set_movement(direction: Vector2) -> void:
	var strengths := [-direction.x, direction.x, -direction.y, direction.y]
	for i in MOVEMENT_ACTIONS.size():
		if strengths[i] > 0.1:
			Input.action_press(MOVEMENT_ACTIONS[i], strengths[i])
		elif Input.is_action_pressed(MOVEMENT_ACTIONS[i]):
			Input.action_release(MOVEMENT_ACTIONS[i])


func _select_trait() -> bool:
	for item in root.find_children("*", "Button", true, false):
		if not item.is_visible_in_tree() or item.disabled:
			continue
		var script := item.get_script() as Script
		if script != null and script.resource_path == "res://UI/TraitSelectionBtn.gd":
			var selected_trait: Resource = item.get("Trait")
			if selected_trait == null:
				continue
			_selections.append(str(selected_trait.get("Name")))
			item.pressed.emit()
			return true
	return false


func _steer_away_from_nearby_enemies(position: Vector2, direction: Vector2) -> Vector2:
	var locators: Object = _world.get("Locators")
	var neighbors: Array = locators.call("get_gameobjects_in_circle", "Enemies", position, 44.0)
	var away := Vector2.ZERO
	for enemy: Node in neighbors:
		var separation := position - Vector2(enemy.get("trackedGlobalPosition"))
		away += separation.normalized() * (1.0 - minf(separation.length(), 44.0) / 44.0)
	return (direction + away * 1.5).normalized()


func _observe_draw(node: Node) -> void:
	if not (node is Sprite2D or node is AnimatedSprite2D or node is Polygon2D or node is Line2D or node is GPUParticles2D):
		return
	if not _world.is_ancestor_of(node) or _active.is_ancestor_of(node):
		return
	var path := node.scene_file_path
	var parent := node.get_parent()
	while path.is_empty() and parent != null and parent != _world:
		path = parent.scene_file_path
		parent = parent.get_parent()
	if path.is_empty():
		return
	await process_frame
	if not is_instance_valid(node):
		return
	var material := node.material as ShaderMaterial
	if material == null or material.shader == null:
		return
	var shader := material.shader
	if shader.has_meta(&"hot_procedural_fx") or shader.has_meta(&"hot_authored_frame") or shader.has_meta(&"hot_frame_particles"):
		_draws[path] = int(_draws.get(path, 0)) + 1


