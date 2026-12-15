#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
source "${CLUB_ENV:-../../larp-build/env.sh}"
base="${CLUB_PHONE_SRC:-../../mod-dev/research/larp-phone}"
dest="${CLUB_BUILD:-../../mod-dev/build-club}/phone"
test "$(git -C "$base" rev-parse HEAD)" = 4406d43eea249800cb8f4a37fd61f701cab47ef3
mkdir -p "$dest"
cp -r "$base"/{src,Cargo.toml,LICENSE} "$dest/"
cp "${CLUB_FONT:-/usr/share/fonts/TTF/DejaVuSans-Bold.ttf}" "$dest/DejaVuSans-Bold.ttf"
cp "${CLUB_FONT_LICENSE:-/usr/share/licenses/ttf-dejavu/LICENSE}" "$dest/FONT-LICENSE"
cp Cargo.lock "$dest/"
cp apps.rs "$dest/src/phone_yt/apps.rs"
# P02: the SDK is compiled into the host as a private module of apps.rs.
cp sdk/lib.rs "$dest/src/phone_yt/phone_sdk.rs"
cp hud_probe.rs "$dest/src/phone_yt/hud_probe.rs"
for art in club log; do
    cp "$art.svg" "$dest/"
    rsvg-convert "$art.svg" | magick png:- -depth 8 "rgba:$dest/$art.rgba"
    test "$(stat -c %s "$dest/$art.rgba")" = 262144
done
python3 prepare.py "$dest"
cd "$dest"
cargo build --locked --target x86_64-pc-windows-msvc --release --no-default-features --features phone --lib
cp "$CARGO_TARGET_DIR/x86_64-pc-windows-msvc/release/club_phone.dll" .
