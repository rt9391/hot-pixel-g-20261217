import os,json,csv,collections
from pathlib import Path
root=Path(__file__).resolve().parent
folder=Path(os.environ["TEMP"])/"codex-hot-global-light/fire-review"/root.name
resources=json.loads((folder/"animations.json").read_text())["resources"]
actors=json.loads((root/"runtime/actor_strides/catalog.json").read_text())["resources"]
vfx=json.loads((root/"runtime/baked/library/catalog.json").read_text())["resources"]
elements=json.loads((root/"runtime/baked/elemental/catalog.json").read_text())["clips"]
by_asset=collections.defaultdict(set)
for k,record in actors.items():
    by_asset[k.split("|")[0]].update(record["animations"])
counts=collections.Counter()
with (folder/"inventory.csv").open("w",newline="",encoding="utf-8-sig") as file:
    out=csv.writer(file)
    out.writerow(["Resource","Animation","Atlas","SourceFPS","Keys","Policy","NominalFPS"])
    for path,records in resources.items():
        for name,(fps,n,asset) in records.items():
            mode="unmapped"
            target=fps
            if fps>=30: mode="native"
            elif path.split("::")[0] in elements and fps in (5,10): mode,target="rebaked",30
            elif name in vfx.get(path,{}): mode,target="vfx",fps*2
            elif name in by_asset[asset]: mode,target="actor_candidate",fps*2
            elif "/brazier/brazier.tres" in path and name.startswith("idle"): mode="overlay32"
            counts[mode]+=1
            out.writerow([path,name,asset,fps,n,mode,target])
print(counts)
