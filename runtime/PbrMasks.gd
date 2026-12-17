extends RefCounted

var _directory: String
var _entries: Dictionary = {}
var _cache: Dictionary = {}
var _profile_textures: Dictionary = {}


func _init(catalog_directory := "pbr_masks") -> void:
	_directory = get_script().resource_path.get_base_dir().path_join(catalog_directory)
	var manifest := _directory.path_join("catalog.json")
	if not FileAccess.file_exists(manifest):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	var pack_sha256 := OS.get_environment("HOT_LIGHTING_PACK_SHA256")
	if not data is Dictionary or pack_sha256.is_empty() or data.get("pack_sha256") != pack_sha256:
		push_error("The " + catalog_directory + " catalog does not match the launcher-verified game pack.")
		return
	_entries = data.get("entries", {})


func for_texture(source: Texture2D) -> Texture2D:
	if source == null:
		return null
	var path := source.resource_path
	if not _entries.has(path):
		return null
	if _cache.has(path):
		return _cache[path]
	var entry: Variant = _entries[path]
	if entry is Dictionary and entry.has("uniform"):
		var profile: Array = entry["uniform"]
		var key := "%d/%d/%d" % profile
		var texture: ImageTexture = _profile_textures.get(key)
		if texture == null:
			var uniform_image := Image.create_empty(1, 1, false, Image.FORMAT_RGB8)
			uniform_image.fill(Color8(profile[0], profile[1], profile[2]))
			texture = ImageTexture.create_from_image(uniform_image)
			_profile_textures[key] = texture
		_cache[path] = texture
		return texture
	var filename: String = entry["mask"] if entry is Dictionary else entry
	var image := Image.load_from_file(_directory.path_join(filename))
	if image == null or Vector2(image.get_size()) != source.get_size():
		push_error("The baked texture " + filename + " does not match " + path)
		return null
	var texture := ImageTexture.create_from_image(image)
	_cache[path] = texture
	return texture
