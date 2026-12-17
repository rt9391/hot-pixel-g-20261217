extends "runtime/GlobalPlay.gd"

const SKELETON := "res://GameElements/Monsters/Stage01/Skeleton_basic.tscn"
const FIREBALL := "res://FX/fireball/fireball_red.tscn"
const FIRE_WALL := "res://GameElements/FireWall.tscn"


func _verify_launch() -> void:
	var world := await _enter_hall()
	if world == null or not is_instance_valid(_active):
		_fail("Could not enter the reference hall.")
		return
	await create_timer(0.4).timeout
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	paused = true
	_active.set_process(false)
	var rc: Node = _active._rc
	var viewport := world.get_viewport()
	var camera := viewport.get_camera_2d()
	var camera_pose := camera.global_transform
	camera.top_level = true
	camera.global_transform = camera_pose
	camera.force_update_scroll()
	var focus := camera.get_screen_center_position()
	var mask_fixture := _spawn(world, FIRE_WALL, focus)
	var wall := mask_fixture.get_node("WallMover/Sprite2D") as Sprite2D
	wall.frame = 5
	wall.scale = Vector2(0.15, 0.15)
	await process_frame
	var solids: Array[Dictionary] = []
	var energies: Array[float] = []
	for tick in 24:
		mask_fixture.global_position = focus + Vector2(0.31 * tick, 0.17 * tick)
		var lights: Array[Dictionary] = []
		for light: Dictionary in _active._gather_lights(mask_fixture):
			if light.get("mask") == wall:
				lights.append(light)
		rc.stage_world(_active._bounds, lights, solids)
		await RenderingServer.frame_post_draw
		var image: Image = rc.emission_view.get_texture().get_image()
		var energy := 0.0
		for y in image.get_height():
			for x in image.get_width():
				energy += image.get_pixel(x, y).get_luminance()
		energies.append(energy)
	mask_fixture.global_position = focus + Vector2(48.0, 0.0)
	wall.scale = Vector2(0.5, 0.5)
	await _camera_test(camera, camera_pose.origin, focus, rc)
	camera.global_position = camera_pose.origin
	camera.force_update_scroll()
	mask_fixture.queue_free()
	await process_frame
	var changes: Array[float] = []
	var mean := 0.0
	for i in energies.size():
		mean += energies[i]
		if i > 0:
			changes.append(absf(energies[i] - energies[i - 1]))
	mean /= energies.size()
	print("HOT_MOTION_MASK ", JSON.stringify({"mean": mean, "min": energies.min(), "max": energies.max(),
		"largest_step_pct": 100.0 * changes.max() / maxf(mean, 0.0001), "samples": energies.size()}))
	var bolts: Array[Node2D] = []
	var positions: Array[Vector2] = []
	for i in 72:
		_spawn(world, SKELETON, focus + Vector2((i % 12 - 5.5) * 30.0, (i / 12 - 2.5) * 32.0))
	for i in 28:
		var at := focus + Vector2((i % 7 - 3.0) * 45.0, (i / 7 - 1.5) * 42.0)
		bolts.append(_spawn(world, FIREBALL, at))
		positions.append(at)
	await process_frame
	RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
	RenderingServer.viewport_set_measure_render_time(rc.emission_view.get_viewport_rid(), true)
	rc.profile_gpu = true
	var frame_times: Array[float] = []
	var world_gpu: Array[float] = []
	var emission_gpu: Array[float] = []
	var rc_stage: Array[float] = []
	var rc_solve: Array[float] = []
	var latest := Time.get_ticks_usec()
	for tick in 130:
		camera.global_position = camera_pose.origin + Vector2(tick * 0.31, sin(tick * 0.05) * 13.0)
		camera.force_update_scroll()
		for i in bolts.size():
			bolts[i].global_position = positions[i] + Vector2(tick * 0.26, sin(tick * 0.05 + i) * 7.0)
		_active._update_field()
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if tick >= 38:
			frame_times.append((now - latest) * 0.001)
			world_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid()))
			emission_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rc.emission_view.get_viewport_rid()))
			rc_stage.append(rc.raster_cpu_ms)
			var gpu := _compute_ms(rc._rd)
			if gpu > 0.0:
				rc_solve.append(gpu)
		latest = now
	var report := {}
	for pair in [["frame", frame_times], ["world", world_gpu], ["emission", emission_gpu], ["stage", rc_stage], ["solve", rc_solve]]:
		if pair[1].is_empty():
			continue
		pair[1].sort()
		var samples: Array = pair[1]
		report[pair[0] + "_p50_ms"] = samples[samples.size() / 2]
		report[pair[0] + "_p95_ms"] = samples[floori((samples.size() - 1) * 0.95)]
	report["emitters"] = rc.emitter_count
	report["size"] = str(viewport.get_texture().get_size())
	report["window"] = str(root.size)
	print("HOT_MOTION_PERF ", JSON.stringify(report))
	quit()


func _spawn(world: Node2D, scene: String, at: Vector2) -> Node2D:
	var item := (load(scene) as PackedScene).instantiate() as Node2D
	item.position = world.to_local(at)
	item.process_mode = Node.PROCESS_MODE_DISABLED
	world.add_child(item)
	return item


func _camera_test(camera: Camera2D, at: Vector2, focus: Vector2, rc: Node) -> void:
	var previous: Array[float] = []
	var series: Array[float] = []
	for tick in 24:
		camera.global_position = at + Vector2(tick * 3.6, tick * 1.4)
		camera.force_update_scroll()
		_active._update_field()
		await RenderingServer.frame_post_draw
		var image: Image = rc.output.get_image()
		var samples: Array[float] = []
		for probe in 12:
			var target := focus + Vector2((probe % 4 - 0.5) * 23.0, (probe / 4 - 1.0) * 25.0)
			samples.append(_irradiance(image, rc.bounds, target))
		if not previous.is_empty():
			var change := 0.0
			var reference := 0.0
			for probe in samples.size():
				change += absf(samples[probe] - previous[probe])
				reference += maxf(0.05, previous[probe])
			series.append(100.0 * change / reference)
		previous = samples
	series.sort()
	print("HOT_MOTION_CAMERA ", JSON.stringify({"p50_step_pct": series[series.size() / 2],
		"max_step_pct": series.back(), "samples": series.size()}))


func _irradiance(image: Image, frame: Rect2, at: Vector2) -> float:
	var size := image.get_size()
	var index := ((at - frame.position) / frame.size * Vector2(size) - Vector2(0.5, 0.5))
	var p := Vector2i(index.floor()).clamp(Vector2i.ZERO, size - Vector2i(2, 2))
	var phase := index - Vector2(p)
	var a := image.get_pixelv(p).get_luminance()
	var b := image.get_pixelv(p + Vector2i.RIGHT).get_luminance()
	var c := image.get_pixelv(p + Vector2i.DOWN).get_luminance()
	var d := image.get_pixelv(p + Vector2i.ONE).get_luminance()
	return lerpf(lerpf(a, b, phase.x), lerpf(c, d, phase.x), phase.y)


func _compute_ms(device: RenderingDevice) -> float:
	var start := -1
	var finish := -1
	for index in device.get_captured_timestamps_count():
		var label := device.get_captured_timestamp_name(index)
		if label == "HOT_RC_seed_begin":
			start = device.get_captured_timestamp_gpu_time(index)
		elif label == "HOT_RC_solve_end":
			finish = device.get_captured_timestamp_gpu_time(index)
	return (finish - start) / 1000000.0 if start >= 0 and finish >= start else 0.0
