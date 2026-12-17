extends "TransportReview.gd"

# Offscreen check for the S1 aura emitter record reuse, the old-vs-new
# two-layer GI comparison, ground-prop slot caching and the tracked index
# lifecycle (untrack / clear).

var _fails: Array[String] = []


func _check(ok: bool, label: String) -> void:
	if ok:
		print("AURA_COLOR_OK ", label)
	else:
		print("AURA_COLOR_FAIL ", label)
		_fails.append(label)


func _v3(v: Vector3) -> String:
	return "%.2f/%.2f/%.2f" % [v.x, v.y, v.z]


func _compare_images(a: Image, b: Image) -> Dictionary:
	var lum_a := 0.0
	var lum_b := 0.0
	var mad := 0.0
	var peak := 0.0
	var over := 0
	var rgb_a := Vector3.ZERO
	var rgb_b := Vector3.ZERO
	var w := mini(a.get_width(), b.get_width())
	var h := mini(a.get_height(), b.get_height())
	for y in h:
		for x in w:
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			lum_a += ca.get_luminance()
			lum_b += cb.get_luminance()
			rgb_a += Vector3(ca.r, ca.g, ca.b)
			rgb_b += Vector3(cb.r, cb.g, cb.b)
			var dr := absf(ca.r - cb.r)
			var dg := absf(ca.g - cb.g)
			var db := absf(ca.b - cb.b)
			mad += dr + dg + db
			var m := maxf(dr, maxf(dg, db))
			peak = maxf(peak, m)
			if m > 0.002:
				over += 1
	var px := maxi(1, w * h)
	return {"lum_a": lum_a, "lum_b": lum_b, "mad": mad / float(px), "peak": peak, "over": over,
		"px": px, "rgb_a": rgb_a, "rgb_b": rgb_b}


func _reset_rc(rc: Variant) -> void:
	rc.set_active(false)
	rc.set_active(true)


func _capture_field(rc: Variant, bounds: Rect2, emitters: Array[Dictionary],
		solids: Array[Dictionary]) -> Dictionary:
	_reset_rc(rc)
	rc.stage_world(bounds, emitters, solids)
	await _render_ticks(8)
	return {"direct": rc.direct.get_image(), "floor": rc.floor_output.get_image(),
		"emit": rc.emission_view.get_texture().get_image()}


func _verify_launch() -> void:
	var outdir := String(OS.get_cmdline_user_args()[0])
	DirAccess.make_dir_recursive_absolute(outdir)
	while not root.has_node("Overworld"):
		await process_frame
	await create_timer(1.0).timeout
	var camp: Variant = root.get_node("Overworld")
	camp.switch_player_character(camp.get_node("Archer_OverworldChar"))
	await create_timer(0.4).timeout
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
	paused = true
	_active.set_process(false)
	var rc: Variant = _active._rc
	var aura: Variant = load("res://GameElements/Abilities/AbilityModScenes/ab_RadiantAura_RadiantAura.tscn").instantiate()
	var g: Variant = load("res://GameElements/Items/Headgear/GorgonMask/itm_h_GorgonMask_scene_uncommon_A.tscn").instantiate()
	hero.add_child(aura)
	hero.add_child(g)
	_fixture(world, BARREL, p + Vector2(42, 5))
	_fixture(world, SKELETON, p + Vector2(-54, 16))
	_fixture(world, BARREL, p + Vector2(100, 23))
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

	var pe: Variant = _active._materials.procedural_effects
	var layer0: Sprite2D = aura.get_child(0)
	var layer1: Sprite2D = aura.get_child(1)
	var owner_node: Node = layer0.get_parent()
	var col1: Variant = owner_node.get("_col1")
	var col2: Variant = owner_node.get("_col2")
	print("AURA_COLOR_PARAMS col1=", col1, " col2=", col2, " col1_type=", (col1.get_class() if col1 != null else "null"),
		" col2_type=", (col2.get_class() if col2 != null else "null"))
	if col1 is Color and col2 is Color:
		var lin1: Color = col1.srgb_to_linear()
		var lin2: Color = col2.srgb_to_linear()
		var sum1 := Vector3(lin1.r * 2.0, lin1.g * 2.0, lin1.b * 2.0)
		var sum2 := Vector3(lin1.r + lin2.r, lin1.g + lin2.g, lin1.b + lin2.b)
		print("AURA_COLOR_EXPECTED linear_col1=", _v3(Vector3(lin1.r, lin1.g, lin1.b)),
			" linear_col2=", _v3(Vector3(lin2.r, lin2.g, lin2.b)),
			" new_over_old=", _v3(sum1 / Vector3(maxf(sum2.x, 0.0001), maxf(sum2.y, 0.0001), maxf(sum2.z, 0.0001))))

	# A. Tracked index and persistent emitter record.
	_check(pe._effects.size() == pe._materials.size(),
		"index_matches_materials " + str(pe._effects.size()) + "/" + str(pe._materials.size()))
	aura.emit()
	aura._process(0.08)
	_active._time = 1.1
	var first_map: Dictionary = pe.stage(_active._time)
	var second_map: Dictionary = pe.stage(_active._time)
	var e_first: Variant = first_map.get(layer0)
	var e_second: Variant = second_map.get(layer0)
	_check(e_first != null and is_same(e_first, e_second), "emitter_record_reused")
	_check(e_first != null and absf(float(e_first.get("power", 0.0)) - 0.88) < 0.001,
		"emitter_power_088 got=" + str(e_first.get("power") if e_first != null else null))

	# B. Old two-layer emitters vs the deduplicated single emitter.
	var solids: Array[Dictionary] = _active._draw_height_mask()
	var gathered: Array[Dictionary] = _active._gather_lights()
	var new_aura: Array[Dictionary] = []
	var old_emitters: Array[Dictionary] = []
	for entry: Dictionary in gathered:
		var mask: Variant = entry.get("mask")
		if mask != null and (mask == aura or (mask is Node and aura.is_ancestor_of(mask))):
			new_aura.append(entry)
			var e1: Dictionary = entry.duplicate()
			e1["power"] = 0.44
			old_emitters.append(e1)
			var e2: Dictionary = entry.duplicate()
			e2["mask"] = layer1
			e2["position"] = layer1.global_position
			e2["power"] = 0.44
			e2["mask_shader"] = _active._materials.radiance_shader_for(layer1.material as ShaderMaterial, false)
			old_emitters.append(e2)
		else:
			old_emitters.append(entry)
	_check(new_aura.size() == 1, "new_aura_emitters_1 got=" + str(new_aura.size()))
	_check(old_emitters.size() == gathered.size() + 1,
		"old_emitters_count " + str(old_emitters.size()) + " vs " + str(gathered.size()))
	# Single-layer split to see how much each native layer contributed.
	for pair in [["primary", layer0], ["secondary", layer1]]:
		var s: Sprite2D = pair[1]
		var m: ShaderMaterial = s.material as ShaderMaterial
		print("AURA_COLOR_LAYER ", pair[0], " mod=", s.modulate, " self=", s.self_modulate, " scale=", s.scale,
			" off=", s.offset, " centered=", s.centered, " flip=", s.flip_h, "/", s.flip_v,
			" rect=", s.get_rect(), " fit=", m.get_shader_parameter(&"aura_fit"),
			" ax=", m.get_shader_parameter(&"aura_x"), " ay=", m.get_shader_parameter(&"aura_y"),
			" base=", m.get_shader_parameter(&"aura_base"), " draw=", m.get_shader_parameter(&"aura_draw"))
	var only1: Array[Dictionary] = []
	var only2: Array[Dictionary] = []
	var no_aura: Array[Dictionary] = []
	for entry: Dictionary in gathered:
		var mask: Variant = entry.get("mask")
		if mask != null and (mask == aura or (mask is Node and aura.is_ancestor_of(mask))):
			var a1: Dictionary = entry.duplicate()
			a1["power"] = 0.44
			only1.append(a1)
			var a2: Dictionary = entry.duplicate()
			a2["mask"] = layer1
			a2["position"] = layer1.global_position
			a2["power"] = 0.44
			a2["mask_shader"] = _active._materials.radiance_shader_for(layer1.material as ShaderMaterial, false)
			only2.append(a2)
		else:
			only1.append(entry)
			only2.append(entry)
			no_aura.append(entry)
	# Old behavior used each layer's own resting tint (col1 / col2).
	var layer0_mat := layer0.material as ShaderMaterial
	var blended: Variant = layer0_mat.get_shader_parameter(&"aura_base")
	if col1 is Color:
		layer0_mat.set_shader_parameter(&"aura_base", col1)
	var cap_base: Dictionary = await _capture_field(rc, _active._bounds, no_aura, solids)
	var cap_l1: Dictionary = await _capture_field(rc, _active._bounds, only1, solids)
	var old_a: Dictionary = await _capture_field(rc, _active._bounds, old_emitters, solids)
	var old_b: Dictionary = await _capture_field(rc, _active._bounds, old_emitters, solids)
	layer0_mat.set_shader_parameter(&"aura_base", blended)
	var cap_l2: Dictionary = await _capture_field(rc, _active._bounds, only2, solids)
	var new_b: Dictionary = await _capture_field(rc, _active._bounds, gathered, solids)
	print("AURA_COLOR_BASE blended=", blended, " col1=", col1, " col2=", col2)
	var base_d: Vector3 = _compare_images(old_b["direct"], cap_base["direct"])["rgb_b"]
	var l1_d: Vector3 = _compare_images(old_b["direct"], cap_l1["direct"])["rgb_b"] - base_d
	var l2_d: Vector3 = _compare_images(old_b["direct"], cap_l2["direct"])["rgb_b"] - base_d
	var old_d: Vector3 = _compare_images(old_b["direct"], old_b["direct"])["rgb_b"] - base_d
	var new_d: Vector3 = _compare_images(old_b["direct"], new_b["direct"])["rgb_b"] - base_d
	print("AURA_COLOR_SPLIT direct base=", _v3(base_d), " l1=", _v3(l1_d), " l2=", _v3(l2_d),
		" old=", _v3(old_d), " new=", _v3(new_d),
		" l2/l1=", _v3(l2_d / Vector3(maxf(l1_d.x, 0.0001), maxf(l1_d.y, 0.0001), maxf(l1_d.z, 0.0001))),
		" new/old=", _v3(new_d / Vector3(maxf(old_d.x, 0.0001), maxf(old_d.y, 0.0001), maxf(old_d.z, 0.0001))))
	for key: String in ["direct", "floor", "emit"]:
		var noise: Dictionary = _compare_images(old_a[key], old_b[key])
		var diff: Dictionary = _compare_images(old_b[key], new_b[key])
		var rgb_a: Vector3 = diff["rgb_a"]
		var rgb_b: Vector3 = diff["rgb_b"]
		print("AURA_COLOR_FIELD key=", key,
			" old_lum=", snappedf(float(diff["lum_a"]), 0.01),
			" new_lum=", snappedf(float(diff["lum_b"]), 0.01),
			" lum_ratio=", snappedf(float(diff["lum_b"]) / maxf(float(diff["lum_a"]), 0.000001), 0.001),
			" noise_mad=", snappedf(float(noise["mad"]), 0.00001),
			" noise_peak=", snappedf(float(noise["peak"]), 0.0001),
			" mad=", snappedf(float(diff["mad"]), 0.00001),
			" peak=", snappedf(float(diff["peak"]), 0.001),
			" over=", int(diff["over"]), "/", int(diff["px"]),
			" rgb_old=", _v3(rgb_a), " rgb_new=", _v3(rgb_b),
			" tint=", snappedf(rgb_b.x / maxf(rgb_a.x, 0.0001), 0.001), "/",
			snappedf(rgb_b.y / maxf(rgb_a.y, 0.0001), 0.001), "/",
			snappedf(rgb_b.z / maxf(rgb_a.z, 0.0001), 0.001))

	# C. Ground-prop fixed slots and invalidation.
	print("AURA_COLOR_GROUND props=", _active._ground_props.size(), " slots=", _active._ground_slots,
		" free=", _active._ground_free_slots.size(), " batch_count=", _active._ground_batch.instance_count,
		" visible=", _active._ground_batch.visible_instance_count)
	var prop := Sprite2D.new()
	prop.global_position = p + Vector2(-60, 40)
	world.add_child(prop)
	prop.visible = true
	var sid: int = prop.get_instance_id()
	var sslot: int = _active._take_ground_slot()
	_active._ground_props[sid] = [prop, Vector2.ZERO, Vector2(30, 12), sslot, Transform2D.IDENTITY,
		false, Vector2.ZERO, Vector2.ZERO, -1]
	_active._stage_ground(solids)
	var t1: Transform2D = _active._ground_batch.get_instance_transform_2d(sslot)
	var c1: Color = _active._ground_batch.get_instance_custom_data(sslot)
	_check(absf(t1.x.x - 70.0) < 0.01 and t1.origin.distance_to(p + Vector2(-60, 40)) < 0.01
		and absf(c1.r - 30.0) < 0.01 and absf(c1.g - 12.0) < 0.01,
		"ground_prop_stamped t=" + str(t1) + " c=" + str(c1))
	prop.global_position = p + Vector2(-23, 17)
	_active._stage_ground(solids)
	var t2: Transform2D = _active._ground_batch.get_instance_transform_2d(sslot)
	_check(t2.origin.distance_to(p + Vector2(-23, 17)) < 0.01, "ground_prop_moves t=" + str(t2.origin))
	prop.visible = false
	_active._stage_ground(solids)
	var t3: Transform2D = _active._ground_batch.get_instance_transform_2d(sslot)
	var c3: Color = _active._ground_batch.get_instance_custom_data(sslot)
	_check(absf(t3.x.x) < 0.0001 and absf(t3.y.y) < 0.0001 and c3.a == 0.0, "ground_prop_hidden t=" + str(t3))
	prop.visible = true
	_active._stage_ground(solids)
	var t4: Transform2D = _active._ground_batch.get_instance_transform_2d(sslot)
	_check(absf(t4.x.x - 70.0) < 0.01 and t4.origin.distance_to(p + Vector2(-23, 17)) < 0.01,
		"ground_prop_reshown t=" + str(t4))
	var gen_before: int = _active._ground_generation
	_active._ground_batch.instance_count = 1
	_active._stage_ground(solids)
	var t5: Transform2D = _active._ground_batch.get_instance_transform_2d(sslot)
	_check(_active._ground_generation == gen_before + 1 and absf(t5.x.x - 70.0) < 0.01
		and t5.origin.distance_to(p + Vector2(-23, 17)) < 0.01,
		"ground_generation_restamp gen=" + str(_active._ground_generation) + " t=" + str(t5))
	_active._clear_ground(sslot)
	_active._ground_props.erase(sid)
	_active._ground_free_slots.append(sslot)
	_active._ground_batch.visible_instance_count = _active._ground_slots
	prop.queue_free()
	await process_frame

	# D. A second native ability instance is auto-tracked, then untrack/clear.
	var before_effects: int = pe._effects.size()
	var before_materials: int = pe._materials.size()
	var extra_aura: Variant = load("res://GameElements/Abilities/AbilityModScenes/ab_RadiantAura_RadiantAura.tscn").instantiate()
	hero.add_child(extra_aura)
	await process_frame
	await process_frame
	extra_aura.global_position = p
	await process_frame
	await process_frame
	var extra_child: Sprite2D = extra_aura.get_child(0)
	var pid: int = extra_child.get_instance_id()
	print("AURA_COLOR_TRACK extra tracked=", pe._materials.has(pid), " effects=", pe._effects.size(),
		" materials=", pe._materials.size(), " before=", before_effects, "/", before_materials)
	_check(pe._materials.has(pid) and pe._effects.size() == before_effects + 2
		and pe._materials.size() == before_materials + 2, "auto_track_indexes")
	var extra_variant: Variant = extra_child.material
	var tracked_again: bool = pe.track(extra_child, extra_child.texture, _active._materials._frame_shader_for)
	_check(tracked_again and pe._effects.size() == before_effects + 2, "retrack_same_no_duplicate")
	_active._materials.untrack(pid)
	_check(not pe._materials.has(pid) and pe._effects.size() == before_effects + 1
		and pe._materials.size() == before_materials + 1
		and extra_child.material != null and extra_child.material != extra_variant,
		"untrack_removes_and_restores")
	extra_aura.queue_free()
	await process_frame
	await process_frame
	_check(pe._effects.size() == before_effects and pe._materials.size() == before_materials,
		"freed_instance_untracks remaining=" + str(pe._effects.size()))

	var variant0: Variant = layer0.material
	var variant1: Variant = layer1.material
	pe.clear()
	var restored0: bool = layer0.material != variant0
	var restored1: bool = layer1.material != variant1
	print("AURA_COLOR_CLEAR effects=", pe._effects.size(), " materials=", pe._materials.size(),
		" restored=", restored0, "/", restored1, " mat0=", layer0.material, " mat1=", layer1.material)
	_check(pe._effects.is_empty() and pe._materials.is_empty() and restored0 and restored1,
		"clear_restores_and_empties")

	if _fails.is_empty():
		print("AURA_COLOR_CHECK_PASS")
		quit()
	else:
		print("AURA_COLOR_INCOMPLETE fails=", _fails)
		quit(2)
