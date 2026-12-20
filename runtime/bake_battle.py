"""Rebuild body-space voxel columns from the local stride library."""

from pathlib import Path
import json
import numpy as np
from PIL import Image, ImageFilter

out = Path(__file__).parent
root = out / "actor_strides"
catalog = json.loads((root / "catalog.json").read_text(encoding="utf-8-sig"))
dirs = "S SSW SW SWW W NWW NW NNW N NNE NE NEE E SEE SE SSE".split()
z, y, x = np.mgrid[1:64:2, -31:32:2, -31:32:2]
data = bytearray()
index = {}
groups = {}
for path, record in catalog["resources"].items():
    tracks = record["animations"]
    for name, key in tracks.items():
        motion, d = name.rsplit("_", 1)
        if motion == "walk_ow":
            continue
        group = (path.replace("_legs.", "_top.").replace("_legs_", "_top_"), motion)
        groups.setdefault(group, {}).setdefault(d, []).append(key)


def frames(key):
    clip = catalog["clips"][key]
    w, h = clip["size"]
    g = clip["gutter"]
    sheet = np.array(Image.open(root / clip["pages"][0]).getchannel("A"))
    cells = []
    for i, _ in clip["indices"]:
        row, col = divmod(i, clip["columns"])
        u, v = col * (w + 2 * g) + g, row * (h + 2 * g) + g
        cells.append(sheet[v : v + h, u : u + w])
    return np.stack(cells)


for group, angles in groups.items():
    if len(angles) < 2:
        # The Bard's combat atlas only contains the south view.
        if "/bard/" in group[0]:
            camp = json.loads((out / "CampHulls.json").read_text())
            offset, count = camp["Bard_OverworldChar/walk_ow"]
            index[angles["S"][0]] = [len(data) // 4, count, 1.0]
            data.extend(
                (out / "CampHulls.bin").read_bytes()[offset : offset + 4096 * count]
            )
        continue
    views = {}
    for d, keys in angles.items():
        layers = [frames(k) for k in keys]
        n = min(map(len, layers))
        views[d] = np.maximum.reduce([a[np.arange(n) * len(a) // n] for a in layers])
    n = min(map(len, views.values()))
    a = np.stack([sheet[:n] for sheet in views.values()])
    h, w = a.shape[2:]
    bottom = np.median(
        np.where(a > 90, np.arange(h)[None, None, :, None], 0).max((2, 3))
    )
    top = np.median(np.where(a > 90, np.arange(h)[None, None, :, None], h).min((2, 3)))
    scale = max(0.5, (bottom - top + 4) / 60)
    votes = np.zeros((n, 32, 32, 32), np.uint8)
    for d, sheet in views.items():
        theta = dirs.index(d) * np.pi / 8
        c, s = np.cos(theta), np.sin(theta)
        u = np.floor(w / 2 + scale * (c * x - s * y)).astype(int)
        v = np.floor(bottom - 2 + scale * (0.45 * (s * x + c * y) - z)).astype(int)
        valid = (u >= 0) & (u < w) & (v >= 0) & (v < h)
        for j, frame in enumerate(sheet[:n]):
            mask = (
                np.asarray(Image.fromarray(frame).filter(ImageFilter.MaxFilter(3))) > 90
            )
            votes[j, valid] += mask[v[valid], u[valid]]
    hull = votes >= max(2, round(len(views) * 0.81))
    if len(views) == 2:
        hull &= x * x + y * y < 14**2
    # Separated limbs can occlude one another in several views.
    if hull.sum((1, 2, 3)).min() < 40 and len(views) == 16:
        hull = votes >= 10
    assert hull.sum((1, 2, 3)).min() >= 40, group
    for keys in angles.values():
        for key in keys:
            index[key] = [len(data) // 4, n, round(scale, 5)]
    data.extend(
        np.packbits(hull, axis=1, bitorder="little").transpose(0, 2, 3, 1).tobytes()
    )
print(len(index), len(data) // 4096)
(out / "BattleHulls.bin").write_bytes(data)
(out / "BattleHulls.json").write_text(json.dumps(index))
