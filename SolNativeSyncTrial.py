"""Benchmark shared native-material reads without altering the frame material."""
from pathlib import Path


def install(snapshot: Path) -> None:
    path = snapshot / "runtime" / "ProceduralEffects.gd"
    source = path.read_text(encoding="utf-8-sig")
    source = source.replace("var _materials: Dictionary = {}", """var _materials: Dictionary = {}
var sol_shared_native_enabled := false
var sol_native_reads := 0
var _sol_native_owners: Dictionary = {}""", 1)
    source = source.replace("	_materials[id] = effect", """	_materials[id] = effect
	if not effect.native_parameters.is_empty():
		_sol_native_owners[effect.original] = int(_sol_native_owners.get(effect.original, 0)) + 1""", 1)
    source = source.replace("		_materials.erase(id)", """		_materials.erase(id)
		if not effect.native_parameters.is_empty():
			var count := int(_sol_native_owners[effect.original]) - 1
			if count == 0:
				_sol_native_owners.erase(effect.original)
			else:
				_sol_native_owners[effect.original] = count""", 1)
    source = source.replace("	var emitters := {}", """	var emitters := {}
	var native_snapshots := {}
	sol_native_reads = 0""", 1)
    source = source.replace("				_stage(effect)", """				var snapshot: Variant = null
				if sol_shared_native_enabled and int(_sol_native_owners.get(effect.original, 0)) > 1:
					if not native_snapshots.has(effect.original):
						native_snapshots[effect.original] = {}
					snapshot = native_snapshots[effect.original]
				_stage(effect, snapshot)""", 1)
    source = source.replace("func _stage(effect: Effect) -> void:", "func _stage(effect: Effect, native_snapshot: Variant = null) -> void:", 1)
    marker = """		var value: Variant = native.get_shader_parameter(field)
		if value != effect.native_parameters[field]:"""
    assert marker in source
    source = source.replace(marker, """		var value: Variant
		if native_snapshot != null and native_snapshot.has(field):
			value = native_snapshot[field]
		else:
			value = native.get_shader_parameter(field)
			sol_native_reads += 1
			if native_snapshot != null:
				native_snapshot[field] = value
		if value != effect.native_parameters[field]:""", 1)
    path.write_text(source, encoding="utf-8")
