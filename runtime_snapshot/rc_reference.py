"""Compare battle RC against direct grid integration, before sky and actor shadows.

python rc_reference.py SNAPSHOT_DIR [--cell X Y] [--rays 4096] [--breakdown]
Requires NumPy. Uses the marked cells or the brightest emitter by default.
"""

import argparse
import json
from functools import lru_cache
from pathlib import Path

import numpy as np


def trace(emission, walls, cell, falloff, rays, *, corner=False):
    """Integrate piecewise constant emission over exact ray/cell intersections."""
    theta = (np.arange(rays) + 0.5) * (2 * np.pi / rays)
    direction = np.stack([np.cos(theta), np.sin(theta)], axis=1)
    step = np.sign(direction).astype(int)
    delta = 1.0 / np.abs(direction)
    edge = delta * (1.0 if corner else 0.5)
    pos = np.tile(cell, (rays, 1))
    if corner:
        pos -= step < 0
    t = np.zeros(rays)
    through = np.ones(rays)
    previous = np.zeros(rays)
    result = np.zeros((rays, 3))
    size = np.array(walls.shape[::-1])
    live = np.flatnonzero(((pos >= 0) & (pos < size)).all(axis=1))
    skip = np.zeros(rays, dtype=bool)
    skip[live] = walls[pos[live, 1], pos[live, 0]] > 0.5
    while live.size:
        x, y = pos[live].T
        w = walls[y, x]
        light = emission[y, x]
        solid = w >= 0.98
        stop = solid | (light[:, 3] > 0.08)
        cutoff = np.minimum(edge[live, 0], edge[live, 1])
        attenuation = 1 + falloff * t[live]
        hit = np.where(solid, light[:, 3], 1.0) / attenuation
        skip[live] &= w > 0.02
        peak = np.where((w > 0.02) & ~skip[live], np.maximum(w, previous[live]), 0)
        coverage = (1 - peak) / (1 - previous[live]).clip(min=0.02)
        coverage = np.minimum(coverage, 1)
        previous[live] = peak
        # Exact integral of 1 / (1 + falloff * t) along this segment.
        length = np.log1p(falloff * (cutoff - t[live]) / attenuation) / falloff
        weight = through[live] * np.where(stop, hit, 0.5142857 * length * coverage)
        result[live] += weight[:, None] * light[:, :3]
        through[live] *= coverage
        t[live] = cutoff
        crossing = edge[live] <= cutoff[:, None] + 1e-10
        pos[live] += crossing * step[live]
        edge[live] += crossing * delta[live]
        inside = ((pos[live] >= 0) & (pos[live] < size)).all(axis=1)
        live = live[inside & ~stop]
    return result.reshape(4, -1, 3).mean(axis=1)


def interpolate(cell, origin, w, h, sample):
    """Use the same world-aligned L0 lattice for measured and reference probes."""
    xy = (np.array(cell) + 0.5 + (np.array(origin, dtype=int) & 1)) / 2 - 0.5
    p = xy.clip([0, 0], [w - 1, h - 1])
    x, y = p.astype(int)
    a, b = p - [x, y]
    u, v = min(w - 1, x + 1), min(h - 1, y + 1)
    return (1 - b) * ((1 - a) * sample(x, y) + a * sample(u, y)) + b * (
        (1 - a) * sample(x, v) + a * sample(u, v)
    )


def sectors(probes, cell, origin):
    h, w = np.array(probes.shape[:2]) // 2
    tiles = probes.reshape(2, h, 2, w, 4).transpose(0, 2, 1, 3, 4).reshape(4, h, w, 4)
    return interpolate(cell, origin, w, h, lambda x, y: tiles[:, y, x, :3])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--cell", type=int, nargs=2, action="append")
    parser.add_argument("--rays", type=int, default=4096)
    parser.add_argument(
        "--breakdown",
        action="store_true",
        help="Separate probe interpolation error from integration and cascade merging",
    )
    args = parser.parse_args()
    if args.rays < 4 or args.rays % 4:
        parser.error("--rays must be a positive multiple of four")
    state = json.loads((args.directory / "state.json").read_text(encoding="utf-8"))
    maps = state["maps"]
    source = "projected_emission" if state["wall_emission_projection"] else "emission"
    if "raw_probes" not in maps or source not in maps:
        parser.error(
            "Capture a new battle snapshot with pre-shadow probes and emission."
        )

    def load(name):
        info = maps[name]
        return np.fromfile(args.directory / info["file"], "<f4").reshape(
            info["h"], info["w"], 4
        )

    emission = load(source)
    walls = load("walls")[:, :, 3]
    probes = load("raw_probes")
    peak = emission[:, :, :3].max(axis=2)
    emission[(peak <= 0.025) & (walls <= 0.02) & (emission[:, :, 3] <= 0.08)] = 0
    cells = args.cell or [mark["rc_cell"] for mark in state.get("marks", [])]
    if not cells:
        cells = [np.unravel_index(peak.argmax(), peak.shape)[::-1]]

    origin = np.array(state["grid_origin"], dtype=int)

    @lru_cache(None)
    def reference_probe(x, y):
        corner = 2 * np.array([x, y]) + 1 - (origin & 1)
        return trace(emission, walls, corner, state["falloff"], args.rays, corner=True)

    for cell in cells:
        if not all(0 <= c < n for c, n in zip(cell, walls.shape[::-1])):
            parser.error(f"cell outside light field: {cell}")
        ref = trace(emission, walls, cell, state["falloff"], args.rays)
        rc = sectors(probes, cell, state["grid_origin"])
        print(
            "cell",
            tuple(cell),
            "reference RGB",
            ref.mean(0).round(5),
            "RC RGB",
            rc.mean(0).round(5),
            "RC minus reference",
            (rc - ref).mean(0).round(5),
        )
        print("sector mean absolute RGB error", np.abs(rc - ref).mean(1).round(5))
        if args.breakdown:
            h, w = np.array(probes.shape[:2]) // 2
            ideal = interpolate(cell, origin, w, h, reference_probe)
            print(
                "interpolation RGB delta",
                (ideal - ref).mean(0).round(5),
                "remaining RGB delta",
                (rc - ideal).mean(0).round(5),
                "wall coverage",
                float(walls[cell[1], cell[0]]),
            )


if __name__ == "__main__":
    main()
