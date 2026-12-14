#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
out=../../.build/S02
umask 077
mkdir -p "$out/scripts/Identity"
lua5.4 -e 'assert(loadfile("main.lua"))'
cp main.lua "$out/scripts/Identity/"
# Keep the same private seed across restarts of this experiment.
if [[ ! -e "$out/scripts/Identity/seed.txt" ]]; then
    python3 -c 'import secrets; print(secrets.randbits(62))' > "$out/scripts/Identity/seed.txt"
fi
(cd "$out" && sha256sum scripts/Identity/{main.lua,seed.txt} > SHA256SUMS)
