import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from SolGIBufferTrial import install as install_buffer_trial
from SolGISwitchTrial import install as install_switch_trial
from SolNativeSyncTrial import install as install_sync_trial

root = Path(__file__).resolve().parent
scratch = Path(os.environ["TEMP"]) / "codex-hot-global-light" / "sol-gi"
game = Path("D:/Games/Halls of Torment")
exe = Path("D:/.artifacts/hot_vector_preview/combat-review/HallsOfTorment.exe")
runner = root.parent / "hot_render_mod" / "RunOffscreenReview.py"
tag, actors, treatment = sys.argv[1:4]
assert tag in ("baseline", "candidate")
assert actors in ("0", "100", "300") and treatment in ("plain", "burn", "hit", "burnab", "switchburn", "switchhit", "hitbatch", "hitsync", "hitmix")
existing = subprocess.run(["tasklist", "/FI", "IMAGENAME eq HallsOfTorment.exe", "/NH"], capture_output=True, check=True)
if b"HallsOfTorment.exe" in existing.stdout:
    sys.exit("Existing game process. Isolated review not started.")

# Only the startup configuration and mutable source are copied into the test directory.
snapshot = root / "diagnostics" / "sol-gi" / (treatment if treatment in ("hitbatch", "hitsync", "hitmix") else tag)
snapshot.mkdir(parents=True, exist_ok=True)
runtime_snapshot = snapshot / "runtime"
runtime_snapshot.mkdir(exist_ok=True)
for path in (root / "runtime").iterdir():
    dst = runtime_snapshot / path.name
    if path.is_file():
        if tag == "baseline" and path.name in ("WorldLights.gd", "ProceduralEffects.gd", "RadianceMasks.gd", "RadianceCascades.gd"):
            frozen = snapshot / ("frozen-" + path.name + ".txt")
            if not frozen.exists():
                shutil.copy2(path, frozen)
            shutil.copy2(frozen, dst)
        else:
            shutil.copy2(path, dst)
    elif not dst.exists():
        subprocess.run(["cmd.exe", "/d", "/c", "mklink", "/J", str(dst), str(path)], check=True, capture_output=True)
for name in ("SolGIReview.gd", "FireReview.gd", "PixelReview.gd"):
    shutil.copy2(root / name, snapshot / name)
fingerprint = hashlib.sha256()
for file in sorted(runtime_snapshot.glob("*.gd")):
    fingerprint.update(file.read_bytes())
print(f"{tag} runtime GDScript sha256 {fingerprint.hexdigest()}", flush=True)
lights = runtime_snapshot / "WorldLights.gd"
source = lights.read_text(encoding="utf-8-sig")
source = source.replace("func _update_field() -> void:", """var gi_review_enabled := false
var gi_review_usec := {}

func _update_field() -> void:""")
for command, key in [
    ("var sources := _gather_lights()", "collect"),
    ("var solids := _draw_height_mask()", "height"),
    ("_stage_ground(solids)", "ground"),
    ("_rc.stage_world(_bounds, sources, solids)", "stage"),
]:
    indent = "\t" if key == "collect" else "\t\t"
    expected = indent + command + "\n"
    prefix, field = source.split("func _update_field() -> void:", 1)
    assert expected in field
    source = prefix + "func _update_field() -> void:" + field.replace(expected, indent + "var t_" + key + " := Time.get_ticks_usec()\n" + expected
        + indent + "gi_review_usec[&\"" + key + "\"] = Time.get_ticks_usec() - t_" + key + "\n", 1)
lights.write_text(source, encoding="utf-8")
if treatment == "burnab":
    install_buffer_trial(snapshot)
if treatment.startswith("switch"):
    assert tag == "candidate"
    install_switch_trial(snapshot, snapshot.parent / "baseline")
if treatment == "hitsync":
    install_sync_trial(snapshot)

scratch.mkdir(parents=True, exist_ok=True)
env = os.environ.copy()
env["APPDATA"] = str(scratch / "profile")
env["LOCALAPPDATA"] = str(scratch / "cache")
cfg = Path(env["APPDATA"]) / "HallsOfTorment"
cfg.mkdir(parents=True, exist_ok=True)
Path(env["LOCALAPPDATA"]).mkdir(exist_ok=True)
(cfg / "settings.json").write_text('{"low_res":false,"fullscreen":false,"vsync":true,"fps_limit":60}')
sha = json.loads((root / "compatibility.json").read_text())["pack_sha256"]
log = scratch / "review.log"
run = subprocess.run([sys.executable, str(runner), str(scratch), str(exe), "--windowed",
    "--resolution", "1280x720", "--path", str(game), "--main-pack", str(game / "HallsOfTorment.pck"),
    "--script", str(snapshot / "SolGIReview.gd"), "--log-file", str(log), "--",
    str(scratch), "--verify-entry", f"--hot-lighting-pack-sha256={sha}", actors, treatment], env=env)
body = log.read_text(encoding="utf8", errors="replace")
if run.returncode or "SCRIPT ERROR" in body or "SHADER ERROR" in body or "SOL_GI_PASS" not in body:
    print("\n".join(body.splitlines()[-45:]))
    sys.exit(1)
for line in body.splitlines():
    if line.startswith("SOL_GI"):
        print(line)

