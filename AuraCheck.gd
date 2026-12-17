extends "TransportReview.gd"

var _fails: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if ok:
		print("AURA_CHECK_OK ", label)
	else:
		print("AURA_CHECK_FAIL ", label)
		_fails.append(label)


func _child_param(item: Variant, key: String) -> Variant:
	if item == null or not (item is CanvasItem):
		return null
	var mat: Variant = item.material
	if mat == null or not (mat is ShaderMaterial):
		return null
	return mat.get_shader_parameter(key)


func _child_shader(item: Variant) -> Variant:
	if item == null or not (item is CanvasItem):
		return null
	var mat: Variant = item.material
	if mat == null:
		return null
	return mat.get(&"shader")


func _mean_patch(img: Image, center: Vector2, radius: int) -> float:
	var cx := int(round(center.x))
	var cy := int(round(center.y))
	var total := 0.0
	var n := 0
	for y in range(cy - radius, cy + radius + 1):
		for x in range(cx - radius, cx + radius + 1):
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				total += img.get_pixel(x, y).get_luminance()
				n += 1
	return total / maxf(1.0, float(n))


func _root_map(world: Variant, img: Image, wpos: Vector2) -> Vector2:
	var vp: Viewport = world.get_viewport()
	var q: Vector2 = vp.get_canvas_transform() * wpos
	var vis_raw: Vector2 = vp.get_visible_rect().size
	var vis := Vector2(maxf(vis_raw.x, 1.0), maxf(vis_raw.y, 1.0))
	var n: Vector2 = q / vis
	var ctrl: Control = null
	var node: Node = vp
	while node != null:
		if node is Control:
			ctrl = node
			break
		node = node.get_parent()
	var local: Vector2 = n * (ctrl.size if ctrl != null else vis)
	var canvas_pos: Vector2 = (ctrl.get_global_transform_with_canvas() * local) if ctrl != null else local
	var root_vis: Vector2 = root.get_visible_rect().size
	return canvas_pos * Vector2(img.get_size()) / Vector2(maxf(root_vis.x, 1.0), maxf(root_vis.y, 1.0))


func _direct_sample(img: Image, bounds: Rect2, pos: Vector2) -> float:
	var q: Vector2i = Vector2i((pos - bounds.position) / bounds.size * Vector2(img.get_size()))
	q.x = clampi(q.x, 0, img.get_width() - 1)
	q.y = clampi(q.y, 0, img.get_height() - 1)
	return snappedf(img.get_pixelv(q).get_luminance(), 0.001)


func _verify_launch() -> void:
	var outdir := String(OS.get_cmdline_user_args()[0])
	var d := outdir
	DirAccess.make_dir_recursive_absolute(d)
	while not root.has_node("Overworld"):
		await process_frame
	await create_timer(1.0).timeout
	var camp: Variant = root.get_node("Overworld")
	camp.switch_player_character(camp.get_node("Archer_OverworldChar"))
	await create_timer(0.4).timeout
	print("AURA_CHECK_CAMP mode=", _active.mode)
	var state: Variant = load("res://world2.tscn").get_state()
	for k in state.get_node_property_count(0):
		if state.get_node_property_name(0, k) == &"WorldIdentifier":
			root.find_child("WorldPool", true, false).call("enterWorld", state.get_node_property_value(0, k), false)
			break
	for i in 150:
		if is_instance_valid(_active) and _active.get_parent().scene_file_path == "res://world2.tscn":
			break
		await create_timer(0.1).timeout
	await create_timer(0.7).timeout
	var world: Variant = _active.get_parent()
	var hero: Variant = world.get("Player")
	var cam: Variant = world.get_viewport().get_camera_2d()
	var p: Vector2 = cam.get_screen_center_position()
	var vp: SubViewport = world.get_viewport()
	print("AURA_CHECK_WORLD scene=", world.scene_file_path, " hero=", hero, " p=", p, " mode=", _active.mode,
		" root_tex=", root.get_texture().get_size(), " root_vis=", root.get_visible_rect().size,
		" vp_tex=", vp.get_texture().get_size(), " vp_vis=", vp.get_visible_rect().size)
	paused = true
	_active.set_process(false)
	var rc: Variant = _active._rc
	var aura: Variant = load("res://GameElements/Abilities/AbilityModScenes/ab_RadiantAura_RadiantAura.tscn").instantiate()
	var g: Variant = load("res://GameElements/Items/Headgear/GorgonMask/itm_h_GorgonMask_scene_uncommon_A.tscn").instantiate()
	hero.add_child(aura)
	hero.add_child(g)
	var barrel := _fixture(world, BARREL, p + Vector2(42, 5))
	var enemy := _fixture(world, SKELETON, p + Vector2(-54, 16))
	var extra := _fixture(world, BARREL, p + Vector2(100, 23))
	await process_frame
	await process_frame
	aura.global_position = p
	g.global_position = p
	g.rotation = 0
	g.visible = false
	_active._time = 1.1
	_active._update_bounds()
	_active._update_field()
	await _render_ticks(3)

	# 1. Children, layer ownership and uniforms.
	var pe: Variant = _active._materials.procedural_effects
	var count: int = aura.get_child_count()
	var names := []
	for i in count:
		var item: Variant = aura.get_child(i)
		names.append(str(item.get_class()) + ":" + str(item.name))
	print("AURA_CHECK_CHILDREN count=", count, " list=", names)
	var tracked_children: Array = []
	var seconds := 0
	var seconds_paired := 0
	var draws_ok := true
	for i in count:
		var item: Variant = aura.get_child(i)
		if not (item is CanvasItem):
			print("AURA_CHECK_CHILD idx=", i, " name=", item.name, " class=", item.get_class(), " non_canvas=true")
			continue
		var mat: Variant = item.material
		var eff: Variant = pe._materials.get(item.get_instance_id())
		var tracked: bool = eff != null
		var variant: bool = tracked and mat == eff.material
		var style_s := "?"
		var second_s := "?"
		var paired_s := "?"
		var base_power_s := "?"
		if tracked:
			style_s = str(eff.style)
			second_s = str(eff.second)
			paired_s = str(eff.paired)
			base_power_s = str(snappedf(float(eff.power), 0.0001))
			tracked_children.append(item)
			if eff.style == &"aura":
				if eff.second:
					seconds += 1
					if eff.paired:
						seconds_paired += 1
					if _child_param(item, "aura_draw") != false:
						draws_ok = false
				else:
					if _child_param(item, "aura_draw") != true:
						draws_ok = false
		print("AURA_CHECK_CHILD idx=", i, " name=", item.name, " class=", item.get_class(),
			" mat=", (mat.get_class() if mat != null else "null"), " tracked=", tracked, " variant=", variant,
			" style=", style_s, " second=", second_s, " paired=", paired_s, " base_power=", base_power_s,
			" aura_draw=", _child_param(item, "aura_draw"), " aura_pulse=", _child_param(item, "aura_pulse"),
			" aura_x=", _child_param(item, "aura_x"), " aura_pivot=", _child_param(item, "aura_pivot"))
	_check(count >= 2, "aura_children>=2 got=" + str(count))
	_check(tracked_children.size() == 2, "tracked_children==2 got=" + str(tracked_children.size()))
	_check(seconds == 1, "second_layer_count==1 got=" + str(seconds))
	_check(seconds_paired == 1, "second_layer_paired got=" + str(seconds_paired))
	_check(draws_ok, "aura_draw_layer1_true_layer2_false")

	# 2. GI emitters registered for the aura.
	_active._time = 1.1
	var all_lights: Array = _active._gather_lights()
	var aura_lights: Array = []
	for entry in all_lights:
		var mask: Variant = entry.get("mask")
		if mask != null and (mask == aura or (mask is Node and aura.is_ancestor_of(mask))):
			aura_lights.append(entry)
	print("AURA_CHECK_EMITTERS total_lights=", all_lights.size(), " aura_count=", aura_lights.size())
	for entry in aura_lights:
		var m: Variant = entry.get("mask")
		var mm: Variant = m.material if m != null and m is CanvasItem else null
		print("AURA_CHECK_EMITTER mask=", m, " mask_name=", (m.name if m != null else ""),
			" is_descendant=", (m != aura and m is Node and aura.is_ancestor_of(m)),
			" power=", entry.get("power"), " color=", entry.get("color"), " reach=", entry.get("radius"),
			" height=", entry.get("height"), " local_light=", entry.get("local_light"),
			" area_emitter=", entry.get("area_emitter"), " mask_shader=", entry.get("mask_shader") != null)
		if mm != null and mm is ShaderMaterial:
			print("AURA_CHECK_MASK_UNIFORMS hot_material_radiance=", mm.get_shader_parameter("hot_material_radiance"),
				" aura_base=", mm.get_shader_parameter("aura_base"), " aura_draw=", mm.get_shader_parameter("aura_draw"),
				" aura_pulse=", mm.get_shader_parameter("aura_pulse"), " aura_fit=", mm.get_shader_parameter("aura_fit"),
				" aura_origin=", mm.get_shader_parameter("aura_origin"), " aura_x=", mm.get_shader_parameter("aura_x"),
				" aura_y=", mm.get_shader_parameter("aura_y"), " aura_pivot=", mm.get_shader_parameter("aura_pivot"))
	_check(aura_lights.size() == 1, "aura_emitter_count==1 got=" + str(aura_lights.size()))
	if aura_lights.size() == 1:
		var pw: Variant = aura_lights[0].get("power")
		_check((pw is float or pw is int) and absf(float(pw) - 0.88) < 0.005, "aura_emitter_power~0.88 got=" + str(pw))
		_check(aura_lights[0].get("local_light") == false, "aura_local_light_false")

	# 3. Release pulse timing.
	var layer0: Variant = aura.get_child(0)
	var layer1: Variant = aura.get_child(1) if count > 1 else null
	_active._time = 1.1
	aura._process(0.0)
	aura.emit()
	print("AURA_CHECK_PULSE_EMIT age=", aura._timeSinceLastEmit, " hits=", aura._numEnemiesHitLastEmit)
	var steps := [[0.0, "0.00"], [0.04, "0.04"], [0.04, "0.08"], [0.09, "0.17"], [0.25, "0.42"], [0.18, "0.60"]]
	var pulses: Array = []
	var direct_series: Array = []
	var floor_series: Array = []
	for step in steps:
		if step[0] > 0.0:
			aura._process(step[0])
		_active._time = 1.1
		_active._update_field()
		await _render_ticks(8)
		var pulse_v: Variant = _child_param(layer0, "aura_pulse")
		var direct_e := _energy(rc.direct.get_image())
		var floor_e := _energy(rc.floor_output.get_image())
		pulses.append(float(pulse_v))
		direct_series.append(direct_e)
		floor_series.append(floor_e)
		print("AURA_CHECK_PULSE target_age=", step[1], " age=", snappedf(float(aura._timeSinceLastEmit), 0.001),
			" pulse0=", pulse_v, " draw0=", _child_param(layer0, "aura_draw"),
			" draw1=", _child_param(layer1, "aura_draw"),
			" direct=", snappedf(direct_e, 0.01), " floor=", snappedf(floor_e, 0.01))
	_check(pulses[2] >= 0.98, "pulse_peak_at_0.08 got=" + str(pulses[2]))
	_check(pulses[3] > 0.05 and pulses[3] < 0.95, "pulse_mid_at_0.17 got=" + str(pulses[3]))
	_check(pulses[4] <= 0.05, "pulse_zero_after_0.42 got=" + str(pulses[4]))
	_check(pulses[5] <= 0.01, "pulse_zero_at_0.60 got=" + str(pulses[5]))
	_check(_child_param(layer0, "aura_draw") == true and _child_param(layer1, "aura_draw") == false, "pulse_draw_flags")
	_check(direct_series[2] > direct_series[0] * 1.2 and direct_series[5] < direct_series[2] * 0.75,
		"pulse_direct_rises_and_falls got=" + str(snappedf(direct_series[0], 0.1)) + "/" + str(snappedf(direct_series[2], 0.1)) + "/" + str(snappedf(direct_series[5], 0.1)))
	_check(floor_series[2] > floor_series[0] * 1.2 and floor_series[5] < floor_series[2] * 0.75,
		"pulse_floor_rises_and_falls got=" + str(snappedf(floor_series[0], 0.1)) + "/" + str(snappedf(floor_series[2], 0.1)) + "/" + str(snappedf(floor_series[5], 0.1)))

	# 4. Occlusion by a wall and extinguishing.
	aura.emit()
	aura._process(0.08)
	_active._time = 1.1
	_active._update_field()
	await _render_ticks(8)
	var di_before: Image = rc.direct.get_image()
	var direct_before := _energy(di_before)
	var right_before := _direct_sample(di_before, rc.bounds, p + Vector2(72, 0))
	var left_before := _direct_sample(di_before, rc.bounds, p + Vector2(-72, 0))
	print("AURA_CHECK_WALL before direct=", snappedf(direct_before, 0.01), " right=", right_before, " left=", left_before)
	var wall := Node2D.new()
	world.add_child(wall)
	wall.global_position = p + Vector2(44, 0)
	_active._caster(wall, Vector2.ZERO, Vector2(12, 134), 42.0, false, Color(0.80, 0.67, 0.56))
	_active._update_field()
	await _render_ticks(8)
	var di_after: Image = rc.direct.get_image()
	var direct_after := _energy(di_after)
	var right_after := _direct_sample(di_after, rc.bounds, p + Vector2(72, 0))
	var left_after := _direct_sample(di_after, rc.bounds, p + Vector2(-72, 0))
	print("AURA_CHECK_WALL with_wall direct=", snappedf(direct_after, 0.01), " right=", right_after, " left=", left_after,
		" wall_pos=", wall.global_position)
	_active._casters.erase(wall.get_instance_id())
	wall.queue_free()
	await process_frame
	_active._update_field()
	await _render_ticks(8)
	var di_removed: Image = rc.direct.get_image()
	var direct_removed := _energy(di_removed)
	var right_removed := _direct_sample(di_removed, rc.bounds, p + Vector2(72, 0))
	print("AURA_CHECK_WALL wall_removed direct=", snappedf(direct_removed, 0.01), " right=", right_removed)
	_check(right_after < right_before * 0.5 and right_before > 0.2, "wall_blocks_right_side got=" + str(right_before) + "->" + str(right_after))
	_check(right_removed > right_before * 0.8, "wall_removed_restores_right got=" + str(right_removed) + " vs " + str(right_before))
	_check(direct_removed > direct_before * 0.9 and direct_removed < direct_before * 1.1, "wall_removed_restores_direct")

	aura.visible = false
	_active._update_field()
	await _render_ticks(8)
	var di_off: Image = rc.direct.get_image()
	var direct_aoff := _energy(di_off)
	var floor_aoff := _energy(rc.floor_output.get_image())
	var right_aoff := _direct_sample(di_off, rc.bounds, p + Vector2(72, 0))
	print("AURA_CHECK_EXTINGUISH aura_hidden direct=", snappedf(direct_aoff, 0.01), " floor=", snappedf(floor_aoff, 0.01), " right=", right_aoff)
	var empty_lights: Array[Dictionary] = []
	var empty_solids: Array[Dictionary] = []
	rc.stage_world(_active._bounds, empty_lights, empty_solids)
	await _render_ticks(8)
	var direct_empty := _energy(rc.direct.get_image())
	var floor_empty := _energy(rc.floor_output.get_image())
	print("AURA_CHECK_EXTINGUISH lights_empty direct=", snappedf(direct_empty, 0.01), " floor=", snappedf(floor_empty, 0.01))
	var hidden_count := 0
	for entry in _active._gather_lights():
		var mask: Variant = entry.get("mask")
		if mask != null and (mask == aura or (mask is Node and aura.is_ancestor_of(mask))):
			hidden_count += 1
	print("AURA_CHECK_EXTINGUISH aura_hidden_lights_gathered=", hidden_count)
	_check(direct_empty < 0.01 and floor_empty < 0.01, "empty_stage_no_residual direct=" + str(snappedf(direct_empty, 0.001)))
	_check(hidden_count == 0, "hidden_aura_no_emitter")
	aura.visible = true

	# 5. Mode switching.
	var aura_ids: Array = []
	for item in tracked_children:
		aura_ids.append(item.get_instance_id())
	for mc in [0, 3, 0, 3]:
		_active.set_mode(mc)
		_active._update_field()
		await _render_ticks(4)
		var rows := []
		for i in aura.get_child_count():
			var item: Variant = aura.get_child(i)
			if not (item is CanvasItem):
				continue
			var mat: Variant = item.material
			var sh: Variant = _child_shader(item)
			var ax: Variant = _child_param(item, "aura_x")
			var eff: Variant = pe._materials.get(item.get_instance_id())
			var is_variant: bool = eff != null and mat == eff.material
			var row := {"idx": i, "name": str(item.name), "mat": (mat.get_class() if mat != null else "null"),
				"shader_nonnull": sh != null, "shader_eq_variant": (eff != null and sh == eff.material.shader),
				"aura_x": ax, "aura_x_readable": ax != null, "variant": is_variant,
				"tracked_id": aura_ids.has(item.get_instance_id())}
			rows.append(row)
		print("AURA_CHECK_MODE requested=", mc, " mode=", _active.mode)
		for row in rows:
			print("AURA_CHECK_MODE_CHILD requested=", mc, " ", row)
		_check(_active.mode == mc, "set_mode_" + str(mc) + "_mode")
		for row in rows:
			if not row["tracked_id"]:
				continue
			if mc == 0:
				_check(not row["variant"], "mode0_native_" + row["name"])
			else:
				_check(row["variant"] and row["shader_nonnull"] and row["aura_x"] is Vector2, "mode3_variant_" + row["name"])
	_check(_active.mode == 3, "final_mode_restored_3")

	# 6. Screenshots off / idle / attack and hero dark-side brightness.
	g.visible = false
	aura.emit()
	aura._process(0.60)
	aura.visible = false
	_active._time = 1.1
	_active._update_field()
	await _render_ticks(6)
	var img_off: Image = root.get_texture().get_image()
	var err_off := img_off.save_png(d.path_join("aura_check_off.png"))
	print("AURA_CHECK_SHOT name=off err=", err_off, " size=", img_off.get_size(), " pulse=", _child_param(layer0, "aura_pulse"))

	aura.visible = true
	_active._time = 1.1
	_active._update_field()
	await _render_ticks(8)
	var pulse_idle: Variant = _child_param(layer0, "aura_pulse")
	var img_idle: Image = root.get_texture().get_image()
	var err_idle := img_idle.save_png(d.path_join("aura_check_idle.png"))
	print("AURA_CHECK_SHOT name=idle err=", err_idle, " size=", img_idle.get_size(), " pulse=", pulse_idle)

	aura.emit()
	aura._process(0.08)
	_active._time = 1.1
	_active._update_field()
	await _render_ticks(8)
	var pulse_peak: Variant = _child_param(layer0, "aura_pulse")
	var img_peak: Image = root.get_texture().get_image()
	var err_peak := img_peak.save_png(d.path_join("aura_check_attack.png"))
	print("AURA_CHECK_SHOT name=attack err=", err_peak, " size=", img_peak.get_size(), " pulse=", pulse_peak,
		" path=", d.path_join("aura_check_attack.png"))
	_check(err_off == OK and err_idle == OK and err_peak == OK, "three_screenshots_saved")
	_check(float(pulse_idle) <= 0.01 and float(pulse_peak) >= 0.98, "shot_pulse_idle0_attack1 got=" + str(pulse_idle) + "/" + str(pulse_peak))

	var hero_pt := _root_map(world, img_peak, hero.global_position)
	var probe_pt := _root_map(world, img_peak, hero.global_position + Vector2(100, 0))
	var unit_px := (probe_pt - hero_pt) / 100.0
	print("AURA_CHECK_DARKMAP hero_world=", hero.global_position, " hero_root_px=", hero_pt, " world100_px=", probe_pt,
		" px_per_world=", unit_px, " cam_center_root_px=", _root_map(world, img_peak, p))
	for side in [["left", Vector2(-1, 0)], ["right", Vector2(1, 0)], ["up", Vector2(0, -1)], ["down", Vector2(0, 1)]]:
		var a := 0.0
		var b := 0.0
		var c := 0.0
		for dist in [10.0, 17.0, 24.0]:
			var pt: Vector2 = hero_pt + side[1] * unit_px * dist
			a += _mean_patch(img_off, pt, 2)
			b += _mean_patch(img_idle, pt, 2)
			c += _mean_patch(img_peak, pt, 2)
		print("AURA_CHECK_DARK side=", side[0], " off=", snappedf(a / 3.0, 0.001), " idle=", snappedf(b / 3.0, 0.001),
			" peak=", snappedf(c / 3.0, 0.001))
	print("AURA_CHECK_DARK center off=", snappedf(_mean_patch(img_off, hero_pt, 3), 0.001),
		" idle=", snappedf(_mean_patch(img_idle, hero_pt, 3), 0.001), " peak=", snappedf(_mean_patch(img_peak, hero_pt, 3), 0.001))

	if _fails.is_empty():
		print("AURA_CHECK_PASS")
		quit()
	else:
		print("AURA_CHECK_INCOMPLETE fails=", _fails)
		quit(2)
