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
radii = {}
entries = []
for row in json.loads(atlas.read_text()):
    if "key" in row:
        assert len(row["key"]) == 16 and int(row["key"], 16)
        assert 0 < row["radius"] < 10000
        assert all(abs(row[v]) < 20000 for v in ("x", "y"))
        entries.append('{key="%s",x=%f,y=%f,z=0,radius=%f,guide=%s,lure=%s}' %
                       (row["key"],row["x"],row["y"],row["radius"],
                        json.dumps(row["guide"],ensure_ascii=False),json.dumps(row["lure"],ensure_ascii=False)))
    for name, key in [("Stoplight Parrotfish", "free"), ("Atlantic Spanish Mackerel", "paid")]:
        if row["name"] == name and row["lure"] == "Small saltwater":
            assert 0 < row["radius"] < 10000
            radii[key] = row["radius"]
            points[key] = [row["x"], row["y"], 0]
assert set(points) == {"home", "dock", "shop", "dealer9", "free", "paid"}
assert set(radii) == {"free", "paid"}
coords = {"radii": "{free=%f,paid=%f}" % (radii["free"], radii["paid"])}
for key, (x, y, z) in points.items():
    assert all(abs(n)<20000 for n in (x,y,z))
    coords[key] = f"{{x={x},y={y},z={z}}}"
if not os.getenv("SCRIPTS_ONLY"):
    assert len(entries)==35
coords["areas"]="{"+",".join(entries)+"}"
main = club/"main.lua"
main.write_text("(function(...)\n"+(here/"trip.lua").read_text()+"\nend)({"+
                ",".join(k+"="+v for k,v in coords.items())+"})\n"+main.read_text())
shutil.copy2(here/"career.lua", club/"career.lua")   # LOOP2 orders, ranks, tags and permits
shutil.copy2(here/"fishinfo.lua", club/"fishinfo.lua")   # phone species pages: tiers, notes, shapes
sys.path.insert(0, str(here))
import assets
assets.write_sounds(club)   # sale, order and black market sounds (vh.audio, ViceHook 0.14+)
# Fish portraits rendered from the player's own game files. Private: never committed or shipped.
if os.getenv("CLUB_PORTRAITS"):
    keys = [line.split()[0] for line in (club/"species.txt").read_text().splitlines() if line.strip()]
    print("portraits packed:", assets.pack_portraits(os.environ["CLUB_PORTRAITS"], club/"portraits", keys))
(club/"locations.txt").write_text("locations v1\n" +
    f"site key_lento {' '.join(map(str,points['shop']))} enable radius=4 vertical=2 name=Isla_clubhouse\n"+
    f"site port_gellhorn {' '.join(map(str,points['dealer9']))} enable radius=4 vertical=3 name=Dealer_9\n")
# Private spawn map from research/spawn/habitat.py, generated from the user's own game files.
if os.getenv("CLUB_HABITAT"):
    habitat = Path(os.environ["CLUB_HABITAT"])
    assert habitat.read_text().startswith("habitat v1 ")
    shutil.copy2(habitat, club/"habitat.txt")
if not os.getenv("SCRIPTS_ONLY"):
    release = Path(os.environ["CLUB_RELEASE"])
    subprocess.run(["sha256sum","--quiet","-c","SHA256SUMS"],cwd=release,check=True)
    for name in ("ViceHook.dll","ViceMenu.asi","club_phone.dll"):
        shutil.copy2(release/"mods"/name,dest/"mods")
    if os.getenv("CLUB_TRIP_PHONE"):
        shutil.copy2(os.environ["CLUB_TRIP_PHONE"], dest/"mods/club_phone.dll")
    if os.getenv("CLUB_TRIP_DLL"):
        shutil.copy2(os.environ["CLUB_TRIP_DLL"], dest/"mods/ViceHook.dll")
        (club/"trip.on").write_text("practice only\n")
    for name in ("LICENSE","NOTICE.md","notices","phone-source"):
        src = release/name
        (shutil.copytree if src.is_dir() else shutil.copy2)(src,dest/name)
    if os.getenv("CLUB_TRIP_PHONE"):
        shutil.copy2("phone/sdk/lib.rs",dest/"phone-source/src/phone_yt/phone_sdk.rs")
with (dest/"SHA256SUMS").open("w") as out:
    for p in sorted((dest/"mods").rglob("*")):
        if p.is_file():
            print(hashlib.sha256(p.read_bytes()).hexdigest(), " "+str(p.relative_to(dest)),file=out)
