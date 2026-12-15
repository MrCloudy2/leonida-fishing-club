#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
lua5.4 capabilities/shop/ledger/test.lua
# E02e: the real Club on the ledger, run from the packaged script folder in a ViceHook-like
# sandbox. Staged into a fresh temporary folder that only this script removes.
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
# package.sh --scripts never deletes: a non-empty folder or a symbolic link is refused untouched.
mkdir "$tmp/busy"; echo keep > "$tmp/busy/sentinel"; ln -s "$tmp/busy" "$tmp/link"
if ./package.sh --scripts "$tmp/busy" 2>/dev/null; then echo "package.sh accepted a non-empty folder"; exit 1; fi
if ./package.sh --scripts "$tmp/link" 2>/dev/null; then echo "package.sh accepted a symbolic link"; exit 1; fi
[[ $(cat "$tmp/busy/sentinel") == keep && $(ls -A "$tmp/busy") == sentinel ]] || { echo "package.sh touched unrelated data"; exit 1; }
./package.sh --scripts "$tmp/club"
lua5.4 capabilities/shop/ledger/club_test.lua "$tmp/club"
echo "package.sh --scripts refuses non-empty and linked folders OK"
