#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
sdk/test.sh
dir=../.build/phone-test
mkdir -p ../.build/phone
for art in club log; do
    rsvg-convert "$art.svg" | magick png:- -depth 8 "rgba:../.build/phone/$art.rgba"
done
cp "${CLUB_FONT:-/usr/share/fonts/TTF/DejaVuSans-Bold.ttf}" ../.build/phone/DejaVuSans-Bold.ttf
mkdir -p "$dir/src"
cp test.lock "$dir/Cargo.lock"
cat > "$dir/Cargo.toml" <<'TOML'
[package]
name = "phone-test"
version = "0.1.0"
edition = "2024"
[dependencies]
fontdue = "0.9.5"
TOML
cp sdk/lib.rs "$dir/src/phone_sdk.rs"
cp host_test.rs "$dir/src/host_test.rs"
{
echo '#![allow(dead_code,unused_imports)]'
echo 'fn home()->std::path::PathBuf {std::path::PathBuf::new()}'
sed -e "s@../../club.rgba@../../phone/club.rgba@g;s@../../log.rgba@../../phone/log.rgba@g" -e '/^use crate::phone_screen/d' -e '/^pub fn start()/,$d' apps.rs
echo 'mod host_test;'
echo 'fn main(){host_test::main()}'
} > "$dir/src/main.rs"
cd "$dir"; CLUB_REPO="$(cd ../.. && pwd)" cargo run --locked --quiet
for name in home species detail Cooler Competition Quests; do
  magick -depth 8 -size 432x768 "bgra:$name.bgra" "$name.png"
done
for name in demo-tides demo-spots demo-board; do
  magick -depth 8 -size 432x768 "bgra:$name.bgra" "$name.png"
done
magick montage demo-tides.png demo-spots.png demo-board.png -tile 3x1 -geometry 258x459+2+0 -background black demo.png
magick montage home.png species.png detail.png Cooler.png Competition.png Quests.png -tile 3x2 -geometry 258x459+2+0 -background black check.png
