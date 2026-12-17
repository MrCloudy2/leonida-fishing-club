#!/usr/bin/env bash
# E01c one-command walkthrough: one landing locked, a pass at the counter, a native Keep through
# reservation, held release and (synthetic) stow into the ledger, phone and counter agreeing, a
# sale with receipt and a game restart. Runs in a new temporary folder, removed on exit.
set -euo pipefail
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/e01c-walk.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/club" "$work/fixtures"
CXX=${CXX:-c++}
"$CXX" -std=c++17 -O2 capabilities/keep/integration/native.cpp -o "$work/native"
"$work/native" walk "$work/club"
"$CXX" -std=c++17 -O2 capabilities/keep/trial/test.cpp -o "$work/trial"
KEEP_TRIAL_FIXTURES="$work/fixtures" "$work/trial" >/dev/null
echo
echo "E01b replay of the trial fixtures (all synthetic):"
python3 -B capabilities/keep/integration/bridge.py synthetic "$work/fixtures" \
    | awk '/^E01C screen/ {for (i=3;i<=NF;i++) if ($i ~ /^(fixture|verdict|origin)=/) printf "%s ", $i; print ""} /^E01C missing/'
