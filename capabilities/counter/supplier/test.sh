#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
base=capabilities/counter/supplier
SCRIPTS_ONLY=1 "$base/package.sh" "$tmp/trial" 100 50 2
lua5.4 "$base/test.lua" "$tmp/trial/mods/scripts/Club" "$@"
