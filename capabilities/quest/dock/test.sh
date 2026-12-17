#!/usr/bin/env bash
# QUEST02: Dot's first delivery in the packaged Club fixture (scripts only, temporary folder).
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
SCRIPTS_ONLY=1 capabilities/counter/supplier/package.sh "$tmp/trial" 100 50 2
lua5.4 capabilities/quest/dock/test.lua "$tmp/trial/mods/scripts/Club" "$@"
