extends Node2D

# Bright pixel centres in the first lit frame, relative to the 80x80 art centre.
const FLASH := {
	&"attack_E": Vector2(33, 0), &"attack_N": Vector2(3, -25),
	&"attack_NE": Vector2(24, -16), &"attack_NEE": Vector2(31, -9),
	&"attack_NNE": Vector2(15, -22), &"attack_NNW": Vector2(-10, -24),
	&"attack_NW": Vector2(-20, -19), &"attack_NWW": Vector2(-29, -13),
	&"attack_S": Vector2(-4, 23), &"attack_SE": Vector2(21, 17),
	&"attack_SEE": Vector2(30, 10), &"attack_SSE": Vector2(10, 22),
	&"attack_SSW": Vector2(-17, 20), &"attack_SW": Vector2(-27, 14),
	&"attack_SWW": Vector2(-33, 5), &"attack_W": Vector2(-31, -4)
}

var actor: AnimatedSprite2D
var age := 1.0
var heading := Vector2.RIGHT
var previous := -1
var strength := 0.0

func sample(delta: float) -> void:
	if not is_instance_valid(actor) or not actor.is_visible_in_tree():
		reset()
		return
	var frame := actor.frame if FLASH.has(actor.animation) else -1
	# One pulse per attack, even if the animation changes facing mid-flash.
	if frame in [1, 2] and (previous < 1 or previous > 2 or frame < previous):
		var tip: Vector2 = FLASH[actor.animation]
		if actor.flip_h:
			tip.x = -tip.x
		global_position = actor.to_global(actor.offset + tip)
		heading = actor.global_transform.basis_xform(tip).normalized()
		age = 0.0
	previous = frame
	if age >= 0.32:
		return
	strength = 1.0 - smoothstep(0.018, 0.115, age)
	visible = true
	queue_redraw()
	age += delta
	if age >= 0.32:
		visible = false
		strength = 0.0

func reset() -> void:
	previous = -1
	age = 1.0
	strength = 0.0
	visible = false

func _draw() -> void:
	var drift := age / 0.32
	for i in 4:
		var p := heading * (2.0 + drift * (9 + i * 3)) + Vector2(sin(i * 3.7) * drift * 6.0, -drift * (10 + i * 2))
		var alpha := 0.18 * smoothstep(0.0, 0.19, drift) * (1.0 - smoothstep(0.26, 1.0, drift))
		draw_circle(p.round(), 1.0 + drift * (2 + i), Color(0.67, 0.61, 0.53, alpha))
	if age < 0.15:
		for i in 3:
			var p := heading.rotated((i - 1) * 0.48) * (3.0 + age * (72 + i * 29))
			draw_rect(Rect2(p.round(), Vector2(2, 1)), Color(1.4, 0.76, 0.25, 1.0 - age / 0.15))
