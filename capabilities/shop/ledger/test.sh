#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
lua5.4 capabilities/shop/ledger/test.lua
# E02e: the real Club on the ledger, run from the packaged script folder in a ViceHook-like sandbox.
mkdir -p .build
./package.sh --scripts .build/club-scripts
lua5.4 capabilities/shop/ledger/club_test.lua .build/club-scripts
