extends Node

const RADIANCE := preload("RadianceCascades.gd")
const TITLE_SURFACE := preload("RadianceTitle.gdshader")
const LOGO_SCENE := "res://UI/Logo/Logo.tscn"

var _logo: Control
var _backdrop: TextureRect
var _outline: TextureRect
var _flames: Array[AnimatedSprite2D] = []
var _rc: RADIANCE
var _material: ShaderMaterial


func install(logo: Control) -> bool:
	_logo = logo
	_backdrop = logo.find_child("BG_Mask", true, false) as TextureRect
	_outline = logo.find_child("Logo_Solid_Black", true, false) as TextureRect
	for name_part in ["Logo_Fire_A", "Logo_Fire_B"]:
		var flame := logo.find_child(name_part, true, false) as AnimatedSprite2D
		if flame != null:
			_flames.append(flame)
	if _backdrop == null or _outline == null or _flames.is_empty() or not _backdrop.material is ShaderMaterial:
		return false
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 119
	logo.add_child(self)
	return true


func _process(_delta: float) -> void:
	var canvas_to_backdrop := _backdrop.get_global_transform_with_canvas().affine_inverse()
	var sources: Array[Dictionary] = []
	if _logo.is_visible_in_tree() and _backdrop.is_visible_in_tree():
		for flame in _flames:
			if not flame.is_visible_in_tree():
				continue
			var opacity := _opacity(flame)
			if opacity > 0.015:
				var color := Color(1.0, 0.51, 0.17).srgb_to_linear()
				var power := opacity
				if flame.material is ShaderMaterial:
					var bright: Variant = flame.material.get_shader_parameter(&"brighten")
					if bright is float:
						power *= bright
				sources.append({"position": canvas_to_backdrop * flame.get_global_transform_with_canvas().origin, "color": color,
					"power": power * 2.3, "radius": 80.0, "mask": flame})
	var enabled := not sources.is_empty()
	if not enabled:
		if _rc != null and _rc.active:
			_rc.set_active(false)
			_material.set_shader_parameter(&"field_extent", Vector4.ZERO)
		return
	if _rc == null:
		_initialize_lighting()
	if not _rc.active:
		_rc.set_active(true)
	if _backdrop.material != _material:
		_wrap_material()
	var rect := Rect2(Vector2.ZERO, _backdrop.size)
	if not rect.has_area():
		return
	var solids: Array[Dictionary] = []
	var silhouettes: Array[Dictionary] = [{"item": _outline, "reflectance": Color(0.64, 0.49, 0.31)}]
	_rc.stage(rect, sources, solids, silhouettes, canvas_to_backdrop)
	var field: Rect2 = _rc.bounds
	if _rc.output.get_width() > 0:
		_material.set_shader_parameter(&"field_extent", Vector4(field.position.x, field.position.y, field.size.x, field.size.y))
		var outline_to_backdrop := canvas_to_backdrop * _outline.get_global_transform_with_canvas()
		_material.set_shader_parameter(&"art_center", outline_to_backdrop * (_outline.size * 0.5))


func _opacity(item: CanvasItem) -> float:
	var alpha := item.self_modulate.a
	var node := item
	while node != null:
		alpha *= node.modulate.a
		if node == _logo:
			break
		node = node.get_parent_item()
	return alpha


func _initialize_lighting() -> void:
	_rc = RADIANCE.new()
	_rc.publish_world_field = false
	add_child(_rc)
	_wrap_material()
	print("HOT_RC_TITLE_BOUND ", _logo.scene_file_path, " flames=", _flames.size())


func _wrap_material() -> void:
	var native := _backdrop.material as ShaderMaterial
	_material = ShaderMaterial.new()
	_material.shader = TITLE_SURFACE
	if native != null:
		for parameter in [&"soft_start", &"soft_end", &"threshold"]:
			var value: Variant = native.get_shader_parameter(parameter)
			if value != null:
				_material.set_shader_parameter(parameter, value)
	_material.set_shader_parameter(&"title_field", _rc.output)
	_backdrop.material = _material
