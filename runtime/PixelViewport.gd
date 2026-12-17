extends Node

const MAX_DENSITY := 2.0

var _views: Array[SubViewport] = []
var _logical_sizes: Dictionary = {}
var _native_scales: Dictionary = {}
var _native_snap: Dictionary = {}
var _global: Node
var _updating := false


func install(normal: SubViewport) -> void:
	var control := normal.get_parent().get_parent()
	var behind := control.get_node_or_null("BehindWallsContainer/BehindWallsViewport") as SubViewport
	if behind == null:
		return
	_global = get_tree().root.get_node_or_null("Global")
	_views.assign([normal, behind])
	for view in _views:
		var container := view.get_parent() as SubViewportContainer
		_native_scales[view] = container.scale
		_native_snap[view] = view.snap_2d_transforms_to_pixel
		_logical_sizes[view] = view.size
		view.size_changed.connect(_on_size_changed.bind(view))
	if _global != null and _global.has_signal(&"SettingsApplied"):
		_global.connect(&"SettingsApplied", _on_settings)
	get_tree().root.size_changed.connect(_on_window_size)
	_refresh()


func _on_settings(key: String) -> void:
	if key.is_empty() or key == "low_res":
		_refresh.call_deferred()


func _on_window_size() -> void:
	_refresh.call_deferred()


func _on_size_changed(view: SubViewport) -> void:
	if _updating:
		return
	_logical_sizes[view] = view.size
	_refresh.call_deferred()


func _refresh() -> void:
	var settings: Dictionary = _global.get("CurrentSettings") if _global != null else {}
	var high := not bool(settings.get("low_res", true))
	var root := get_tree().root
	var logical_window := root.get_visible_rect().size
	var window_scale := Vector2(root.size) / logical_window.max(Vector2.ONE)
	var density := clampf(minf(window_scale.x, window_scale.y), 1.0, MAX_DENSITY) if high else 1.0
	_updating = true
	for view in _views:
		var container := view.get_parent() as SubViewportContainer
		var logical: Vector2i = _logical_sizes[view]
		var physical := Vector2i((Vector2(logical) * density).round())
		var native_scale: Vector2 = _native_scales[view]
		view.size_2d_override = logical if high else Vector2i.ZERO
		view.size_2d_override_stretch = high
		view.snap_2d_transforms_to_pixel = false if high else bool(_native_snap[view])
		view.size = physical
		container.scale = native_scale * Vector2(logical) / Vector2(physical).max(Vector2.ONE)
	_updating = false
	# Camera2D can be paused when a menu changes the logical viewport.
	# Its old canvas translation still refers to the previous half width.
	for view in _views:
		var camera := view.get_camera_2d()
		if camera != null and camera.is_inside_tree():
			camera.force_update_scroll()
