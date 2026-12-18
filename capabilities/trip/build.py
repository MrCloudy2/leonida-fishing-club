"""Build only into a new private directory. Coordinates and atlas stay outside Git."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

here = Path(__file__).resolve().parent
os.chdir(here.parents[1])
dest, atlas, config = map(Path, sys.argv[1:])
dest.mkdir()
club = dest / "mods/scripts/Club"
subprocess.run(["./package.sh", "--scripts", club], check=True)
subprocess.run(["lua5.4", here/"seed.lua", club], check=True)
points = json.loads(config.read_text())
for row in json.loads(atlas.read_text()):
    for name, key in [("Stoplight Parrotfish", "free"), ("Atlantic Spanish Mackerel", "paid")]:
        if row["name"] == name and row["lure"] == "Small saltwater":
            points[key] = [row["x"], row["y"], 0]
assert set(points) == {"home", "dock", "shop", "dealer9", "free", "paid"}
coords = {}
for key, (x, y, z) in points.items():
    assert all(abs(n)<20000 for n in (x,y,z))
    coords[key] = f"{{x={x},y={y},z={z}}}"
main = club/"main.lua"
main.write_text("(function(...)\n"+(here/"trip.lua").read_text()+"\nend)({"+
                ",".join(k+"="+v for k,v in coords.items())+"})\n"+main.read_text())
(club/"locations.txt").write_text("locations v1\n" +
    f"site key_lento {' '.join(map(str,points['shop']))} enable radius=4 vertical=2 name=Isla_clubhouse\n"+
    f"site port_gellhorn {' '.join(map(str,points['dealer9']))} enable radius=4 vertical=3 name=Dealer_9\n")
if not os.getenv("SCRIPTS_ONLY"):
    release = Path(os.environ["CLUB_RELEASE"])
    subprocess.run(["sha256sum","--quiet","-c","SHA256SUMS"],cwd=release,check=True)
    for name in ("ViceHook.dll","ViceMenu.asi","club_phone.dll"):
        shutil.copy2(release/"mods"/name,dest/"mods")
    for name in ("LICENSE","NOTICE.md","notices","phone-source"):
        src = release/name
        (shutil.copytree if src.is_dir() else shutil.copy2)(src,dest/name)
with (dest/"SHA256SUMS").open("w") as out:
    for p in sorted((dest/"mods").rglob("*")):
        if p.is_file():
            print(hashlib.sha256(p.read_bytes()).hexdigest(), " "+str(p.relative_to(dest)),file=out)
