extends "FireReview.gd"

const WARMUP := 30
const SAMPLES := 180


func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(.5).timeout
	var center := world.get_viewport().get_camera_2d().get_screen_center_position()
	paused = true
	_active.set_process(false)
	var actors := []
	for j in 500:
		var node := _fixture(world, SKELETON, center + Vector2((j * 173) % 640 - 320, (j * 71) % 460 - 230))
		var mover := node.get_node("Skeleton2DMover") as RigidBody2D
		mover.freeze = true
		actors.append(mover)
		if j % 20 == 19:
			await process_frame
	await process_frame
	var rc: Node = _active._rc
	var lights: Array[Dictionary] = _active._gather_lights()
	var previous_times := []
	var current_times := []
	var compared := 0
	var mismatches := 0
	for tick in range(-WARMUP, SAMPLES):
		for actor in actors:
			actor.position.x += .3 if tick % 20 < 10 else -.3
		if tick == 2:
			actors[0].hide()
		if tick == 3:
			actors[0].show()
		if tick == 4:
			actors[1].rotation = .35
			actors[1].scale = Vector2(1.25, .8)
		if tick == 5:
			actors[2].position += Vector2(4000, 4000)
		if tick == 8:
			actors[2].position -= Vector2(4000, 4000)
		var verify := tick in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 90, 179]
		var previous: Array[Dictionary]
		var current: Array[Dictionary]
		var first_snapshot := []
		var start: int
		var previous_us: int
		var current_us: int
		if posmod(tick, 2) == 0:
			start = Time.get_ticks_usec()
			previous = _active._diagnostic_previous_collect()
			previous_us = Time.get_ticks_usec() - start
			if verify:
				first_snapshot = _snapshot(previous)
			start = Time.get_ticks_usec()
			current = _active._draw_height_mask()
			current_us = Time.get_ticks_usec() - start
			if verify:
				mismatches += _differences(first_snapshot, current)
		else:
			start = Time.get_ticks_usec()
			current = _active._draw_height_mask()
			current_us = Time.get_ticks_usec() - start
			if verify:
				first_snapshot = _snapshot(current)
			start = Time.get_ticks_usec()
			previous = _active._diagnostic_previous_collect()
			previous_us = Time.get_ticks_usec() - start
			if verify:
				mismatches += _differences(first_snapshot, previous)
		if verify:
			compared += first_snapshot.size()
		rc.stage_world(_active._bounds, lights, current)
		await RenderingServer.frame_post_draw
		if tick >= 0:
			previous_times.append(previous_us * .001)
			current_times.append(current_us * .001)
	previous_times.sort()
	current_times.sort()
	print("HOT_CROWD_COLLECT_AB samples=", SAMPLES, " previous_p50=", previous_times[SAMPLES / 2],
		" current_p50=", current_times[SAMPLES / 2], " previous_p95=", previous_times[int(SAMPLES * .95) - 1],
		" current_p95=", current_times[int(SAMPLES * .95) - 1], " compared=", compared,
		" mismatches=", mismatches, " casters=", rc.character_blocker_count)
	if mismatches != 0 or compared < 5000 or rc.character_blocker_count < 490:
		_fail("The candidate changed the collected caster list")
		return
	print("HOT_CROWD_COLLECT_AB_PASS")
	quit()


func _snapshot(solids: Array[Dictionary]) -> Array:
	var result := []
	for solid in solids:
		result.append([solid.caster, solid.center, solid.size])
	return result


func _differences(expected: Array, solids: Array[Dictionary]) -> int:
	if expected.size() != solids.size():
		return 1
	var failures := 0
	for i in solids.size():
		var solid: Dictionary = solids[i]
		if expected[i][0] != solid.caster or expected[i][1] != solid.center or expected[i][2] != solid.size:
			failures += 1
	return failures
