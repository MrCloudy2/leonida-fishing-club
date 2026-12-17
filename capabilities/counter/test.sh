#!/usr/bin/env bash
# E02c counter tests and the scripted walkthrough. Lua 5.4 only, from any directory.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p .build
lua5.4 capabilities/counter/test.lua
lua5.4 capabilities/counter/test_tabs.lua
lua5.4 capabilities/counter/demo.lua > .build/counter-demo.txt
grep -q "Sold 2 fish   +\$24" .build/counter-demo.txt
echo "Counter walkthrough OK: .build/counter-demo.txt"
