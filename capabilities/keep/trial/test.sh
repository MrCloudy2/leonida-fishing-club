#!/usr/bin/env bash
# E01b trial: offline tests from a clean checkout (C++17, Python 3). No game, save or trace needed.
set -euo pipefail
cd "$(dirname "$0")/../../.."
export KEEP_TRIAL_FIXTURES=.build/keep-trial/fixtures
rm -rf "$KEEP_TRIAL_FIXTURES"; mkdir -p "$KEEP_TRIAL_FIXTURES"
"${CXX:-c++}" -std=c++17 -O2 -Wall -Wextra -Werror capabilities/keep/trial/test.cpp -o .build/test-keep-trial
.build/test-keep-trial
python3 -B capabilities/keep/trial/test_replay.py
python3 -B -c 'import ast,sys; [ast.parse(open(p).read()) for p in sys.argv[1:]]' capabilities/keep/trial/{prepare,replay}.py
