#!/usr/bin/env bash
# Private fixture only, new destination and explicit test coordinates.
set -euo pipefail
cd "$(dirname "$0")/../.."
base=capabilities/storefront
# N04: the drawn storefront (Club/shopview.lua) needs no native build. N01_ALERT=1 adds the
# earlier single-page native alert client and its ASI for comparison.
alert=${N01_ALERT:-0}
if [[ -z ${SCRIPTS_ONLY:-} && $alert == 1 ]]; then "$base/build.sh"; fi
capabilities/counter/supplier/package.sh "$@"
if [[ $alert == 1 ]]; then cp "$base/storefront.lua" "$1/mods/scripts/Club/"; fi
if [[ -n ${N04_KEYS:-} ]]; then cp -- "$N04_KEYS" "$1/mods/scripts/Club/keys.txt"; fi
if [[ ${N01_BENCH:-0} == 1 ]]; then cat "$base/place.lua" >> "$1/mods/scripts/Club/main.lua"; fi
if [[ ${N01_PROBE:-0} == 1 ]]; then cat "$base/probe.lua" >> "$1/mods/scripts/Club/main.lua"; fi
if [[ -z ${SCRIPTS_ONLY:-} && $alert == 1 ]]; then
    cp .build/storefront/ClubPage.asi "$1/mods/"
    cp .build/storefront/ViceHook-LICENSE "$1/notices/"
    cp "$base/VISE-LICENSE" "$1/notices/VISE-pages.txt"
fi
(cd "$1" && find mods -type f -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS && sha256sum --quiet -c SHA256SUMS)
