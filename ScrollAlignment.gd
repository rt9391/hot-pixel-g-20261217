extends Node

var lighting: Node
var previous := Rect2()

func _ready() -> void:
	RenderingServer.frame_pre_draw.connect(_align)

func _align() -> void:
	if previous.has_area():
		lighting._align_bloom(previous)
	previous = lighting._rc.bounds
