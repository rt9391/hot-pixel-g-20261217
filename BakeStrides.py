"""Bake loop-interpolated actor poses and their linked maps with matching atlas regions."""

from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor, as_completed
from hashlib import sha256
import argparse
import json
import math
from pathlib import Path
import re
import subprocess
import tempfile

from PIL import Image, ImageChops


ROOT = Path(__file__).resolve().parent
WORK = Path(tempfile.gettempdir()) / "codex-hot-global-light"
MODEL = WORK / "purple-fireball-bake/rife-cpu/rife-v4"
RUNTIME = ROOT / "runtime"
OUT = RUNTIME / "actor_strides"
MATERIALS = RUNTIME / "pbr_masks"
LOCOMOTION = re.compile(r"^(?:walk|run|move|fly|gallop|stride|swim|crawl)(?:_|$)", re.I)
THRESHOLD = 3


def premultiply(image, alpha):
    return Image.merge("RGB", [ImageChops.multiply(image.getchannel(channel), alpha) for channel in "RGB"])


def unpremultiply(image, alpha, default):
    result = Image.new("RGB", image.size)
    result.putdata([tuple(min(255, round(c * 255 / a)) for c in color) if a >= THRESHOLD else default
                    for color, a in zip(image.get_flattened_data(), alpha.get_flattened_data(), strict=True)])
    return result


def crop_bounds(rectangles, color):
    source_width, source_height = rectangles[0][2:]
    coverage = color.getchannel("A")
    boxes = [coverage.crop((x, y, x + w, y + h)).getbbox() for x, y, w, h in set(map(tuple, rectangles))]
    boxes = [box for box in boxes if box is not None]
    if not boxes:
        return None
    return (max(0, min(box[0] for box in boxes) - 2), max(0, min(box[1] for box in boxes) - 2),
            min(source_width, max(box[2] for box in boxes) + 2),
            min(source_height, max(box[3] for box in boxes) + 2))


def aligned_clip(rectangles, color, normal, surface, bounds):
    start_x, start_y, end_x, end_y = bounds
    width, height = end_x - start_x, end_y - start_y
    stride_x, stride_y = (math.ceil((side + 16) / 32) * 32 for side in (width, height))
    lanes = 2 + int(normal is not None) + int(surface is not None)
    regions = [(8 + stride_x * i, 8, 8 + stride_x * i + width, 8 + height) for i in range(lanes)]
    keys = []
    for x, y, _, _ in rectangles:
        rect = (x + start_x, y + start_y, x + end_x, y + end_y)
        tile = color.crop(rect)
        alpha = tile.getchannel("A")
        pixels = [premultiply(tile, alpha), alpha.convert("RGB")]
        for texture in (normal, surface):
            if texture is not None:
                pixels.append(premultiply(texture.crop(rect), alpha))
        packed = Image.new("RGB", (stride_x * lanes, stride_y))
        for image, lane in zip(pixels, regions, strict=True):
            packed.paste(image, lane[:2])
        keys.append(packed)
    return keys, regions, (start_x, start_y)


def infer(clips, stage, batch, loop):
    source = stage / f"{batch}-keys"
    result = stage / f"{batch}-predictions"
    source.mkdir()
    result.mkdir()
    start = 0
    ranges = {}
    for name, frames in clips.items():
        ranges[name] = range(start, start + len(frames))
        for frame in [*frames, frames[0] if loop else frames[-1]]:
            frame.save(source / f"{start:06}.png", compress_level=1)
            start += 1
    exe = MODEL.parent / "rife-ncnn-vulkan.exe"
    command = [str(exe), "-i", str(source), "-o", str(result), "-n", str(start * 2),
               "-g", "0", "-m", str(MODEL), "-j", "2:1:2"]
    logfile = stage / f"{batch}.log"
    with logfile.open("wb") as log:
        try:
            subprocess.run(command, cwd=exe.parent, stdout=log, stderr=subprocess.STDOUT, check=True,
                           creationflags=subprocess.BELOW_NORMAL_PRIORITY_CLASS | subprocess.CREATE_NO_WINDOW)
        except subprocess.CalledProcessError as error:
            raise RuntimeError(logfile.read_text(errors="replace")) from error
    return {name: [Image.open(result / f"{2 * i + 2:08}.png").convert("RGB") for i in indices]
            for name, indices in ranges.items()}


def pad_tile(page, tile, x, y, gutter):
    w, h = tile.size
    page.paste(tile, (x, y))
    for column, origin in ((tile.crop((0, 0, 1, h)), x - gutter),
                           (tile.crop((w - 1, 0, w, h)), x + w)):
        page.paste(column.resize((gutter, h)), (origin, y))
    for row, origin in ((page.crop((x - gutter, y, x + w + gutter, y + 1)), y - gutter),
                        (page.crop((x - gutter, y + h - 1, x + w + gutter, y + h)), y + h)):
        page.paste(row.resize((w + gutter * 2, gutter)), (x - gutter, origin))


def write_animation(asset, animation, frames, regions, source_tiles, offsets, crop_offset, has_normal, has_surface):
    size = source_tiles[0][0].size
    w, h = size
    name = sha256(f"{asset}/{animation}".encode()).hexdigest()[:18]
    gutter, columns = 2, 8
    page_size = ((w + gutter * 2) * columns, (h + gutter * 2) * math.ceil(len(frames) / columns))
    pages = [Image.new("RGBA", page_size)]
    if has_normal:
        pages.append(Image.new("RGB", page_size, (128, 128, 255)))
    if has_surface:
        pages.append(Image.new("RGB", page_size, (128, 224, 0)))
    for index, frame in enumerate(frames):
        x, y = index % columns * (w + 2 * gutter) + gutter, index // columns * (h + 2 * gutter) + gutter
        if index in offsets:
            tiles = source_tiles[offsets[index]]
        else:
            color, alpha, *maps = [frame.crop(region) for region in regions]
            alpha = alpha.convert("L").point(lambda a: a if a >= THRESHOLD else 0)
            tile = unpremultiply(color, alpha, (0, 0, 0)).convert("RGBA")
            tile.putalpha(alpha)
            tiles = [tile]
            defaults = []
            if has_normal:
                defaults.append((128, 128, 255))
            if has_surface:
                defaults.append((128, 224, 0))
            tiles += [unpremultiply(pixels, alpha, default) for pixels, default in zip(maps, defaults, strict=True)]
            restored = [Image.new("RGBA", size)] + [Image.new("RGB", size, default) for default in defaults]
            for full, inset in zip(restored, tiles, strict=True):
                full.paste(inset, crop_offset)
            tiles = restored
        for page, tile in zip(pages, tiles, strict=True):
            pad_tile(page, tile, x, y, gutter)
    filenames = [f"{name}-{i}.png" for i in range(len(pages))]
    for image, filename in zip(pages, filenames, strict=True):
        image.save(OUT / filename, compress_level=4)
    clip = {"size": list(size), "upscale": 1, "gutter": gutter, "columns": columns,
            "capacity": len(frames), "pages": filenames[:1], "indices": [[i + j for j in range(2)] for i in range(0, len(frames), 2)]}
    if animation.startswith("attack_"):
        last = clip["indices"][-1][0]
        clip["indices"][-1] = [last] * 2
    if has_normal:
        clip["auxiliary_pages"] = filenames[1:2]
        clip["auxiliary_uniform"] = "normal_map"
    if has_surface:
        clip["material_pages"] = filenames[-1:]
    return name, clip


def source_image(base, filename, mode):
    return Image.open(base / filename).convert(mode) if filename else None


def bake_one(record, source, mask_catalog, attacks=False):
    asset = record["source"]
    color = source_image(source, record["color_png"], "RGBA")
    normal = source_image(source, record.get("normal_png"), "RGB")
    entry = mask_catalog.get(asset)
    mask_path = entry if isinstance(entry, str) else entry.get("mask") if isinstance(entry, dict) else None
    surface = source_image(MATERIALS, mask_path, "RGB")
    if normal is not None and normal.size != color.size:
        normal = normal.resize(color.size, Image.Resampling.NEAREST)
    for map_name, texture in (("normal", normal), ("material", surface)):
        if texture is not None and texture.size != color.size:
            raise ValueError(f"{asset}: {map_name} {texture.size} differs from color {color.size}")
    same_size = defaultdict(dict)
    for animation, rectangles in record["animations"].items():
        selected = animation.startswith("attack_") if attacks else bool(LOCOMOTION.match(animation))
        if not selected or len(rectangles) < 2:
            continue
        if len(set((r[2], r[3]) for r in rectangles)) != 1:
            continue
        same_size[tuple(rectangles[0][2:])][animation] = rectangles
    groups = defaultdict(dict)
    for by_size in same_size.values():
        bounds = crop_bounds([r for rectangles in by_size.values() for r in rectangles], color)
        if bounds is None:
            continue
        for animation, rectangles in by_size.items():
            keys, regions, crop_offset = aligned_clip(rectangles, color, normal, surface, bounds)
            groups[keys[0].size][animation] = (keys, regions, rectangles, crop_offset)
    clips, mapping = {}, {}
    validate = record.get("normal", "")
    with tempfile.TemporaryDirectory(prefix="actor-stride-", dir=WORK) as tmp:
        directory = Path(tmp)
        for group, batch in enumerate(groups.values()):
            prefix = f"g{group}"
            keys = {name: data[0] for name, data in batch.items()}
            halves = infer(keys, directory, prefix + "-half", not attacks)
            for name, (original, regions, rectangles, crop_offset) in batch.items():
                interleaved = []
                for i, key in enumerate(original):
                    if attacks and i == len(original) - 1:
                        interleaved.extend([key] * 2)
                    else:
                        interleaved.extend([key, halves[name][i]])
                source_tiles = []
                for x, y, w, h in rectangles:
                    box = (x, y, x + w, y + h)
                    source_tiles.append([color.crop(box)] + [texture.crop(box) for texture in (normal, surface) if texture is not None])
                offsets = {key * 2: key for key in range(len(original))}
                if attacks:
                    offsets.update({len(interleaved) - i: len(original) - 1 for i in (1,)})
                key, clip = write_animation(record.get("resource_key", asset), name, interleaved, regions, source_tiles, offsets, crop_offset,
                                            normal is not None, surface is not None)
                clips[key] = clip
                mapping[name] = key
    return {"normal": validate, "animations": mapping}, clips


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("--merge", action="store_true")
    parser.add_argument("--jobs", type=int, default=1)
    parser.add_argument("--swordsman-attacks", action="store_true")
    args = parser.parse_args()
    records = json.loads((args.source / "inputs.json").read_text(encoding="utf-8"))
    OUT.mkdir(exist_ok=True)
    catalog_path = OUT / "catalog.json"
    catalog = json.loads(catalog_path.read_text()) if args.merge and catalog_path.exists() else {"resources": {}, "clips": {}}
    masks = json.loads((MATERIALS / "catalog.json").read_text())["entries"]
    pending = {record.get("resource_key", record["source"]): record for record in records
               if ("/swordsman/" in record["source"] if args.swordsman_attacks
                   else record.get("resource_key", record["source"]) not in catalog["resources"])}
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        jobs = {pool.submit(bake_one, record, args.source, masks, args.swordsman_attacks): source
                for source, record in pending.items()}
        for job in as_completed(jobs):
            source = jobs[job]
            resource, clips = job.result()
            if clips:
                if args.swordsman_attacks and source in catalog["resources"]:
                    catalog["resources"][source]["animations"].update(resource["animations"])
                else:
                    catalog["resources"][source] = resource
                catalog["clips"].update(clips)
                staged = catalog_path.with_suffix(".tmp")
                staged.write_text(json.dumps(catalog, separators=(",", ":")), encoding="utf-8")
                staged.replace(catalog_path)
            print(f"{source}: {len(clips)} {'attack' if args.swordsman_attacks else 'movement'} clips", flush=True)


if __name__ == "__main__":
    main()
