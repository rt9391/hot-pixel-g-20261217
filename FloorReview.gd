extends "FireReview.gd"

func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(1.0).timeout
	var focus := world.get_viewport().get_camera_2d().get_screen_center_position()
	await _measure_fire(world, focus)
	_rates()
	print("HOT_FIRE_FLOOR_PASS")
	quit()

func _measure_fire(world: Node2D, focus: Vector2) -> void:
	var lamp := _fixture(world, "res://GameElements/Breakables/Brazier.tscn", focus + Vector2(90, 40))
	var light := lamp.get_node("torch6_pointlight") as PointLight2D
	var flame := lamp.get_node("StaticBody2D/CollectableSprite") as AnimatedSprite2D
	await create_timer(0.2).timeout
	_active.set_process(false)
	var rc: Node = _active._rc
	var solids: Array[Dictionary] = _active._draw_height_mask().filter(func(item): return lamp.is_ancestor_of(item.caster.node))
	var pos := light.to_global(light.offset)
	light.set_process(false)
	light.get("_noise").seed = 12345
	light.set("_currentFlickerProgress",0.0)
	print("HOT_FIRE_PARAMS ",light.get("_minEnergy")," ",light.get("_maxEnergy")," ",light.get("Speed")," ",flame.sprite_frames.get_frame_count(flame.animation)," fps=",flame.sprite_frames.get_animation_speed(flame.animation))
	var ember := flame.get_node_or_null("BrazierEmbers") as Sprite2D
	var observed := {}
	var power: Array[float] = []
	var samples: Array[float] = []
	for i in 180:
		light.call("_process", 1.0 / 60.0)
		_active._time += 1.0 / 60.0
		_active._step_torch_levels(1.0 / 60.0)
		var lights: Array[Dictionary] = []
		for entry: Dictionary in _active._gather_lights():
			if entry.position.is_equal_approx(pos):
				lights.append(entry)
		if lights.is_empty():
			_fail("Missing brazier")
			return
		rc.stage_world(_active._bounds, lights, solids)
		await RenderingServer.frame_post_draw
		if ember != null and ember.is_visible_in_tree():
			observed[ember.frame] = true
		if i >= 30:
			power.append(lights[0].power)
			samples.append(_at_world(rc,rc.output.get_image(),pos+Vector2(30,15)).get_luminance())
	if observed.size() < 10:
		_fail("Brazier animation stalled")
		return
	print("HOT_FIRE_EMBERS ", observed.size()," ", flame.animation, " ",flame.is_playing()," scale ",flame.get_global_transform_with_canvas().get_scale())
	print("HOT_FIRE_FLOOR power=", _range(power)," floor=",_range(samples)," mean=",samples.reduce(func(a,b): return a+b)/samples.size())
	flame.pause()
	var view := world.get_viewport()
	var scale := view.get_texture().get_size() / view.get_visible_rect().size
	var center := Vector2i(flame.get_global_transform_with_canvas().origin * scale)
	var crop := Rect2i(center - Vector2i(58, 116), Vector2i(116, 145))
	var folder := OS.get_cmdline_user_args()[0]
	for i in flame.sprite_frames.get_frame_count(flame.animation):
		flame.set_frame_and_progress(i,0.0)
		await _settle_fire()
		var visual := view.get_texture().get_image().get_region(crop)
		visual.save_png(folder.path_join("brazier-%d.png" % i))
		print("HOT_FIRE_VISUAL ",i," ",_energy(visual))
	lamp.queue_free()
	var level := _fixture(world, "res://FX/level_up/level_up.tscn",focus)
	level.call("play_simple")
	await process_frame
	await process_frame
	print("HOT_FIRE_LEVEL_PATH ",level.get_class()," ",level.get("animation")," ",level.get("sprite_frames")," ",level.get("material")," ",level.get_node_or_null("BakedVfxDisplay"))
	var series := {}
	var empty: Array[Dictionary] = []
	for i in 110:
		await RenderingServer.frame_post_draw
		if not is_instance_valid(level):
			break
		var only: Array[Dictionary] = []
		for entry: Dictionary in _active._gather_lights(level):
			var mask := entry.get("mask") as CanvasItem
			if mask != null and (mask == level or level.is_ancestor_of(mask)):
				only.append(entry)
		rc.stage_world(_active._bounds,only,empty)
		var key := str(level.get("frame"))
		if not series.has(key):
			await _settle_fire()
			series[key] = [rc.mask_count,snappedf(_energy(rc.emission_view.get_texture().get_image()),0.01)]
	print("HOT_FIRE_LEVEL ",series)


func _rates() -> void:
	var base := OS.get_cmdline_user_args()[0].get_base_dir().get_base_dir()
	var scan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base.path_join("actor-rollout/scan.json")))
	for group in ["actors", "vfx"]:
		var records: Dictionary = BAKED_FRAMES._actor_resources if group == "actors" else BAKED_FRAMES._resources
		var rates := {}
		var missing := 0
		for key: String in records:
			var path := key
			var names: Dictionary = records[key]
			if group == "actors":
				names = names.animations
				path = scan.actors[key].frames if scan.actors.has(key) else key.get_basename() + ".tres"
			var owner: Resource
			if "::" in path:
				owner = load(path.get_slice("::",0))
			var frames := load(path) as SpriteFrames
			if frames == null:
				missing += names.size()
				continue
			for name: String in names:
				if not frames.has_animation(name):
					missing += 1
					continue
				var speed := frames.get_animation_speed(name)
				rates[speed] = int(rates.get(speed,0)) + 1
				if "/level_up/" in path:
					print("HOT_FIRE_LEVEL_RATE ",speed)
		print("HOT_FIRE_RATES ", group, " ", rates, " missing=",missing)
