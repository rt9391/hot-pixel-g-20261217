extends "PixelReview.gd"

const IMPACTS := ["res://FX/fire/flame_strike.tscn", "res://FX/frost/frost_strike.tscn",
	"res://FX/blood/blood_strike.tscn", "res://FX/lightning/lightning_hit.tscn", "res://FX/hound/hound_attack.tscn"]


func _verify_launch() -> void:
	var world := await _enter_hall()
	if world == null:
		_fail("Could not load the native hall.")
		return
	await create_timer(0.4).timeout
	paused = true
	_active.set_process(false)
	var rc: Node = _active._rc
	var focus := Vector2.ZERO
	var box := Rect2(-448, -384, 896, 768)
	var wall := Node2D.new()
	world.add_child(wall)
	wall.global_position = focus + Vector2(44, 0)
	_active._caster(wall, Vector2.ZERO, Vector2(12, 134), 42.0, false, Color(0.80, 0.67, 0.56))
	var solids: Array[Dictionary] = [{"caster": _active._casters[wall.get_instance_id()],
		"center": wall.global_position, "size": Vector2(12, 134)}]
	var lights: Array[Dictionary] = []
	_active._add_light(lights, focus, 32.0, Color(1, 0.64, 0.28), 2.0, 105.0)
	rc.stage_world(box, lights, solids)
	await _render_ticks(12)
	var initial := _bounce_energy(rc)
	var values: Array[float] = []
	for n in 12:
		rc.stage_world(Rect2(box.position + Vector2(6 * n, 0), box.size), lights, solids)
		await _render_ticks(2)
		values.append(_bounce_energy(rc))
	lights.clear()
	rc.stage_world(box, lights, solids)
	await _render_ticks(3)
	var residual := _bounce_energy(rc)
	print("HOT_FIRE_BOUNCE initial=", initial, " range=", values.min(), "..", values.max(), " residual=", residual)
	if initial <= 0.001 or residual > 0.01 * initial:
		_fail("Lost the wall bounce or left a ghost after extinguishing the light.")
		return
	var empty: Array[Dictionary] = []
	if "--bounce-only" in OS.get_cmdline_user_args():
		print("HOT_FIRE_TRANSPORT_PASS")
		quit()
		return
	focus = world.get_viewport().get_camera_2d().get_screen_center_position()
	box = _active._bounds
	for path in IMPACTS:
		var target := _fixture(world, path, focus)
		target.process_mode = Node.PROCESS_MODE_DISABLED
		await process_frame
		await process_frame
		var sprites := target.find_children("*", "AnimatedSprite2D", true, false)
		if target is AnimatedSprite2D:
			sprites.append(target)
		var found := false
		for sprite: AnimatedSprite2D in sprites:
			sprite.play(sprite.animation)
			var frames := sprite.sprite_frames.get_frame_count(sprite.animation)
			for key in range(1, frames - 1):
				sprite.set_frame_and_progress(key, 0.25)
				var emitted: Array[Dictionary] = []
				for entry: Dictionary in _active._gather_lights(target):
					var mask := entry.get("mask") as CanvasItem
					if mask != null and (mask == target or target.is_ancestor_of(mask)):
						emitted.append(entry)
				if emitted.is_empty():
					continue
				rc.stage_world(box, emitted, empty)
				await _render_ticks(3)
				var local := _energy(rc.local_view.get_texture().get_image())
				var distant := _energy(rc.emission_view.get_texture().get_image())
				var direct := _energy(rc.direct.get_image())
				var floor_light := _energy(rc.floor_output.get_image())
				if local > 0.001 and distant > 0.001 and direct > 0.001 and floor_light > 0.001:
					print("HOT_FIRE_IMPACT ", path, " key=", key, " local=", local, " distant=", distant)
					found = true
					break
			if found:
				break
		if not found:
			_fail("Missing contact, direct or floor light from " + path)
			return
		target.queue_free()
		await process_frame
	rc.stage_world(box, empty, empty)
	await _render_ticks(3)
	if _energy(rc.local_view.get_texture().get_image()) > 0.001 or _energy(rc.direct.get_image()) > 0.001:
		_fail("Residual local lighting after the last effect.")
		return
	print("HOT_FIRE_TRANSPORT_PASS")
	quit()


func _render_ticks(count: int) -> void:
	for tick in count:
		await RenderingServer.frame_post_draw


func _bounce_energy(rc: Node) -> float:
	var total: Image = rc.output.get_image()
	var direct: Image = rc.direct.get_image()
	return _energy(total) - _energy(direct)
