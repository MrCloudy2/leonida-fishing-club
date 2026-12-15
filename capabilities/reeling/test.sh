#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
python3 -B -m unittest -v test_reeling test_replay test_response
