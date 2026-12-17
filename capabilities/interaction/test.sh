#!/usr/bin/env bash
# N02 · contextual interaction: adapter tests, examples and a scripted preview run.
set -euo pipefail
cd "$(dirname "$0")"
lua5.4 test.lua
out=$(lua5.4 preview.lua -s "a;a;w;w;wait 200;lt;wait 400;right;lt;s;s;s;s;s;s")
grep -q "> browse key_lento gen 1 token 1" <<<"$out"
grep -q "> cancel key_lento gen 1 token 1 (walked away)" <<<"$out"
echo "interaction preview: ok"
