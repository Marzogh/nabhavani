#!/bin/sh
set -eu

plugin_dir=$(CDPATH= cd "$(dirname "$0")" && pwd)
artifacts="$plugin_dir/Artifacts"
frameworks="$artifacts/Frameworks"
release=v0.6.0
archive="libmpv-xcframeworks_${release}_macos-universal-video-encodersgpl.tar.gz"
sha256=9c5fa2c63f5410d4394b3ffeb9ef37e0c06b98f682a781f02fe8d71c9a1303d4

if [ -d "$frameworks/Mpv.xcframework" ] &&
   [ -d "$frameworks/Avfilter.xcframework" ] &&
   [ -f "$frameworks/.archive-sha256" ] &&
   [ "$(cat "$frameworks/.archive-sha256")" = "$sha256" ]; then
  exit 0
fi

mkdir -p "$artifacts"
scratch=$(mktemp -d "$artifacts/.prepare.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' HUP INT TERM

verify_archive() {
  printf '%s  %s\n' "$sha256" "$1" | /usr/bin/shasum -a 256 -c
}

if [ ! -f "$artifacts/$archive" ] || ! verify_archive "$artifacts/$archive"; then
  printf 'Downloading macOS libmpv %s and its FFmpeg filters\n' "$release"
  /usr/bin/curl --fail --location --show-error --progress-bar --retry 2 \
    "https://github.com/media-kit/libmpv-darwin-build/releases/download/$release/$archive" \
    -o "$scratch/$archive"
  verify_archive "$scratch/$archive"
  mv "$scratch/$archive" "$artifacts/$archive"
fi

printf 'Extracting the verified macOS media frameworks\n'
mkdir "$scratch/Frameworks"
/usr/bin/tar -xzf "$artifacts/$archive" --strip-components 1 -C "$scratch/Frameworks"
test -d "$scratch/Frameworks/Mpv.xcframework"
test -d "$scratch/Frameworks/Avfilter.xcframework"
printf '%s\n' "$sha256" > "$scratch/Frameworks/.archive-sha256"
rm -rf "$frameworks"
mv "$scratch/Frameworks" "$frameworks"
