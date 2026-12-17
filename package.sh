#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
# The Club script folder. ViceHook loads files from that folder only, so the shared ledger
# modules and the E02c counter controller ship flat beside main.lua.
club=(Club/supplier.lua Club/shopview.lua Club/dot.lua capabilities/quest/quest.lua Club/main.lua Club/manifest.ini Club/species.txt Club/guide.txt capabilities/shop/shop.lua capabilities/shop/ledger/ledger.lua capabilities/counter/counter.lua capabilities/locations/registry.lua capabilities/locations/sites.lua capabilities/locations/desk.lua capabilities/locations/markers.lua)
# N05: the location glue ships as sitehooks.lua (vh.lua would read as ViceHook's own).
hooks=capabilities/locations/vh.lua
if [[ ${1:-} == --scripts ]]; then
    # Offline: stage only the script folder, for tests. No DLLs needed.
    # Never deletes anything: the folder must be new or empty, and not a symbolic link.
    dest="${2:?usage: package.sh --scripts DIR}"
    if [[ -L $dest ]]; then echo "refusing symbolic link $dest" >&2; exit 1; fi
    if [[ -e $dest && ! -d $dest ]]; then echo "refusing $dest: not a folder" >&2; exit 1; fi
    if [[ -d $dest && -n $(ls -A "$dest") ]]; then echo "refusing $dest: not empty" >&2; exit 1; fi
    mkdir -p "$dest"
    cp "${club[@]}" "$dest/"
    cp "$hooks" "$dest/sitehooks.lua"
    exit 0
fi
build="${CLUB_BUILD:-.build/release}"
dest="$build/FishingClub-0.3.1-test"
mkdir -p "$dest"/{mods/scripts/Club,notices,phone-source,phone,docs,research}
cp "$build/out/ViceHook.dll" "$build/phone/club_phone.dll" "$build/ViceMenu.asi" "$dest/mods/"
cp "${club[@]}" "$dest/mods/scripts/Club/"
cp "$hooks" "$dest/mods/scripts/Club/sitehooks.lua"
cp README.md ROADMAP.md TASKS.md CLAUDE.md AGENTS.md CONTRIBUTING.md LICENSE NOTICE.md Kerosene-LICENSE "$dest/"
mkdir -p "$dest"/{tasks,capabilities/{markers,models}}
cp tasks/*.md "$dest/tasks/"
for area in markers models; do cp "capabilities/$area/README.md" "$dest/capabilities/$area/"; done
cp docs/{development.md,integration.md,state.md,club.png} "$dest/docs/"
cp research/{README.md,prior-art.md,vicehook.md,example.csv,fights.py} "$dest/research/"
cp phone/{README.md,LICENSE,club.svg} "$dest/phone/"
cp -r "$build"/phone/{club.rgba,log.rgba,club.svg,log.svg,Cargo.lock,Cargo.toml,src,LICENSE,FONT-LICENSE,DejaVuSans-Bold.ttf} "$dest/phone-source/"
cp Kerosene-LICENSE "$build"/vicehook/{LICENSE,NOTICE.md,data/LICENSE-nativedb} "$dest/notices/"
cp "$build/minhook/LICENSE.txt" "$dest/notices/MinHook.txt"
cp "$build/vicehook/sdk/compat/vise/LICENSE" "$dest/notices/VISE-LICENSE"
cp "$build/vicehook/sdk/compat/shvi/LICENSE" "$dest/notices/SHVI-headers-LICENSE"
(cd "$dest" && sha256sum mods/ViceHook.dll mods/club_phone.dll mods/ViceMenu.asi mods/scripts/Club/{supplier.lua,shopview.lua,dot.lua,quest.lua,main.lua,manifest.ini,species.txt,guide.txt,shop.lua,ledger.lua,counter.lua,registry.lua,sites.lua,desk.lua,markers.lua,sitehooks.lua} > SHA256SUMS)
python3 - "$dest" <<'PY'
from pathlib import Path
import sys,zipfile
root=Path(sys.argv[1])
with zipfile.ZipFile(str(root)+'.zip','w',zipfile.ZIP_DEFLATED) as z:
    files = [
        "README.md", "ROADMAP.md", "TASKS.md", "CLAUDE.md", "AGENTS.md", "CONTRIBUTING.md",
        "LICENSE", "NOTICE.md", "Kerosene-LICENSE", "phone/LICENSE", "phone/club.svg", "phone/README.md", "docs/development.md",
        "docs/integration.md", "docs/state.md", "docs/club.png", "research/README.md",
        "research/prior-art.md", "research/vicehook.md", "research/example.csv", "research/fights.py",
        "capabilities/markers/README.md", "capabilities/models/README.md", "SHA256SUMS",
        *sorted(Path("tasks").glob("*.md")),
        *(line.split("  ", 1)[1] for line in (root/"SHA256SUMS").read_text().splitlines()),
    ]
    for f in [*(root/name for name in files), *root.glob("notices/*"), *root.glob("phone-source/**/*")]:
        if f.is_file(): z.write(f,f.relative_to(root))
PY
