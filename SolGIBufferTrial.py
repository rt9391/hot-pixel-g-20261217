"""Patch only the radiance benchmark snapshot for the buffer experiment."""
from pathlib import Path


def install(snapshot: Path) -> None:
    path = snapshot / "runtime" / "RadianceCascades.gd"
    source = path.read_text(encoding="utf-8-sig")
    source = source.replace("var _emitter_batch: MultiMesh", """var sol_buffer_enabled := false
var sol_buffer_bytes := 0
var _sol_emitter_buffer := PackedFloat32Array()
var _sol_moment_buffer := PackedFloat32Array()
var _emitter_batch: MultiMesh""")
    marker = "\t_reserve(_emitter_batch, emitters.size())"
    assert marker in source
    source = source.replace(marker, marker + """
	sol_buffer_bytes = 0
	if sol_buffer_enabled:
		_sol_emitter_buffer.resize(_emitter_batch.instance_count * 12)
		if moment_view != null:
			_sol_moment_buffer.resize(_moments.instance_count * 12)""")
    marker = "\tif moment_view != null:_moments.visible_instance_count = keys"
    assert marker in source
    source = source.replace(marker, """	if sol_buffer_enabled:
		if points > 0:
			_emitter_batch.buffer = _sol_emitter_buffer
			sol_buffer_bytes += _sol_emitter_buffer.size() * 4
		if keys > 0:
			_moments.buffer = _sol_moment_buffer
			sol_buffer_bytes += _sol_moment_buffer.size() * 4
""" + marker)
    marker = "\tbatch.set_instance_transform_2d(index, Transform2D(angle, dimensions, 0.0, center))"
    assert marker in source
    source = source.replace(marker, """	if sol_buffer_enabled and (batch == _emitter_batch or batch == _moments):
		var slot := index * 12
		var floats := _sol_emitter_buffer if batch == _emitter_batch else _sol_moment_buffer
		floats[slot] = dimensions.x
		floats[slot + 3] = center.x
		floats[slot + 5] = dimensions.y
		floats[slot + 7] = center.y
		floats[slot + 8] = ink.r
		floats[slot + 9] = ink.g
		floats[slot + 10] = ink.b
		floats[slot + 11] = ink.a
		if batch == _emitter_batch:
			_sol_emitter_buffer = floats
		else:
			_sol_moment_buffer = floats
		return
""" + marker)
    path.write_text(source, encoding="utf-8")
