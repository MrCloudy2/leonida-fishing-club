#!/bin/bash
# Owner preview of the player phone with the private atlas, places and spawn map.
# Fish portraits come from CLUB_PORTRAITS (default captures/fish-models, private renders).
# Usage: capabilities/trip/preview.sh <atlas.json> <config.json> <habitat.txt>
# Writes snapshots to .build/trip-preview and PNG frames to .build/trip-preview-frames (both
# ignored). Nothing private is printed or committed.
set -euo pipefail
cd "$(dirname "$0")/../.."
[ $# -eq 3 ] || { echo "usage: $0 atlas.json config.json habitat.txt" >&2; exit 2; }
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
SCRIPTS_ONLY=1 CLUB_HABITAT="$3" CLUB_PORTRAITS="${CLUB_PORTRAITS:-captures/fish-models}" python3 capabilities/trip/build.py "$d/pkg" "$1" "$2" >/dev/null
places=$(python3 -c 'import json,sys; c=json.load(open(sys.argv[1])); print(";".join(",".join(map(str,c[k])) for k in ("home","shop","dealer9")))' "$2")
rm -rf .build/trip-preview && mkdir -p .build/trip-preview
[ -d "$d/pkg/mods/scripts/Club/portraits" ] && cp -r "$d/pkg/mods/scripts/Club/portraits" .build/trip-preview/
TRIP_PREVIEW="$places" TRIP_PHONE_OUT=$PWD/.build/trip-preview lua5.4 capabilities/trip/test.lua "$d/pkg/mods/scripts/Club" | grep -E "^Trip preview|Trip map grid" || true
phone/test.sh >/dev/null
cd .build/trip-preview-frames
for f in *.bgra; do magick -depth 8 -size 432x768 "bgra:$f" "${f%.bgra}.png" && rm "$f"; done
ls | wc -l
