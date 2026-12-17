#!/usr/bin/env bash
# Private fixture only, new destination and explicit test coordinates.
set -euo pipefail
cd "$(dirname "$0")/../.."
base=capabilities/storefront
if [[ -z ${SCRIPTS_ONLY:-} ]]; then "$base/build.sh"; fi
capabilities/counter/supplier/package.sh "$@"
cp "$base/storefront.lua" "$1/mods/scripts/Club/"
if [[ ${N01_BENCH:-0} == 1 ]]; then cat "$base/place.lua" >> "$1/mods/scripts/Club/main.lua"; fi
if [[ ${N01_PROBE:-0} == 1 ]]; then cat "$base/probe.lua" >> "$1/mods/scripts/Club/main.lua"; fi
if [[ -z ${SCRIPTS_ONLY:-} ]]; then
    cp .build/storefront/ClubPage.asi "$1/mods/"
    cp .build/storefront/ViceHook-LICENSE "$1/notices/"
    cp "$base/VISE-LICENSE" "$1/notices/VISE-pages.txt"
fi
(cd "$1" && find mods -type f -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS && sha256sum --quiet -c SHA256SUMS)
