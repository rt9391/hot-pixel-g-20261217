"""Orthographic mirror checks for an F8 snapshot. Requires NumPy.

python mirror_reference.py SNAPSHOT_DIR [--stretch 1.34]
Positions are logical canvas pixels or world units. A single isolated fire
also allows a per-cell comparison with the flat-surface specular response.
"""

import argparse
import json
from pathlib import Path

import numpy as np


def layer(root, state, name):
    info = state["maps"][name]
    return np.fromfile(root / info["file"], "<f4").reshape(
        info["h"], info["w"], info["ch"]
    )


def fire_response(root, state, foot, height, angle):
    # Compare the lobe separately from RC attenuation and the material finish.
    light = layer(root, state, "fire_incident")
    spec = layer(root, state, "fire_reflection")
    luma = np.array([0.45, 0.47, 0.08])
    incident = light[..., :3] @ luma
    reflected = spec[..., :3] @ luma
    h, w = np.array(incident.shape) // 2
    energy, result = [a.reshape(2, h, 2, w).sum((0, 2)) for a in (incident, reflected)]
    x0, y0, sx, sy = state["rc_bounds"]
    y, x = np.indices((h, w))
    x = x0 + (x + 0.5) * sx / w - foot[0]
    y = (y0 + (y + 0.5) * sy / h - foot[1]) / np.sin(angle)
    # The facet that sends the lamp to the eye bisects their two directions.
    # Its tilt from vertical determines the flat Blinn-Phong response.
    distance = np.sqrt(x * x + y * y + height * height)
    slope = np.hypot(x, distance * np.cos(angle) - y) / (
        height + distance * np.sin(angle)
    )
    expected = (1 + slope**2) ** -22
    keep = (energy > 0.005) & (expected > 0.01)
    if not keep.any():
        print("No illuminated samples near the predicted specular point.")
        return
    actual = result[keep] / energy[keep]
    error = np.abs(actual - expected[keep])
    print(
        f"flat specular: cells={len(error)} mean_abs={error.mean():.6f} max_abs={error.max():.6f}"
    )


def check(root, stretch):
    state = json.loads((root / "state.json").read_text(encoding="utf-8"))
    angle = np.arcsin(1 / stretch)
    camera = state["camera"]
    canvas = camera["canvas_transform"]
    origin = np.array(canvas["origin"])
    basis = np.array([canvas["x"], canvas["y"]], dtype=float).T
    mirrors = state.get("reflections", [])
    props = [r for r in mirrors if r.get("scenery")]
    walls = [r for r in props if (r.get("wall_span") or [0, 0])[1]]
    print(f"scenery={len(props)} column_walls={len(walls)}")
    errors = []
    for r in props:
        if r in walls:
            continue
        pose = r["transform"]
        for key in ("x", "y", "origin"):
            expected = basis @ pose[key]
            expected[1] *= -1
            if key == "origin":
                expected += [
                    origin[0],
                    2 * r["axis_uv"] * camera["view_size"][1] - origin[1],
                ]
            errors.append(np.linalg.norm(r["proxy"][key] - expected))
    if errors:
        print(f"rigid mirror max error about recorded feet: {max(errors):.5f} px")
    emitters = [e for e in state["emitters"] if e.get("floor_fire")]
    for e in emitters:
        p = np.array(e["position"], dtype=float)
        rise = e["height"] * np.cos(angle)
        foot = p + [0, rise if e["airborne_fire"] else 0]
        predicted = foot + [0, rise]
        print(f"fire {p.round(3)} foot={foot.round(3)} reflected={predicted.round(3)}")
        if e["airborne_fire"] and e.get("mask_global_position"):
            for r in mirrors:
                if r["effect"] and np.allclose(
                    r["transform"]["origin"],
                    e["mask_global_position"],
                    atol=0.001,
                    rtol=0,
                ):
                    delta = np.array(r["proxy"]["origin"]) - origin - basis @ predicted
                    print(f"  sprite error={np.linalg.norm(delta):.5f} px")
        if (
            len(emitters) == 1
            and state["shadow_lamp_count"] == 1
            and not state.get("gaze")
        ):
            fire_response(root, state, foot, e["height"], angle)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path)
    parser.add_argument("--stretch", type=float, default=1.34)
    args = parser.parse_args()
    check(args.snapshot, args.stretch)
