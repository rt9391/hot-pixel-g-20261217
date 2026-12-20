extends SceneTree

const LIGHTS := preload("WorldLights.gd")
const TITLE_LIGHTING := preload("RadianceTitle.gd")
const DAMAGE_NUMBER_MOTION := preload("DamageNumberMotion.gd")
const BAKED_FRAMES := preload("BakedFrames.gd")
const PIXEL_VIEWPORT := preload("PixelViewport.gd")
const TEXT_INDICATOR := "res://FX/text_indicator/text_indicator.tscn"
const TEXT_INDICATOR_STATE := [&"Lifetime", &"Icons", &"TextLabel", &"IconRect", &"animation_easing", &"_managed_by_pool"]
const WORLD_VIEW := NodePath("GlobalMenus/WorldRenderingViewports/NormalWorldContainer/NormalWorldViewport")
const WORLD_SCRIPT := "res://Scripts/world.gd"
const ENTER := NodePath("GlobalMenus/RegisterOfHallsMenu/RegisterFrame/EnterButton")
const CAMP_HERO := NodePath("Swordman_OverworldChar")
const PACK_HASH_ARG := "--hot-lighting-pack-sha256="

class LightingKeys extends Node:
	var lighting: Node

	func _input(event: InputEvent) -> void:
		if event is InputEventKey and event.keycode == KEY_F7 and event.pressed and not event.echo:
			if is_instance_valid(lighting):
				lighting.set_mode((lighting.mode + 1) % 4)
				print("HOT_GI_MODE ", ["native", "direct", "direct_and_bounce", "radiance_cascades"][lighting.mode])
				get_viewport().set_input_as_handled()

var _active: Node
var _snapshots_enabled := false
var _snapshot: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var arguments := OS.get_cmdline_user_args()
	var fingerprint := OS.get_environment("HOT_LIGHTING_PACK_SHA256")
	for argument in arguments:
		if argument.begins_with(PACK_HASH_ARG):
			fingerprint = argument.trim_prefix(PACK_HASH_ARG)
		elif argument.begins_with("--hot-snapshot-dir="):
			_snapshots_enabled = true
	if RegEx.create_from_string("^[0-9a-f]{64}$").search(fingerprint) == null:
		_fail("Start the lighting mod through Start-Mod.cmd so the game pack can be checked.")
		return
	OS.set_environment("HOT_LIGHTING_PACK_SHA256", fingerprint)
	var verifying := "--verify-entry" in arguments
	if verifying:
		var global := root.get_node_or_null("Global")
		if global != null and global.get("DontSaveOnQuit") is bool:
			global.set("DontSaveOnQuit", true)
	if not _start_game():
		_fail("Could not start the original game")
		return
	if verifying:
		await _verify_launch()


func _start_game() -> bool:
	var bake_script: Script = BAKED_FRAMES
	if not BAKED_FRAMES.prepare(bake_script.resource_path.get_base_dir()):
		return false
	node_added.connect(_on_native_world)
	var existing_logo := root.get_node_or_null("GlobalMenus/Logo") as Control
	if existing_logo != null:
		_attach_title.call_deferred(existing_logo)
	var existing_camp := root.get_node_or_null("Overworld") as Node2D
	if existing_camp != null:
		_watch_camp.call_deferred(existing_camp)
	return current_scene != null or change_scene_to_file(String(ProjectSettings.get_setting("application/run/main_scene"))) == OK


func _on_native_world(node: Node) -> void:
	if node.scene_file_path == TEXT_INDICATOR:
		if node.get_script() != DAMAGE_NUMBER_MOTION:
			var state: Array = []
			for property in TEXT_INDICATOR_STATE:
				state.append(node.get(property))
			node.set_script(DAMAGE_NUMBER_MOTION)
			for index in TEXT_INDICATOR_STATE.size():
				node.set(TEXT_INDICATOR_STATE[index], state[index])
		return
	if node is Control and node.scene_file_path == TITLE_LIGHTING.LOGO_SCENE:
		_attach_title.call_deferred(node)
		return
	if node is Node2D and node.scene_file_path == LIGHTS.CAMP_SCENE and node.get_parent() == root:
		_watch_camp.call_deferred(node)
		return
	if not node is Node2D or node.scene_file_path.is_empty() or node.get_parent() != root.get_node_or_null(WORLD_VIEW):
		return
	var script := node.get_script() as Script
	while script != null:
		if script.resource_path == WORLD_SCRIPT:
			_attach.call_deferred(node)
			return
		script = script.get_base_script()


func _attach(world: Node2D) -> void:
	if not is_instance_valid(world) or not world.is_inside_tree():
		return
	var camp := world.scene_file_path == LIGHTS.CAMP_SCENE and world.get_parent() == root
	if (camp and not world.is_visible_in_tree()) or (not camp and world.get_parent() != root.get_node_or_null(WORLD_VIEW)):
		return
	if not camp:
		var normal := world.get_viewport() as SubViewport
		var control := normal.get_parent().get_parent()
		if not control.has_node("PixelWorldViewport"):
			var sampling := PIXEL_VIEWPORT.new()
			sampling.name = "PixelWorldViewport"
			control.add_child(sampling)
			sampling.install(normal)
	var preferred_mode := LIGHTS.RADIANCE_MODE
	if is_instance_valid(_active):
		var previous := _active.get_parent()
		if previous == world:
			return
		preferred_mode = _active.mode
		if previous != null:
			_active.set_mode(0)
			previous.remove_child(_active)
		_active.queue_free()
	var lighting := LIGHTS.new()
	lighting.name = "WorldLighting"
	world.add_child(lighting)
	lighting.install(world, preferred_mode)
	_active = lighting
	var keys := LightingKeys.new()
	keys.process_mode = Node.PROCESS_MODE_ALWAYS
	keys.lighting = lighting
	root.add_child(keys)
	lighting.tree_exiting.connect(keys.queue_free)
	if _snapshots_enabled and not _install_snapshot(lighting):
		print("HOT_GI_SNAPSHOT_HOOK failed dir=", get_script().resource_path)
	print("HOT_GI_MODE ", ["native", "direct", "direct_and_bounce", "radiance_cascades"][lighting.mode],
		" world=", world.scene_file_path)


func _install_snapshot(lighting: Node) -> bool:
	# load() on an absolute script path outside res:// returns null here; compile the source by hand instead.
	var lighting_script: Script = LIGHTS
	var base := lighting_script.resource_path.get_base_dir().get_base_dir()
	var gi_path := base.path_join("runtime_snapshot/GiSnapshot.gd")
	if not FileAccess.file_exists(gi_path):
		return false
	var gi_script := GDScript.new()
	gi_script.source_code = FileAccess.get_file_as_string(gi_path)
	if gi_script.reload() != OK:
		return false
	if is_instance_valid(_snapshot):
		# Detach before freeing so the new node can keep the exact name "GiSnapshot".
		if _snapshot.get_parent() != null:
			_snapshot.get_parent().remove_child(_snapshot)
		_snapshot.queue_free()
		_snapshot = null
	_snapshot = gi_script.new()
	_snapshot.set("lighting", lighting)
	_snapshot.name = "GiSnapshot"
	root.add_child(_snapshot)
	lighting.tree_exiting.connect(_snapshot.queue_free)
	return true


func _watch_camp(camp: Node2D) -> void:
	if not is_instance_valid(camp) or not camp.is_inside_tree():
		return
	var refresh := _camp_visibility.bind(camp)
	if not camp.visibility_changed.is_connected(refresh):
		camp.visibility_changed.connect(refresh)
	_camp_visibility(camp)


func _camp_visibility(camp: Node2D) -> void:
	if camp.is_visible_in_tree():
		_attach.call_deferred(camp)


func _attach_title(logo: Control) -> void:
	if not is_instance_valid(logo) or not logo.is_inside_tree() or logo.has_node("RadianceTitle"):
		return
	var title := TITLE_LIGHTING.new()
	title.name = "RadianceTitle"
	if not title.install(logo):
		title.free()
		push_error("The native title did not expose its backdrop and flame layers")


func _verify_launch() -> void:
	var world := await _enter_hall()
	if world == null:
		_fail("Could not play into the original hall from the normal startup")
		return
	await create_timer(2.0).timeout
	if not is_instance_valid(_active) or _active.mode != LIGHTS.RADIANCE_MODE or int(_active.diagnostics().receivers) < 800:
		_fail("The playable entry did not attach the world light field")
		return
	for expected in [0, 1, 2, LIGHTS.RADIANCE_MODE]:
		var toggle := InputEventKey.new()
		toggle.keycode = KEY_F7
		toggle.pressed = true
		root.push_input(toggle)
		await process_frame
		if _active.mode != expected:
			_fail("F7 did not select the expected lighting mode")
			return
	var receiver: Sprite2D
	for sprite: Sprite2D in world.find_children("*", "Sprite2D", true, false):
		var material := sprite.material as ShaderMaterial
		if material != null and material.shader != null and material.shader.has_meta(&"hot_field_bound"):
			receiver = sprite
			break
	if receiver == null:
		_fail("No native surface with wrapped material was found")
		return
	var copy := receiver.duplicate(0) as Sprite2D
	copy.material = receiver.material.duplicate(true)
	world.add_child(copy)
	await process_frame
	await RenderingServer.frame_post_draw
	if copy.material.shader.code.count("global uniform sampler2D hot_scene_light :") != 1:
		_fail("A material copied by a later node was wrapped twice")
		return
	copy.queue_free()
	# Let the wave spawn and move with the normal game clock.
	await create_timer(7.0).timeout
	print("HOT_GI_DYNAMIC_MATERIAL_PASS copied_shader_declarations=1")
	print("HOT_GI_PLAY_PASS ", _active.diagnostics())
	quit()


func _enter_hall() -> Node2D:
	for frame in range(480):
		await process_frame
		var camp := root.get_node_or_null("Overworld")
		if camp != null:
			await create_timer(0.85).timeout
			var hero := camp.get_node_or_null(CAMP_HERO)
			if hero == null:
				return null
			if camp.get("current_player_character") == null:
				camp.switch_player_character(hero)
			camp.on_entrance_reached(hero.find_child("CharacterBody2D", true, false))
			break
	for attempt in range(140):
		await create_timer(0.1).timeout
		var view := root.get_node_or_null(WORLD_VIEW)
		if is_instance_valid(_active) and _active.get_parent() != null and _active.get_parent().get_parent() == view:
			return _active.get_parent() as Node2D
		var enter := root.get_node_or_null(ENTER) as BaseButton
		if enter != null and enter.is_visible_in_tree() and not enter.disabled:
			enter.pressed.emit()
	return null


func _fail(message: String) -> void:
	push_error(message)
	quit(2)
