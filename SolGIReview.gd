extends "FireReview.gd"

const HIT := "res://FX/small_explosion_hit.tscn"
const HIT_MIX := [HIT, "res://FX/small_explosion_hit_blue.tscn", "res://FX/small_explosion_hit_green.tscn"]
const SAMPLE_COUNT := 120


func _verify_launch() -> void:
	seed(18421)
	var world := await _enter_hall()
	if world == null:
		_fail("Missing hall")
		return
	await create_timer(.5).timeout
	var args := OS.get_cmdline_user_args()
	var count := int(args[3])
	var treatment := args[4]
	var sync_trial := treatment == "hitsync"
	var mixed := treatment == "hitmix"
	var hit_batch := treatment == "hitbatch" or sync_trial or mixed
	if hit_batch:
		treatment = "hit"
	var buffer_trial := treatment == "burnab"
	var switch_trial := treatment.begins_with("switch")
	if switch_trial:
		treatment = treatment.trim_prefix("switch")
	if buffer_trial:
		treatment = "burn"
	var camera := world.get_viewport().get_camera_2d()
	var center := camera.get_screen_center_position()
	var camera_origin := camera.global_position
	var rc: Node = _active._rc
	if not hit_batch and rc._masks.get(&"_hit_batch") != null:
		rc._masks._hit_batch.enabled = false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	paused = true
	_active.set_process(false)
	var actors: Array[Node2D] = []
	var tracks: Array[Node] = []
	var hits: Array[AnimatedSprite2D] = []
	for j in count:
		var node := _fixture(world, SKELETON, center + Vector2((j * 173) % 640 - 320, (j * 71) % 460 - 230))
		var actor := node.get_node("Skeleton2DMover") as RigidBody2D
		actor.freeze = true
		actors.append(actor)
		if treatment == "burn":
			var modifier := node.call("add_effect", load(BURN), world.get("Player")) as Node
			if modifier == null:
				_fail("Native burn failed")
				return
			modifier.set("_calculated_damage", 0)
		if j % 20 == 19:
			await process_frame
	for j in (100 if treatment == "hit" else 0):
		var path: String = HIT_MIX[mini(j / 25, 2)] if mixed and j % 5 != 0 else HIT
		var hit := _fixture(world, path, center + Vector2((j * 173) % 640 - 320, (j * 71) % 460 - 230)) as AnimatedSprite2D
		if mixed:
			hit.flip_h = j % 11 == 0
			hit.flip_v = j % 13 == 0
			hit.rotation = float(j % 7) * .023
			hit.scale = Vector2(1.0 + float(j % 3) * .08, .97)
			if j % 17 == 0:
				hit.modulate = Color(.8, .9, 1.0, .65)
		hits.append(hit)
		if j % 20 == 19:
			await process_frame
	await process_frame
	for actor in actors:
		for track in actor.get_parent().find_children("BakedActorDisplay", "", true, false):
			tracks.append(track)
	for hit in hits:
		hit.play(hit.animation)
	if hit_batch:
		await _hit_batch_series(camera, camera_origin, actors, tracks, hits, rc, sync_trial, mixed)
		return
	var samples := {"frame": [], "effects_and_field": [], "collect": [], "height": [], "ground": [], "stage": []}
	_active.gi_review_enabled = true
	var buffer_samples := [[], []]
	var switch_samples := [[], []]
	var last := Time.get_ticks_usec()
	for tick in range(-32, SAMPLE_COUNT):
		camera.global_position = camera_origin + Vector2(sin(tick * .11) * 7.0, cos(tick * .13) * 3.0)
		camera.force_update_scroll()
		for actor in actors:
			actor.position.x += .3 if posmod(tick, 20) < 10 else -.3
		for track in tracks:
			track.refresh(.016)
		for hit in hits:
			var frame_count := hit.sprite_frames.get_frame_count(hit.animation)
			hit.set_frame_and_progress(clampi(roundi(float(frame_count - 1) * .33), 0, frame_count - 1), float(posmod(tick, 20)) / 20.0)
			var display := hit.get_node_or_null("BakedVfxDisplay")
			if display != null:
				display.refresh()
		if buffer_trial:
			rc.sol_buffer_enabled = bool(posmod(tick, 2))
		if switch_trial:
			var previous := bool(posmod(tick, 2))
			_active.sol_previous = previous
			_active._materials.procedural_effects.sol_previous = previous
			rc._masks.sol_previous = previous
		_active._time += 1.0 / 60.0
		var start := Time.get_ticks_usec()
		_active._update_field()
		var end := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if tick >= 0:
			samples.frame.append((now - last) * .001)
			samples.effects_and_field.append((end - start) * .001)
			for key in ["collect", "height", "ground", "stage"]:
				samples[key].append(_active.gi_review_usec[key] * .001)
			if buffer_trial:
				buffer_samples[posmod(tick, 2)].append([_active.gi_review_usec.stage * .001, (now - last) * .001, rc.sol_buffer_bytes])
			if switch_trial:
				switch_samples[posmod(tick, 2)].append([_active.gi_review_usec.collect * .001,
					_active.gi_review_usec.stage * .001, (now - last) * .001])
		last = now
	if switch_trial:
		print("SOL_GI_SWITCH candidate/base ", JSON.stringify(switch_samples))
	if buffer_trial:
		print("SOL_GI_BUFFER ", JSON.stringify(buffer_samples))
	var report := {}
	for key in samples:
		var group: Array = samples[key].duplicate()
		group.sort()
		report[key] = [group[60], group[113], group[118], group.back()]
	print("SOL_GI ", JSON.stringify({"actors": count, "treatment": treatment, "burns": _active._burn_light_count,
		"masks": rc.mask_count, "local": rc.local_mask_count, "emitters": rc.emitter_count, "casters": rc.character_blocker_count,
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), "size": str(root.size),
		"percentiles": report, "series": samples}))
	if rc.character_blocker_count < count or (treatment == "burn" and _active._burn_light_count < count) or (treatment == "hit" and rc.mask_count < hits.size()):
		_fail("Expected native fixture counts were absent")
		return
	var probes := {}
	for name in ["emission", "field", "wall", "floor"]:
		var image: Image
		match name:
			"emission":
				image = rc.emission_view.get_texture().get_image()
			"field":
				image = rc.output.get_image()
			"wall":
				image = rc.wall_view.get_texture().get_image()
			"floor":
				image = rc.floor_view.get_texture().get_image()
		var sums := PackedFloat64Array()
		sums.resize(4)
		var peak := 0.0
		var weighted := Vector2.ZERO
		for y in image.get_height():
			for x in image.get_width():
				var pixel := image.get_pixel(x, y)
				var light := pixel.get_luminance()
				sums[0] += pixel.r
				sums[1] += pixel.g
				sums[2] += pixel.b
				sums[3] += pixel.a
				peak = maxf(peak, light)
				weighted += Vector2(x, y) * light
		probes[name] = {"sum_rgba": Array(sums), "peak_luma": peak, "weighted_luma": [weighted.x, weighted.y]}
	print("SOL_GI_FIELDS ", JSON.stringify(probes))
	print("SOL_GI_PASS")
	quit()


func _hit_batch_series(camera: Camera2D, origin: Vector2, actors: Array[Node2D], tracks: Array[Node],
		hits: Array[AnimatedSprite2D], rc: Node, sync_trial: bool, mixed: bool) -> void:
	var batch: RefCounted = rc._masks._hit_batch
	var start_time: float = _active._time
	var initial: Array[Vector2] = []
	for actor in actors:
		initial.append(actor.position)
	var reference: Array[Image] = []
	_active.gi_review_enabled = true
	for phase in [false, true, true, false, false, true]:
		batch.enabled = phase and not sync_trial
		if sync_trial:
			_active._materials.procedural_effects.sol_shared_native_enabled = phase
		var frame_times: Array[float] = []
		var stages: Array[float] = []
		var gathers: Array[float] = []
		var fixture_counts: Array[int] = []
		var last := Time.get_ticks_usec()
		for tick in range(-25, SAMPLE_COUNT):
			camera.global_position = origin + Vector2(sin(tick * .11) * 7.0, cos(tick * .13) * 3.0)
			camera.force_update_scroll()
			for j in actors.size():
				actors[j].position = initial[j] + Vector2(sin(tick * .32) * .6, 0.0)
			for track in tracks:
				track.refresh(.016)
			for i in hits.size():
				var hit := hits[i]
				var frame_count := hit.sprite_frames.get_frame_count(hit.animation)
				var drift := posmod(i + tick / 20, 7) * .067 if mixed else 0.0
				hit.set_frame_and_progress(clampi(roundi(float(frame_count - 1) * (.33 + drift)), 0, frame_count - 1), float(posmod(tick + (i if mixed else 0), 20)) / 20.0)
				if mixed:
					hit.visible = not (posmod(tick, 40) < 9 and posmod(i, 8) == 0)
				var display := hit.get_node_or_null("BakedVfxDisplay")
				if display != null:
					display.refresh()
			_active._time = start_time + (tick + 25) / 60.0
			if mixed and tick in [4, 23, 57, 92]:
				var target_mode: int = {4: 2, 23: 3, 57: 0, 92: 3}[tick]
				_active.set_mode(target_mode)
			_active._update_field()
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			if tick >= 0:
				frame_times.append((now - last) * .001)
				stages.append(_active.gi_review_usec.stage * .001)
				gathers.append(_active.gi_review_usec.collect * .001)
				fixture_counts.append(batch.count)
			last = now
		var emission: Image = rc.emission_view.get_texture().get_image()
		var field: Image = rc.output.get_image()
		var shapes: Image = rc._shape_view.get_texture().get_image()
		if reference.is_empty():
			reference.assign([emission, field, shapes])
		var comparison := [
			_image_difference(reference[0], emission),
			_image_difference(reference[1], field),
			_image_difference(reference[2], shapes),
		]
		print("SOL_GI_BATCH ", JSON.stringify({"enabled": phase, "sync_trial": sync_trial, "emission_field_shapes": comparison,
			"native_reads": _active._materials.procedural_effects.get(&"sol_native_reads") if sync_trial else 0,
			"stage_ms": stages, "collect_ms": gathers, "frame_ms": frame_times, "batch_count_by_frame": fixture_counts,
			"batch_count": batch.batches, "uploaded": batch.uploaded, "uniform_reads": batch.uniform_reads, "mask_count": rc.mask_count, "fallbacks": batch.fallbacks,
			"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)}))
		if rc.mask_count < hits.size():
			_fail("Expected small hit masks disappeared")
			return
	print("SOL_GI_PASS")
	quit()


func _image_difference(reference: Image, actual: Image) -> Dictionary:
	if reference.get_size() != actual.get_size():
		return {"size_mismatch": true}
	if reference.get_data() == actual.get_data():
		return {"max": 0.0, "rmse": 0.0, "energy_rel": 0.0}
	var max_delta := 0.0
	var square_delta := 0.0
	var expected_total := 0.0
	var actual_total := 0.0
	var max_position := Vector2i.ZERO
	for y in reference.get_height():
		for x in reference.get_width():
			var a := reference.get_pixel(x, y)
			var b := actual.get_pixel(x, y)
			var delta := maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))
			square_delta += delta * delta
			if delta > max_delta:
				max_delta = delta
				max_position = Vector2i(x, y)
			expected_total += a.get_luminance()
			actual_total += b.get_luminance()
	return {"max": max_delta, "peak_at": [max_position.x, max_position.y],
		"rmse": sqrt(square_delta / (reference.get_width() * reference.get_height())),
		"energy_rel": (actual_total - expected_total) / maxf(0.00001, expected_total)}
