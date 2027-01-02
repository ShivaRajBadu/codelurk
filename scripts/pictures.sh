#!/bin/sh
# Makes the film and the pictures in the README, from the real window and a made-up project. You'll see the window for a moment.
# Needs cwebp and img2webp: brew install webp
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
swift build --product UIChecks
checks=.build/debug/UIChecks
"$checks" --pictures "$out"
"$checks" --film "$out"
"$checks" --film --dark "$out"
for f in "$out"/film-*/frames.txt; do img2webp "$f"; done
cp "$out"/film-*.webp docs/images/
for f in "$out"/*.png; do cwebp -quiet -lossless -z 9 "$f" -o "docs/images/$(basename "$f" .png).webp"; done
rm -r "$out"
