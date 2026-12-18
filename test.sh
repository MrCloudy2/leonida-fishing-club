#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
"${CXX:-c++}" -std=c++17 -O2 test.cpp -o .build/test-landing
.build/test-landing
"${CXX:-c++}" -std=c++17 -O2 capabilities/markers/test.cpp -o .build/test-marker
.build/test-marker
capabilities/keep/test.sh
capabilities/keep/integration/test.sh
capabilities/shop/test.sh
capabilities/shop/ledger/test.sh
capabilities/payments/test.sh
capabilities/counter/test.sh
capabilities/counter/trial/test.sh
capabilities/counter/host/test.sh
capabilities/quest/test.sh
capabilities/interaction/test.sh
capabilities/counter/supplier/test.sh
capabilities/locations/test.sh
capabilities/storefront/test.sh
capabilities/trip/test.sh
lua5.4 test.lua
lua5.4 test-season.lua
python3 -m unittest discover -s research -p 'test_*.py'
if [[ ${1:-} == --phone ]]; then phone/test.sh; fi
