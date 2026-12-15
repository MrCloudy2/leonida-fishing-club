#!/usr/bin/env bash
# F05b native tension cue: offline tests from a clean checkout (C++17, Python 3.12+). No game data.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=.build/tension-native
mkdir -p "$out"
flags=(-std=c++17 -O2 -Wall -Wextra -Wpedantic -Werror -ffp-contract=off)
cxx=${CXX:-c++}
"$cxx" "${flags[@]}" capabilities/tension-native/test.cpp -o "$out/test"
"$cxx" "${flags[@]}" capabilities/tension-native/tool.cpp -o "$out/tool"
"$out/test"
# Address and undefined-behaviour sanitizers over the same tests, when the compiler has them.
if "$cxx" "${flags[@]}" -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
     capabilities/tension-native/test.cpp -o "$out/test-san" 2>/dev/null; then
  "$out/test-san"
else
  echo "sanitizers unavailable, skipped"
fi
# Differential: every rank against the merged Python reference, bit for bit.
python3 -B capabilities/tension-native/differential.py --seeds "${F05B_SEEDS:-40}" --tool "$out/tool" \
  --write-ops "$out/synthetic.ops"
# Deterministic frames: hidden, rank 0 and rank 4 at four resolutions against the golden hashes.
"$out/tool" preview --ops "$out/synthetic.ops" --out "$out/golden" --no-png
if ! diff -u capabilities/tension-native/golden-frames.txt "$out/golden/hashes.txt"; then
  echo "frame hashes changed; inspect the previews, then refresh golden-frames.txt" >&2
  exit 1
fi
# Second compiler, when present, must agree with the views and the frames.
if [[ -z ${CXX:-} ]] && command -v clang++ >/dev/null; then
  clang++ "${flags[@]}" capabilities/tension-native/tool.cpp -o "$out/tool-clang"
  python3 -B capabilities/tension-native/differential.py --seeds 8 --tool "$out/tool-clang" >/dev/null
  "$out/tool-clang" preview --ops "$out/synthetic.ops" --out "$out/golden-clang" --no-png
  diff -u capabilities/tension-native/golden-frames.txt "$out/golden-clang/hashes.txt"
  echo "clang++ agrees"
fi
python3 -B -m unittest discover -s capabilities/tension-native -p 'test_*.py'
