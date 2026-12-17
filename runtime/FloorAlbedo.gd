extends Node2D
# Cache only the artwork. Never instance game scripts, physics or navigation here.
var source: Node2D

func setup(item: Node2D) -> void:
	source = item
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if source is TileMap or source is TileMapLayer:
		source.changed.connect(queue_redraw)
	elif source is Sprite2D:
		source.texture_changed.connect(queue_redraw)
		source.frame_changed.connect(queue_redraw)

func sync() -> void:
	var shown := source.is_visible_in_tree()
	if visible != shown:visible = shown
	if not shown:return
	var pose := source.global_transform
	if transform != pose:transform = pose
	if z_index != source.z_index:z_index = source.z_index
	var tint := source.modulate * source.self_modulate
	if modulate != tint:modulate = tint

func _draw() -> void:
	if not is_instance_valid(source):return
	if source is Sprite2D:
		var sprite := source as Sprite2D
		if sprite.texture == null:return
		var region := sprite.region_rect if sprite.region_enabled else Rect2(Vector2.ZERO,sprite.texture.get_size())
		region.size /= Vector2(sprite.hframes,sprite.vframes)
		region.position += region.size * Vector2(sprite.frame_coords)
		var dst := sprite.get_rect()
		if sprite.flip_h:dst.size.x *= -1
		if sprite.flip_v:dst.size.y *= -1
		draw_texture_rect_region(sprite.texture,dst,region)
		return
	var multi := source is TileMap
	var tiles: TileSet = source.tile_set
	if not tiles:return
	for layer in source.get_layers_count() if multi else 1:
		if multi and not source.is_layer_enabled(layer):continue
		var cells: Array = source.get_used_cells(layer) if multi else source.get_used_cells()
		for c in cells:
			var index: int = source.get_cell_source_id(layer,c) if multi else source.get_cell_source_id(c)
			if not tiles.has_source(index):continue
			var atlas := tiles.get_source(index) as TileSetAtlasSource
			if not atlas or not atlas.texture:continue
			var coords: Vector2i = source.get_cell_atlas_coords(layer,c) if multi else source.get_cell_atlas_coords(c)
			if not atlas.has_tile(coords):continue
			var rect := Rect2(atlas.get_tile_texture_region(coords))
			var data: TileData = source.get_cell_tile_data(layer,c) if multi else source.get_cell_tile_data(c)
			if not data:continue
			var center: Vector2 = source.map_to_local(c) - Vector2(data.texture_origin)
			var extent := Vector2(rect.size.y,rect.size.x) if data.transpose else rect.size
			var size := extent * Vector2(-1 if data.flip_h else 1,-1 if data.flip_v else 1)
			draw_texture_rect_region(atlas.texture,Rect2(center-extent*0.5,size),rect,data.modulate,data.transpose)
