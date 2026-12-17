"""Bake original projectile motion and independent light channels from analytic fields."""

import json
import math
from pathlib import Path
import random

from PIL import Image


SIZE = 32
UPSCALE = 2
GUTTER = 4
COLUMNS = 13
FPS = 30
KEYS = 26
RUNTIME = Path(__file__).resolve().parent / "runtime"


def smooth(low, high, value):
    t = min(1.0, max(0.0, (value - low) / (high - low)))
    return t * t * (3.0 - 2.0 * t)


def palette(stops, heat):
    position = max(0.0, min(1.0, heat)) * (len(stops) - 1)
    index = min(len(stops) - 2, int(position))
    mix = position - index
    return tuple(a + (b - a) * mix for a, b in zip(stops[index], stops[index + 1]))


def particle_paths(phase, seed, basilisk):
    rng = random.Random(seed)
    particles = []
    for i in range(15 if basilisk else 12):
        age = (phase * (2 + i % 3) + rng.random()) % 1.0
        drift = rng.uniform(-0.11, 0.11)
        bend = rng.uniform(-0.20, 0.20)
        start = rng.uniform(-0.40, -0.12)
        radius = rng.uniform(0.13, 0.25)
        speed = rng.uniform(0.68, 1.06)
        strength = rng.uniform(0.32, 0.80)
        envelope = smooth(0.0, 0.18, age) * (1.0 - smooth(0.44, 1.0, age))
        x = start + speed * age
        orbit = math.sin(math.tau * (phase * (2 + i % 2) + age * 0.83 + drift))
        y = drift * (1.0 + age) + bend * orbit * age
        if basilisk:
            y += (0.27 if i % 2 else -0.27) * smooth(0.18, 0.84, age)
        particles.append((x, y, radius * (1.0 + age * 0.26), strength * envelope, age))
    return particles


def flame_field(x, y, phase, particles, basilisk):
    bend = 0.05 * math.sin(math.tau * (3 * phase - x * 0.65))
    shear = y + bend * smooth(-0.42, 0.55, x)
    core = math.exp(-(((x + 0.26) / 0.35) ** 2 + (shear / 0.26) ** 2))
    density = core * 0.95
    heat_mass = core
    for px, py, radius, strength, age in particles:
        r2 = ((x - px) / (radius * 1.28)) ** 2 + ((shear - py) / radius) ** 2
        weight = math.exp(-r2 * 1.7) * strength
        density += weight
        heat_mass += weight * (0.71 - age * 0.55)
    eddies = math.sin(15 * x + 9 * y - math.tau * phase * 4) * math.sin(12 * y - 4 * x + math.tau * phase * 3)
    density *= 0.96 + eddies * 0.15
    heat = smooth(0.26, 1.05, heat_mass * (0.97 + eddies * 0.08))
    coverage = smooth(0.11, 0.49, density)
    if basilisk:
        heat = max(heat, 0.36 * smooth(0.29, 0.71, density))
    return heat, coverage


def frost_field(x, y, phase):
    drift = 0.06 * math.sin(math.tau * phase * 3)
    x += 0.16 + drift
    angle = math.tau * phase * 2 + 0.22
    ca, sa = math.cos(angle), math.sin(angle)
    u, v = x * ca - y * sa, x * sa + y * ca
    edge = (abs(u) * 1.13 + abs(v) * 0.86) / 0.48
    shell = 1.0 - smooth(0.77, 1.10, edge)
    facet = 1.0 - smooth(0.035, 0.23, abs(u - v * 0.33))
    inner = (1.0 - smooth(0.02, 0.44, math.hypot(u, v))) * 0.77
    heat = (0.31 + facet * 0.28 + inner) * shell
    coverage = shell * 0.96
    for i in range(7):
        orbit = math.tau * (phase * (3 + i % 2) + i / 7)
        distance = 0.46 + 0.16 * math.sin(math.tau * (phase * 2 + i / 7))
        dx = x - math.cos(orbit) * distance
        dy = y - math.sin(orbit) * distance * 0.79
        flake = 1.0 - smooth(0.039, 0.119, abs(dx) + abs(dy))
        coverage = max(coverage, flake * 0.83)
        heat = max(heat, flake * (0.53 + 0.13 * math.sin(orbit)))
    tail = math.exp(-(((x - 0.46) / 0.31) ** 2 + ((y - drift) / 0.145) ** 2)) * 0.52
    return heat, max(coverage, tail)


def outputs(phase, variant):
    frost = variant == "frost"
    basilisk = variant == "basilisk"
    particles = particle_paths(phase, 91 if basilisk else 21, basilisk) if not frost else []
    if frost:
        stops = ((0.10, 0.33, 0.61), (0.19, 0.71, 0.91), (0.65, 0.94, 1.0), (0.94, 1.0, 1.0))
        glow_color = (0.22, 0.64, 1.0)
    elif basilisk:
        stops = ((0.21, 0.10, 0.53), (0.43, 0.27, 0.88), (0.69, 0.54, 0.98), (0.94, 0.86, 1.0))
        glow_color = (0.43, 0.24, 1.0)
    else:
        stops = ((0.36, 0.075, 0.48), (0.64, 0.17, 0.86), (0.87, 0.46, 0.98), (1.0, 0.85, 1.0))
        glow_color = (0.74, 0.28, 1.0)
    color_pixels, light_pixels = [], []
    for j in range(SIZE):
        y = (j + 0.5) / (SIZE / 2) - 1.0
        for i in range(SIZE):
            x = (i + 0.5) / (SIZE / 2) - 1.0
            heat, coverage = frost_field(x, y, phase) if frost else flame_field(x, y, phase, particles, basilisk)
            coverage *= (1.0 - smooth(0.80, 0.98, max(abs(x), abs(y))))
            color_pixels.append((*palette(stops, heat), coverage))
            radiance = coverage * (0.16 + 0.66 * smooth(0.08, 0.95, heat))
            bloom = coverage * smooth(0.38, 0.89, heat)
            light_pixels.append([*(channel * radiance for channel in glow_color), bloom])
    return color_pixels, light_pixels


def encode_pixel(channels):
    return tuple(round(min(1.0, max(0.0, channel)) * 255.0) for channel in channels)


def paste_tile(atlas, i, pixels):
    tile = Image.new("RGBA", (SIZE, SIZE))
    tile.putdata([encode_pixel(channels) for channels in pixels])
    stride = SIZE + 2 * GUTTER
    atlas.paste(tile, (i % COLUMNS * stride + GUTTER, i // COLUMNS * stride + GUTTER))


def bake_clip(directory, variant, key_fps):
    count = round(KEYS / key_fps * FPS)
    stride = SIZE + 2 * GUTTER
    dimensions = (COLUMNS * stride, math.ceil(count / COLUMNS) * stride)
    color_atlas = Image.new("RGBA", dimensions, (0, 0, 0, 0))
    emission_atlas = Image.new("RGBA", dimensions, (0, 0, 0, 0))
    frames = [outputs(index / count, variant) for index in range(count)]
    energy = [sum(pixel[2] for pixel in light) for _, light in frames]
    average = sum(energy) / len(energy)
    for index, (color, light) in enumerate(frames):
        # Reduce global energy pumping without freezing the individual embers.
        correction = (average / energy[index]) ** 0.80
        for pixel in light:
            for channel in range(3):
                pixel[channel] *= correction
        paste_tile(color_atlas, index, color)
        paste_tile(emission_atlas, index, light)
    color_name = variant + "-color.png"
    emission_name = variant + "-emission.png"
    color_atlas.save(directory / color_name, optimize=True)
    emission_atlas.save(directory / emission_name, optimize=True)
    return {"color": color_name, "emission": emission_name, "frames": count}


def main():
    source = json.loads((RUNTIME / "baked/library/catalog.json").read_text(encoding="utf-8"))
    directory = RUNTIME / "baked/elemental"
    directory.mkdir(exist_ok=True)
    variants = {
        "res://FX/fireball/fireball_small_purple.tscn": "purple",
        "res://FX/fireball/fireball_small_purple_basilisk.tscn": "basilisk",
        "res://FX/frostball_small.tscn": "frost",
    }
    clips = {}
    for scene, variant in variants.items():
        original = source["resources"][scene + "::SpriteFrames_llj6a"]["default"]
        authored = source["clips"][original]
        if authored["size"] != [SIZE // UPSCALE, SIZE // UPSCALE] or len(authored["indices"]) != KEYS:
            raise ValueError(f"Unexpected native frame layout for {scene}")
        key_fps = source["presentation_fps"] / (authored["display_frames"] / KEYS)
        clips[scene] = bake_clip(directory, variant, key_fps)
        print(f"{variant}: {clips[scene]['frames']} frames at {FPS} FPS")
    catalog = {"upscale": UPSCALE, "size": SIZE // UPSCALE, "gutter": GUTTER // UPSCALE,
               "columns": COLUMNS, "clips": clips}
    (directory / "catalog.json").write_text(json.dumps(catalog, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
