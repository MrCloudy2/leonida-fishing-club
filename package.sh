#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
build="${CLUB_BUILD:-../mod-dev/build-club}"
dest="$build/FishingClub-0.3.0-test"
mkdir -p "$dest"/{mods/scripts/Club,notices,phone-source,phone,docs,research}
cp "$build/out/ViceHook.dll" "$build/phone/club_phone.dll" "$dest/mods/"
cp Club/{main.lua,manifest.ini,species.txt,guide.txt} "$dest/mods/scripts/Club/"
cp README.md ROADMAP.md TASKS.md CLAUDE.md Kerosene-LICENSE "$dest/"
cp docs/{development.md,integration.md,club.png} "$dest/docs/"
cp research/{README.md,example.csv,fights.py} "$dest/research/"
cp phone/{README.md,club.svg} "$dest/phone/"
cp -r "$build"/phone/{club.rgba,log.rgba,club.svg,log.svg,Cargo.lock,Cargo.toml,src,LICENSE,FONT-LICENSE,DejaVuSans-Bold.ttf} "$dest/phone-source/"
cp Kerosene-LICENSE "$build"/vicehook/{LICENSE,NOTICE.md,data/LICENSE-nativedb} "$dest/notices/"
cp "$build/minhook/LICENSE.txt" "$dest/notices/MinHook.txt"
(cd "$dest" && sha256sum mods/*.dll mods/scripts/Club/{main.lua,manifest.ini,species.txt,guide.txt} > SHA256SUMS)
python3 - "$dest" <<'PY'
from pathlib import Path
import sys,zipfile
root=Path(sys.argv[1])
with zipfile.ZipFile(str(root)+'.zip','w',zipfile.ZIP_DEFLATED) as z:
    for f in [root/'README.md',root/'ROADMAP.md',*(root/name for name in 'TASKS.md CLAUDE.md Kerosene-LICENSE phone/club.svg docs/development.md docs/integration.md docs/club.png research/README.md research/example.csv research/fights.py'.split()),root/'SHA256SUMS',*(root/line.split('  ',1)[1] for line in (root/'SHA256SUMS').read_text().splitlines()),*root.glob('notices/*'),root/'phone/README.md',*root.glob('phone-source/**/*')]:
        if f.is_file(): z.write(f,f.relative_to(root))
PY
