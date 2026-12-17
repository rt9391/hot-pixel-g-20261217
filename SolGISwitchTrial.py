"""Switch between source revisions in the same paused benchmark process."""
from pathlib import Path
import re


def install(snapshot: Path, baseline: Path) -> None:
    files = {
        "WorldLights.gd": {"_gather_lights": "effect_owner"},
        "ProceduralEffects.gd": {"stage": "time, effect_owner", "_stage": "effect"},
        "RadianceMasks.gd": {"_copy_emissive_material": "source, proxy, target, shader, gain"},
    }
    for filename, functions in files.items():
        path = snapshot / "runtime" / filename
        source = path.read_text(encoding="utf-8-sig")
        previous = (baseline / ("frozen-" + filename + ".txt")).read_text(encoding="utf-8-sig")
        for func, args in functions.items():
            marker = f"func {func}("
            original = previous[previous.index(marker):]
            original = re.split(r"\n(?=(?:static func|func|var|const|class) )", original, maxsplit=1)[0]
            previous_name = f"_sol_previous_{func}"
            original = original.replace(marker, f"func {previous_name}(", 1)
            first = source.index(marker)
            signature_end = source.index(":" + "\n", first) + 1
            signature = source[first:signature_end]
            returns_void = "-> void:" in signature
            fallback = (
                f"\n\tif sol_previous:\n\t\t{previous_name}({args})\n\t\treturn"
                if returns_void else f"\n\tif sol_previous:\n\t\treturn {previous_name}({args})"
            )
            source = source[:signature_end] + fallback + source[signature_end:]
            if filename == "RadianceMasks.gd":
                original = original.replace("_material_uniforms", "_sol_previous_uniforms")
            source += "\n\n" + original + "\n"
        source += "\n\nvar sol_previous := false\n"
        if filename == "RadianceMasks.gd":
            source += "var _sol_previous_uniforms: Dictionary = {}\n"
        path.write_text(source, encoding="utf-8")

