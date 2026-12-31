#!/bin/sh
# Makes the file people download: dist/CodeLurk-<version>.dmg, with its checksum beside it.
set -eu
cd "$(dirname "$0")/.."
scripts/build-app.sh --universal
file="CodeLurk-$(cat VERSION).dmg"
inside=$(mktemp -d)
trap 'rm -rf "$inside"' EXIT
cp -R dist/CodeLurk.app "$inside/"
ln -s /Applications "$inside/Applications"
rm -f "dist/$file"
hdiutil create -quiet -volname CodeLurk -srcfolder "$inside" -fs HFS+ -format UDZO "dist/$file"
(cd dist && shasum -a 256 "$file" > "$file.sha256" && cat "$file.sha256")
