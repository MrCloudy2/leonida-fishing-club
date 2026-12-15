#!/usr/bin/env bash
# P01 offline SDK tests. Needs only rustc (edition 2024). No game, network or Cargo registry.
set -euo pipefail
cd "$(dirname "$0")"
out=../../.build/phone-sdk
mkdir -p "$out"
SDK_FIXTURES="$PWD/fixtures" rustc --edition 2024 --test -D warnings tests.rs -o "$out/sdk-tests"
"$out/sdk-tests" -q
