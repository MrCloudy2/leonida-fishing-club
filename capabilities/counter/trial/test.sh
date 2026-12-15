#!/usr/bin/env bash
# E02d trial: offline checks from a clean checkout (Lua 5.4). The game-binding test needs the pinned
# ViceHook release zip only for the package; without it the Lua files are tested from source.
set -euo pipefail
cd "$(dirname "$0")/../../.."
pkg=.build/counter-trial/lua
rm -rf "$pkg"; mkdir -p "$pkg"
cp capabilities/counter/trial/{main.lua,ledger.lua,selfcheck.lua} capabilities/counter/counter.lua \
   capabilities/shop/shop.lua Club/species.txt Club/guide.txt "$pkg/"
lua5.4 capabilities/counter/trial/test.lua "$pkg"
