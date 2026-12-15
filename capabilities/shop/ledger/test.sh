#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
lua5.4 capabilities/shop/ledger/test.lua
