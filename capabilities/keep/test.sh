#!/usr/bin/env bash
# E01a Keep acknowledgement: offline tests from a clean checkout (C++17, Lua 5.4, POSIX).
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p .build
"${CXX:-c++}" -std=c++17 -O2 -Wall -Wextra capabilities/keep/test.cpp -o .build/test-keep
.build/test-keep
"${CXX:-c++}" -std=c++17 -O2 -Wall -Wextra capabilities/keep/e2e.cpp -o .build/e2e-keep
.build/e2e-keep capabilities/keep/serve.lua
lua5.4 capabilities/keep/test_authority.lua
lua5.4 capabilities/keep/test_legacy.lua
capabilities/keep/observer/test.sh
