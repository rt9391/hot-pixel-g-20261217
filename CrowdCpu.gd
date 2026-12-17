extends "FireReview.gd"

const WARMUP := 45
const SAMPLE_COUNT := 180


func _verify_launch() -> void:
	var world := await _enter_hall()
	await create_timer(.5).timeout
	var center := world.get_viewport().get_camera_2d().get_screen_center_position()
	paused = true
	_active.set_process(false)
	var actors := []
	var tracks := []
	var animations := {}
	var rc: Node = _active._rc
	for count in [0, 100, 300, 500]:
		while actors.size() < count:
			var j := actors.size()
			var node := _fixture(world, SKELETON, center + Vector2((j * 173) % 640 - 320, (j * 71) % 460 - 230))
			var mover := node.get_node("Skeleton2DMover") as RigidBody2D
			mover.freeze = true
			actors.append(mover)
			if j % 20 == 19:
				await process_frame
		await process_frame
		tracks.clear()
		animations.clear()
		for actor in actors:
			var found: Array = actor.get_parent().find_children("*", "", true, false).filter(func(n): return n.name == &"BakedActorDisplay")
			for track in found:
				track.set_process(false)
				var animation := _choose_animation(track)
				if animation != &"":
					track.sprite.animation = animation
					track.sprite.pause()
					track.sprite.set_frame_and_progress(0, 0.0)
				animations[str(animation)] = int(animations.get(str(animation), 0)) + 1
				tracks.append(track)
		for variant in (["held", "cycling"] if count == 500 else ["held"]):
			var samples := {"move": [], "keys": [], "refresh": [], "bounds": [], "lights": [], "casters": [], "stage": [], "total": [], "frame": []}
			var frame_keys := 0
			var last := Time.get_ticks_usec()
			var solids_count := 0
			for tick in range(-WARMUP, SAMPLE_COUNT):
				var started := Time.get_ticks_usec()
				for actor in actors:
					actor.position.x += .3 if tick % 20 < 10 else -.3
				var after_move := Time.get_ticks_usec()
				if variant == "cycling":
					for j in tracks.size():
						if posmod(tick + j, 10) == 0:
							var sprite: AnimatedSprite2D = tracks[j].sprite
							var size := sprite.sprite_frames.get_frame_count(sprite.animation)
							if size > 1:
								sprite.set_frame_and_progress((sprite.frame + 1) % size, 0.0)
								if tick >= 0:
									frame_keys += 1
				var after_keys := Time.get_ticks_usec()
				for track in tracks:
					track.refresh(.016)
				var after_refresh := Time.get_ticks_usec()
				_active._update_bounds()
				var after_bounds := Time.get_ticks_usec()
				var lights: Array[Dictionary] = _active._gather_lights()
				var after_lights := Time.get_ticks_usec()
				var solids: Array[Dictionary] = _active._draw_height_mask()
				var after_casters := Time.get_ticks_usec()
				rc.stage_world(_active._bounds, lights, solids)
				var after_stage := Time.get_ticks_usec()
				solids_count = solids.size()
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				if tick >= 0:
					samples.move.append((after_move - started) * .001)
					samples.keys.append((after_keys - after_move) * .001)
					samples.refresh.append((after_refresh - after_keys) * .001)
					samples.bounds.append((after_bounds - after_refresh) * .001)
					samples.lights.append((after_lights - after_bounds) * .001)
					samples.casters.append((after_casters - after_lights) * .001)
					samples.stage.append((after_stage - after_casters) * .001)
					samples.total.append((after_stage - started) * .001)
					samples.frame.append((now - last) * .001)
				last = now
			var report := {}
			for name in samples:
				var group: Array = samples[name]
				group.sort()
				report[name] = [group[SAMPLE_COUNT / 2], group[int(SAMPLE_COUNT * .95) - 1]]
			print("HOT_CROWD_CPU count=", count, " variant=", variant, " samples=", SAMPLE_COUNT,
				" tracks=", tracks.size(), " animations=", JSON.stringify(animations), " key_changes=", frame_keys,
				" solids=", solids_count, " casters=", rc.character_blocker_count, " p50_p95_ms=", JSON.stringify(report))
	if rc.character_blocker_count < 490 or tracks.size() < 490:
		_fail("Expected 500 actor tracks and 500 character blockers")
		return
	print("HOT_CROWD_CPU_PASS")
	quit()


func _choose_animation(track: Node) -> StringName:
	var fallback := &""
	for key in track.clips:
		var name := StringName(key)
		if not track.sprite.sprite_frames.has_animation(name) or track.sprite.sprite_frames.get_frame_count(name) < 2:
			continue
		if fallback == &"":
			fallback = name
		var lowered := str(name).to_lower()
		if "walk" in lowered or "move" in lowered or "run" in lowered:
			return name
	return fallback
