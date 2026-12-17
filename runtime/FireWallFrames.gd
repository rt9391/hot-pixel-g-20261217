extends Node

const ORANGE := "res://FX/firewall/firewall.png"
const PURPLE := "res://FX/firewall/firewall_purple.png"
const PHASES := 2

static var atlases: Dictionary = {}

var sprite: Sprite2D
var pages: Array[Texture2D]
var phase := -1


static func apply(item: CanvasItem, directory: String) -> void:
	var wall := item as Sprite2D
	if wall == null or wall.texture == null:
		return
	var path := wall.texture.resource_path
	if path != ORANGE and path != PURPLE:
		return
	var layout := Vector2i(13, 2) if path == ORANGE else Vector2i(7, 4)
	if Vector2i(wall.hframes, wall.vframes) != layout:
		return
	var script := wall.get_script() as Script
	if script == null or script.resource_path != "res://FX/CycledAnimationSprite.gd":
		return
	if not atlases.has(path):
		var base := directory.path_join("pixel_assets")
		var loaded: Array[Texture2D] = []
		for index in PHASES:
			var image := Image.load_from_file(base.path_join("%s-%d.png" % [path.get_file().get_basename(), index * 2]))
			if image == null:
				return
			var texture := ImageTexture.create_from_image(image)
			texture.set_size_override(wall.texture.get_size())
			loaded.append(texture)
		atlases[path] = loaded
	var track := new()
	track.name = "PixelFireWallFrames"
	track.sprite = wall
	track.pages = atlases[path]
	track.process_priority = 10
	wall.add_child(track)


func _process(_delta: float) -> void:
	if not sprite.is_visible_in_tree():
		return
	var duration: float = sprite.get("_frame_duration")
	if duration <= 0.0:
		return
	var remainder: float = sprite.get("_frame_time_counter")
	var next := clampi(floori((1.0 - remainder / duration) * PHASES), 0, PHASES - 1)
	if next != phase:
		sprite.texture = pages[next]
		phase = next
