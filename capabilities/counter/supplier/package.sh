#!/usr/bin/env bash
# New directory only. Explicit coordinates stay local. No installation.
set -euo pipefail
cd "$(dirname "$0")/../../.."
[[ $# == 4 ]] || { echo "usage: $0 NEW_DIRECTORY X Y Z" >&2; exit 1; }
dest=$1
mkdir -- "$dest"
club="$dest/mods/scripts/Club"
./package.sh --scripts "$club"
lua5.4 capabilities/counter/supplier/fixture.lua "$club" "$2" "$3" "$4"
if [[ -z ${SCRIPTS_ONLY:-} ]]; then
    release=${CLUB_RELEASE:-.build/release/FishingClub-0.3.1-test}
    (cd "$release" && sha256sum --quiet -c SHA256SUMS)
    cp "$release"/mods/{ViceHook.dll,ViceMenu.asi,club_phone.dll} "$dest/mods/"
    cp -r "$release"/{LICENSE,NOTICE.md,notices,phone-source} "$dest/"
fi
(cd "$dest" && find mods -type f -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS && sha256sum --quiet -c SHA256SUMS)
