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
get_source vicehook 0x000NULL/vicehook c4f35328796b0b5119c0e2b1412a7839b10870fe
get_source minhook TsudaKageyu/minhook 9fbd087432700d73fc571118d6a9697a36443d88
get_source larp-phone aaddrruuss/larp-phone-mod 4406d43eea249800cb8f4a37fd61f701cab47ef3
./build.sh
./phone/build.sh
./package.sh
(cd "$CLUB_BUILD/FishingClub-0.3.0-test" && sha256sum -c SHA256SUMS)
