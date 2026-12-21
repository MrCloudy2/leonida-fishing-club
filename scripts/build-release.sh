#!/usr/bin/env bash
# Build outside the game runtime. The caller supplies the Windows cross toolchain.
set -euo pipefail
cd "$(dirname "$0")/.."
export CLUB_ENV="$(realpath "${CLUB_ENV:-../larp-build/env.sh}")"
test -f "$CLUB_ENV" || { echo 'Set CLUB_ENV to the cross-build shell environment.' >&2; exit 1; }
export CLUB_BUILD="$PWD/.build/release"
export CLUB_PHONE_SRC="$CLUB_BUILD/larp-phone"
mkdir -p "$CLUB_BUILD"
get_source() {
    local path="$CLUB_BUILD/$1" upstream="$2" commit="$3"
    if [[ ! -e "$path" ]]; then
        git init -q "$path"
        git -C "$path" fetch -q --depth 1 "https://github.com/$upstream.git" "$commit"
        git -C "$path" checkout -q --detach FETCH_HEAD
    fi
    if [[ $(git -C "$path" rev-parse HEAD) != "$commit" || -n $(git -C "$path" status --porcelain) ]]; then
        echo "Expected clean $upstream at $commit in $path" >&2
        exit 1
    fi
}
get_source vicehook 0x000NULL/vicehook 3f0355fbf38e41e9000ab6252ce04a7a60064d9e
get_source minhook TsudaKageyu/minhook 9fbd087432700d73fc571118d6a9697a36443d88
get_source larp-phone aaddrruuss/larp-phone-mod 4406d43eea249800cb8f4a37fd61f701cab47ef3
# Only ViceMenu comes from the official archive. Never run its installer.
asset=ViceHook-0.27.1-windows-x64.zip
zip=${VICEHOOK_ZIP:-$CLUB_BUILD/$asset}
if [[ ! -e "$zip" && -z ${VICEHOOK_ZIP:-} ]]; then
    curl -fsSL "https://github.com/0x000NULL/vicehook/releases/download/v0.27.1/$asset" -o "$zip.tmp"
    mv "$zip.tmp" "$zip"
fi
echo "37d386ba9ffe739c5cccdfa72eb494ab686b62d46a0b8bbb6450a3e4cd57e15d  $zip" | sha256sum -c -
unzip -p "$zip" bin/ViceMenu.asi > "$CLUB_BUILD/ViceMenu.asi"
echo "ca2f38dbd937b4e5ec127f63491cb07be1b4f42890af0a657a176c2b9bcd04a0  $CLUB_BUILD/ViceMenu.asi" | sha256sum -c -
./build.sh
./phone/build.sh
./package.sh
(cd "$CLUB_BUILD/FishingClub-0.3.1-test" && sha256sum -c SHA256SUMS)
