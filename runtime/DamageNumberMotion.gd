extends "res://FX/text_indicator/text_indicator.gd"

const GOLD_PICKUP_ICON := 5
const GRAVITY := 430.0
const AIR_DRAG := 4.5

var _icon_index := -1
var _hit_motion := false
var _origin: Vector2
var _launch: Vector2
var _age := 0.0
var _tilt := 0.0
var _impact := 0.0
var _above_mirror := false


func set_icon(icon_index: int) -> void:
	_icon_index = icon_index
	super.set_icon(icon_index)


func play() -> void:
	rotation = 0.0
	var text := TextLabel.text
	_hit_motion = text.is_valid_int() and not text.begins_with("+") and _icon_index != GOLD_PICKUP_ICON
	_route_number()
	if not _hit_motion:
		super.play()
		return

	visible = true
	modulate.a = 1.0
	_remaining_lifetime = Lifetime
	_origin = global_position
	_start_scale = scale
	_age = 0.0
	_impact = clampf((scale.x - 1.0) * 0.55, 0.0, 0.75)
	var side := -1.0 if randf() < 0.5 else 1.0
	_launch = Vector2(side * randf_range(47.0, 78.0), -142.0 - 26.0 * _impact)
	_tilt = -side * (0.10 + 0.045 * _impact)
	_pose(0.0)
	set_process(true)


func _route_number() -> void:
	# Keep the pooled node in its native hierarchy. Draw hits after the mirror's screen copy.
	if not is_inside_tree():
		return
	var view := get_viewport()
	var layer: CanvasLayer
	if view.has_meta(&"hot_damage_layer"):
		layer = view.get_meta(&"hot_damage_layer") as CanvasLayer
	if _hit_motion and is_instance_valid(layer):
		RenderingServer.canvas_item_set_parent(get_canvas_item(), layer.get_canvas())
		_above_mirror = true
	elif _above_mirror:
		var parent := get_parent() as CanvasItem if not is_set_as_top_level() else null
		RenderingServer.canvas_item_set_parent(get_canvas_item(), parent.get_canvas_item() if parent else get_canvas())
		RenderingServer.canvas_item_set_transform(get_canvas_item(), transform)
		_above_mirror = false


func _process(delta: float) -> void:
	if not _hit_motion:
		super._process(delta)
		return
	if not visible:
		return
	_age += delta
	_remaining_lifetime = Lifetime - _age
	if _remaining_lifetime <= 0.0:
		rotation = 0.0
		if _managed_by_pool:
			_managed_by_pool.return_instance(self)
		else:
			queue_free()
		return
	_pose(_age)


func _pose(t: float) -> void:
	var travel := Vector2(_launch.x * (1.0 - exp(-AIR_DRAG * t)) / AIR_DRAG,
		(_launch.y + 0.5 * GRAVITY * t) * t)
	global_position = _origin + travel
	var overshoot := (0.28 + 0.16 * _impact) * smoothstep(0.0, 0.052, t) * exp(-maxf(t - 0.052, 0.0) * 18.0)
	var compression := 1.0 - smoothstep(0.0, 0.048, t)
	var stretch := Vector2(1.0 + 0.08 * compression, 1.0 - 0.28 * compression)
	scale = _start_scale * stretch * (1.0 + overshoot)
	rotation = _tilt * (1.0 - smoothstep(0.070, 0.260, t))
	modulate.a = 1.0 - smoothstep(0.65, 1.0, t / Lifetime)
	if _above_mirror:
		RenderingServer.canvas_item_set_transform(get_canvas_item(), global_transform)
