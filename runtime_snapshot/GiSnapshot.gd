extends Node

# F8 saves a quick snapshot. Shift+F8 freezes the displayed frame for marking.
# Output: <game dir>/gi_snapshots/snap_<time>_<n>/  (override with env HOT_GI_SNAPSHOT_DIR)

const HOTKEY := KEY_F8
const MARK_COLORS := [Color.GOLD, Color.SKY_BLUE]

var lighting: Node
var _count := 0
var _busy := false
var _label: Label
var _preview: TextureRect
var _crosshairs: Control
var _instructions: Label
var _pending := {}
var _marks := PackedVector2Array()
var _frame_to_view := Transform2D.IDENTITY
var _view_to_world := Transform2D.IDENTITY
var _marking := false
var _was_paused := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var box := VBoxContainer.new()
	box.position = Vector2(8, 8)
	layer.add_child(box)
	var button := Button.new()
	button.text = "GI SNAPSHOT (F8)"
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(_capture)
	box.add_child(button)
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_label)
	var mark_button := Button.new()
	mark_button.text = "MARK GI (Shift+F8)"
	mark_button.focus_mode = Control.FOCUS_NONE
	mark_button.pressed.connect(_capture.bind(true))
	box.add_child(mark_button)

	_preview = TextureRect.new()
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layer.add_child(_preview)
	_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_preview.hide()
	_crosshairs = Control.new()
	_crosshairs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.add_child(_crosshairs)
	_crosshairs.draw.connect(_draw_marks)
	_preview.resized.connect(_crosshairs.queue_redraw)
	_instructions = Label.new()
	_instructions.position = Vector2(14, 12)
	_instructions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_instructions.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_instructions.add_theme_constant_override(&"outline_size", 6)
	_preview.add_child(_instructions)


func _input(event: InputEvent) -> void:
	if _marking:
		get_viewport().set_input_as_handled()
		if _preview.visible:
			_mark_input(event)
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == HOTKEY:
		get_viewport().set_input_as_handled()
		_capture(event.shift_pressed)


func _capture(mark_scene := false) -> void:
	if _busy:
		return
	if not _can_capture():
		_label.text = "Select Radiance Cascades with F7, then capture."
		return
	_busy = true
	_count += 1
	var displayed_frame: Image
	if mark_scene:
		_was_paused = get_tree().paused
		_marking = true
		get_tree().paused = true
		# Keep the frame the player saw, even if the renderer settles after pausing.
		displayed_frame = get_viewport().get_texture().get_image()
		_set_mark_transforms(lighting.get("_view"))
	_label.text = "snapshot %d..." % _count
	# Create readback views before drawing so their RIDs are bound even
	# with a separate render thread. They never participate in the solve.
	var rc: Node = lighting.get("_rc")
	var probes := Texture2DRD.new()
	var projected := Texture2DRD.new()
	if rc.battle:
		probes.texture_rd_rid = rc._other_tiles
		projected.texture_rd_rid = rc._projected_emission
	await RenderingServer.frame_post_draw
	if not _can_capture() or not is_instance_valid(rc) or rc != lighting.get("_rc"):
		_finish_capture("Snapshot skipped: no active GI.")
		return
	var capture := _collect_snapshot()
	if rc.battle:
		# Only slot zero contains unoccluded RC sectors; the rest are lamp weights.
		capture.layers["raw_probes"] = probes.get_image().get_region(Rect2i(Vector2i.ZERO,rc.SIZE))
		if capture.state.wall_emission_projection:
			capture.layers["projected_emission"] = projected.get_image()
		capture["hulls"] = rc.hull_frame
	if not mark_scene:
		_save_capture(capture)
		return
	var world_frame: Image = capture.layers.world_view
	if displayed_frame == null or displayed_frame.is_empty() or world_frame.is_empty():
		_finish_capture("Snapshot skipped: no displayed frame.")
		return
	capture["trigger"] = displayed_frame
	_pending = capture
	_preview.texture = ImageTexture.create_from_image(displayed_frame)
	_refresh_marks()
	_preview.show()


func _can_capture() -> bool:
	return is_instance_valid(lighting) and lighting.get("mode") == 3 and lighting.get("_rc") != null


func _set_mark_transforms(view: Viewport) -> void:
	_frame_to_view = Transform2D.IDENTITY
	if view is SubViewport:
		var container := view.get_parent() as SubViewportContainer
		var drawn_size := container.size if container.stretch else Vector2(view.size)
		var texture_to_container := Transform2D.IDENTITY.scaled(drawn_size / Vector2(view.size))
		var view_to_frame := get_viewport().get_final_transform() \
			* container.get_global_transform_with_canvas() * texture_to_container
		_frame_to_view = view_to_frame.affine_inverse()
	_view_to_world = (view.get_final_transform() * view.get_canvas_transform()).affine_inverse()


func _mark_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				_finish_capture("Snapshot cancelled.")
			HOTKEY, KEY_ENTER, KEY_KP_ENTER:
				_save_capture(_pending)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_marks.clear()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			var uv: Vector2 = event.position / _preview.size
			var at: Vector2 = _frame_to_view * (uv * Vector2(_pending.trigger.get_size()))
			if Rect2(Vector2.ZERO, Vector2(_pending.layers.world_view.get_size())).has_point(at):
				if _marks.size() == MARK_COLORS.size():
					_marks.clear()
				_marks.append(uv)
		_refresh_marks()


func _refresh_marks() -> void:
	var controls := "GI paused  |  Left click: mark both sides (%d/2)  |  Right click: clear"
	_instructions.text = (controls % _marks.size()) + "\nF8 / Enter: save  |  Esc: cancel"
	_crosshairs.queue_redraw()


func _draw_marks() -> void:
	for index in _marks.size():
		var p := _marks[index] * _preview.size
		var ink: Color = MARK_COLORS[index]
		_crosshairs.draw_line(p - Vector2(8, 0), p + Vector2(8, 0), ink, 2.0)
		_crosshairs.draw_line(p - Vector2(0, 8), p + Vector2(0, 8), ink, 2.0)


func _save_capture(capture: Dictionary) -> void:
	var saved := _write_snapshot(capture)
	_finish_capture("saved: " + saved.get_file() if not saved.is_empty() else "Snapshot write failed.")


func _finish_capture(message: String) -> void:
	_pending.clear()
	_marks.clear()
	_preview.hide()
	_preview.texture = null
	_label.text = message
	_busy = false
	_restore_pause()


func _restore_pause() -> void:
	if _marking:
		_marking = false
		get_tree().paused = _was_paused


func _exit_tree() -> void:
	_restore_pause()


func _snapshot_root() -> String:
	# User arg first: env vars are dropped when the launcher falls back to an elevated (runas) start.
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--hot-snapshot-dir="):
			return argument.trim_prefix("--hot-snapshot-dir=")
	var env := OS.get_environment("HOT_GI_SNAPSHOT_DIR")
	if not env.is_empty():
		return env
	var base := OS.get_executable_path().get_base_dir()
	if base.is_empty():
		base = ProjectSettings.globalize_path("user://")
	return base.path_join("gi_snapshots")


func _collect_snapshot() -> Dictionary:
	var rc: Node = lighting.get("_rc")
	var materials: Object = lighting.get("_materials")
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
	var layers := {}
	var frame := get_viewport().get_texture().get_image()
	_collect_view(layers, lighting.get("_view"), "world_view")
	for tag in ["direct", "output", "directional", "key_moments"]:
		var tex: Texture2DRD = rc.get(tag)
		layers[tag] = tex.get_image()
	_collect_view(layers, rc.get("emission_view"), "emission")
	_collect_view(layers, rc.get("wall_view"), "walls")
	if rc.battle:
		_collect_view(layers,rc.ledge_view,"ledges")
		var bands: Image = rc.fire_reflection.get_image()
		var size: Vector2i = rc.SIZE*2
		layers["fire_reflection"] = bands.get_region(Rect2i(Vector2i.ZERO,size))
		layers["fire_incident"] = bands.get_region(Rect2i(0,size.y,size.x,size.y))
		layers["floor_moments"] = bands.get_region(Rect2i(0,2*size.y,size.x,size.y))
	_collect_view(layers, rc.get("_shape_view"), "shape_samples")
	var area_resolve: Variant = rc.get("_area_resolve")
	if area_resolve is Control and (area_resolve as Control).visible:
		_collect_view(layers, rc.get("_area_view"), "area")
	if int(rc.get("local_mask_count")) > 0:
		_collect_view(layers, rc.get("local_view"), "local_light")
		_collect_view(layers, rc.get("local_mask_view"), "local_mask")
	_collect_view(layers, rc.get("floor_view"), "floor_albedo")
	_collect_view(layers, lighting.get("_ground"), "ground_mask")
	_collect_view(layers, lighting.get("_bloom_view"), "bloom")

	var state := {}
	state["stamp"] = stamp
	state["lighting_mode"] = int(lighting.get("mode"))
	state["time"] = float(lighting.get("_time"))
	var world_node: Variant = lighting.get("_world")
	state["world_path"] = String((world_node as Node).scene_file_path) if world_node is Node else ""
	state["bounds_world"] = _v(lighting.get("_bounds"))
	var rb: Rect2 = rc.get("bounds")
	state["rc_bounds"] = _v(rb)
	state["grid_origin"] = _v(rc.get("_grid_origin"))
	state["cell"] = rb.size.x / 224.0
	var reach := float(rc.get("light_reach"))
	state["light_reach"] = reach
	state["falloff"] = 0.027 / (1.0 + 0.9 * (reach - 1.0))
	state["emitter_count"] = int(rc.get("emitter_count"))
	state["mask_count"] = int(rc.get("mask_count"))
	state["blocker_count"] = int(rc.get("blocker_count"))
	state["character_blocker_count"] = int(rc.get("character_blocker_count"))
	state["volume_count"] = lighting._hulls.count
	if rc.battle:
		state["shadow_lamp_count"] = int(rc.hull_frame.decode_float(52))
		state["ledge_height"] = rc.ledge_height
	state["local_mask_count"] = int(rc.get("local_mask_count"))
	state["active"] = bool(rc.get("active"))
	state["bounce_enabled"] = bool(rc.get("bounce_enabled"))
	state["floor_enabled"] = bool(rc.get("floor_enabled"))
	state["wall_emission_projection"] = rc.wall_emission_projection \
		and rc.blocker_count > rc.character_blocker_count
	state["has_reflectors"] = bool(rc.get("_has_reflectors"))
	state["history_epoch"] = int(rc.get("_history_epoch"))
	state["blast_count"] = int(lighting.get("_blast_count"))
	state["dynamic_light_count"] = int(lighting.get("_dynamic_light_count"))
	state["burn_light_count"] = int(lighting.get("_burn_light_count"))
	state["light_count"] = int(lighting.get("_light_count"))
	state["gaze"] = _clean(rc.get("gaze"))
	state["gaze_light"] = _clean(materials.gaze_light())
	state["sky_profile"] = _v(lighting._sky_profile())
	state["cavern_key"] = _v(lighting.get("_cavern_key"))
	state["world_hdr"] = bool(lighting.get("_resolve") != null and int(lighting.get("mode")) == 3)
	state["procedural_clock"] = float(lighting.get("_time"))
	var grid_origin: Variant = rc.get("_grid_origin")
	if rc.camp:
		state["probe_phase"] = [0.,0.]
	elif grid_origin is Vector2i:
		state["probe_phase"] = [float((grid_origin as Vector2i).x & 1) / 224.0, float((grid_origin as Vector2i).y & 1) / 192.0]
	state["paused"] = get_tree().paused
	state["camera"] = _camera_state()
	var reflections: Variant = lighting.get("_reflections")
	if reflections != null and is_instance_valid(reflections.draws) and reflections.draws.visible:
		_collect_view(layers, reflections.mask, "reflection_cover")
		if not reflections.scenery_sources._active.is_empty():
			_collect_view(layers,reflections.scenery_view,"reflection_scenery")
		state["reflections"] = _reflection_state(reflections)
	state["proc_effects"] = _proc_effects(materials)
	state["emitters"] = _emitters(rc)
	state["solids"] = _solids()
	state["materials"] = _material_state(materials)
	state["viewports"] = _viewport_sizes(rc)
	return {"state": state, "frame": frame, "layers": layers}


func _reflection_state(reflections: RefCounted) -> Array:
	var records := []
	var active: Dictionary = reflections.mirrors._active
	for id in active:
		var proxy: Node2D = active[id]
		if not is_instance_valid(proxy) or not proxy.visible:
			continue
		var mat := proxy.material as ShaderMaterial
		var row := {"proxy": _v(proxy.transform), "axis_uv": mat.get_shader_parameter("axis"),
			"effect": mat.get_shader_parameter("effect"), "alpha": proxy.self_modulate.a}
		row["scenery"] = mat.get_shader_parameter("scenery")
		row["compression"] = mat.get_shader_parameter("compression")
		if row.scenery:
			row["wall_span"] = _v(mat.get_shader_parameter("wall_span"))
			row["lip"] = mat.get_shader_parameter("lip")
		if is_instance_id_valid(id):
			var source := instance_from_id(id) as Node2D
			row["source"] = _node_desc(source)
			row["path"] = str(source.get_path()) if source.is_inside_tree() else ""
			row["transform"] = _v(source.global_transform)
			if source is Line2D:
				row["points"] = _v(source.points)
				row["width"] = source.width
			if source is AnimatedSprite2D:
				row["animation"] = String(source.animation)
				row["frame"] = source.frame
		if proxy is Sprite2D:
			row["rect"] = _v(proxy.get_rect())
		records.append(row)
	return records


func _write_snapshot(capture: Dictionary) -> String:
	var state: Dictionary = capture.state
	var dir := _snapshot_root().path_join("snap_%s_%02d" % [state.stamp, _count])
	var absdir := ProjectSettings.globalize_path(dir)
	if DirAccess.dir_exists_absolute(absdir):
		absdir += "_%d" % Time.get_ticks_msec()
	if DirAccess.make_dir_recursive_absolute(absdir) != OK:
		push_error("Could not create GI snapshot directory: " + absdir)
		return ""
	var frame: Image = capture.frame
	if frame == null or frame.save_png(absdir.path_join("frame.png")) != OK:
		return ""
	if capture.has("trigger"):
		var trigger: Image = capture.trigger
		if trigger.save_png(absdir.path_join("trigger.png")) != OK:
			return ""
		state["marks"] = _mark_state(capture)
		state["trigger_frame_to_world_view"] = _v(_frame_to_view)
		state["trigger_world_view_to_world"] = _v(_view_to_world)
		_save_marked_frame(trigger, absdir.path_join("marked.png"))
	var maps := {}
	for tag: String in capture.layers:
		var img: Image = capture.layers[tag]
		if img == null or img.is_empty():
			continue
		var file_name := absdir.path_join(tag)
		if tag == "world_view":
			img.save_png(file_name + ".png")
		var info := _save_raw(img, file_name + ".f32")
		if not info.is_empty():
			maps[tag] = info
			if tag != "world_view":
				_save_preview(img, file_name + ".png")
	state["maps"] = maps
	if capture.has("hulls"):
		var hulls := FileAccess.open(absdir.path_join("hulls.bin"), FileAccess.WRITE)
		if hulls == null:
			return ""
		hulls.store_buffer(capture.hulls)
		hulls.close()
		state["hull_frame"] = "hulls.bin"
	var file := FileAccess.open(absdir.path_join("state.json"), FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify(state, "  "))
	file.close()
	print("HOT_GI_SNAPSHOT dir=", absdir, " emitters=", state["emitter_count"], " masks=", state["mask_count"],
		" local=", state["local_mask_count"], " gaze=", state["gaze_light"])
	return absdir


func _mark_state(capture: Dictionary) -> Array:
	var points := []
	var bounds: Array = capture.state.rc_bounds
	var origin := Vector2(bounds[0], bounds[1])
	var size := Vector2(bounds[2], bounds[3])
	var cell: float = capture.state.cell
	var frame_size := Vector2(capture.trigger.get_size())
	for uv in _marks:
		var frame_px := uv * frame_size
		var view_px := _frame_to_view * frame_px
		var world := _view_to_world * view_px
		var field_uv := (world - origin) / size
		var pixel := Vector2i(((world - origin) / cell).floor())
		var samples := {}
		for tag in ["emission", "walls", "direct", "output"]:
			var image: Image = capture.layers[tag]
			if Rect2i(Vector2i.ZERO, image.get_size()).has_point(pixel):
				samples[tag] = _v(image.get_pixelv(pixel))
		points.append({"frame_px": _v(frame_px), "world_view_px": _v(view_px),
			"world": _v(world), "field_uv": _v(field_uv), "rc_cell": _v(pixel), "rgba": samples})
	return points


func _save_marked_frame(frame: Image, path: String) -> void:
	if _marks.is_empty():
		return
	var marked := frame.duplicate() as Image
	var bounds := Rect2i(Vector2i.ZERO, frame.get_size())
	for index in _marks.size():
		var point := Vector2i(_marks[index] * Vector2(bounds.size))
		for axis in [Vector2i.RIGHT, Vector2i.DOWN]:
			for step in range(-12, 13):
				var pixel: Vector2i = point + step * axis
				if bounds.has_point(pixel):
					marked.set_pixelv(pixel, MARK_COLORS[index])
	marked.save_png(path)


func _collect_view(layers: Dictionary, view: Variant, tag: String) -> void:
	if view is Viewport:
		layers[tag] = view.get_texture().get_image()


func _save_raw(img: Image, path: String) -> Dictionary:
	if img == null:
		return {}
	if img.get_format() != Image.FORMAT_RGBAF:
		img.convert(Image.FORMAT_RGBAF)
	var w := img.get_width()
	var h := img.get_height()
	if w <= 0 or h <= 0:
		return {}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {}
	f.store_buffer(img.get_data())
	f.close()
	return {"w": w, "h": h, "ch": 4, "dtype": "float32", "file": path.get_file()}


# Normalized preview for small maps only (per-map max). Analysis reads the .f32.
func _save_preview(img: Image, path: String) -> void:
	if img == null:
		return
	var w := img.get_width()
	var h := img.get_height()
	if w <= 0 or h <= 0 or w > 640:
		return
	var src := img
	if src.get_format() != Image.FORMAT_RGBAF:
		src.convert(Image.FORMAT_RGBAF)
	var peak := 0.0001
	for y in h:
		for x in w:
			var c := src.get_pixel(x, y)
			peak = maxf(peak, maxf(c.r, maxf(c.g, c.b)))
	var out := Image.create_empty(w, h, false, Image.FORMAT_RGB8)
	for y in h:
		for x in w:
			var c := src.get_pixel(x, y)
			out.set_pixel(x, y, Color(
				pow(clampf(c.r / peak, 0.0, 1.0), 0.45), pow(clampf(c.g / peak, 0.0, 1.0), 0.45),
				pow(clampf(c.b / peak, 0.0, 1.0), 0.45), 1.0))
	out.save_png(path)


func _v(v: Variant) -> Variant:
	if v == null:
		return null
	if v is Vector2:
		return [v.x, v.y]
	if v is Vector2i:
		return [v.x, v.y]
	if v is Vector4:
		return [v.x, v.y, v.z, v.w]
	if v is Color:
		return [v.r, v.g, v.b, v.a]
	if v is Rect2:
		return [v.position.x, v.position.y, v.size.x, v.size.y]
	if v is Transform2D:
		return {"x": [v.x.x, v.x.y], "y": [v.y.x, v.y.y], "origin": [v.origin.x, v.origin.y]}
	if v is PackedVector2Array:
		var pa: Array = []
		for p in (v as PackedVector2Array):
			pa.append([p.x, p.y])
		return pa
	return v


func _clean(v: Variant) -> Variant:
	if v == null or v is bool or v is int or v is float or v is String:
		return v
	if v is StringName:
		return String(v)
	if v is Vector2 or v is Vector2i or v is Vector4 or v is Color or v is Rect2 or v is Transform2D or v is PackedVector2Array:
		return _v(v)
	if v is Dictionary:
		var out := {}
		for k in v:
			out[String(k)] = _clean(v[k])
		return out
	if v is Array:
		var arr: Array = []
		for item in v:
			arr.append(_clean(item))
		return arr
	return null


func _node_desc(n: Variant) -> Variant:
	if not is_instance_valid(n) or not (n is Node):
		return null
	var node := n as Node
	var script_path := ""
	if node.get_script() != null:
		script_path = String((node.get_script() as Script).resource_path)
	return {"name": String(node.name), "class": node.get_class(), "scene": String(node.scene_file_path),
		"script": script_path}


func _camera_state() -> Dictionary:
	var view: Viewport = lighting.get("_view")
	var out := {}
	if view == null:
		return out
	out["view_size"] = _v(view.get_visible_rect().size)
	out["canvas_transform"] = _v(view.get_canvas_transform())
	out["global_canvas_transform"] = _v(view.get_global_canvas_transform())
	out["screen_center_world"] = _v(view.get_canvas_transform().affine_inverse() * view.get_visible_rect().get_center())
	out["window_size"] = _v(get_tree().root.size)
	out["use_hdr_2d"] = view.use_hdr_2d
	var cam := view.get_camera_2d()
	if cam != null:
		out["camera_zoom"] = _v(cam.zoom)
		out["camera_global_pos"] = _v(cam.global_position)
		out["camera_screen_center"] = _v(cam.get_screen_center_position())
	return out


# RenderingServer.global_shader_parameter_get is editor-only (spams errors outside the editor),
# so the few globals that matter are mirrored from their source fields in state.json instead:
# sky_profile, cavern_key, world_hdr, procedural_clock, probe_phase, bounds_world, rc_bounds, camera.

func _proc_effects(materials: Object) -> Array:
	var out: Array = []
	var pe: Object = materials.get("procedural_effects")
	if pe == null:
		return out
	var effects: Array = pe.get("_effects")
	for e in effects:
		if e == null:
			continue
		var item: Variant = e.get("node")
		if not (item is CanvasItem) or not is_instance_valid(item):
			continue
		var item2d := item as Node2D
		out.append({
			"node": _node_desc(item),
			"visible": (item as CanvasItem).is_visible_in_tree(),
			"global_position": _v(item2d.global_position),
			"global_scale": _v(item2d.global_scale),
			"kernel": int(e.get("kernel")),
			"hue": _v(e.get("hue")),
			"power": float(e.get("power")),
			"phase": float(e.get("phase")),
			"burst": bool(e.get("burst")),
			"local_light": bool(e.get("local_light")),
			"style": String(e.get("style")),
			"reach": float(e.get("reach")),
			"second": bool(e.get("second")),
			"paired": bool(e.get("paired")),
			"bounds": _v(e.get("bounds")),
			"emitter": _clean(e.get("emitter")),
			"material_params": _shader_params(e.get("material")),
		})
	return out


func _shader_params(mat: Variant) -> Dictionary:
	var out := {}
	if mat is ShaderMaterial:
		var m := mat as ShaderMaterial
		if m.shader != null:
			for u in m.shader.get_shader_uniform_list():
				var v: Variant = m.get_shader_parameter(StringName(u.name))
				if v != null and not (v is Texture):
					out[String(u.name)] = _clean(v)
			out["_shader"] = m.shader.resource_path
	return out


func _emitters(rc: Node) -> Array:
	var out: Array = []
	var srcs: Array = lighting.get("_snapshot_sources")
	var rb: Rect2 = rc.get("bounds")
	var cell := rb.size.x / 224.0
	var origin := rb.position
	for s in srcs:
		var pos: Vector2 = s.get("position")
		var mask: Variant = s.get("mask")
		var mask_valid := is_instance_valid(mask)
		var d := {
			"position": _v(pos),
			"field_uv": [(pos.x - origin.x) / maxf(cell, 0.0001) / 224.0, (pos.y - origin.y) / maxf(cell, 0.0001) / 192.0],
			"height": s.get("height"),
			"color": _v(s.get("color")),
			"power": s.get("power"),
			"radius": s.get("radius"),
			"mask_gain": s.get("mask_gain"),
			"player_fill": s.get("player_fill", false),
			"fire_glow": s.get("fire_glow", false),
			"floor_fire": s.get("floor_fire",false),
			"airborne_fire": s.get("airborne_fire",false),
			"local_light": s.get("local_light", false),
			"area_emitter": s.get("area_emitter", false),
			"bounce_offset": _v(s.get("bounce_offset")),
			"receivers": _v(s.get("receivers")),
			"mask": _node_desc(mask),
			"mask_expired": typeof(mask) == TYPE_OBJECT and not mask_valid,
		}
		var ms: Variant = s.get("mask_shader")
		if ms is Shader:
			d["mask_shader"] = (ms as Shader).resource_path
		if mask_valid and mask is CanvasItem:
			d["mask_visible"] = mask.is_visible_in_tree()
			d["mask_material"] = _shader_params(mask.material)
			if mask is Node2D:
				var m2 := mask as Node2D
				d["mask_global_position"] = _v(m2.global_position)
				d["mask_rotation"] = m2.global_rotation
				d["mask_scale"] = _v(m2.global_scale)
			if mask is Line2D:
				d["mask_points"] = _v((mask as Line2D).points)
		out.append(d)
	return out


func _solids() -> Array:
	var out: Array = []
	var casters: Dictionary = lighting.get("_casters")
	var records: Dictionary = lighting.get("_stamp_records")
	for id in casters:
		var c: Variant = casters[id]
		if c == null:
			continue
		var n: Variant = c.get("node")
		if not (n is Node2D) or not is_instance_valid(n):
			continue
		var rec: Variant = records.get(id)
		var n2 := n as Node2D
		var d := {
			"node": _node_desc(n),
			"caster_center": _v(rec.get("center")) if rec is Dictionary else _v(n2.global_position),
			"caster_size": _v(rec.get("size")) if rec is Dictionary else _v(c.get("size")),
			"caster_rotation": rec.get("rotation") if rec is Dictionary else 0.0,
			"height": c.get("height"),
			"rounded": c.get("rounded"),
			"reflectance": _v(c.get("reflectance")),
			"opacity": c.get("opacity"),
			"radiance_opacity": c.get("radiance_opacity"),
			"node_visible": n2.is_visible_in_tree(),
		}
		out.append(d)
	return out


func _material_state(materials: Object) -> Dictionary:
	var out := {}
	var floors: Dictionary = materials.get("floor_sources")
	var list: Array = []
	for id in floors:
		var item: Variant = floors[id]
		var d := {"id": id}
		if item is Node:
			d["node"] = _node_desc(item)
			if item is CanvasItem and (item as CanvasItem).material is ShaderMaterial:
				d["material_params"] = _shader_params((item as CanvasItem).material)
			if item is Node2D:
				d["global_position"] = _v((item as Node2D).global_position)
			var tex: Variant = item.get("texture")
			if tex is Texture2D:
				d["texture"] = (tex as Texture2D).resource_path
		list.append(d)
	out["floor_sources"] = list
	var gazes: Dictionary = materials.get("_gazes")
	var gl: Array = []
	for id in gazes:
		var g: Array = gazes[id]
		var gd := {"id": id, "node": _node_desc(g[0]) if g.size() > 0 else null}
		if g.size() > 2 and g[2] is ShaderMaterial:
			gd["params"] = _shader_params(g[2])
		gl.append(gd)
	out["gazes"] = gl
	return out


func _viewport_sizes(rc: Node) -> Dictionary:
	var out := {}
	var view: Viewport = lighting.get("_view")
	if view != null:
		out["world_viewport"] = _v(view.get_visible_rect().size)
	out["window"] = _v(get_tree().root.size)
	var ar: Variant = rc.get("_area_resolve")
	out["area_visible"] = (ar as Control).visible if ar is Control else false
	return out
