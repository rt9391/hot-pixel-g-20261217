"""Repack existing RIFE pages, retaining original poses and just one midpoint."""
import json
import math
import os
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent
SOURCE = ROOT.parent / "hot_pixel_floor_gi"
PLANES = ("pages", "auxiliary_pages", "material_pages", "emission_pages")


def repack(job):
    directory, name, clip = job
    selected = []
    lookup = {}
    rows = []
    for keys in clip["indices"]:
        row = []
        for index in (keys[0], keys[len(keys) // 2]):
            if index not in lookup:
                lookup[index] = len(selected)
                selected.append(index)
            row.append(lookup[index])
        rows.append(row)
    cols = min(clip["columns"], len(selected))
    capacity = min(clip["capacity"], len(selected))
    w, h = [(length + 2 * clip["gutter"]) * clip["upscale"] for length in clip["size"]]
    for field in PLANES:
        if not clip.get(field):
            continue
        originals = [Image.open(SOURCE / directory / f) for f in clip[field]]
        pages = []
        for first in range(0, len(selected), capacity):
            slots = selected[first:first + capacity]
            page = Image.new(originals[0].mode, (cols * w, math.ceil(len(slots) / cols) * h))
            for dst, index in enumerate(slots):
                src, slot = divmod(index, clip["capacity"])
                x, y = slot % clip["columns"] * w, slot // clip["columns"] * h
                assert x + w <= originals[src].width and y + h <= originals[src].height
                page.paste(originals[src].crop((x, y, x + w, y + h)), (dst % cols * w, dst // cols * h))
            target = ROOT / directory / clip[field][len(pages)]
            temporary = target.with_suffix(".part")
            page.save(temporary, format="PNG", compress_level=3)
            os.replace(temporary, target)
            pages.append(target.name)
        clip[field] = pages
    clip.update(indices=rows, columns=cols, capacity=capacity)
    if "display_frames" in clip:
        clip["display_frames"] = len(rows) * 2
        clip["inferred"] = len(selected) - len({r[0] for r in rows})
    return name, clip


if __name__ == "__main__":
    for directory in ("runtime/actor_strides", "runtime/baked/library"):
        catalog = json.loads((SOURCE / directory / "catalog.json").read_text())
        catalog.pop("presentation_fps", None)
        catalog["max_multiplier"] = 2
        jobs = [(directory, key, clip) for key, clip in catalog["clips"].items()]
        with ProcessPoolExecutor(max_workers=5) as pool:
            catalog["clips"] = dict(pool.map(repack, jobs, chunksize=6))
        target = ROOT / directory / "catalog.json"
        temporary = target.with_suffix(".part")
        temporary.write_text(json.dumps(catalog, separators=(",", ":")))
        os.replace(temporary, target)
        print(directory, len(jobs), flush=True)
