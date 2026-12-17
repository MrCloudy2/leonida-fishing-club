#!/usr/bin/env bash
# E02f: the packaged Club with the counter host binding, in a ViceHook-like sandbox.
# Staged into a fresh temporary folder that only this script removes.
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
./package.sh --scripts "$tmp/club"
[[ -f $tmp/club/counter.lua ]] || { echo "package.sh did not stage counter.lua"; exit 1; }
lua5.4 capabilities/counter/host/test.lua "$tmp/club"
